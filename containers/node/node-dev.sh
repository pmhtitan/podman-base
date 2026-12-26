#!/bin/sh
# Arranque de ws-node: espera a que exista el proyecto, instala dependencias
# si faltan y levanta el servidor de Vite con HMR.
cd /var/www/html

if [ ! -f package.json ]; then
    echo "[ws-node] No hay package.json todavía. Crea el proyecto con 'make laravel-new'."
    echo "[ws-node] Esperando..."
    while [ ! -f package.json ]; do sleep 5; done
    sleep 10   # deja terminar a composer create-project
fi

if [ ! -d node_modules ]; then
    echo "[ws-node] Instalando dependencias npm..."
    npm install
fi

echo "[ws-node] Arrancando Vite en 0.0.0.0:${VITE_PORT:-5173}"
exec npm run dev -- --host 0.0.0.0 --port "${VITE_PORT:-5173}" --strictPort
