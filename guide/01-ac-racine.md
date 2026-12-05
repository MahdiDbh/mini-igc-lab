# Étape 1 : l'AC racine

Objectif : créer la **clé privée** et le **certificat auto-signé** de l'AC racine, dans un script
`scripts/01-init-root.sh`.

---

## 1. Théorie

### 1.1 Cryptographie asymétrique : la base de tout

Chaque entité possède une **paire de clés** :

- la **clé privée** reste secrète. Elle sert à **signer** ;
- la **clé publique** est diffusée. Elle sert à **vérifier** une signature.

Signer, c'est : calculer l'empreinte (hash, ex. SHA-256) des données, puis transformer cette empreinte
avec la clé privée. Vérifier, c'est : recalculer l'empreinte, et contrôler avec la clé publique qu'elle
correspond à la signature. Si un seul bit des données change, l'empreinte change, et la vérification échoue.

**Le problème** : une clé publique n'est qu'une suite d'octets. Rien ne dit à qui elle appartient.
C'est le rôle du **certificat**.

### 1.2 Le certificat X.509

Un certificat est un document qui dit : *« la clé publique X appartient à l'identité Y »*,
**signé par une autorité de certification (AC)**. Il contient notamment :

| Champ               | Contenu                                                        |
|---------------------|----------------------------------------------------------------|
| Subject             | L'identité du titulaire (`CN=`, `O=`, `C=`...)                 |
| Issuer              | L'identité de l'AC qui a signé                                 |
| Public Key          | La clé publique du titulaire                                   |
| Serial Number       | Numéro unique attribué par l'AC (sert à la révocation)         |
| Validity            | `Not Before` / `Not After`                                     |
| Extensions (v3)     | Ce que le certificat a le **droit** de faire                   |
| Signature           | La signature de l'AC sur tout ce qui précède                   |

### 1.3 Pourquoi la racine est « auto-signée »

Toute chaîne de confiance doit s'arrêter quelque part. La racine signe **son propre certificat** :
`Subject == Issuer`. Cette signature ne prouve rien en soi. La confiance dans la racine vient
d'**ailleurs** : on l'installe volontairement dans un *magasin de confiance* (navigateur, OS,
ou ici l'option `-CAfile`). C'est un **acte de confiance explicite**.

### 1.4 Pourquoi une racine + une intermédiaire

La racine ne signera **qu'une seule chose** : l'AC intermédiaire (étape 2). Comme elle ne sert presque
jamais, sa clé peut rester **hors ligne** (dans un coffre, un HSM déconnecté). Si l'intermédiaire, qui
travaille tous les jours, est compromise, on la révoque depuis la racine et on en recrée une. La confiance
des utilisateurs, ancrée dans la racine, n'est pas perdue.

### 1.5 Les extensions d'un certificat d'AC

| Extension                      | Valeur pour la racine     | Signification                                                    |
|--------------------------------|---------------------------|------------------------------------------------------------------|
| `basicConstraints`             | `critical, CA:TRUE`       | Ce certificat **est** une AC et peut signer d'autres certificats |
| `keyUsage`                     | `critical, keyCertSign, cRLSign` | La clé ne sert **qu'à** signer des certificats et des CRL |
| `subjectKeyIdentifier` (SKI)   | `hash`                    | Identifiant de la clé (empreinte de la clé publique)            |
| `authorityKeyIdentifier` (AKI) | `keyid`                   | Identifiant de la clé de l'émetteur. Pour une racine : AKI = SKI |

**`critical`** signifie : *un logiciel qui ne comprend pas cette extension doit rejeter le certificat*.
On le met sur les extensions qui restreignent les droits, pour qu'elles ne soient jamais ignorées.

> Remarque : on ne met **pas** de `pathlen` sur la racine. C'est l'intermédiaire qui aura `pathlen:0`
> (elle pourra signer des certificats finaux, mais pas d'autres AC).

### 1.6 Choix techniques

| Choix              | Valeur          | Pourquoi                                                                 |
|--------------------|-----------------|--------------------------------------------------------------------------|
| Algorithme         | RSA 4096 bits   | Clé à longue durée de vie (10 ans) : on prend de la marge. (ECDSA P-384 est une alternative moderne) |
| Hash de signature  | SHA-256         | Standard actuel. SHA-1 est cassé et refusé partout                       |
| Durée              | 3650 jours      | 10 ans. Une racine dure plus longtemps que ce qu'elle signe             |
| Protection de la clé | AES-256 + phrase de passe | Si le fichier fuit, il reste inutilisable sans la phrase de passe |
| Droits fichiers    | `private/` en 700, clé en 400 | Seul le propriétaire peut lire la clé                       |

---

## 2. Pratique

### 2.1 Les commandes à comprendre

**a) Préparer le dossier privé**

```bash
mkdir -p root-ca/private
chmod 700 root-ca/private
```

**b) Générer la clé privée chiffrée**

```bash
openssl genpkey -algorithm RSA \
  -pkeyopt rsa_keygen_bits:4096 \
  -aes-256-cbc \
  -out root-ca/private/root.key
chmod 400 root-ca/private/root.key
```

- `genpkey` : commande moderne de génération de clés (remplace `genrsa`) ;
- `-aes-256-cbc` : chiffre la clé sur disque. OpenSSL demande une phrase de passe.

**c) Créer le certificat auto-signé**

