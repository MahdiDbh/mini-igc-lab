#!/usr/bin/env bash
#
# check-expiry.sh : supervision de l'IGC
#
#   Contrôle la date d'expiration des certificats et le Next Update de la CRL.
#   Sous le seuil, envoie une alerte sur Discord.
#
# Configuration (variables d'environnement ou fichier .env, voir .env.example) :
#   DISCORD_WEBHOOK_URL    URL du webhook (secret, jamais versionné)
#   ALERT_THRESHOLD_DAYS   seuil pour les certificats (30 jours par défaut)
#   CRL_THRESHOLD_DAYS     seuil pour la CRL (7 jours par défaut)
#
# Code de sortie : 0 = tout va bien, 1 = alerte, 2 = erreur (fichier absent, envoi raté)

set -euo pipefail

# Se placer à la racine du dépôt : permet le lancement depuis cron
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# ---------- Configuration ----------
# Une variable déjà définie dans l'environnement passe avant le fichier .env
ENV_URL="${DISCORD_WEBHOOK_URL:-}"
ENV_CERT="${ALERT_THRESHOLD_DAYS:-}"
ENV_CRL="${CRL_THRESHOLD_DAYS:-}"
if [[ -f .env ]]; then
  # shellcheck disable=SC1091
  source ./.env
fi
WEBHOOK="${ENV_URL:-${DISCORD_WEBHOOK_URL:-}}"
CERT_DAYS="${ENV_CERT:-${ALERT_THRESHOLD_DAYS:-30}}"
CRL_DAYS="${ENV_CRL:-${CRL_THRESHOLD_DAYS:-7}}"

INDEX="intermediate-ca/index.txt"
CRL="intermediate-ca/intermediate.crl"
ALERTS=()
ERROR=0

# ---------- Fonctions ----------
# check <nom> <date d'expiration> <seuil en jours>
check() {
  local name="$1" end="$2" threshold="$3" left
  left=$(( ($(date -d "$end" +%s) - $(date +%s)) / 86400 ))
  if (( $(date -d "$end" +%s) <= $(date +%s) )); then
    echo "[ALERTE] $name : EXPIRÉ depuis le $end"
    ALERTS+=("$name : EXPIRÉ depuis le $end")
  elif (( left < threshold )); then
    echo "[ALERTE] $name : expire dans $left jours ($end)"
    ALERTS+=("$name : expire dans $left jours ($end)")
  else
    echo "[OK]     $name : $left jours restants"
  fi
}

# missing <fichier> : un fichier absent est aussi une alerte
missing() {
  echo "[ERREUR] $1 : fichier absent"
  ALERTS+=("$1 : fichier absent")
  ERROR=1
}

is_revoked() {
  local serial
  serial="$(openssl x509 -in "$1" -noout -serial)"
  awk -F'\t' -v s="${serial#serial=}" '$1 == "R" && $4 == s { found = 1 } END { exit !found }' "$INDEX"
}

# ---------- 1. Certificats ----------
echo "==> Certificats (seuil : $CERT_DAYS jours)"
for cert in root-ca/root.crt intermediate-ca/intermediate.crt certs/ocsp.crt certs/sara.crt; do
  if [[ ! -f "$cert" ]]; then
    missing "$cert"
  elif is_revoked "$cert"; then
    echo "[INFO]   $cert : révoqué, expiration ignorée"
  else
    end="$(openssl x509 -in "$cert" -noout -enddate)"
    check "$cert" "${end#notAfter=}" "$CERT_DAYS"
  fi
done

# ---------- 2. CRL ----------
echo "==> CRL (seuil : $CRL_DAYS jours)"
if [[ ! -f "$CRL" ]]; then
  missing "$CRL"
else
  end="$(openssl crl -in "$CRL" -noout -nextupdate)"
  check "$CRL" "${end#nextUpdate=}" "$CRL_DAYS"
fi

# ---------- 3. Alerte Discord ----------
if (( ${#ALERTS[@]} == 0 )); then
  echo "==> Tout va bien, aucune alerte."
  exit 0
fi

if [[ -z "$WEBHOOK" ]]; then
  echo "==> Alerte NON envoyée : DISCORD_WEBHOOK_URL n'est pas défini (voir .env.example)." >&2
  exit 2
fi

MESSAGE="**Mini IGC Lab : action requise**"
for alert in "${ALERTS[@]}"; do MESSAGE+="\\n- $alert"; done

# L'URL est passée par l'entrée standard : elle n'apparaît pas dans `ps aux`
if curl --config - --fail --silent --show-error --max-time 10 \
     --header "Content-Type: application/json" \
     --data "{\"content\": \"$MESSAGE\"}" --output /dev/null <<< "url = \"$WEBHOOK\""; then
  echo "==> Alerte envoyée sur Discord."
else
  echo "==> ÉCHEC de l'envoi sur Discord." >&2
  exit 2
fi

if (( ERROR )); then exit 2; fi
exit 1
