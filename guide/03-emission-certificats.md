# Étape 3 : émission des certificats (Sara et OCSP)

Objectif : l'AC intermédiaire émet ses deux premiers **certificats finaux** :

- **Sara** : une utilisatrice qui signera des documents (étape 4) ;
- **OCSP** : le répondeur qui dira « good » ou « revoked » (étape 7).

Fichiers : sections `[usr_sign]` et `[ocsp]` de `ca.cnf`, `scripts/03-issue-cert.sh`.

---

## 1. Théorie

### 1.1 Certificat d'AC et certificat final

| | AC (racine, intermédiaire) | Certificat final (Sara, OCSP) |
|---|---|---|
| `basicConstraints` | `CA:TRUE` | `CA:FALSE` : ne peut signer **aucun** certificat |
| Rôle | Signer des certificats et des CRL | Signer des **données** (document, réponse OCSP) |
| Durée | Longue (5 à 10 ans) | Courte (~1 an) : on limite la durée d'exposition |

### 1.2 Un certificat = un usage

Chaque certificat reçoit **le minimum de droits** pour sa fonction (principe du moindre privilège).
Deux extensions s'en chargent :

- **`keyUsage`** : les opérations cryptographiques permises (bas niveau) ;
- **`extendedKeyUsage`** (EKU) : les usages applicatifs permis (haut niveau).

| | Sara (`[usr_sign]`) | OCSP (`[ocsp]`) |
|---|---|---|
| `keyUsage` | `digitalSignature, nonRepudiation` | `digitalSignature` |
| `extendedKeyUsage` | `emailProtection` (signature S/MIME / CMS) | `OCSPSigning` |

- **`nonRepudiation`** (aussi appelé *contentCommitment*) : la signature engage le signataire.
  Il ne peut pas nier avoir signé. C'est l'usage typique d'une **signature de document**, par opposition
  à une simple authentification.
- **`emailProtection`** : c'est l'EKU que `openssl cms -verify` contrôle par défaut (usage « S/MIME
  signing »). Sans lui, la vérification à l'étape 5 échouerait.
- **`OCSPSigning`** : un client OCSP n'accepte une réponse que si elle est signée par l'AC elle-même
  **ou** par un certificat qu'elle a émis avec cet EKU. Cela permet de **déléguer** les réponses
  OCSP sans exposer la clé de l'AC.

### 1.3 Les adresses de révocation sont DANS le certificat

```
crlDistributionPoints = URI:http://127.0.0.1:8080/intermediate.crl
authorityInfoAccess   = OCSP;URI:http://127.0.0.1:2560
```

Quand un logiciel vérifie le certificat de Sara, il lit ces champs pour savoir **où** demander si le
certificat a été révoqué : télécharger la CRL (étape 6) ou interroger le répondeur OCSP (étape 7).
L'adresse est figée au moment de l'émission : si on change de serveur, il faut réémettre les certificats.

### 1.4 `noCheck` : qui vérifie le vérificateur ?

Le certificat OCSP porte l'extension **OCSP No Check**. Sans elle, pour faire confiance à une réponse
OCSP, le client devrait vérifier que le certificat du répondeur n'est pas révoqué... en interrogeant
le répondeur lui-même. C'est une boucle. `noCheck` dit au client : *ne vérifie pas la révocation de ce
certificat*. Contrepartie : il doit avoir une **durée de vie courte**, car on ne pourra pas le révoquer
efficacement.

### 1.5 Ce que fait `openssl ca` (et que `openssl x509 -req` ne faisait pas)

À l'étape 2, la racine signait avec `openssl x509 -req`, sans mémoire. Ici, l'intermédiaire utilise
`openssl ca`, qui joue le rôle d'une vraie AC :

1. vérifie la **signature de la CSR** (preuve de possession) : `Signature ok` ;
2. applique la **politique** (`policy_loose`) : `O=Mini IGC Lab` obligatoire, `CN` obligatoire ;
3. affiche le sujet et **demande confirmation** (`Sign the certificate? [y/n]`). C'est le moment où,
   en production, l'**AE** (Autorité d'Enregistrement) a vérifié l'identité du demandeur ;
