#!/usr/bin/env bash
# 12 — AC15: statická analýza Trivy (shift-left, PŘED nasazením). Misconfigurace
# v Kubernetes MANIFESTECH přes 'trivy config' — privileged, root, hostPath,
# image :latest, chybějící limity … — insecure vs secure.
# Nepotřebuje běžící cluster ani kubectl — čte jen soubory.
# (Pozn.: CVE sken image přes 'trivy image' je součástí projektu A, ne B.)
set -euo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/env.sh" 2>/dev/null || true
MANIFESTS="$(cd "$(dirname "$0")/../manifests" && pwd)"

if ! command -v trivy >/dev/null 2>&1; then
  bad "trivy není nainstalován."
  say "Instalace (oficiální skript, jako v projektu A):"
  echo "  curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sudo sh -s -- -b /usr/local/bin"
  echo
  say "Co tento skript po instalaci spustí:"
  echo "  trivy config $MANIFESTS/insecure   # odhalí privileged, root, hostPath, chybějící limity"
  echo "  trivy config $MANIFESTS/secure     # výrazně čistší výsledek"
  exit 1
fi

good "Trivy: $(trivy --version 2>/dev/null | head -1)"
say "Statická analýza manifestů před nasazením — doplňuje runtime obrany (RBAC/PSA/NetworkPolicy)."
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
good "Trivy hotovo: 'trivy config' chytí misconfigurace v manifestech už v CI (shift-left) —"
good "insecure vs secure jasně odliší, ještě než pod naběhne. (CVE sken image řeší projekt A.)"
