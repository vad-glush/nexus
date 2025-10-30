# Limit Exceed Load Test

Скрипт: `test_limit_exceed.sh` — генерирует HTTP‑запросы к реальным репозиториям Nexus, чтобы накручивать счётчики Usage Center (Requests Per Day / Month).

## Требования
- Запущенный Nexus из `NEXUS_WORK/docker-compose.yml`
- Доступность UI по `http://localhost:8081`

## Быстрый старт (250k запросов)

```bash
POSTGRES_URL=http://localhost:8081 \
POSTGRES_USER=admin \
POSTGRES_PASSWORD=admin123 \
TARGET_REQUESTS=250000 \
BATCH_SIZE=1000 \
bash NEXUS_WORK/777/test_limit_exceed.sh | tee NEXUS_WORK/777/limit_exceed_$(date +%Y%m%d_%H%M%S).log
```

Параметры можно опускать — у скрипта есть значения по умолчанию. `H2_URL` необязателен.

## Переменные окружения
- `POSTGRES_URL` — базовый URL Nexus (по умолчанию `http://localhost:8081`)
- `POSTGRES_USER` — логин (по умолчанию `admin`)
- `POSTGRES_PASSWORD` — пароль (по умолчанию `admin123`)
- `TARGET_REQUESTS` — целевое число запросов (по умолчанию 20550)
- `BATCH_SIZE` — размер одного пакета запросов (по умолчанию 1000)
- `H2_URL`, `H2_USER`, `H2_PASSWORD` — второй инстанс (опционально)

## Примечания
- Скрипт периодически запрашивает API `repositories` и делает обращения к нескольким репозиториям (`maven-releases`, `maven-snapshots`, `maven-central`).
- Для ускорения можно запускать несколько инстансов параллельно в отдельных терминалах/сеансах.


