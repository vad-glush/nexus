#!/usr/bin/env bash
set -euo pipefail

# Block or allow writes of the per-request usage metric in Nexus DB
# Actions:
#   enable  - create trigger to drop inserts for METRIC_NAME (default: content_request_count)
#   disable - drop trigger and function (restores normal counting)
#   status  - show trigger presence and current row counts
#
# Connection (standard libpq env):
#   PGHOST, PGPORT, PGUSER, PGPASSWORD, PGDATABASE
# Defaults match docker-compose in NEXUS_WORK

ACTION=${1:-}
METRIC_NAME=${METRIC_NAME:-content_request_count}

export PGHOST=${PGHOST:-localhost}
export PGPORT=${PGPORT:-5432}
export PGUSER=${PGUSER:-nexus}
export PGDATABASE=${PGDATABASE:-nexus}
: "${PGPASSWORD:=nexuspass}"

psql_exec() {
  psql -v ON_ERROR_STOP=1 -Atc "$1"
}

create_function() {
  psql -v ON_ERROR_STOP=1 -c \
    "CREATE OR REPLACE FUNCTION nexus.block_usage_metric() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN IF NEW.metric_name=''${METRIC_NAME}'' THEN RETURN NULL; ELSE RETURN NEW; END IF; END;';" >/dev/null
}

create_trigger() {
  psql_exec "CREATE TRIGGER trg_block_usage_metric
             BEFORE INSERT ON nexus.metrics_log
             FOR EACH ROW EXECUTE FUNCTION nexus.block_usage_metric();"
}

drop_trigger() {
  psql -v ON_ERROR_STOP=1 -c \
    "DROP TRIGGER IF EXISTS trg_block_usage_metric ON nexus.metrics_log;" >/dev/null
}

drop_function() {
  psql -v ON_ERROR_STOP=1 -c \
    "DROP FUNCTION IF EXISTS nexus.block_usage_metric();" >/dev/null
}

show_status() {
  echo "Connection: host=$PGHOST db=$PGDATABASE user=$PGUSER"
  echo "Metric guarded: ${METRIC_NAME}"
  echo "-- Trigger presence --"
  psql_exec "SELECT CASE WHEN EXISTS (
                SELECT 1 FROM pg_trigger t
                JOIN pg_class c ON c.oid=tgrelid
                JOIN pg_namespace n ON n.oid=c.relnamespace
                WHERE t.tgname='trg_block_usage_metric'
                  AND n.nspname='nexus' AND c.relname='metrics_log')
              THEN 'enabled' ELSE 'disabled' END;"
  echo "-- Row counts in nexus.metrics_log --"
  psql -F $'\t' -v ON_ERROR_STOP=1 -Atc \
    "SELECT metric_name, count(*) FROM nexus.metrics_log
       GROUP BY metric_name ORDER BY metric_name;" || true
}

usage() {
  cat <<USAGE
Usage:
  METRIC_NAME=content_request_count \
  PGHOST=postgres PGUSER=nexus PGPASSWORD=nexuspass PGDATABASE=nexus \
  ${0##*/} <enable|disable|status>

Examples:
  ${0##*/} status
  ${0##*/} enable
  ${0##*/} disable
USAGE
}

wait_for_table() {
  echo "[block_usage_counter.sh] Waiting for table nexus.metrics_log to exist..."
  for i in {1..90}; do  # 3 минуты по 2 секунды
    if psql -v ON_ERROR_STOP=1 -tAc "SELECT to_regclass('nexus.metrics_log') IS NOT NULL;" | grep -q t; then
      echo "[block_usage_counter.sh] Table nexus.metrics_log is present."
      return 0
    fi
    sleep 2
  done
  echo "[block_usage_counter.sh] Timeout: nexus.metrics_log not present after 180s. Blocker not applied." >&2
  return 1
}

case "${ACTION}" in
  enable)
    echo "Enabling block for metric '${METRIC_NAME}'..."
    wait_for_table || exit 1
    create_function
    drop_trigger || true
    create_trigger
    echo "Done."
    ;;
  disable)
    echo "Disabling block..."
    drop_trigger || true
    drop_function || true
    echo "Done."
    ;;
  status)
    show_status
    ;;
  *)
    usage; exit 2;
    ;;
esac


