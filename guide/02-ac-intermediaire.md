# Étape 2 : l'AC intermédiaire et `ca.cnf`

Objectif : créer l'**AC intermédiaire**, signée par la racine. C'est elle qui émettra tous les
certificats des utilisateurs. Fichiers produits : `ca.cnf`, `scripts/02-init-intermediate.sh`.

---

## 1. Théorie

### 1.1 Rappel : pourquoi une intermédiaire

| AC racine                               | AC intermédiaire                                  |
|-----------------------------------------|---------------------------------------------------|
| Signe **une seule fois** (l'intermédiaire) | Signe **tous les jours** (utilisateurs, OCSP, CRL) |
| Hors ligne en production                | En ligne, exposée                                 |
| 10 ans                                  | 5 ans                                             |
| Si compromise : **toute** l'IGC est à refaire | Si compromise : la racine la révoque, on en crée une autre |

La racine est le « coffre-fort » : on la sort le moins possible. L'intermédiaire fait le travail courant.

### 1.2 La CSR (Certificate Signing Request)

L'intermédiaire ne se signe pas elle-même : elle **demande** un certificat à la racine.
Cette demande s'appelle une **CSR** et contient :

- l'identité demandée (`CN=Mini IGC Lab Intermediate CA`) ;
- la clé publique de l'intermédiaire ;
- une signature faite avec **sa propre clé privée**.

Cette dernière signature est la **preuve de possession** : le demandeur prouve qu'il détient
la clé privée qui correspond à la clé publique, sans jamais la transmettre.
C'est le message `Certificate request self-signature ok` affiché pendant le script.

> Point clé : la clé privée de l'intermédiaire **ne quitte jamais** son dossier. La racine ne voit
> que la CSR, qui ne contient que des informations publiques.

### 1.3 La validation d'une chaîne

Pour vérifier le certificat de Sara (étape 3), un logiciel remonte la chaîne :

```
sara.crt ──(Issuer = ?)──> intermediate.crt ──(Issuer = ?)──> root.crt (de confiance)
```

À chaque maillon, il vérifie :

1. que le **Issuer** du certificat est le **Subject** du certificat au-dessus ;
2. que l'**AKI** (Authority Key Identifier) du certificat est égal au **SKI** (Subject Key
   Identifier) du certificat au-dessus : c'est ainsi qu'on retrouve la bonne clé, même si deux AC
   portaient le même nom ;
3. que la **signature** est valide avec la clé publique du certificat au-dessus ;
4. que le certificat au-dessus a bien le droit de signer (`CA:TRUE`, `keyCertSign`) ;
5. les **dates** de validité et le **pathlen**.

Le fichier `certs/chain.pem` contient l'intermédiaire puis la racine, **du bas vers le haut**.

### 1.4 `pathlen:0`

`basicConstraints = critical, CA:TRUE, pathlen:0` signifie : *« je suis une AC, mais il peut y avoir
**zéro** AC en dessous de moi »*. L'intermédiaire peut signer Sara, mais si un attaquant lui volait
sa clé, il ne pourrait pas créer une **nouvelle AC** valide dans la chaîne. C'est une limite des dégâts.

### 1.5 La base de données d'une AC (`openssl ca`)

Une vraie AC **se souvient** de tout ce qu'elle a émis. Sans cela, impossible de révoquer.
`openssl ca` utilise quelques fichiers texte :

| Fichier       | Rôle                                                                 |
|---------------|----------------------------------------------------------------------|
| `index.txt`   | Registre : une ligne par certificat émis                             |
| `serial`      | Prochain numéro de série (hexadécimal), incrémenté à chaque émission |
| `crlnumber`   | Numéro de la prochaine CRL (une CRL a un numéro croissant)           |
| `newcerts/`   | Une copie de chaque certificat émis, nommée `<serial>.pem`           |

Format d'une ligne de `index.txt` (séparateur : tabulation) :

```
V   271215193711Z       A920EE8F39A9...   unknown   /O=Mini IGC Lab/CN=Sara
│   │               │   │                 │         └─ sujet
│   │               │   │                 └─ (fichier, inutilisé)
│   │               │   └─ numéro de série
│   │               └─ date de révocation (vide si non révoqué)
│   └─ date d'expiration (AAMMJJhhmmssZ)
└─ état : V = valide, R = révoqué, E = expiré
```

C'est ce fichier qui passera de `V` à `R` à l'étape 6, et que liront la CRL et le répondeur OCSP.

### 1.6 Pourquoi un numéro de série aléatoire