4. attribue le **numéro de série** (`serial`, puis l'incrémente) ;
5. inscrit une ligne `V` dans **`index.txt`** et garde une copie dans **`newcerts/<serial>.pem`**.

### 1.6 Pourquoi la clé de Sara est chiffrée, et pas celle de l'OCSP

| Clé | Chiffrée ? | Pourquoi |
|---|---|---|
| Sara | Oui | Une personne tape sa phrase de passe au moment de signer |
| OCSP | Non | Un **service** doit pouvoir démarrer seul, sans humain pour taper une phrase de passe |

La clé OCSP non chiffrée est un compromis du lab. En production, elle serait dans un **HSM** :
le service peut l'utiliser, mais personne ne peut l'extraire.

---

## 2. Pratique

### 2.1 Les commandes pour Sara

**a) Dossier des clés des titulaires**

```bash
mkdir -p certs/private && chmod 700 certs/private
```

**b) Clé de Sara** (RSA 3072, chiffrée : choisis la phrase de passe **de Sara**)

```bash
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -aes-256-cbc \
  -out certs/private/sara.key
chmod 400 certs/private/sara.key
```

RSA 3072 suffit pour un certificat d'un an (équivalent à 128 bits de sécurité).

**c) CSR de Sara** (phrase de passe de Sara)

```bash
openssl req -new -config ca.cnf \
  -key certs/private/sara.key \
  -subj "/C=FR/O=Mini IGC Lab/CN=Sara" \
  -out certs/sara.csr
```

**d) Émission par l'intermédiaire** (phrase de passe de l'**intermédiaire**, puis `y` deux fois)

```bash
openssl ca -config ca.cnf \
  -extensions usr_sign \
  -days 375 -notext \
  -in certs/sara.csr -out certs/sara.crt
```

- `-extensions usr_sign` : la section de `ca.cnf` à appliquer ;
- `-notext` : n'écrit que le certificat PEM, sans le texte lisible devant.

Les deux questions :

```
Sign the certificate? [y/n]: y
1 out of 1 certificate requests certified, commit? [y/n]: y
```

La première signe. La seconde **enregistre** dans `index.txt` et `serial`.

**e) Nettoyage et vérification**

```bash
rm certs/sara.csr
openssl verify -CAfile root-ca/root.crt -untrusted intermediate-ca/intermediate.crt certs/sara.crt
```

`-CAfile` = ce en quoi on a **confiance** (la racine seule). `-untrusted` = les certificats
intermédiaires fournis pour **construire** la chaîne, mais qui doivent eux-mêmes être validés.
C'est plus rigoureux que de mettre `chain.pem` en `-CAfile`, qui ferait de l'intermédiaire une
ancre de confiance.

### 2.2 Les commandes pour l'OCSP

Mêmes étapes, avec trois différences :

| | Sara | OCSP |
|---|---|---|
| Clé | `-aes-256-cbc` (chiffrée) | **sans** `-aes-256-cbc` |
| Sujet | `/C=FR/O=Mini IGC Lab/CN=Sara` | `/C=FR/O=Mini IGC Lab/CN=Mini IGC Lab OCSP Responder` |
| Extensions | `-extensions usr_sign` | `-extensions ocsp` |

### 2.3 Ou bien : le script

```bash
./scripts/03-issue-cert.sh
```

Le script fait les deux émissions et affiche `index.txt` à la fin. Si un certificat existe déjà,
il ne le réémet pas.

