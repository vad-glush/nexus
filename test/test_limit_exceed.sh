#!/bin/bash

# Тест для выхода за лимит 20,000 запросов в день
# Текущий счетчик: 450 / 20,000

echo "🚀 Тест для выхода за лимит 20,000 запросов в день"
echo "=================================================="

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    echo -e "${BLUE}[$(date '+%H:%M:%S')]${NC} $1"
}

success() {
    echo -e "${GREEN}✅${NC} $1"
}

warning() {
    echo -e "${YELLOW}⚠️${NC} $1"
}

error() {
    echo -e "${RED}❌${NC} $1"
}

# Конфигурация (переопределяется переменными окружения)
# Основной Nexus (PostgreSQL)
POSTGRES_URL=${POSTGRES_URL:-${NEXUS_URL:-"http://localhost:8081"}}
POSTGRES_USER=${POSTGRES_USER:-${ADMIN_USER:-"admin"}}
POSTGRES_PASSWORD=${POSTGRES_PASSWORD:-${ADMIN_PASS:-${ADMIN_PASSWORD:-"admin123"}}}

# Второй Nexus (опционально, для сравнительных прогонов); если URL пустой — будет пропущен
H2_URL=${H2_URL:-${SECONDARY_NEXUS_URL:-""}}
H2_USER=${H2_USER:-${SECONDARY_ADMIN_USER:-$POSTGRES_USER}}
H2_PASSWORD=${H2_PASSWORD:-${SECONDARY_ADMIN_PASS:-${SECONDARY_ADMIN_PASSWORD:-$POSTGRES_PASSWORD}}}

# Функция для получения метрик
get_metrics() {
    local url=$1
    local user=$2
    local password=$3
    
    local metrics=$(curl -s -u "$user:$password" "$url/service/rest/v1/monthly-metrics" 2>/dev/null)
    
    if [ $? -eq 0 ] && [ -n "$metrics" ]; then
        echo "$metrics" | jq -r '.[0] | "\(.requestCount) \(.componentCount)"' 2>/dev/null
    else
        echo "ERROR"
    fi
}

# Функция для отображения метрик
display_metrics() {
    local postgres_metrics=$1
    local h2_metrics=$2
    local iteration=$3
    
    echo ""
    echo "================================================================"
    log "Итерация $iteration - Текущие метрики:"
    echo ""
    
    printf "%-15s %-15s %-15s\n" "Версия" "Запросы" "Компоненты"
    echo "------------------------------------------------------------"
    
    if [ "$postgres_metrics" != "ERROR" ]; then
        IFS=' ' read -r postgres_requests postgres_components <<< "$postgres_metrics"
        printf "%-15s %-15s %-15s\n" "PostgreSQL" "$postgres_requests" "$postgres_components"
    else
        printf "%-15s %-15s %-15s\n" "PostgreSQL" "ОШИБКА" "ОШИБКА"
    fi
    
    if [ "$h2_metrics" != "ERROR" ]; then
        IFS=' ' read -r h2_requests h2_components <<< "$h2_metrics"
        printf "%-15s %-15s %-15s\n" "H2" "$h2_requests" "$h2_components"
    else
        printf "%-15s %-15s %-15s\n" "H2" "$h2_requests" "$h2_components"
    fi
    
    echo ""
}

# Функция для получения списка репозиториев
get_repositories() {
    local url=$1
    local user=$2
    local password=$3
    
    local repos=$(curl -s -u "$user:$password" "$url/service/rest/v1/repositories" 2>/dev/null)
    
    if [ $? -eq 0 ] && [ -n "$repos" ]; then
        echo "$repos" | jq -r '.[].name' 2>/dev/null
    else
        echo ""
    fi
}

# Функция для создания запросов к репозиториям
make_repository_requests() {
    local url=$1
    local user=$2
    local password=$3
    local version_name=$4
    local count=$5
    
    log "Делаем $count запросов к $version_name..."
    
    # Получаем список репозиториев
    local repos=$(get_repositories "$url" "$user" "$password")
    
    if [ -z "$repos" ]; then
        warning "Не удалось получить список репозиториев для $version_name"
        return
    fi
    
    # Берем первые 3 репозитория
    local repo_array=($repos)
    local selected_repos=("${repo_array[@]:0:3}")
    
    log "Используем репозитории: ${selected_repos[*]}"
    
    # Делаем запросы к каждому репозиторию
    for repo in "${selected_repos[@]}"; do
        log "Запросы к репозиторию: $repo"
        
        for i in $(seq 1 $((count / 3))); do
            # Запрос к корню репозитория
            local response1=$(curl -s -o /dev/null -w "%{http_code}" \
                -u "$user:$password" \
                "$url/repository/$repo/")
            
            # Запрос к метаданным (если это Maven репозиторий)
            local response2="200"
            if [[ "$repo" == *"maven"* ]]; then
                response2=$(curl -s -o /dev/null -w "%{http_code}" \
                    -u "$user:$password" \
                    "$url/repository/$repo/maven-metadata.xml")
            fi
            
            # Запрос к несуществующему файлу (должен вернуть 404, но запрос засчитается)
            local response3=$(curl -s -o /dev/null -w "%{http_code}" \
                -u "$user:$password" \
                "$url/repository/$repo/test-file-$(date +%s)-$i.txt")
            
            # Проверяем на ограничения скорости (HTTP 429)
            if [ "$response1" = "429" ] || [ "$response2" = "429" ] || [ "$response3" = "429" ]; then
                error "Обнаружено ограничение скорости (HTTP 429) в $version_name!"
                return 1
            fi
            
            if [ $((i % 100)) -eq 0 ]; then
                echo -n "."
            fi
        done
        echo ""
    done
    
    success "Завершены запросы к $version_name"
    return 0
}