Le premier numéro de série est tiré au hasard sur 128 bits (`openssl rand -hex 16`). Les règles du
CA/Browser Forum imposent au moins 64 bits d'aléa : un numéro imprévisible empêche certaines attaques
par collision de hash, où l'attaquant doit prédire exactement le contenu du certificat qui sera signé.

### 1.7 `ca.cnf`, section par section

| Section                 | Rôle                                                                        |
|-------------------------|-----------------------------------------------------------------------------|
| `[ca]`, `[CA_default]`  | Où sont la base, la clé, le certificat de l'AC ; durées par défaut          |
| `[policy_loose]`        | Quels champs du DN sont exigés dans les demandes                            |
| `[req]`                 | Valeurs par défaut pour créer une CSR                                       |
| `[v3_intermediate_ca]`  | Les extensions que la racine met dans le certificat de l'intermédiaire      |

Deux réglages de sécurité à retenir :

- **`copy_extensions = none`** : l'AC **ignore** les extensions demandées dans la CSR. Sinon, un
  demandeur pourrait glisser `CA:TRUE` dans sa CSR et obtenir un certificat d'AC. C'est l'AC qui
  décide des droits, jamais le demandeur ;
- **`organizationName = match`** : l'AC n'émet que pour l'organisation `Mini IGC Lab`.

Les sections pour Sara et l'OCSP seront ajoutées à l'étape 3, celle de la CRL à l'étape 6.

---

## 2. Pratique

### 2.1 Les commandes du script

**a) Préparer la base**

```bash
mkdir -p intermediate-ca/private intermediate-ca/newcerts certs
chmod 700 intermediate-ca/private
: > intermediate-ca/index.txt              # crée un fichier vide
openssl rand -hex 16 > intermediate-ca/serial
echo 1000 > intermediate-ca/crlnumber
```

**b) Clé de l'intermédiaire** : même commande qu'à l'étape 1, avec une **autre** phrase de passe.
Deux AC = deux secrets indépendants.

**c) La CSR**

```bash
openssl req -new -config ca.cnf \
  -key intermediate-ca/private/intermediate.key \
  -subj "/C=FR/O=Mini IGC Lab/CN=Mini IGC Lab Intermediate CA" \
  -out intermediate-ca/intermediate.csr
```

Sans `-x509`, `req` produit une **demande**, pas un certificat.

**d) La racine signe**

```bash
openssl x509 -req \
  -in intermediate-ca/intermediate.csr \
  -CA root-ca/root.crt -CAkey root-ca/private/root.key \
  -CAserial root-ca/root.srl -CAcreateserial \
  -days 1825 -sha256 \
  -extfile ca.cnf -extensions v3_intermediate_ca \
  -out intermediate-ca/intermediate.crt
```

- `-CA` / `-CAkey` : le certificat et la clé de l'**émetteur** (la racine) ;
- `-CAcreateserial` : crée `root-ca/root.srl`, le numéro de série attribué par la racine ;
- `-extfile ca.cnf -extensions v3_intermediate_ca` : les extensions à inscrire.

> Simplification du lab : la racine utilise `openssl x509 -req` et n'a pas de base `index.txt`.
> Elle ne pourrait donc pas révoquer l'intermédiaire ni publier sa propre CRL. Une vraie racine
> a sa propre base et publie une CRL (rarement, par exemple une fois par an).

**e) La chaîne**

```bash
cat intermediate-ca/intermediate.crt root-ca/root.crt > certs/chain.pem
```

### 2.2 Lancer le script

```bash
./scripts/02-init-intermediate.sh
```

Trois saisies de phrase de passe, dans cet ordre :

| Invite                                   | Quelle phrase de passe ?            |
|------------------------------------------|-------------------------------------|
| `Enter PEM pass phrase` + `Verifying`    | **Nouvelle**, pour l'intermédiaire  |
| `Enter pass phrase for ...intermediate.key` | Celle de l'**intermédiaire** (CSR)  |
| `Enter pass phrase for root-ca/private/root.key` | Celle de la **racine**      |

Note la nouvelle phrase dans ton gestionnaire de mots de passe : elle servira à chaque émission,
révocation et CRL.

---

## 3. Vérifications

