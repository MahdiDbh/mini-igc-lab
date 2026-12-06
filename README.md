# Mini IGC Lab

Un petit laboratoire d'**IGC** (Infrastructure de Gestion de Clés, ou PKI) construit avec **OpenSSL**, pour comprendre de bout en bout le cycle de vie d'un certificat : émission, signature d'un document, vérification, révocation, **CRL** et **OCSP**.

> Projet d'apprentissage, pas une IGC de production. Les limites sont détaillées en fin de document.

## Avancement

Le projet est construit étape par étape. Chaque étape est documentée dans [`guide/`](guide/).

**Pour tout comprendre en une seule page : [explication complète et workflow](guide/README.md).**

- [x] Étape 0 : mise en place du dépôt ([guide](guide/00-mise-en-place.md))
- [x] Étape 1 : AC racine ([guide](guide/01-ac-racine.md))
- [x] Étape 2 : AC intermédiaire et `ca.cnf` ([guide](guide/02-ac-intermediaire.md))
- [x] Étape 3 : émission des certificats (Sara, OCSP) ([guide](guide/03-emission-certificats.md))
- [x] Étape 4 : signature d'un document (CMS) ([guide](guide/04-signature-document.md))
- [x] Étape 5 : vérification de la signature ([guide](guide/05-verification-signature.md))
- [x] Étape 6 : révocation et CRL ([guide](guide/06-revocation-crl.md))
- [x] Étape 7 : répondeur OCSP ([guide](guide/07-ocsp.md))
- [x] Étape 8 : supervision (alertes Discord) ([guide](guide/08-supervision.md))

## Objectif

Reproduire, à petite échelle, ce que fait une autorité de certification :

- une **AC racine** qui ne sert qu'à signer une **AC intermédiaire** ;
- une AC intermédiaire qui émet les certificats des utilisateurs ;
- un utilisateur (Sara) qui **signe un document** avec son certificat ;
- une **vérification** qui détecte toute modification du document ;
- une **révocation**, publiée dans une **CRL** et visible via un répondeur **OCSP** ;
- un script de **supervision** qui alerte avant l'expiration des certificats et de la CRL.

## Architecture

```mermaid
flowchart TD
    ROOT["AC racine<br/>auto-signée, 10 ans<br/>(hors ligne en production)"]
    INT["AC intermédiaire<br/>pathlen:0, 5 ans"]
    SARA["Certificat de Sara<br/>signature de documents"]
    OCSPCERT["Certificat OCSP<br/>signe les réponses"]
    DOC["contrat + signature<br/>(CMS / .p7s)"]
    DB[("index.txt<br/>base de l'AC")]
    CRL["CRL<br/>liste des révoqués"]
    OCSP["Répondeur OCSP<br/>:2560"]

    ROOT -->|signe| INT
    INT -->|émet| SARA
    INT -->|émet| OCSPCERT
    SARA -->|signe| DOC
    INT --> DB
    DB --> CRL
    DB --> OCSP
    OCSPCERT -.-> OCSP
```

## Stack

| Outil       | Rôle                                                                          |
|-------------|-------------------------------------------------------------------------------|
| OpenSSL 3.x | Génération des clés, des certificats, des CRL, signature CMS, répondeur OCSP |
| Bash        | Automatisation des étapes                                                     |
| curl        | Envoi des alertes (webhook Discord)                                           |

## Structure du dépôt

```
mini-igc-lab/
├── README.md
├── ca.cnf                    # configuration de l'AC intermédiaire et des extensions
├── .gitignore                # exclut toutes les clés privées
├── .env.example              # modèle des variables d'environnement (secrets non versionnés)
├── guide/                    # documentation pas à pas (théorie + pratique)
├── root-ca/                  # AC racine (clé privée non versionnée)
├── intermediate-ca/          # AC émettrice : index.txt, serial, crlnumber, CRL
├── certs/                    # certificats de Sara, de l'OCSP, chaîne de confiance
├── docs/                     # documents signés
└── scripts/
    ├── 01-init-root.sh
    ├── 02-init-intermediate.sh
    ├── 03-issue-cert.sh
    ├── 04-sign-document.sh
    ├── 05-verify-document.sh
    ├── 06-revoke.sh
    ├── 07-ocsp-demo.sh
    └── check-expiry.sh
```

## Prérequis

- Linux (testé sur Kali)
- OpenSSL 3.x : `openssl version`
- Lancer tous les scripts **depuis la racine du dépôt** (les chemins de `ca.cnf` sont relatifs)

## Démarrage rapide

