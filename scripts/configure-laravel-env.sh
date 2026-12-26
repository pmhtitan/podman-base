#!/usr/bin/env bash
# Ajusta el .env de Laravel (dentro de ws-php) para usar MySQL y Redis de los
# contenedores. Lo ejecuta `make laravel-new`; puedes relanzarlo con
# `make laravel-env` sin perder el resto de valores.
set -euo pipefail
ENV_FILE="${ENV_FILE:-/var/www/html/.env}"

[ -f "$ENV_FILE" ] || cp /var/www/html/.env.example "$ENV_FILE"

set_env() {
    local key="$1" value="$2"
    if grep -qE "^#?[[:space:]]*${key}=" "$ENV_FILE"; then
        sed -i -E "s|^#?[[:space:]]*${key}=.*|${key}=${value}|" "$ENV_FILE"
    else
        echo "${key}=${value}" >> "$ENV_FILE"
    fi
}

set_env APP_URL          "http://localhost:${APP_PORT:-8080}"

set_env DB_CONNECTION    mysql
set_env DB_HOST          mysql
set_env DB_PORT          3306
set_env DB_DATABASE      "${MYSQL_DATABASE:-laravel}"
set_env DB_USERNAME      "${MYSQL_USER:-laravel}"
set_env DB_PASSWORD      "${MYSQL_PASSWORD:-secret}"

set_env REDIS_CLIENT     phpredis
set_env REDIS_HOST       ws-redis
set_env REDIS_PORT       6379
set_env CACHE_STORE      redis
set_env SESSION_DRIVER   redis
set_env QUEUE_CONNECTION redis

echo ".env de Laravel configurado para MySQL (mysql) y Redis (ws-redis)."
