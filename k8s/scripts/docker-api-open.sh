#!/usr/bin/env bash
# docker-api-open.sh — DEMO (NEBEZPEČNÉ): vystaví Docker API na VM2 na TCP 2375
# (BEZ TLS, BEZ autentizace) přes systemd drop-in a restartuje docker.
# → v 09-host-docker-api.sh se pak spustí ÚTOČNÁ větev. Zpět: ./docker-api-close.sh
#
# Expozici řešíme systemd drop-inem (ne 'hosts' v daemon.json — to koliduje s
# '-H fd://' a dockerd by nenastartoval). Idempotentní: ExecStart bereme z VENDOR
# unitu, takže opakované spuštění nepřidává TCP dvakrát.
#
# POZOR: spouštěj JEN na vlastní laboratorní VM2. Restart dockeru krátce shodí
# pody běžící na VM2 (k3s agent). Vyžaduje root (sám se povýší přes sudo).
set -euo pipefail
[[ $EUID -ne 0 ]] && exec sudo -E bash "$0" "$@"
source "$(dirname "$0")/lib.sh"

PORT="${DOCKER_API_PORT:-2375}"
DROPIN_DIR="/etc/systemd/system/docker.service.d"
DROPIN="$DROPIN_DIR/10-expose-tcp.conf"

bad "NEBEZPEČNÉ DEMO: vystavuji Docker API na tcp://0.0.0.0:${PORT} (bez TLS/auth)."

# POJISTKA: 'hosts' v daemon.json koliduje s -H flagem → docker by nenastartoval.
# TCP řešíme výhradně drop-inem (flag), takže 'hosts' z daemon.json odstraníme.
DAEMON_JSON="/etc/docker/daemon.json"
if [[ -f "$DAEMON_JSON" ]] && grep -q '"hosts"' "$DAEMON_JSON"; then
  warn "daemon.json obsahuje 'hosts' → koliduje s -H flagem. Odstraňuji (záloha .bak.*)."
  cp "$DAEMON_JSON" "${DAEMON_JSON}.bak.$(date +%s)"
  if command -v jq >/dev/null 2>&1; then
    tmp="$(mktemp)"; jq 'del(.hosts)' "$DAEMON_JSON" > "$tmp" && mv "$tmp" "$DAEMON_JSON"
  else
    sed -i '/"hosts"/d' "$DAEMON_JSON"
  fi
  say "Klíč 'hosts' z daemon.json odstraněn."
fi

BASE_UNIT="$(systemctl show -p FragmentPath --value docker 2>/dev/null || true)"
[[ -z "$BASE_UNIT" || ! -f "$BASE_UNIT" ]] && { bad "Nenašel jsem unit docker.service — je docker nainstalovaný?"; exit 1; }
ORIG_EXEC="$(awk -F'ExecStart=' '/^ExecStart=/{print $2; exit}' "$BASE_UNIT")"
[[ -z "$ORIG_EXEC" ]] && { bad "Nenašel jsem původní ExecStart v $BASE_UNIT"; exit 1; }

mkdir -p "$DROPIN_DIR"
cat > "$DROPIN" <<EOF
[Service]
ExecStart=
ExecStart=${ORIG_EXEC} -H tcp://0.0.0.0:${PORT}
EOF
say "Zapsán drop-in ${DROPIN}:"
run cat "$DROPIN"

systemctl daemon-reload
run systemctl restart docker
sleep 2

if ss -ltn 2>/dev/null | grep -q ":${PORT} "; then
  bad "Docker API teď POSLOUCHÁ na :${PORT} → útočná větev 09 je aktivní."
else
  warn "Port ${PORT} zatím nevidím (ss). Zkontroluj: systemctl status docker ; journalctl -u docker -n30"
fi
good "Hotovo. Spusť teď  ./09-host-docker-api.sh  (uvidíš ÚTOK). Zpět: ./docker-api-close.sh"