> Le dépôt contient déjà une IGC générée, sans ses clés privées. Pour créer la tienne, commence par [retirer les fichiers générés](guide/README.md#8-refaire-le-lab-depuis-zéro).

```bash
./scripts/01-init-root.sh           # crée l'AC racine
./scripts/02-init-intermediate.sh   # crée l'AC intermédiaire, signée par la racine
./scripts/03-issue-cert.sh          # émet le certificat de Sara et celui de l'OCSP
./scripts/04-sign-document.sh       # Sara signe le contrat
./scripts/05-verify-document.sh     # vérifie la signature
./scripts/07-ocsp-demo.sh           # OCSP avant la révocation : good
./scripts/06-revoke.sh              # révoque Sara et publie la CRL
./scripts/07-ocsp-demo.sh           # OCSP après la révocation : revoked
```

## Démonstration

### 1. Chaîne de confiance

```bash
openssl verify -CAfile root-ca/root.crt intermediate-ca/intermediate.crt
```

```
intermediate-ca/intermediate.crt: OK
```

### 2. Signature et intégrité du document

Signature valide sur le document original :

```
CMS Verification successful
```

Après l'ajout d'une seule ligne au document :

```
CMS Verification failure
```

Toute modification, même minime, invalide la signature.

### 3. Révocation : OCSP avant et après

Avant la révocation :

```
certs/sara.crt: good
```

Après la révocation (raison : `keyCompromise`) :

```
certs/sara.crt: revoked
    Reason: keyCompromise
```

Dans `intermediate-ca/index.txt`, l'état du certificat de Sara passe de `V` (valide) à `R` (révoqué).

### 4. Révocation : CRL

```bash
openssl crl -in intermediate-ca/intermediate.crl -noout -text
```

La CRL contient le numéro de série du certificat de Sara, la raison de révocation et un champ **Next Update** : la date limite avant laquelle une nouvelle CRL doit être publiée.

```bash
openssl verify -crl_check -CAfile certs/chain.pem \
  -CRLfile intermediate-ca/intermediate.crl certs/sara.crt
```

```
error 23 at 0 depth lookup: certificate revoked
```

### 5. Supervision (MCO)

`scripts/check-expiry.sh` vérifie :

- la date d'expiration de chaque certificat non révoqué de l'IGC ;
- la date **Next Update** de la CRL.

En dessous d'un seuil configurable (30 jours pour les certificats, 7 pour la CRL), il envoie une alerte sur Discord. L'URL du webhook est lue dans une variable d'environnement et n'est jamais versionnée.

*(captures à ajouter)*

## Ce que j'ai appris

- **Pourquoi deux niveaux d'AC** : la racine ne signe que l'intermédiaire. Elle peut donc rester hors ligne, ce qui protège le sommet de la confiance. Si l'intermédiaire est compromise, on la révoque sans reconstruire toute l'IGC.
- **CRL ou OCSP** : la CRL est une liste complète, publiée périodiquement, avec une date limite de validité. L'OCSP répond pour un seul certificat, quasiment en temps réel. Les deux ont leur point de défaillance : une CRL qui n'est pas republiée à temps, ou un répondeur OCSP indisponible.
- **Un état OCSP périmé est un vrai risque** : le répondeur de test d'OpenSSL garde `index.txt` en mémoire et ne le recharge qu'après avoir traité une requête. Juste après la révocation, sa première réponse était encore `good`, et la suivante `revoked` (observé avec OpenSSL 3.6). En production, un répondeur désynchronisé de la base de l'AC peut faire accepter un certificat révoqué. C'est un point à surveiller dans le MCO d'une IGC.
- **Les extensions comptent** : `basicConstraints`, `keyUsage` et `extendedKeyUsage` limitent ce que chaque certificat a le droit de faire. Les adresses de la CRL et de l'OCSP sont inscrites directement dans le certificat.

## Limites et passage en production

| Dans ce lab                         | En production                                                                 |
|-------------------------------------|-------------------------------------------------------------------------------|
| Clés stockées dans des fichiers     | Clés des AC dans un **HSM**, qu'elles ne quittent jamais                      |
| Racine sur la même machine          | Racine **hors ligne**, utilisée lors de cérémonies de clés                    |
| Répondeur OCSP de test d'OpenSSL    | Répondeur robuste, en haute disponibilité, synchronisé avec la base de l'AC  |
| Pas de vérification d'identité      | Une **AE** vérifie l'identité avant chaque émission                           |
| Signature CMS détachée              | Signature intégrée aux documents (PAdES pour les PDF)                         |
| Aucun cadre réglementaire           | Politique de certification, exigences **eIDAS** et normes **ETSI**, audits    |

## Sécurité du dépôt

- Aucune clé privée n'est versionnée (`*.key` et `private/` sont dans `.gitignore`).
- Les secrets (webhook Discord) sont passés par variable d'environnement (voir `.env.example`).

## Pistes d'amélioration

- [ ] Stocker la clé de l'AC intermédiaire dans **SoftHSM2** (HSM logiciel, via PKCS#11)
- [ ] Déployer le répondeur OCSP sur mon cluster k3s, en GitOps avec ArgoCD ([gitops-k8s-cluster](https://github.com/MahdiDbh/gitops-k8s-cluster))
- [ ] Exporter les dates d'expiration en métriques Prometheus

## Auteur

Mahdi Debbah, étudiant ingénieur en cybersécurité à l'EPITA
[GitHub](https://github.com/MahdiDbh)
