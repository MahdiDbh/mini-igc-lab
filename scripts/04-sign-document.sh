#!/usr/bin/env bash
#
# 04-sign-document.sh : Sara signe un contrat (signature CMS détachée)
#
#   entrée : docs/contrat.txt       (créé s'il n'existe pas)
#   sortie : docs/contrat.txt.p7s   (signature + certificats de Sara et de l'intermédiaire)
#
# Usage : ./scripts/04-sign-document.sh   (depuis la racine du dépôt)

set -euo pipefail

DOC="docs/contrat.txt"
SIG="$DOC.p7s"
CERT="certs/sara.crt"
KEY="certs/private/sara.key"
INT_CERT="intermediate-ca/intermediate.crt"

# ---------- Garde-fous ----------
if [[ ! -f ca.cnf || ! -d scripts ]]; then
  echo "Erreur : lance ce script depuis la racine du dépôt (ca.cnf introuvable)." >&2
  exit 1
fi
if [[ ! -f "$CERT" || ! -f "$KEY" ]]; then
  echo "Erreur : certificat ou clé de Sara absent. Lance d'abord ./scripts/03-issue-cert.sh" >&2
  exit 1
fi
if [[ -e "$SIG" ]]; then
  echo "Erreur : $SIG existe déjà. Supprime-le si tu veux signer à nouveau." >&2
  exit 1
fi

# ---------- 1. Le document ----------
mkdir -p docs
if [[ ! -e "$DOC" ]]; then
  cat > "$DOC" <<'TXT'
CONTRAT DE DEMONSTRATION (document fictif)

Sara s'engage a livrer le projet Mini IGC Lab.
Montant : 1000 euros.
TXT
  echo "==> Document créé : $DOC"
fi

# ---------- 2. La signature ----------
echo "==> Signature de $DOC (phrase de passe de SARA)"
openssl cms -sign -binary \
  -in "$DOC" \
  -signer "$CERT" -inkey "$KEY" \
  -certfile "$INT_CERT" \
  -md sha256 \
  -outform DER -out "$SIG"

echo "==> Signature créée :"
ls -l "$DOC" "$SIG"