```bash
openssl req -x509 -new \
  -key root-ca/private/root.key \
  -sha256 -days 3650 \
  -subj "/C=FR/O=Mini IGC Lab/CN=Mini IGC Lab Root CA" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -out root-ca/root.crt
```

- `req` sert normalement à créer une **demande** de certificat (CSR). Avec `-x509`, il produit
  directement un certificat **auto-signé** ;
- `-subj` : le nom distingué (DN). `C` = pays, `O` = organisation, `CN` = nom commun ;
- `-addext` : ajoute une extension. OpenSSL 3 ajoute déjà SKI et AKI automatiquement.

### 2.2 Ce que tu dois écrire : `scripts/01-init-root.sh`

À toi d'assembler le script. Il doit :

1. commencer par `#!/usr/bin/env bash` puis `set -euo pipefail` (arrêt à la première erreur,
   variable non définie = erreur, erreur dans un pipe = erreur) ;
2. **refuser d'écraser** une racine existante : si `root-ca/private/root.key` existe déjà,
   afficher un message et sortir avec `exit 1` (écraser la racine casserait toute l'IGC) ;
3. créer `root-ca/private` avec les bons droits ;
4. générer la clé, puis le certificat ;
5. afficher à la fin le sujet et les dates du certificat (`openssl x509 -noout -subject -dates`).

Bonus : mettre le nom de l'AC et la durée dans des variables en haut du script.

Puis : `chmod +x scripts/01-init-root.sh` et lance-le **depuis la racine du dépôt**.

---

## 3. Vérifications

```bash
# 1. Lire le certificat
openssl x509 -in root-ca/root.crt -noout -text
```

À contrôler dans la sortie :
- `Issuer` et `Subject` sont **identiques** (auto-signé) ;
- `Public-Key: (4096 bit)` ;
- `Signature Algorithm: sha256WithRSAEncryption` ;
- `Basic Constraints: critical` / `CA:TRUE` ;
- `Key Usage: critical` / `Certificate Sign, CRL Sign` ;
- `Subject Key Identifier` == `Authority Key Identifier`.

```bash
# 2. Le certificat se vérifie contre lui-même
openssl verify -CAfile root-ca/root.crt root-ca/root.crt
# attendu : root-ca/root.crt: OK

# 3. La clé est bien chiffrée (doit demander la phrase de passe)
openssl pkey -in root-ca/private/root.key -noout

# 4. La clé et le certificat vont ensemble (les deux empreintes doivent être identiques)
openssl x509 -in root-ca/root.crt -noout -pubkey | sha256sum
openssl pkey -in root-ca/private/root.key -pubout | sha256sum

# 5. La clé ne partira PAS sur GitHub
git check-ignore -v root-ca/private/root.key
# attendu : .gitignore:...:**/private/   root-ca/private/root.key
git status    # root.key ne doit PAS apparaître
```

---

## 4. Questions pour vérifier ta compréhension

1. Pourquoi la signature d'un certificat auto-signé ne prouve-t-elle rien sur l'identité ?
2. Que se passerait-il si on oubliait `CA:TRUE` sur la racine ?
3. Pourquoi marquer `keyUsage` comme `critical` ?
4. Pourquoi le certificat `root.crt` peut-il être publié sur GitHub, mais pas `root.key` ?

## 5. Notes personnelles

### Réponses aux questions

**1. Pourquoi la signature d'un certificat auto-signé ne prouve-t-elle rien sur l'identité ?**

Parce que le certificat est signé avec **sa propre clé**. N'importe qui peut générer une clé et
créer un certificat auto-signé au nom de « Banque de France » : la signature sera mathématiquement
valide. Elle prouve seulement que le certificat n'a pas été modifié et que son auteur possède la
clé privée, **pas** qui il est. La confiance dans une racine vient d'un choix explicite : on
l'installe dans un magasin de confiance (navigateur, OS, `-CAfile`).

**2. Que se passerait-il si on oubliait `CA:TRUE` sur la racine ?**

La racine n'aurait pas le droit d'être une AC. Elle pourrait techniquement signer l'intermédiaire,
mais **toute vérification de la chaîne échouerait**. Test réalisé avec une racine en `CA:FALSE` :

```
error 79 at 1 depth lookup: invalid CA certificate
```

**3. Pourquoi marquer `keyUsage` comme `critical` ?**

`critical` n'a rien à voir avec la clé privée. C'est une consigne aux logiciels de vérification :
*si tu ne comprends pas cette extension, rejette le certificat*. On l'utilise sur les extensions qui
**restreignent** les droits (`keyUsage`, `basicConstraints`), pour qu'un logiciel ne puisse pas les
ignorer et autoriser un usage interdit.

**4. Pourquoi `root.crt` peut-il être publié sur GitHub, mais pas `root.key` ?**

`root.crt` ne contient que des informations **publiques** : l'identité de l'AC, sa clé publique et
les extensions. Il est fait pour être distribué : c'est ce que tout le monde installe pour vérifier
les signatures. `root.key` est la clé **privée de l'AC** : celui qui la possède peut émettre des
certificats au nom de la racine, auxquels tout le monde ferait confiance. Une fuite compromettrait
toute l'IGC.

### Difficultés rencontrées

- `genpkey` a échoué avec `You must type in 4 to 1024 characters` : la phrase de passe ne s'affiche
  pas pendant la saisie, j'avais validé sans rien taper. Il faut la taper à l'aveugle (deux fois).
- Ne pas mettre la phrase de passe dans le script (`-pass pass:...`) : elle apparaîtrait dans
  l'historique Bash et dans `ps aux`.