#!/usr/bin/env bash
# 12 — AC15: statická analýza Trivy (shift-left, PŘED nasazením). Dva nezávislé režimy:
#   trivy config — misconfigurace v MANIFESTECH (privileged, root, hostPath,
#                  :latest, chybějící limity …) — insecure vs secure.
#   trivy image  — známé CVE v OS/balíčcích použitého image.
# Nepotřebuje běžící cluster ani kubectl — čte jen soubory a image.
# (Dřív byl tenhle sken součástí 12-golden-standard.sh; teď samostatně.)
set -euo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/env.sh" 2>/dev/null || true
MANIFESTS="$(cd "$(dirname "$0")/../manifests" && pwd)"
SCAN_IMAGE="${SCAN_IMAGE:-alpine:3.19}"

if ! command -v trivy >/dev/null 2>&1; then
  bad "trivy není nainstalován."
  say "Instalace (oficiální skript, jako v projektu A):"
  echo "  curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sudo sh -s -- -b /usr/local/bin"
  echo
  say "Co tento skript po instalaci spustí:"
  echo "  trivy config $MANIFESTS/insecure   # odhalí privileged, root, hostPath, chybějící limity"
  echo "  trivy config $MANIFESTS/secure     # výrazně čistší výsledek"
  echo "  trivy image  $SCAN_IMAGE           # CVE v obsahu image"
  exit 1
fi

good "Trivy: $(trivy --version 2>/dev/null | head -1)"
say "Statická analýza před nasazením — doplňuje runtime obrany (RBAC/PSA/NetworkPolicy)."
pause

echo
say "1) Misconfig sken INSECURE manifestů (čekáme nálezy HIGH/CRITICAL):"
say "   (privileged, runAsUser:0, hostPath, image :latest, chybějící limity …)"
run trivy config --quiet --severity HIGH,CRITICAL "$MANIFESTS/insecure" || true
pause

echo
say "2) Misconfig sken SECURE manifestů (čekáme výrazně méně / 0):"
run trivy config --quiet --severity HIGH,CRITICAL "$MANIFESTS/secure" || true
pause

echo
say "3) CVE sken použitého image ($SCAN_IMAGE):"
run trivy image --quiet --severity HIGH,CRITICAL "$SCAN_IMAGE" || true
pause

echo
good "Trivy hotovo: 'trivy config' chytí misconfigurace v manifestech už v CI (shift-left),"
good "'trivy image' najde známé CVE v obsahu image. Obojí ještě PŘED tím, než pod naběhne."
