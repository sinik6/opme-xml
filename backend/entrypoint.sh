#!/bin/sh
set -eu

if [ -n "${DB_HOST:-}" ]; then
    echo "[entrypoint] Waiting for PostgreSQL at ${DB_HOST}:${DB_PORT:-5432}..."
    python - <<'PY'
import os
import sys
import time
import psycopg2

host = os.environ.get("DB_HOST", "localhost")
port = int(os.environ.get("DB_PORT", "5432"))
dbname = os.environ.get("DB_NAME", "opme_db")
user = os.environ.get("DB_USER", "postgres")
password = os.environ.get("DB_PASSWORD", "")

for attempt in range(1, 31):
    try:
        conn = psycopg2.connect(
            host=host,
            port=port,
            dbname=dbname,
            user=user,
            password=password,
            connect_timeout=3,
        )
        conn.close()
        print(f"[entrypoint] PostgreSQL is ready (attempt {attempt}).")
        sys.exit(0)
    except Exception as exc:
        if attempt == 30:
            print(f"[entrypoint] PostgreSQL unavailable after 30 attempts: {exc}", file=sys.stderr)
            sys.exit(1)
        time.sleep(1)
PY
fi

# Detect web server command to avoid migration/collectstatic race conditions with celery_worker & celery_beat
IS_WEB_CMD="false"
case "${1:-}" in
    gunicorn|uvicorn|daphne)
        IS_WEB_CMD="true"
        ;;
    python|python3)
        case "${2:-} ${3:-}" in
            *runserver*) IS_WEB_CMD="true" ;;
        esac
        ;;
esac

RUN_MIGRATIONS="${RUN_MIGRATIONS:-$IS_WEB_CMD}"
RUN_COLLECTSTATIC="${RUN_COLLECTSTATIC:-$IS_WEB_CMD}"

if [ "$RUN_MIGRATIONS" = "true" ] || [ "$RUN_MIGRATIONS" = "1" ]; then
    echo "[entrypoint] Applying database migrations..."
    python manage.py migrate --noinput
fi

if [ "$RUN_COLLECTSTATIC" = "true" ] || [ "$RUN_COLLECTSTATIC" = "1" ]; then
    echo "[entrypoint] Collecting static files into /app/staticfiles..."
    python manage.py collectstatic --noinput
fi

exec "$@"
