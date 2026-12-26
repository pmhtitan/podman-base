#!/usr/bin/env bash
# =============================================================================
#  sync-code: sincroniza A (workspace, /src, solo lectura) -> B (test, /dest)
#
#  sync.sh run   -> sincronización inicial + vigilancia (según SYNC_MODE)
#  sync.sh once  -> una sincronización y termina (lo usa `make test`)
# =============================================================================
set -uo pipefail

SRC="${SYNC_SRC:-/src}"
DEST="${SYNC_DEST:-/dest}"
MODE="${SYNC_MODE:-watch}"
DEBOUNCE="${SYNC_DEBOUNCE:-1}"
EXCLUDES=/etc/sync-code/excludes.txt
LOCK=/tmp/sync-code.lock

# Carpetas que no se vigilan con inotify: son enormes (vendor, node_modules)
# o cambian constantemente sin interés para los tests (storage, logs...).
WATCH_EXCLUDE="^${SRC}/(\.git|vendor|node_modules|storage|bootstrap/cache|public/hot|public/build|\.phpunit\.cache|coverage)(/|$)"

log() { echo "[sync-code-test $(date +%H:%M:%S)] $*"; }

do_sync() {
    # flock evita dos rsync simultáneos (watcher + `make test-sync`)
    flock "$LOCK" rsync -a --delete --exclude-from="$EXCLUDES" "$SRC/" "$DEST/"
}

if [ "${1:-run}" = "once" ]; then
    do_sync && log "Sincronización puntual completada."
    exit $?
fi

if [ ! -d "$SRC" ]; then
    log "ERROR: no existe $SRC"
    exit 1
fi

log "Sincronización inicial $SRC -> $DEST"
do_sync && log "Inicial completada."

if [ "$MODE" = "manual" ]; then
    log "SYNC_MODE=manual: solo se sincroniza con 'make test-sync' / 'make test'."
    exec sleep infinity
fi

log "Vigilando cambios (debounce ${DEBOUNCE}s)..."
while true; do
    # Bloquea hasta el primer cambio; luego espera DEBOUNCE para agrupar ráfagas
    if inotifywait -qq -r \
        -e modify,create,delete,move,attrib \
        --exclude "$WATCH_EXCLUDE" \
        "$SRC"; then
        sleep "$DEBOUNCE"
        do_sync && log "Cambios sincronizados."
    else
        # Si inotify falla (p.ej. límite fs.inotify.max_user_watches), polling
        log "inotifywait falló; reintentando en modo polling (5s)."
        sleep 5
        do_sync
    fi
done
