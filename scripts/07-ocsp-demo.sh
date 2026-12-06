#!/usr/bin/env bash
#
# 07-ocsp-demo.sh : demande au répondeur OCSP le statut du certificat de Sara
#
#   Démarre le répondeur (port 2560), pose la question, puis l'arrête.
#   À lancer AVANT la révocation (good) et APRÈS (revoked).
#
# Usage : ./scripts/07-ocsp-demo.sh   (depuis la racine du dépôt)

set -euo pipefail

PORT=2560
INT_CERT="intermediate-ca/intermediate.crt"
INDEX="intermediate-ca/index.txt"

# ---------- Garde-fous ----------
for f in "$INT_CERT" "$INDEX" root-ca/root.crt certs/sara.crt certs/ocsp.crt certs/private/ocsp.key; do
  if [[ ! -f "$f" ]]; then
    echo "Erreur : $f introuvable. Lance ce script depuis la racine du dépôt, après l'étape 3." >&2
    exit 1
  fi
done

LOG="$(mktemp)"
PID=""
cleanup() {
  if [[ -n "$PID" ]]; then kill "$PID" 2>/dev/null || true; fi
  rm -f -- "$LOG"
}
trap cleanup EXIT

# ---------- 1. Démarrer le répondeur ----------
echo "==> Démarrage du répondeur OCSP sur le port $PORT"
openssl ocsp -index "$INDEX" -port "$PORT" \
  -rsigner certs/ocsp.crt -rkey certs/private/ocsp.key \
  -CA "$INT_CERT" > "$LOG" 2>&1 &
PID=$!

# Attendre qu'il soit prêt (5 secondes maximum)
for _ in {1..25}; do
  if grep -q "waiting for OCSP" "$LOG" || ! kill -0 "$PID" 2>/dev/null; then break; fi
  sleep 0.2
done
if ! kill -0 "$PID" 2>/dev/null || ! grep -q "waiting for OCSP" "$LOG"; then
  echo "Erreur : le répondeur n'a pas démarré (port $PORT déjà utilisé ?)" >&2
  cat "$LOG" >&2
  exit 1
fi

# ---------- 2. Poser la question ----------
echo "==> Statut du certificat de Sara ?"
openssl ocsp -issuer "$INT_CERT" -cert certs/sara.crt \
  -url "http://127.0.0.1:$PORT" -timeout 5 \
  -CAfile root-ca/root.crt -verify_other "$INT_CERT"
