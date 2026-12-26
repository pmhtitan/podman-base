#!/bin/sh
# Ejecuta `npm ci` solo si package-lock.json ha cambiado (entorno de test).
set -e
cd /var/www/html

if [ ! -f package-lock.json ]; then
    echo "No hay package-lock.json todavía; nada que instalar."
    exit 0
fi

hash=$(md5sum package-lock.json | cut -d' ' -f1)
if [ ! -f node_modules/.lock-md5 ] || [ "$(cat node_modules/.lock-md5)" != "$hash" ]; then
    echo "package-lock.json ha cambiado -> npm ci"
    npm ci --no-audit --no-fund
    echo "$hash" > node_modules/.lock-md5
fi
