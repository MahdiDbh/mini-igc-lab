#!/usr/bin/env bash
#
# 05-verify-document.sh : vérifie la signature du contrat
#
#   Test 1 : document original        -> la vérification doit RÉUSSIR
#   Test 2 : copie avec 1 ligne ajoutée -> la vérification doit ÉCHOUER
#
# Aucune clé privée ni phrase de passe : tout le monde peut vérifier.
# Le contrat original n'est jamais modifié (le test 2 utilise une copie temporaire).
#
# Usage : ./scripts/05-verify-document.sh   (depuis la racine du dépôt)

set -euo pipefail

DOC="docs/contrat.txt"
SIG="$DOC.p7s"
ROOT_CERT="root-ca/root.crt"

# ---------- Garde-fous ----------
for f in "$DOC" "$SIG" "$ROOT_CERT"; do
  if [[ ! -f "$f" ]]; then
    echo "Erreur : $f introuvable. Lance ce script depuis la racine du dépôt, après l'étape 4." >&2
    exit 1
  fi
done

TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

# verify <document> : vérifie le document avec la signature de Sara
verify() {
  openssl cms -verify -binary \
    -inform DER -in "$SIG" \
    -content "$1" \
    -CAfile "$ROOT_CERT" \
    -signer "$TMP/signer.crt" \
    -out /dev/null
}

# ---------- Test 1 : original ----------
echo "==> Test 1 : document original"
if ! verify "$DOC"; then
  echo "ÉCHEC : la signature du document original est invalide." >&2
  exit 1
fi
echo "Signataire : $(openssl x509 -in "$TMP/signer.crt" -noout -subject)"

# ---------- Test 2 : copie modifiée ----------
echo
echo "==> Test 2 : copie du document avec une ligne ajoutée (l'erreur est attendue)"
cp "$DOC" "$TMP/contrat-modifie.txt"
echo "Montant modifie : 9000 euros." >> "$TMP/contrat-modifie.txt"

if verify "$TMP/contrat-modifie.txt"; then
  echo "ÉCHEC : un document modifié a été accepté !" >&2
  exit 1
fi

echo
echo "==> OK : original accepté, document modifié rejeté."