> Conseil (leçon de l'étape 2) : si tu fais les commandes à la main, lance-les **une par une** et
> vérifie que chaque fichier existe avant de passer à la suivante.

---

## 3. Vérifications

```bash
# 1. Les deux certificats sont valides jusqu'à la racine
openssl verify -CAfile root-ca/root.crt -untrusted intermediate-ca/intermediate.crt \
  certs/sara.crt certs/ocsp.crt
# attendu : certs/sara.crt: OK   certs/ocsp.crt: OK

# 2. Sara a bien le droit de signer des documents (usage S/MIME)
openssl verify -purpose smimesign -CAfile root-ca/root.crt \
  -untrusted intermediate-ca/intermediate.crt certs/sara.crt

# 3. Les extensions de Sara
openssl x509 -in certs/sara.crt -noout -text | sed -n '/X509v3 extensions/,/Signature Algorithm/p'
# attendu : CA:FALSE, Digital Signature + Non Repudiation, E-mail Protection,
#           CRL Distribution Points, Authority Information Access (OCSP)

# 4. Les extensions de l'OCSP
openssl x509 -in certs/ocsp.crt -noout -text | grep -A1 -E "Extended Key Usage|OCSP No Check"
# attendu : OCSP Signing, OCSP No Check

# 5. La base de l'AC : deux lignes "V"
cat intermediate-ca/index.txt
ls intermediate-ca/newcerts/

# 6. Le numéro de série dans index.txt = celui du certificat
openssl x509 -in certs/sara.crt -noout -serial

# 7. Rien de secret ne part sur GitHub
git check-ignore -v certs/private/sara.key certs/private/ocsp.key
git status
```

---

## 4. Questions pour vérifier ta compréhension

1. Pourquoi le certificat de Sara est-il en `CA:FALSE` ? Que pourrait faire Sara sinon ?
2. Quelle est la différence entre `keyUsage` et `extendedKeyUsage` ?
3. Pourquoi l'adresse du répondeur OCSP est-elle écrite dans le certificat de Sara ?
4. Pourquoi la clé du répondeur OCSP n'est-elle pas chiffrée ? Quel est le risque, et comment le réduit-on en production ?
5. À quoi sert la deuxième question `commit? [y/n]` de `openssl ca` ?

## 5. Notes personnelles

### Réponses aux questions

**1. Pourquoi le certificat de Sara est-il en `CA:FALSE` ? Que pourrait faire Sara sinon ?**

Parce que Sara est une utilisatrice, pas une autorité : elle signe des **documents**, jamais des
certificats. Avec `CA:TRUE` et `keyCertSign`, elle pourrait émettre de faux certificats au nom de
n'importe qui. Dans ce lab, le `pathlen:0` de l'intermédiaire les ferait quand même rejeter, mais
on ne compte pas sur une seule protection.

**2. Quelle est la différence entre `keyUsage` et `extendedKeyUsage` ?**

- `keyUsage` : **quelle opération** la clé peut faire (signer des données, signer des certificats...) ;
- `extendedKeyUsage` : **dans quel contexte** (e-mail / CMS, réponses OCSP, serveur web...).

Exemple : Sara et le répondeur OCSP ont tous les deux `digitalSignature`. C'est l'EKU qui les
distingue : `emailProtection` pour Sara, `OCSPSigning` pour le répondeur. Sara ne peut donc pas
signer de fausses réponses OCSP.

**3. Pourquoi l'adresse du répondeur OCSP est-elle écrite dans le certificat de Sara ?**

Pour que le logiciel qui vérifie le certificat sache **où demander** s'il est révoqué, sans
configuration. L'adresse est signée par l'AC avec le reste du certificat : personne ne peut la
remplacer par celle d'un faux répondeur.

**4. Pourquoi la clé du répondeur OCSP n'est-elle pas chiffrée ? Quel est le risque ?**

Le répondeur est un service : il doit démarrer seul, sans humain pour taper une phrase de passe.
Le risque : celui qui vole le fichier peut signer de fausses réponses `good` pour un certificat
révoqué. Dans le lab, seuls les droits du fichier (400) la protègent. En production, on met la clé
dans un **HSM** et on donne au certificat OCSP une durée de vie courte.

**5. À quoi sert la deuxième question `commit? [y/n]` de `openssl ca` ?**

Elle valide l'**enregistrement** : ligne `V` dans `index.txt`, `serial` incrémenté, copie dans
`newcerts/`. Si on répond `n`, l'émission est annulée : aucun certificat n'est délivré et rien n'est
inscrit dans la base. Un certificat émis est donc toujours connu de l'AC, et donc révocable.
