# Étape 6 : révocation et CRL

Scénario : la clé privée de Sara a été volée. Son certificat est valable jusqu'en décembre 2027,
mais il ne faut plus lui faire confiance **dès maintenant**. L'AC le révoque.

---

## 1. Théorie

### 1.1 Révoquer

Un certificat déjà distribué ne peut pas être effacé ni modifié. L'AC publie donc l'information
« ne faites plus confiance au certificat n° X ». Dans `index.txt`, la ligne de Sara change :

```
V   271216172726Z                                F06CDA46...   CN=Sara     <- avant
R   271216172726Z   <date>,keyCompromise         F06CDA46...   CN=Sara     <- après
```

Raisons courantes : `keyCompromise` (clé volée), `superseded` (certificat remplacé),
`cessationOfOperation` (plus utilisé). Une révocation est définitive, sauf avec la raison
`certificateHold` (suspension).

### 1.2 La CRL

La **CRL** (Certificate Revocation List) est la liste des certificats révoqués. Elle contient les
numéros de série, les dates et les raisons. Elle est **signée par l'AC**, donc infalsifiable, et
publique.

| Champ         | Rôle                                                              |
|---------------|-------------------------------------------------------------------|
| `Last Update` | Date de publication                                               |
| `Next Update` | Date limite : après elle, la CRL est périmée (ici 30 jours)       |
| `CRL Number`  | Numéro croissant, pour reconnaître la plus récente                |

Deux pièges :

- **révoquer ne suffit pas** : tant qu'une nouvelle CRL n'est pas publiée, personne ne le sait ;
- **une CRL périmée bloque tout** : un logiciel strict rejette alors même les certificats valides.
  C'est pourquoi l'étape 8 surveillera `Next Update`.

---

## 2. Pratique

Dans cet ordre, une commande à la fois :

```bash
./scripts/03-issue-cert.sh   # 1. seulement si certs/ocsp.crt n'existe pas encore
./scripts/07-ocsp-demo.sh    # 2. AVANT : attendu "certs/sara.crt: good"
./scripts/06-revoke.sh       # 3. révocation : taper "oui"
./scripts/07-ocsp-demo.sh    # 4. APRÈS : attendu "certs/sara.crt: revoked"
```

`06-revoke.sh` demande **deux fois** la phrase de passe de l'**intermédiaire** : une fois pour
révoquer, une fois pour signer la CRL. Les commandes importantes :

```bash
openssl ca -config ca.cnf -revoke certs/sara.crt -crl_reason keyCompromise
openssl ca -config ca.cnf -gencrl -out intermediate-ca/intermediate.crl
```

---

## 3. Vérifications

```bash
# 1. Lire la CRL : numéro de série de Sara, Key Compromise, Next Update
openssl crl -in intermediate-ca/intermediate.crl -noout -text

# 2. Sans la CRL : Sara semble toujours valide !
openssl verify -CAfile certs/chain.pem certs/sara.crt
# attendu : certs/sara.crt: OK

# 3. Avec la CRL : Sara est rejetée
openssl verify -crl_check -CAfile certs/chain.pem \
  -CRLfile intermediate-ca/intermediate.crl certs/sara.crt
# attendu : error 23 at 0 depth lookup: certificate revoked

# 4. Le contrat signé, vérifié avec la CRL
openssl cms -verify -binary -inform DER -in docs/contrat.txt.p7s -content docs/contrat.txt \
  -CAfile <(cat root-ca/root.crt intermediate-ca/intermediate.crl) -crl_check -out /dev/null
# attendu : CMS Verification failure ... certificate revoked
```

Le contrat a pourtant été signé **avant** la révocation. Mais sans horodatage fiable, rien ne le
prouve : un voleur pourrait antidater une signature. C'est l'utilité d'une autorité d'horodatage (TSA).

---

## 4. Questions pour vérifier ta compréhension

1. Pourquoi ne peut-on pas simplement supprimer le certificat de Sara ?
2. Pourquoi la CRL est-elle signée par l'AC ?
3. On révoque Sara, mais on oublie de publier une nouvelle CRL. Que se passe-t-il ?
4. Que se passe-t-il quand la date `Next Update` est dépassée ?

## 5. Notes personnelles

### Réponses aux questions

**1. Pourquoi ne peut-on pas simplement supprimer le certificat de Sara ?**

Parce que des **copies** existent partout : dans chaque `.p7s` qu'elle a envoyé, chez les
destinataires, chez le voleur. Supprimer `sara.crt` de notre machine ne change rien pour eux. Il faut
donc publier l'information « ce certificat n'est plus valable ».

**2. Pourquoi la CRL est-elle signée par l'AC ?**

Pour garantir son **intégrité** et son **origine**. Sans signature, un attaquant pourrait retirer Sara
de la liste, ou y ajouter des certificats valides pour bloquer des utilisateurs.

**3. On révoque Sara, mais on oublie de publier une nouvelle CRL. Que se passe-t-il ?**

Ceux qui utilisent l'ancienne CRL voient toujours Sara comme valide. Le voleur peut donc continuer à
signer à sa place, et ses signatures sont **acceptées**.

**4. Que se passe-t-il quand la date `Next Update` est dépassée ?**

C'est la **CRL** qui est périmée, pas le certificat. Un logiciel strict ne peut plus savoir qui est
révoqué, donc il rejette **tous** les certificats de cette AC, même valides
(`CRL has expired`). Un logiciel permissif ignore le problème et risque d'accepter un certificat
révoqué. Solution : republier une CRL avant cette date, en relançant `06-revoke.sh`.
