# Comprendre Mini IGC Lab

Ce document explique tout le projet : les notions, le workflow complet et le rôle de chaque fichier.
Les détails de chaque étape sont dans les guides [00](00-mise-en-place.md) à [08](08-supervision.md).

**Sommaire** : [L'idée](#1-lidée-en-une-minute) · [Les notions](#2-les-notions-de-base) ·
[Le workflow](#3-le-workflow-complet) · [Les étapes](#4-les-étapes-en-détail) ·
[Les fichiers](#5-les-fichiers) · [Les extensions](#6-qui-a-le-droit-de-faire-quoi) ·
[Maintenance](#7-maintenance) · [Refaire le lab](#8-refaire-le-lab-depuis-zéro) ·
[Erreurs](#9-erreurs-fréquentes) · [Entretien](#10-questions-dentretien) · [Glossaire](#11-glossaire)

---

## 1. L'idée en une minute

Sara signe un contrat. Comment être sûr que c'est bien elle, et que le contrat n'a pas été modifié ?

Une **IGC** (Infrastructure de Gestion de Clés, *PKI* en anglais) répond à cette question. Elle
fonctionne comme l'administration qui délivre les cartes d'identité :

| Dans la vie réelle               | Dans le lab                         |
|----------------------------------|-------------------------------------|
| Le ministère                     | AC racine                           |
| La préfecture                    | AC intermédiaire                    |
| La citoyenne                     | Sara                                |
| Sa carte d'identité              | Son certificat, `sara.crt`          |
| Sa signature manuscrite          | Sa clé privée, `sara.key`           |
| La liste des cartes volées       | La CRL                              |
| Le guichet « carte valide ? »    | Le répondeur OCSP                   |

On fait confiance à la carte de Sara parce qu'on fait confiance au ministère.

---

## 2. Les notions de base

**Les deux clés.** La clé **privée** est secrète et sert à **signer**. La clé **publique** est
distribuée et sert à **vérifier**.

**L'empreinte (hash).** C'est un résumé de taille fixe d'un fichier, ici en SHA-256. Un seul caractère
modifié donne une empreinte complètement différente.

**La signature.** On calcule l'empreinte du document, puis on la signe avec la clé privée. Signer
n'est **pas** chiffrer : le document reste lisible par tous.

**Le certificat.** Il dit « cette clé publique appartient à Sara », et il est signé par une AC.

**La chaîne de confiance.** Sara est signée par l'intermédiaire, elle-même signée par la racine. La
racine se signe elle-même : on lui fait confiance par **choix**, pas grâce à sa signature.

**La révocation.** Elle retire la confiance avant la date d'expiration, par exemple si une clé est
volée.

---

## 3. Le workflow complet

### Vue d'ensemble

```mermaid
flowchart TD
    A["1. Créer l'AC racine"] --> B["2. La racine signe l'AC intermédiaire"]
    B --> C["3. L'intermédiaire émet les certificats de Sara et de l'OCSP"]
    C --> D["4. Sara signe le contrat"]
    D --> E["5. Vérification du contrat : valide"]
    E --> F["OCSP : good"]
    F --> G["6. Clé volée : révocation et CRL"]
    G --> H["7. OCSP : revoked"]
    H --> I["8. Supervision des dates d'expiration"]
```

### Obtenir un certificat

```mermaid
sequenceDiagram
    participant S as Sara
    participant I as AC intermédiaire
    participant B as index.txt
    S->>S: Génère sa clé privée
    S->>I: CSR : nom, clé publique, signature
    I->>I: Vérifie la CSR et la politique
    I->>B: Enregistre le certificat (V)
    I->>S: sara.crt
    Note over S,I: La clé privée de Sara ne quitte jamais sa machine
```

### Signer et vérifier

```mermaid
sequenceDiagram
    participant S as Sara
    participant D as Destinataire
    participant O as Répondeur OCSP
    S->>S: Empreinte du contrat, puis signature
    S->>D: contrat.txt et contrat.txt.p7s
    D->>D: 1. Le certificat remonte-t-il à ma racine ?
    D->>D: 2. La signature est-elle celle de Sara ?
    D->>D: 3. L'empreinte est-elle la même ?
    D->>O: 4. Le certificat est-il révoqué ?
    O->>D: good ou revoked (réponse signée)
```

Le contrôle n° 4 n'est **pas automatique** : `openssl cms -verify` ne vérifie pas la révocation par
défaut. Dans le lab, on le fait séparément, avec la CRL ou l'OCSP.

### Révoquer

```mermaid
flowchart LR
    V["Clé volée"] --> R["Révocation"]
    R --> DB[("index.txt : V devient R")]
    DB --> CRL["Nouvelle CRL, signée par l'AC"]
    DB --> OCSP["Répondeur OCSP : revoked"]
```

---

## 4. Les étapes en détail

| Étape | Commande | Ce qu'elle fait | Phrase de passe demandée |
|---|---|---|---|
| [1](01-ac-racine.md) | `01-init-root.sh` | Crée la clé et le certificat auto-signé de la racine (10 ans) | Racine (nouvelle) |
| [2](02-ac-intermediaire.md) | `02-init-intermediate.sh` | Crée l'intermédiaire, signée par la racine (5 ans) | Intermédiaire (nouvelle), puis racine |
| [3](03-emission-certificats.md) | `03-issue-cert.sh` | Émet les certificats de Sara et de l'OCSP (375 jours) | Sara (nouvelle), puis intermédiaire |
| [4](04-signature-document.md) | `04-sign-document.sh` | Sara signe `contrat.txt` | Sara |
| [5](05-verification-signature.md) | `05-verify-document.sh` | Accepte l'original, rejette une copie modifiée | Aucune |
| [6](06-revocation-crl.md) | `06-revoke.sh` | Révoque Sara et publie la CRL | Intermédiaire (deux fois) |
| [7](07-ocsp.md) | `07-ocsp-demo.sh` | Demande le statut de Sara au répondeur OCSP | Aucune |
| [8](08-supervision.md) | `check-expiry.sh` | Alerte sur Discord avant une expiration | Aucune |

Tous les scripts sont dans `scripts/` et se lancent depuis la racine du dépôt. La logique est toujours
la même : **clé → demande (CSR) → signature par l'AC → vérification**.

---

## 5. Les fichiers

### Publics, versionnés sur GitHub

| Fichier                              | Contenu                                                     |
|--------------------------------------|-------------------------------------------------------------|
| `ca.cnf`                             | Règles de l'AC et droits de chaque type de certificat       |
| `root-ca/root.crt`                   | Certificat de la racine                                     |
| `intermediate-ca/intermediate.crt`   | Certificat de l'intermédiaire                               |
| `intermediate-ca/index.txt`          | Registre des certificats émis : `V` valide, `R` révoqué     |
| `intermediate-ca/serial`             | Prochain numéro de série                                    |
| `intermediate-ca/crlnumber`          | Prochain numéro de CRL                                      |
| `intermediate-ca/newcerts/`          | Copie de chaque certificat émis                             |
| `intermediate-ca/intermediate.crl`   | Liste des certificats révoqués                              |
| `certs/sara.crt`, `certs/ocsp.crt`   | Certificats finaux                                          |
| `certs/chain.pem`                    | Intermédiaire et racine réunies                             |
| `docs/contrat.txt`                   | Le document signé                                           |
| `docs/contrat.txt.p7s`               | La signature de Sara                                        |

### Secrets, jamais sur GitHub

| Fichier                                    | Si quelqu'un le vole et peut l'utiliser           |
|--------------------------------------------|---------------------------------------------------|
| `root-ca/private/root.key`                 | Toute l'IGC est à refaire                         |
| `intermediate-ca/private/intermediate.key` | Il peut émettre de faux certificats               |
| `certs/private/sara.key`                   | Il peut signer à la place de Sara                 |
| `certs/private/ocsp.key`                   | Il peut envoyer de fausses réponses `good`        |
| `.env`                                     | Il peut écrire dans le salon Discord              |

Les trois premières clés sont chiffrées par une phrase de passe. `ocsp.key` ne l'est pas, car un
service doit pouvoir démarrer seul.

---

## 6. Qui a le droit de faire quoi

| Certificat    | `basicConstraints`   | `keyUsage`                                 | `extendedKeyUsage` | En clair                              |
|---------------|----------------------|--------------------------------------------|--------------------|---------------------------------------|
| Racine        | `CA:TRUE`            | `keyCertSign, cRLSign`                     | aucun              | Signe l'intermédiaire                 |
| Intermédiaire | `CA:TRUE, pathlen:0` | `digitalSignature, keyCertSign, cRLSign`   | aucun              | Signe les certificats finaux et la CRL, mais pas d'autre AC |
| Sara          | `CA:FALSE`           | `digitalSignature, nonRepudiation`         | `emailProtection`  | Signe des documents                   |
| OCSP          | `CA:FALSE`           | `digitalSignature`                         | `OCSPSigning`      | Signe des réponses OCSP               |

- `keyUsage` : **quelle opération** la clé peut faire.
- `extendedKeyUsage` : **dans quel contexte**.
- `critical` : un logiciel qui ne comprend pas l'extension doit rejeter le certificat.

---

## 7. Maintenance

| Quand                         | Quoi                                              | Comment                          |
|-------------------------------|---------------------------------------------------|----------------------------------|
| Chaque jour                   | Contrôler les dates                               | `check-expiry.sh`, avec cron     |
| Au moins tous les 30 jours    | Republier la CRL, puis la pousser sur GitHub      | `06-revoke.sh`                   |
| Chaque année                  | Renouveler le certificat OCSP                     | Nouvelle émission par l'AC       |
| Si une clé est volée          | Révoquer, puis publier la CRL **immédiatement**   | `openssl ca -revoke`, `-gencrl`  |

---

## 8. Refaire le lab depuis zéro

Le dépôt contient déjà des certificats, mais pas leurs clés privées. Les scripts refusent donc de
créer une nouvelle IGC par-dessus. Pour recommencer, travailler dans un **nouveau clone**, jamais dans
le dossier d'origine :

```bash
git clone https://github.com/MahdiDbh/mini-igc-lab.git mini-igc-test
cd mini-igc-test

# Retirer les fichiers générés (dans ce clone seulement)
git rm -rq root-ca/root.crt root-ca/root.srl certs/chain.pem certs/sara.crt certs/ocsp.crt \
  docs/contrat.txt.p7s intermediate-ca/intermediate.crt intermediate-ca/intermediate.crl \
  intermediate-ca/newcerts intermediate-ca/index.txt intermediate-ca/index.txt.attr \
  intermediate-ca/serial intermediate-ca/crlnumber
```

Lancer ensuite, un par un :

```bash
./scripts/01-init-root.sh
./scripts/02-init-intermediate.sh
./scripts/03-issue-cert.sh
./scripts/04-sign-document.sh
./scripts/05-verify-document.sh
./scripts/07-ocsp-demo.sh        # good
./scripts/06-revoke.sh
./scripts/07-ocsp-demo.sh        # revoked
```

---

## 9. Erreurs fréquentes

| Message                                  | Cause                                              | Solution                                   |
|------------------------------------------|----------------------------------------------------|--------------------------------------------|
| `You must type in 4 to 1024 characters`  | Phrase de passe vide ou trop courte                | La taper à l'aveugle : rien ne s'affiche   |
| `No such file or directory`              | Étape précédente sautée ou ratée, ou mauvais dossier | Vérifier l'ordre : clé, CSR, certificat  |
| `unable to get local issuer certificate` | La racine ou l'intermédiaire n'est pas fournie     | Ajouter `-CAfile` ou `-untrusted`          |
| `CMS Verification failure`               | Document modifié, ou certificat non accepté        | Lire la ligne d'erreur qui suit            |
| `certificate revoked`                    | Le certificat est révoqué                          | Normal pour Sara                           |
| `CRL has expired`                        | `Next Update` est dépassé                          | Relancer `06-revoke.sh`                    |
| Le répondeur OCSP ne démarre pas         | Le port 2560 est déjà utilisé                      | Arrêter l'ancien répondeur avec `Ctrl+C`   |

---

## 10. Questions d'entretien

**Pourquoi deux niveaux d'AC ?**
La racine sert rarement, donc sa clé peut rester hors ligne. Si l'intermédiaire est compromise, on la
remplace sans perdre la confiance dans la racine.

**Pourquoi faire confiance à un certificat auto-signé ?**
Sa signature ne prouve pas son identité. On choisit de l'installer comme racine de confiance, après
l'avoir obtenue par un canal sûr.

**CRL ou OCSP ?**
La CRL est une liste complète, utilisable hors ligne, mais moins récente. L'OCSP répond presque en
temps réel pour un certificat, mais il faut pouvoir le joindre.

**Que faire si l'OCSP est en panne ?**
Refuser (*hard-fail*) est sûr, mais bloque le service. Accepter (*soft-fail*) garde le service
disponible, mais un certificat révoqué peut passer.

**Un problème concret observé dans ce lab ?**
Juste après la révocation, le répondeur a encore répondu `good` une fois, car il gardait l'ancienne
base en mémoire. Il faut surveiller la synchronisation entre l'AC et le répondeur.

**Que changer pour la production ?**
Clés dans un HSM, racine hors ligne, vérification d'identité par une AE, horodatage des signatures,
répondeur OCSP redondant, politique de certification et audits.

---

## 11. Glossaire

| Terme       | Définition                                                                  |
|-------------|-----------------------------------------------------------------------------|
| **AC**      | Autorité de Certification : signe les certificats                           |
| **AE**      | Autorité d'Enregistrement : vérifie l'identité du demandeur                 |
| **CMS**     | Format standard de signature, utilisé dans le `.p7s`                        |
| **CRL**     | Liste des certificats révoqués, signée par l'AC                             |
| **CSR**     | Demande de certificat : nom, clé publique et preuve de possession           |
| **HSM**     | Boîtier sécurisé d'où les clés ne sortent jamais                            |
| **IGC**     | Infrastructure de Gestion de Clés (PKI)                                     |
| **MCO**     | Maintien en Condition Opérationnelle                                        |
| **OCSP**    | Protocole pour demander le statut d'un certificat                           |
| **TSA**     | Autorité d'horodatage : fournit une date de signature fiable                |
| **X.509**   | Format standard des certificats                                             |
