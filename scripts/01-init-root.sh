#!/usr/bin/env bash
#
# 01-init-root.sh : création de l'AC racine
#
#   - clé privée RSA 4096, chiffrée en AES-256 (phrase de passe demandée)
#   - certificat auto-signé, valable 10 ans
#   - extensions : CA:TRUE, keyCertSign + cRLSign (critical)
#
# Usage : ./scripts/01-init-root.sh   (depuis la racine du dépôt)

set -euo pipefail

# ---------- Paramètres ----------
ROOT_DIR="root-ca"
KEY="$ROOT_DIR/private/root.key"
CERT="$ROOT_DIR/root.crt"
DAYS=3650                       # 10 ans
KEY_BITS=4096
SUBJECT="/C=FR/O=Mini IGC Lab/CN=Mini IGC Lab Root CA"

# ---------- Garde-fous ----------
# 1. On doit être à la racine du dépôt (les chemins sont relatifs)
if [[ ! -d "$ROOT_DIR" || ! -d scripts ]]; then
  echo "Erreur : lance ce script depuis la racine du dépôt (mini-igc-lab/)." >&2
  exit 1
fi

# 2. Ne JAMAIS écraser une racine existante : cela casserait toute la chaîne
if [[ -e "$KEY" || -e "$CERT" ]]; then
  echo "Erreur : une AC racine existe déjà ($KEY ou $CERT)." >&2
  echo "Supprime-la volontairement si tu veux vraiment recommencer." >&2
  exit 1
fi

# ---------- 1. Dossier privé ----------
mkdir -p "$ROOT_DIR/private"
chmod 700 "$ROOT_DIR/private"

# ---------- 2. Clé privée chiffrée ----------
echo "==> Génération de la clé privée RSA $KEY_BITS bits (choisis une phrase de passe, 4 caractères min.)"
openssl genpkey -algorithm RSA \
  -pkeyopt rsa_keygen_bits:"$KEY_BITS" \
  -aes-256-cbc \
  -out "$KEY"
chmod 400 "$KEY"

# ---------- 3. Certificat auto-signé ----------
echo "==> Création du certificat auto-signé (saisis la phrase de passe de la clé)"
openssl req -x509 -new \
  -key "$KEY" \
  -sha256 -days "$DAYS" \
  -subj "$SUBJECT" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -out "$CERT"

# ---------- 4. Contrôles ----------
echo "==> AC racine créée :"
openssl x509 -in "$CERT" -noout -subject -issuer -dates
openssl verify -CAfile "$CERT" "$CERT"
