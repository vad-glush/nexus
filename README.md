NEXUS_WORK quick start

1) Copy ENV_EXAMPLE.txt to .env and adjust values
2) docker compose --env-file .env -f NEXUS_WORK/docker-compose.yml up -d --build
3) Start load:
   - HTTP: TOTAL_REQUESTS=400000 CONCURRENCY=100 bash NEXUS_WORK/load/http-load.sh
   - Mixed: REQS=100000 CONC=100 TAGS=50 bash NEXUS_WORK/load/run-all.sh
4) Bump Quartz next_fire_time by job name:
   - One job by name:
     PGPASSWORD=... JOB_NAME="my-job" NEXT_IN_SECS=86400 bash NEXUS_WORK/scripts/bump_next_fire_by_job.sh
   - Bulk by filter:
     PGPASSWORD=... FILTER="Metrics" UPDATE_ALL=1 NEXT_IN_SECS=86400 bash NEXUS_WORK/scripts/bump_next_fire_by_job.sh

Notes
- Bump scripts join `nexus.qrtz_job_details` with `nexus.qrtz_triggers`, so they are robust to job ID changes across restarts.
- Set `NEXT_EPOCH` to an absolute epoch millis (e.g., 1759171562000) to target a specific time.


Usage counter block (optional)
- To temporarily stop the Usage Center "Requests Per Day" counter from growing, you can block DB inserts for the metric `content_request_count`.
- Script: `scripts/block_usage_counter.sh` (uses `psql` and standard `PG*` env vars; defaults match this compose stack).

Examples:
```bash
# See status and current row counts
bash NEXUS_WORK/scripts/block_usage_counter.sh status

# Enable block (reversible)
bash NEXUS_WORK/scripts/block_usage_counter.sh enable

# Disable block and restore default behavior
bash NEXUS_WORK/scripts/block_usage_counter.sh disable
```

Notes:
- The block is implemented as a `BEFORE INSERT` trigger on `nexus.metrics_log` which drops rows where `metric_name='content_request_count'`.
- Does not affect artifact serving; fully reversible.

