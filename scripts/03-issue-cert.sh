#!/usr/bin/env bash
#
# 03-issue-cert.sh : l'AC intermédiaire émet deux certificats
#
#   - Sara : signature de documents (extensions [usr_sign] de ca.cnf)
#            clé chiffrée : c'est une personne, elle tape sa phrase de passe
#   - OCSP : signature des réponses OCSP (extensions [ocsp] de ca.cnf)
#            clé NON chiffrée : un service doit démarrer sans humain
#            (en production : clé dans un HSM)
#
# Usage : ./scripts/03-issue-cert.sh   (depuis la racine du dépôt)

set -euo pipefail

CONFIG="ca.cnf"
CHAIN="certs/chain.pem"
PRIV_DIR="certs/private"
DAYS=375

# ---------- Garde-fous ----------
if [[ ! -f "$CONFIG" || ! -d scripts ]]; then
  echo "Erreur : lance ce script depuis la racine du dépôt (ca.cnf introuvable)." >&2
  exit 1
fi
if [[ ! -f intermediate-ca/intermediate.crt || ! -f "$CHAIN" ]]; then
  echo "Erreur : AC intermédiaire absente. Lance d'abord ./scripts/02-init-intermediate.sh" >&2
  exit 1
fi

mkdir -p "$PRIV_DIR"
chmod 700 "$PRIV_DIR"

# ---------- Fonction d'émission ----------
# issue <nom> <sujet> <section d'extensions> <chiffrer la clé : yes|no>
issue() {
  local name="$1" subject="$2" ext="$3" encrypt="$4"
  local key="$PRIV_DIR/$name.key"
  local csr="certs/$name.csr"
  local crt="certs/$name.crt"

  if [[ -e "$crt" ]]; then
    echo "==> $crt existe déjà : émission ignorée."
    return 0
  fi

  echo
  echo "==================== $name ===================="

  # 1. Clé privée du titulaire
  if [[ "$encrypt" == "yes" ]]; then
    echo "==> Clé de $name (choisis SA phrase de passe)"
    openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -aes-256-cbc -out "$key"
  else
    echo "==> Clé de $name (non chiffrée : service automatique)"
    openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out "$key"
  fi
  chmod 400 "$key"

  # 2. CSR : le titulaire demande un certificat
  echo "==> CSR de $name"
  openssl req -new -config "$CONFIG" -key "$key" -subj "$subject" -out "$csr"

  # 3. L'AC intermédiaire émet le certificat
  #    `openssl ca` : vérifie la politique, attribue le n° de série,
  #    inscrit le certificat dans index.txt, en garde une copie dans newcerts/
  echo "==> Émission par l'AC intermédiaire (phrase de passe de l'INTERMÉDIAIRE, puis 'y' deux fois)"
  openssl ca -config "$CONFIG" \
    -extensions "$ext" \
    -days "$DAYS" -notext \
    -in "$csr" -out "$crt"

  rm -f "$csr"

  # 4. Contrôle
  openssl verify -CAfile root-ca/root.crt -untrusted intermediate-ca/intermediate.crt "$crt"
}

issue sara "/C=FR/O=Mini IGC Lab/CN=Sara" usr_sign yes
issue ocsp "/C=FR/O=Mini IGC Lab/CN=Mini IGC Lab OCSP Responder" ocsp no

echo
echo "==> Base de l'AC (intermediate-ca/index.txt) :"
cat intermediate-ca/index.txt
