# Étape 7 : le répondeur OCSP

Objectif : comprendre comment fonctionne l'OCSP, et voir qu'un répondeur peut répondre `good`
pour un certificat déjà révoqué.

---

## 1. Théorie

**OCSP** (Online Certificate Status Protocol) : au lieu de télécharger toute la CRL, le client pose
une question sur **un seul** certificat.

```
client  ──  « statut du certificat n° F06CDA46... ? »  ──>  répondeur (lit index.txt)
client  <──  « revoked », signé avec ocsp.key           ──  répondeur
```

| Réponse   | Signification                                                          |
|-----------|------------------------------------------------------------------------|
| `good`    | Pas révoqué, à la connaissance du répondeur                            |
| `revoked` | Révoqué, avec la date et la raison                                     |
| `unknown` | Le répondeur ne connaît pas ce certificat                              |

`Response verify OK` signifie que la **réponse** est authentique : elle est signée par un certificat
`OCSPSigning` émis par notre intermédiaire. Cela ne veut **pas** dire que Sara est valide.

|                 | CRL                              | OCSP                                        |
|-----------------|----------------------------------|---------------------------------------------|
| Contenu         | Tous les révoqués                | Un seul certificat                          |
| Fraîcheur       | Jusqu'à la prochaine publication | Presque temps réel                          |
| Hors ligne      | Oui, une fois téléchargée        | Non, il faut joindre le répondeur           |
| Vie privée      | Bonne                            | Le répondeur voit quel certificat on vérifie |
| Panne typique   | CRL périmée                      | Répondeur indisponible ou désynchronisé     |

---

## 2. Pratique

```bash
./scripts/07-ocsp-demo.sh
# attendu : Response verify OK, puis certs/sara.crt: revoked
```

---

## 3. Expérience : la réponse périmée

On rejoue la révocation sur une **copie** de la base. La vraie base n'est pas modifiée et aucune
phrase de passe n'est demandée. Il faut **deux terminaux**, tous deux à la racine du dépôt.

**Terminal 1** : créer une copie où Sara est encore `V`, puis démarrer le répondeur.

```bash
awk -F'\t' -v OFS='\t' '{ $1="V"; $3="" } 1' intermediate-ca/index.txt > /tmp/index-test.txt
openssl ocsp -index /tmp/index-test.txt -port 2560 \
  -rsigner certs/ocsp.crt -rkey certs/private/ocsp.key \
  -CA intermediate-ca/intermediate.crt
```

**Terminal 2** : définir la question, puis la poser.

```bash
ask() { openssl ocsp -issuer intermediate-ca/intermediate.crt -cert certs/sara.crt \
  -url http://127.0.0.1:2560 -CAfile root-ca/root.crt \
  -verify_other intermediate-ca/intermediate.crt; }

ask                                                # good
cp intermediate-ca/index.txt /tmp/index-test.txt   # Sara devient R dans la base
ask                                                # good    <- FAUX : réponse périmée !
ask                                                # revoked
```

Pour finir, `Ctrl+C` dans le terminal 1.

**Explication** : le répondeur garde la base en mémoire. Il regarde si le fichier a changé **avant**
de se mettre en attente d'une question, pas au moment de répondre. La première réponse après la
révocation utilise donc l'ancienne base (observé avec OpenSSL 3.6).

---

## 4. Questions pour vérifier ta compréhension

1. Que signifie `Response verify OK` ?
2. Pourquoi la réponse OCSP doit-elle être signée ?
3. Cite un avantage de l'OCSP sur la CRL, et un avantage de la CRL sur l'OCSP.
4. Le répondeur OCSP est en panne. Que peut faire le client, et quel est le risque de chaque choix ?

## 5. Notes personnelles

### Réponses aux questions

**1. Que signifie `Response verify OK` ?**

Que la **réponse** est authentique : elle est bien signée par notre répondeur et n'a pas été modifiée.
Cela ne dit rien sur le certificat de Sara. On peut d'ailleurs avoir les deux en même temps :

```
Response verify OK
certs/sara.crt: revoked
```

**2. Pourquoi la réponse OCSP doit-elle être signée ?**

Parce qu'elle circule sur le réseau, en HTTP. Sans signature, un attaquant placé entre le client et le
répondeur pourrait remplacer `revoked` par `good`. La signature ne protège pas contre une modification
de la base elle-même : le répondeur signerait alors une information fausse.

**3. Un avantage de l'OCSP sur la CRL, et un de la CRL sur l'OCSP ?**

- OCSP : réponse presque en temps réel, pour un seul certificat ;
- CRL : une fois téléchargée, elle fonctionne hors ligne, jusqu'à `Next Update`.

**4. Le répondeur OCSP est en panne. Que peut faire le client ?**

| Choix                        | Risque                                                            |
|------------------------------|-------------------------------------------------------------------|
| Utiliser la CRL à la place   | Information peut-être moins récente                               |
| Refuser (**hard-fail**)      | Sûr, mais le service est bloqué pour tout le monde                |
| Accepter (**soft-fail**)     | Disponible, mais un certificat révoqué peut passer. Un attaquant n'a qu'à bloquer l'OCSP |
