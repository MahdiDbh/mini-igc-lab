#!/usr/bin/env bash
#
# 02-init-intermediate.sh : création de l'AC intermédiaire
#
#   1. prépare la base de l'AC (index.txt, serial, crlnumber, newcerts/)
#   2. génère la clé privée de l'intermédiaire (RSA 4096, AES-256)
#   3. crée une demande de certificat (CSR)
#   4. la RACINE signe la CSR -> certificat de l'intermédiaire (5 ans, pathlen:0)
#   5. construit la chaîne de confiance certs/chain.pem
#
# Usage : ./scripts/02-init-intermediate.sh   (depuis la racine du dépôt)

set -euo pipefail

# ---------- Paramètres ----------
CONFIG="ca.cnf"

ROOT_KEY="root-ca/private/root.key"
ROOT_CERT="root-ca/root.crt"
ROOT_SERIAL="root-ca/root.srl"        # numéros de série attribués par la racine

INT_DIR="intermediate-ca"
INT_KEY="$INT_DIR/private/intermediate.key"
INT_CSR="$INT_DIR/intermediate.csr"
INT_CERT="$INT_DIR/intermediate.crt"
CHAIN="certs/chain.pem"

DAYS=1825                              # 5 ans
KEY_BITS=4096
SUBJECT="/C=FR/O=Mini IGC Lab/CN=Mini IGC Lab Intermediate CA"

# ---------- Garde-fous ----------
if [[ ! -f "$CONFIG" || ! -d scripts ]]; then
  echo "Erreur : lance ce script depuis la racine du dépôt (ca.cnf introuvable)." >&2
  exit 1
fi

if [[ ! -f "$ROOT_KEY" || ! -f "$ROOT_CERT" ]]; then
  echo "Erreur : AC racine absente. Lance d'abord ./scripts/01-init-root.sh" >&2
  exit 1
fi

if [[ -e "$INT_KEY" || -e "$INT_CERT" ]]; then
  echo "Erreur : une AC intermédiaire existe déjà ($INT_KEY ou $INT_CERT)." >&2
  echo "Supprime-la volontairement si tu veux vraiment recommencer." >&2
  exit 1
fi

# ---------- 1. Base de données de l'AC ----------
echo "==> Préparation de la base de l'AC intermédiaire"
mkdir -p "$INT_DIR/private" "$INT_DIR/newcerts" certs
chmod 700 "$INT_DIR/private"

: > "$INT_DIR/index.txt"                       # registre vide
openssl rand -hex 16 > "$INT_DIR/serial"       # premier n° de série : aléatoire, 128 bits
echo 1000 > "$INT_DIR/crlnumber"               # numéro de la première CRL

# ---------- 2. Clé privée de l'intermédiaire ----------
echo "==> Génération de la clé de l'intermédiaire (NOUVELLE phrase de passe, différente de la racine)"
openssl genpkey -algorithm RSA \
  -pkeyopt rsa_keygen_bits:"$KEY_BITS" \
  -aes-256-cbc \
  -out "$INT_KEY"
chmod 400 "$INT_KEY"

# ---------- 3. Demande de certificat (CSR) ----------
echo "==> Création de la CSR (phrase de passe de l'INTERMÉDIAIRE)"
openssl req -new \
  -config "$CONFIG" \
  -key "$INT_KEY" \
  -subj "$SUBJECT" \
  -out "$INT_CSR"

# ---------- 4. La racine signe l'intermédiaire ----------
echo "==> Signature par l'AC racine (phrase de passe de la RACINE)"
openssl x509 -req \
  -in "$INT_CSR" \
  -CA "$ROOT_CERT" -CAkey "$ROOT_KEY" \
  -CAserial "$ROOT_SERIAL" -CAcreateserial \
  -days "$DAYS" -sha256 \
  -extfile "$CONFIG" -extensions v3_intermediate_ca \
  -out "$INT_CERT"

rm -f "$INT_CSR"   # la CSR n'a plus d'utilité une fois le certificat émis

# ---------- 5. Chaîne de confiance ----------
# Ordre : du bas vers le haut (intermédiaire, puis racine)
cat "$INT_CERT" "$ROOT_CERT" > "$CHAIN"

# ---------- 6. Contrôles ----------
echo "==> AC intermédiaire créée :"
openssl x509 -in "$INT_CERT" -noout -subject -issuer -dates
openssl verify -CAfile "$ROOT_CERT" "$INT_CERT"
