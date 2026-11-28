#!/usr/bin/env bash
# 05 — AC11: obrana proti 01-rbac-escalation.sh. Dedikovaný SA safeapp-sa s
# minimální Role a BEZ automountu tokenu. Ověříme, že dřívější postup (číst
# secrets, vytvářet pody) teď přes toto SA SELŽE.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/env.sh" 2>/dev/null || true
NS_SECURE="${NS_SECURE:-secure-demo}"
require_kubectl
# Fallback, kdyz na nodu neni samostatna binarka kubectl (jen "k3s kubectl"):
if ! command -v kubectl >/dev/null 2>&1; then kubectl() { k3s kubectl "$@"; }; fi
MANIFESTS="$(cd "$(dirname "$0")/../manifests" && pwd)"
SA="system:serviceaccount:${NS_SECURE}:safeapp-sa"

good "Obrana (AC11): minimální RBAC + automountServiceAccountToken: false."
say "Nasadíme namespace secure-demo a minimální RBAC."
pause

echo
say "1) Nasazení (namespace z 01-workload + RBAC z 02-rbac-minimal):"
# Namespace je definovaný v 01-workload.yaml; vytvoříme ho bez závislosti na image.
kubectl get ns "$NS_SECURE" >/dev/null 2>&1 || \
  kubectl create ns "$NS_SECURE" >/dev/null
kube_apply "$MANIFESTS/secure/02-rbac-minimal.yaml"
pause

echo
say "2) REÁLNÉ pokusy jménem SA (impersonace přes --as) — přesně postupy z 01, teď padnou."
say "   RBAC se vyhodnotí pro '${C_BLD}${SA}${C_RST}', takže API vrátí tvrdou hlášku Forbidden."
echo
say "2a) Vylistovat secrets v namespace (v 01 takhle unikly):"
expect_fail "SA safeapp-sa NESMÍ číst secrets" -- \
  kubectl get secrets --as="$SA" -n "$NS_SECURE"
echo
say "2b) Přečíst konkrétní secret (v 01 se takhle dešifroval):"
expect_fail "SA safeapp-sa NESMÍ číst app-secrets" -- \
  kubectl get secret app-secrets --as="$SA" -n "$NS_SECURE" -o yaml
echo
say "2c) Vytvořit pod (v 01 takhle vznikl attacker-pod):"
expect_fail "SA safeapp-sa NESMÍ vytvářet pody" -- \
  kubectl run attacker-pod --image=alpine:latest --as="$SA" -n "$NS_SECURE" --command -- sleep 3600
echo
say "2d) Cokoli v kube-system (v 01 odtud šly číst systémové secrets):"
expect_fail "SA safeapp-sa NESMÍ nic v kube-system" -- \
  kubectl get secrets --as="$SA" -n kube-system
echo
say "   Co SA naopak SMÍ (minimální nutné právo — čtení ConfigMap) → projde bez chyby:"
run kubectl get configmaps --as="$SA" -n "$NS_SECURE"
pause

echo
say "3) Token se do podů safeapp vůbec neautomountuje (automountServiceAccountToken: false):"
run kubectl -n "$NS_SECURE" get sa safeapp-sa -o jsonpath='{.automountServiceAccountToken}{"\n"}'
echo "   → false znamená, že v kontejneru žádný token /var/run/secrets/.../token není."
pause

echo
say "3b) Důkaz ZEVNITŘ podu: spustíme diagnostický pod jako safeapp-sa (automount: false)"
say "    a zkusíme se z něj autentizovat vůči API serveru — bez tokenu to padne."
# Idempotentně: případný starý pod smažeme, aby šel skript spustit opakovaně.
kubectl -n "$NS_SECURE" delete pod rbac-notoken --ignore-not-found >/dev/null 2>&1 || true
run kubectl -n "$NS_SECURE" run rbac-notoken --image=alpine:3.19 --restart=Never \
  --overrides='{"spec":{"serviceAccountName":"safeapp-sa","automountServiceAccountToken":false}}' \
  --command -- sleep 3600
if wait_pod "$NS_SECURE" run=rbac-notoken 60; then
  echo
  say "   V podu NENÍ adresář s tokenem (SA volume se vůbec nenamountoval):"
  run kubectl -n "$NS_SECURE" exec rbac-notoken -- sh -c 'ls -la /var/run/secrets/kubernetes.io/serviceaccount/ 2>&1 || true'
  echo
  say "   Volání API zevnitř podu bez tokenu → server tě bere jako system:anonymous a odmítne:"
  expect_fail "autentizace z podu bez tokenu (system:anonymous)" -- \
    kubectl -n "$NS_SECURE" exec rbac-notoken -- \
    wget --no-check-certificate -T 5 -O- "https://kubernetes.default.svc/api/v1/namespaces/${NS_SECURE}/secrets"
else
  warn "Diagnostický pod rbac-notoken nenaběhl (image/pull?) → in-pod test přeskočen."
fi
# Úklid diagnostického podu.
kubectl -n "$NS_SECURE" delete pod rbac-notoken --ignore-not-found >/dev/null 2>&1 || true
pause

echo
good "Výsledek: i kdyby se útočník dostal do podu, nemá token (páka B) ani práva (páka A) → postup z 01 selže."
