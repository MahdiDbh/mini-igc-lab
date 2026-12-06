# Étape 4 : Sara signe un document

Objectif : Sara signe `docs/contrat.txt` avec sa clé privée. Résultat : `docs/contrat.txt.p7s`.

---

## 1. Théorie

### 1.1 Ce que fait une signature

1. On calcule l'**empreinte** SHA-256 du contrat.
2. Cette empreinte et l'heure de signature forment les **attributs signés**.
3. Sara signe ces attributs avec sa **clé privée**.

Une signature apporte :

| Propriété        | Signification                                          |
|------------------|--------------------------------------------------------|
| Intégrité        | Le document n'a pas changé depuis la signature         |
| Authenticité     | La signature vient de la clé de Sara                   |
| Non-répudiation  | Sara peut difficilement nier avoir signé               |

Elle n'apporte **pas** la confidentialité : le contrat reste lisible par tous.
**Signer n'est pas chiffrer.**

### 1.2 CMS et `.p7s`

**CMS** (Cryptographic Message Syntax) est le format standard de signature, successeur de PKCS#7.
Notre signature est **détachée** : le contrat reste intact et la signature est dans un fichier à part.
Il faut donc transmettre **les deux fichiers**.

Le `.p7s` contient l'empreinte du contrat, l'heure de signature, la signature, le certificat de Sara
et celui de l'intermédiaire. Il ne contient **ni le contrat, ni la clé privée, ni la racine** : le
destinataire doit déjà avoir la racine et avoir choisi de lui faire confiance.

### 1.3 Limite : l'heure de signature

L'heure vient de l'ordinateur de Sara, qui pourrait la changer. En production, une **autorité
d'horodatage** (TSA) fournit une date fiable.

---

## 2. Pratique

```bash
./scripts/04-sign-document.sh
```

Une seule saisie : la phrase de passe de **Sara**. La commande importante du script :

```bash
openssl cms -sign -binary \
  -in docs/contrat.txt \
  -signer certs/sara.crt -inkey certs/private/sara.key \
  -certfile intermediate-ca/intermediate.crt \
  -md sha256 \
  -outform DER -out docs/contrat.txt.p7s
```

| Option         | Rôle                                                                   |
|----------------|------------------------------------------------------------------------|
| `-sign`        | Signer (détaché par défaut)                                            |
| `-binary`      | Signer les octets exacts, sans convertir les fins de ligne             |
| `-signer`      | Le certificat de Sara                                                  |
| `-inkey`       | La clé privée de Sara                                                  |
| `-certfile`    | Joint l'intermédiaire, pour que le destinataire reconstruise la chaîne |
| `-md sha256`   | L'algorithme d'empreinte                                               |
| `-outform DER` | Format binaire, habituel pour un `.p7s`                                |

> Ne modifie plus `docs/contrat.txt` après la signature. Dans `.gitattributes`, `docs/* -text`
> empêche aussi Git de changer ses fins de ligne, ce qui casserait la signature.

---

## 3. Vérifications

```bash
# 1. Les deux fichiers existent
ls -l docs/

# 2. Les certificats embarqués : Sara et l'intermédiaire
openssl pkcs7 -inform DER -in docs/contrat.txt.p7s -print_certs -noout

# 3. Le contrat n'est pas dans la signature
openssl cms -cmsout -print -noout -inform DER -in docs/contrat.txt.p7s | grep eContent:
# attendu : eContent: <ABSENT>

# 4. L'empreinte signée est celle du contrat (comparer les deux valeurs)
openssl cms -cmsout -print -noout -inform DER -in docs/contrat.txt.p7s | grep -A5 messageDigest
sha256sum docs/contrat.txt
```

La vérification de la signature elle-même est l'objet de l'étape 5.

---

## 4. Questions pour vérifier ta compréhension

1. Avec quelle clé Sara signe-t-elle ? Avec quelle clé vérifie-t-on ?
2. Le contrat signé est-il secret ? Pourquoi ?
3. Pourquoi faut-il envoyer `contrat.txt` **et** `contrat.txt.p7s` ?
4. Pourquoi la racine n'est-elle pas dans le `.p7s` ?

## 5. Notes personnelles

### Réponses aux questions

**1. Avec quelle clé Sara signe-t-elle ? Avec quelle clé vérifie-t-on ?**

Elle signe avec sa **clé privée**. On vérifie la signature avec la **clé publique de Sara**, qui se
trouve dans `sara.crt`. Le certificat de l'intermédiaire sert à autre chose : vérifier que
`sara.crt` est authentique.

**2. Le contrat signé est-il secret ? Pourquoi ?**

Non. Signer ne **chiffre** pas : `contrat.txt` reste en clair et tout le monde peut le lire. La
signature protège contre la modification, pas contre la lecture.

**3. Pourquoi faut-il envoyer `contrat.txt` et `contrat.txt.p7s` ?**

La signature est **détachée** : le `.p7s` contient l'empreinte du contrat, pas son texte. Le
destinataire recalcule l'empreinte de `contrat.txt` et la compare à celle du `.p7s`. Sans le contrat,
il n'y a rien à comparer. Sans le `.p7s`, il n'y a pas de preuve.

**4. Pourquoi la racine n'est-elle pas dans le `.p7s` ?**

Parce que le destinataire doit **déjà** l'avoir et lui faire confiance. Une racine reçue avec le
document ne prouverait rien : un attaquant pourrait joindre sa propre fausse racine. Ce n'est pas lié
au fait qu'elle soit hors ligne : c'est sa clé **privée** qui est hors ligne, son certificat est public.