```bash
# 1. La chaîne est valide (démo n°1 du README)
openssl verify -CAfile root-ca/root.crt intermediate-ca/intermediate.crt
# attendu : intermediate-ca/intermediate.crt: OK

# 2. Les extensions
openssl x509 -in intermediate-ca/intermediate.crt -noout -text | grep -A1 -E "Basic Constraints|Key Usage"
# attendu : CA:TRUE, pathlen:0  /  Digital Signature, Certificate Sign, CRL Sign

# 3. Le chaînage AKI -> SKI : les deux valeurs doivent être identiques
openssl x509 -in intermediate-ca/intermediate.crt -noout -ext authorityKeyIdentifier
openssl x509 -in root-ca/root.crt -noout -ext subjectKeyIdentifier

# 4. Issuer de l'intermédiaire = Subject de la racine
openssl x509 -in intermediate-ca/intermediate.crt -noout -issuer
openssl x509 -in root-ca/root.crt -noout -subject

# 5. La base est prête
ls intermediate-ca/      # crlnumber  index.txt  intermediate.crt  newcerts  private  serial

# 6. Rien de secret ne part sur GitHub
git check-ignore -v intermediate-ca/private/intermediate.key
git status
```

---

## 4. Questions pour vérifier ta compréhension

1. Pourquoi la racine n'a-t-elle jamais besoin de voir la clé privée de l'intermédiaire ?
2. Que se passerait-il si on mettait `copy_extensions = copy` et qu'un utilisateur demandait `CA:TRUE` ?
3. Avec `pathlen:0`, que se passe-t-il si l'intermédiaire signe un certificat avec `CA:TRUE` ?
4. Pourquoi `index.txt` est-il indispensable pour la révocation ?

## 5. Notes personnelles

### Réponses aux questions

**1. Pourquoi la racine n'a-t-elle jamais besoin de voir la clé privée de l'intermédiaire ?**

Parce qu'un certificat ne contient que la **clé publique**. La racine signe « cette clé publique
appartient à *Mini IGC Lab Intermediate CA* » : elle n'a besoin que de la clé publique et de
l'identité, toutes deux dans la CSR. Pour prouver qu'elle possède bien la clé privée
correspondante, l'intermédiaire **signe la CSR avec elle** (preuve de possession,
`self-signature ok`). La clé privée ne quitte donc jamais `intermediate-ca/private/`.

**2. Que se passerait-il avec `copy_extensions = copy` si un utilisateur demandait `CA:TRUE` ?**

L'AC ne refuserait rien. Au contraire, elle **recopierait** l'extension `CA:TRUE` de la CSR dans
le certificat : l'utilisateur obtiendrait un certificat d'AC et pourrait signer des certificats
à son tour. C'est pour cela qu'on met `copy_extensions = none` : c'est l'AC qui décide des droits,
jamais le demandeur. (En production, on peut utiliser `copy` pour récupérer les noms alternatifs
(SAN) d'un serveur web, mais seulement après filtrage par l'AE.)

**3. Avec `pathlen:0`, que se passe-t-il si l'intermédiaire signe un certificat avec `CA:TRUE` ?**

Test réalisé : l'intermédiaire émet un certificat « Evil » en `CA:TRUE`, puis Evil signe un
certificat « Victime ».

```
evil.crt: OK                                      <- Evil seul : accepté (vu comme certificat final)
error 25 at 2 depth lookup: path length constraint exceeded   <- tout ce qu'Evil signe : REJETÉ
```

`pathlen:0` signifie « aucune AC en dessous de moi ». Le certificat Evil existe, mais **rien de ce
qu'il signe n'est accepté** : la contrainte est appliquée par le logiciel qui vérifie la chaîne.
C'est une défense en profondeur. Même si l'AC fait une erreur d'émission (par exemple
`copy_extensions = copy`, question 2), l'attaquant ne peut pas créer une sous-AC utilisable.

**4. Pourquoi `index.txt` est-il indispensable pour la révocation ?**

Révoquer, c'est déclarer « le certificat n° X n'est plus valable ». Pour cela, l'AC doit **savoir
ce qu'elle a émis** : numéro de série, sujet, date d'expiration. C'est le rôle de `index.txt`.
À la révocation (étape 6), la ligne du certificat passe de `V` à `R` avec la date et la raison.
Ensuite :

- la **CRL** est générée à partir de toutes les lignes `R` de `index.txt` ;
- le **répondeur OCSP** lit `index.txt` pour répondre `good` ou `revoked`.

Sans `index.txt`, il n'y a ni CRL ni OCSP : l'AC ne pourrait pas retirer sa confiance à un
certificat avant sa date d'expiration. C'est d'ailleurs la limite de notre racine, qui signe avec
`openssl x509 -req` sans base de données. 
