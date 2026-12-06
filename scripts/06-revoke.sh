#!/usr/bin/env bash
#
# 06-revoke.sh : révoque le certificat de Sara et publie la CRL
#
#   1. révocation (raison : keyCompromise) : index.txt passe de V à R
#   2. génération de la CRL, signée par l'AC intermédiaire
#   3. contrôle : le certificat de Sara doit être REJETÉ
#
# Si Sara est déjà révoquée, le script republie simplement une nouvelle CRL.
#
# Usage : ./scripts/06-revoke.sh   (depuis la racine du dépôt)

set -euo pipefail

CONFIG="ca.cnf"
CERT="certs/sara.crt"
CRL="intermediate-ca/intermediate.crl"
CHAIN="certs/chain.pem"
INDEX="intermediate-ca/index.txt"

# ---------- Garde-fous ----------
for f in "$CONFIG" "$CERT" "$CHAIN" "$INDEX"; do
  if [[ ! -f "$f" ]]; then
    echo "Erreur : $f introuvable. Lance ce script depuis la racine du dépôt, après l'étape 3." >&2
    exit 1
  fi
done
if [[ ! -f certs/ocsp.crt ]]; then
  echo "Erreur : certs/ocsp.crt absent. Lance d'abord ./scripts/03-issue-cert.sh," >&2
  echo "puis ./scripts/07-ocsp-demo.sh pour voir la réponse 'good' AVANT la révocation." >&2
  exit 1
fi

# ---------- 1. Révocation ----------
SERIAL="$(openssl x509 -in "$CERT" -noout -serial)"
SERIAL="${SERIAL#serial=}"
STATE="$(awk -F'\t' -v s="$SERIAL" '$4 == s { print $1 }' "$INDEX")"

if [[ "$STATE" == "R" ]]; then
  echo "==> Sara est déjà révoquée : publication d'une nouvelle CRL seulement."
else
  echo "La révocation pour keyCompromise est DÉFINITIVE."
  read -r -p "Révoquer le certificat de Sara ? (tape oui) : " answer
  if [[ "$answer" != "oui" ]]; then
    echo "Annulé : rien n'a été modifié."
    exit 1
  fi
  echo "==> Révocation (phrase de passe de l'INTERMÉDIAIRE)"
  openssl ca -config "$CONFIG" -revoke "$CERT" -crl_reason keyCompromise
fi

# ---------- 2. CRL ----------
echo "==> Génération de la CRL (phrase de passe de l'INTERMÉDIAIRE)"
openssl ca -config "$CONFIG" -gencrl -out "$CRL"
openssl crl -in "$CRL" -noout -lastupdate -nextupdate

# ---------- 3. Contrôle ----------
echo "==> Vérification avec la CRL (l'erreur 23 est attendue)"
RESULT="$(openssl verify -crl_check -CAfile "$CHAIN" -CRLfile "$CRL" "$CERT" 2>&1 || true)"
echo "$RESULT"
if [[ "$RESULT" != *"certificate revoked"* ]]; then
  echo "ÉCHEC : le certificat de Sara n'est pas vu comme révoqué." >&2
  exit 1
fi

echo
echo "==> OK : Sara est révoquée. Base de l'AC :"
cat "$INDEX"