# Основной тест
log "Начинаем тест для выхода за лимит..."
echo ""

# Получаем начальные метрики
log "Получение начальных метрик..."
initial_postgres=$(get_metrics "$POSTGRES_URL" "$POSTGRES_USER" "$POSTGRES_PASSWORD")
initial_h2=$(get_metrics "$H2_URL" "$H2_USER" "$H2_PASSWORD")

display_metrics "$initial_postgres" "$initial_h2" "0 (начальные)"

# Конфигурация нагрузки
# TARGET_REQUESTS — общее количество запросов; BATCH_SIZE — размер одного пакета
TARGET_REQUESTS=${TARGET_REQUESTS:-20550}
BATCH_SIZE=${BATCH_SIZE:-1000}

log "Цель: $TARGET_REQUESTS запросов (batch=$BATCH_SIZE)"

# Делаем запросы пакетами
total_batches=$(( (TARGET_REQUESTS + BATCH_SIZE - 1) / BATCH_SIZE ))
done_reqs=0
for batch in $(seq 1 $total_batches); do
    remaining=$((TARGET_REQUESTS - done_reqs))
    this_batch=$(( remaining > BATCH_SIZE ? BATCH_SIZE : remaining ))

    log "Пакет $batch из $total_batches (size=$this_batch)"

    # Делаем запросы к PostgreSQL версии
    if ! make_repository_requests "$POSTGRES_URL" "$POSTGRES_USER" "$POSTGRES_PASSWORD" "PostgreSQL" $this_batch; then
        error "Обнаружено ограничение в PostgreSQL версии!"
        break
    fi

    # Делаем запросы ко второму инстансу (если задан)
    if [ -n "$H2_URL" ]; then
        if ! make_repository_requests "$H2_URL" "$H2_USER" "$H2_PASSWORD" "H2" $this_batch; then
            error "Обнаружено ограничение во втором инстансе!"
            break
        fi
    fi

    done_reqs=$((done_reqs + this_batch))

    # Проверяем метрики каждые 5 пакетов
    if [ $((batch % 5)) -eq 0 ]; then
        log "Проверка метрик после пакета $batch..."
        current_postgres=$(get_metrics "$POSTGRES_URL" "$POSTGRES_USER" "$POSTGRES_PASSWORD")
        if [ -n "$H2_URL" ]; then
          current_h2=$(get_metrics "$H2_URL" "$H2_USER" "$H2_PASSWORD")
        else
          current_h2="ERROR"
        fi

        display_metrics "$current_postgres" "$current_h2" "$batch"

        # Проверяем, не превысили ли лимит
        if [ "$current_postgres" != "ERROR" ]; then
            IFS=' ' read -r postgres_requests postgres_components <<< "$current_postgres"
            if [ "$postgres_requests" -gt 200000 ]; then
                warning "PostgreSQL: превышен лимит 200,000 запросов (текущее значение: $postgres_requests)"
            fi
        fi

        if [ "$current_h2" != "ERROR" ]; then
            IFS=' ' read -r h2_requests h2_components <<< "$current_h2"
            if [ "$h2_requests" -gt 200000 ]; then
                warning "H2: превышен лимит 200,000 запросов (текущее значение: $h2_requests)"
            fi
        fi
    fi

    # Небольшая пауза между пакетами
    sleep 2
done

# Финальные метрики
log "Получение финальных метрик..."
final_postgres=$(get_metrics "$POSTGRES_URL" "$POSTGRES_USER" "$POSTGRES_PASSWORD")
if [ -n "$H2_URL" ]; then
  final_h2=$(get_metrics "$H2_URL" "$H2_USER" "$H2_PASSWORD")
else
  final_h2="ERROR"
fi

display_metrics "$final_postgres" "$final_h2" "ФИНАЛЬНЫЕ"

echo ""
log "Тестирование завершено!"
echo ""
log "Итоговые результаты:"
echo "==================="

# Сравниваем начальные и финальные значения
if [ "$initial_postgres" != "ERROR" ] && [ "$final_postgres" != "ERROR" ]; then
    IFS=' ' read -r initial_req initial_comp <<< "$initial_postgres"
    IFS=' ' read -r final_req final_comp <<< "$final_postgres"
    
    echo "PostgreSQL:"
    echo "  Начальные запросы: $initial_req"
    echo "  Финальные запросы: $final_req"
    echo "  Изменение: $((final_req - initial_req))"
    echo "  Лимит: 20,000"
    if [ "$final_req" -gt 20000 ]; then
        error "  СТАТУС: ПРЕВЫШЕН ЛИМИТ!"
    else
        success "  СТАТУС: В ПРЕДЕЛАХ ЛИМИТА"
    fi
fi

if [ "$initial_h2" != "ERROR" ] && [ "$final_h2" != "ERROR" ]; then
    IFS=' ' read -r initial_req initial_comp <<< "$initial_h2"
    IFS=' ' read -r final_req final_comp <<< "$final_h2"
    
    echo "H2:"
    echo "  Начальные запросы: $initial_req"
    echo "  Финальные запросы: $final_req"
    echo "  Изменение: $((final_req - initial_req))"
    echo "  Лимит: 20,000"
    if [ "$final_req" -gt 20000 ]; then
        error "  СТАТУС: ПРЕВЫШЕН ЛИМИТ!"
    else
        success "  СТАТУС: В ПРЕДЕЛАХ ЛИМИТА"
    fi
fi

echo ""
log "Тест завершен!"
