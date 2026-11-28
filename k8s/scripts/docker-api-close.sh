#!/usr/bin/env bash
# docker-api-close.sh — OBRANA: zruší vystavení Docker API (jen unix socket),
# zapíše zpevněný /etc/docker/daemon.json a restartuje docker.
# → v 09-host-docker-api.sh se pak spustí OBRANNÁ větev. Opak: ./docker-api-open.sh
#
# daemon.json ZÁMĚRNĚ bez 'hosts' (nekoliduje se systemd '-H fd://') a bez
# 'userns-remap' (na k3s nodu rušivý — relokace /var/lib/docker). Jen bezpečné
# zpevnění: no-new-privileges, icc:false, live-restore.
#
# POZOR: spouštěj JEN na vlastní laboratorní VM2. Restart dockeru krátce shodí
# pody běžící na VM2 (k3s agent). Vyžaduje root (sám se povýší přes sudo).
set -euo pipefail
[[ $EUID -ne 0 ]] && exec sudo -E bash "$0" "$@"
source "$(dirname "$0")/lib.sh"

PORT="${DOCKER_API_PORT:-2375}"
DROPIN="/etc/systemd/system/docker.service.d/10-expose-tcp.conf"
DAEMON_JSON="/etc/docker/daemon.json"

good "OBRANA: ruším vystavení Docker API a zpevňuji daemon.json."

# 1) Odstraň drop-in, který vystavoval TCP (z docker-api-open.sh).
if [[ -f "$DROPIN" ]]; then
  rm -f "$DROPIN"
  say "Odstraněn drop-in ${DROPIN} → TCP expozice zrušena."
else
  say "Drop-in ${DROPIN} neexistuje → TCP expozice už není."
fi

# 2) Zpevněný daemon.json (záloha předchozího).
mkdir -p /etc/docker
[[ -f "$DAEMON_JSON" ]] && cp "$DAEMON_JSON" "${DAEMON_JSON}.bak.$(date +%s)" && say "Záloha: ${DAEMON_JSON}.bak.*"
cat > "$DAEMON_JSON" <<'JSON'
{
  "no-new-privileges": true,
  "icc": false,
  "live-restore": true
}
JSON
say "Zapsán ${DAEMON_JSON}:"
run cat "$DAEMON_JSON"

systemctl daemon-reload
run systemctl restart docker
sleep 2

if ss -ltn 2>/dev/null | grep -q ":${PORT} "; then
  bad "Port ${PORT} pořád POSLOUCHÁ! Zkontroluj další drop-iny v /etc/systemd/system/docker.service.d/ nebo 'hosts' v daemon.json."
else
  good "Docker API na :${PORT} už NEposlouchá → obranná větev 09 je aktivní."
fi
good "Hotovo. Spusť teď  ./09-host-docker-api.sh  (uvidíš OBRANU). Zpět: ./docker-api-open.sh"
