# Étape 5 : vérifier la signature

Objectif : prouver que le contrat vient de Sara et n'a pas changé, puis montrer qu'une
modification est détectée.

---

## 1. Théorie

Le destinataire a besoin de trois fichiers, tous **publics** :

| Fichier                 | Rôle                                        |
|-------------------------|---------------------------------------------|
| `docs/contrat.txt`      | Le document                                 |
| `docs/contrat.txt.p7s`  | La signature et les certificats             |
| `root-ca/root.crt`      | La racine à laquelle il fait déjà confiance |

Il n'a besoin d'**aucune clé privée**. OpenSSL contrôle trois choses :

| Contrôle      | Question                                                        | Si ça échoue                             |
|---------------|-----------------------------------------------------------------|------------------------------------------|
| **Chaîne**    | Le certificat de Sara remonte-t-il à ma racine ?                | `unable to get local issuer certificate` |
| **Signature** | La clé publique de Sara valide-t-elle la signature ?            | `CMS Verification failure`               |
| **Intégrité** | L'empreinte du contrat est-elle celle qui a été signée ?        | `CMS Verification failure`               |

Un seul échec suffit à rejeter le document.

**Limite** : cette commande ne vérifie **pas la révocation**. Si le certificat de Sara est révoqué,
elle répond toujours `successful`. C'est le sujet des étapes 6 et 7.

---

## 2. Pratique

```bash
./scripts/05-verify-document.sh
```

Aucune phrase de passe n'est demandée. Le script fait deux tests :

1. le contrat original : `CMS Verification successful` ;
2. une **copie** avec une ligne ajoutée : `CMS Verification failure`. Cette erreur est attendue.

La commande importante :

```bash
openssl cms -verify -binary \
  -inform DER -in docs/contrat.txt.p7s \
  -content docs/contrat.txt \
  -CAfile root-ca/root.crt \
  -out /dev/null
```

| Option           | Rôle                                                       |
|------------------|------------------------------------------------------------|
| `-in`            | La signature                                               |
| `-content`       | Le document à contrôler (nécessaire car signature détachée) |
| `-CAfile`        | La racine de confiance                                     |
| `-out /dev/null` | N'affiche pas le contenu du contrat                        |

---

## 3. Expérience : et sans la racine ?

```bash
openssl cms -verify -binary -inform DER -in docs/contrat.txt.p7s \
  -content docs/contrat.txt -no-CAfile -no-CApath -no-CAstore -out /dev/null
# attendu : unable to get local issuer certificate
```

Le contrat est intact, mais il est rejeté : sans racine de confiance, rien ne prouve que ce
certificat est vraiment celui de Sara.

---

## 4. Questions pour vérifier ta compréhension

1. Pourquoi la vérification ne demande-t-elle aucune phrase de passe ?
2. Pourquoi une seule ligne ajoutée suffit-elle à invalider la signature ?
3. Un attaquant modifie le contrat et le signe avec sa propre clé et un faux certificat « Sara ». Que se passe-t-il ?
4. Si le certificat de Sara est révoqué, que répond cette commande ?

## 5. Notes personnelles

### Réponses aux questions

**1. Pourquoi la vérification ne demande-t-elle aucune phrase de passe ?**

Parce qu'elle n'utilise que des éléments **publics** : le contrat, la signature et les certificats.
La phrase de passe protège la clé **privée** de Sara, qui sert seulement à signer.

**2. Pourquoi une seule ligne ajoutée suffit-elle à invalider la signature ?**

OpenSSL recalcule l'**empreinte** SHA-256 du contrat reçu et la compare à celle qui a été signée. Il
ne compare pas les deux textes : le `.p7s` ne contient pas le contrat. Un seul caractère modifié
donne une empreinte complètement différente, donc un échec.

**3. Un attaquant signe un contrat modifié avec un faux certificat « Sara ». Que se passe-t-il ?**

La vérification échoue. Sa signature correspond bien à son contrat, mais son faux certificat ne
remonte pas à **notre racine**. N'importe qui peut écrire « Sara » dans un certificat ; seule notre
intermédiaire peut en signer un qui soit accepté.

**4. Si le certificat de Sara est révoqué, que répond cette commande ?**

`CMS Verification successful`. Par défaut, OpenSSL **ne vérifie pas la révocation** : il faut le lui
demander (`-crl_check` avec une CRL) ou interroger l'OCSP. De plus, la révocation n'empêche pas
techniquement de signer : Sara, ou un voleur, a toujours la clé. C'est à celui qui **vérifie** de
contrôler le statut du certificat.
