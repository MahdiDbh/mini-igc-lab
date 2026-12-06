# Étape 8 : supervision et alertes Discord

Objectif : être prévenu **avant** qu'un certificat ou la CRL n'expire.

---

## 1. Théorie

Le **MCO** (Maintien en Condition Opérationnelle) consiste à garder un service en état de marche.
Dans une IGC, une date oubliée suffit à provoquer une panne :

| Élément expiré       | Conséquence                                               | Action                         |
|----------------------|-----------------------------------------------------------|--------------------------------|
| Certificat OCSP      | Les réponses OCSP sont rejetées                           | Émettre un nouveau certificat  |
| CRL (`Next Update`)  | Un logiciel strict rejette tous les certificats de l'AC   | Relancer `06-revoke.sh`        |
| AC intermédiaire     | Tous les certificats qu'elle a émis sont rejetés          | Créer une nouvelle AC          |
| AC racine            | Toute l'IGC est à refaire                                 | Préparer longtemps à l'avance  |

**Pourquoi deux seuils ?** Les certificats durent au moins un an : 30 jours d'avance conviennent. La
CRL ne dure que 30 jours : avec le même seuil, elle serait en alerte dès le lendemain de sa
publication. Son seuil est donc de 7 jours. Trop d'alertes inutiles, et on finit par les ignorer.

**Le webhook est un secret** : toute personne qui connaît l'URL peut écrire dans le salon. Elle est
donc dans `.env`, ignoré par Git. Si elle fuite, il faut supprimer le webhook dans Discord et en créer
un autre.

---

## 2. Pratique

**a) Créer le webhook** : dans Discord, *Paramètres du serveur → Intégrations → Webhooks →
Nouveau webhook → Copier l'URL*.

**b) Configurer `.env`**

```bash
cp .env.example .env
chmod 600 .env
nano .env                  # remplacer l'URL d'exemple par la vraie
git check-ignore -v .env   # doit afficher une règle du .gitignore
```

**c) Lancement normal** : aucune alerte attendue.

```bash
./scripts/check-expiry.sh
```

**d) Provoquer une alerte de test** en augmentant le seuil de la CRL :

```bash
CRL_THRESHOLD_DAYS=60 ./scripts/check-expiry.sh
# attendu : [ALERTE] ... puis "Alerte envoyée sur Discord."
```

| Code de sortie (`echo $?`) | Signification                              |
|----------------------------|--------------------------------------------|
| 0                          | Tout va bien                               |
| 1                          | Alerte envoyée                             |
| 2                          | Erreur : fichier absent ou envoi impossible |

**e) Automatiser (facultatif)** : `crontab -e`, puis ajouter cette ligne pour un contrôle chaque jour
à 9 h, en adaptant le chemin :

```
0 9 * * * /chemin/vers/mini-igc-lab/scripts/check-expiry.sh > /dev/null 2>&1
```

Limite : cron ne s'exécute que si la machine est allumée. Et si le script ou Discord est en panne,
aucune alerte n'arrive : **pas d'alerte ne veut pas dire que tout va bien**.

---

## 3. Questions pour vérifier ta compréhension

1. Pourquoi la CRL a-t-elle un seuil différent des certificats ?
2. Pourquoi l'URL du webhook est-elle dans `.env` et pas dans le script ?
3. Pourquoi le script ignore-t-il l'expiration du certificat de Sara ?
4. Tu ne reçois aucune alerte pendant 6 mois. Peux-tu en conclure que tout va bien ?

## 4. Notes personnelles

### Réponses aux questions

**1. Pourquoi la CRL a-t-elle un seuil différent des certificats ?**

À cause de sa **durée de vie** : elle n'est valable que 30 jours, contre un an ou plus pour les
certificats. Avec un seuil de 30 jours, elle serait presque toujours en alerte. Avec 7 jours, l'alerte
arrive au bon moment et reste utile.

**2. Pourquoi l'URL du webhook est-elle dans `.env` et pas dans le script ?**

Parce que c'est un **secret** et que le script est public sur GitHub. Toute personne qui a l'URL peut
écrire dans le salon. `.env` est ignoré par Git, donc il reste sur la machine.

**3. Pourquoi le script ignore-t-il l'expiration du certificat de Sara ?**

Parce qu'il est **révoqué** : plus personne ne doit lui faire confiance, qu'il soit expiré ou non. Une
alerte ne demanderait aucune action, ce serait du bruit.

**4. Aucune alerte pendant 6 mois. Peut-on en conclure que tout va bien ?**

Non. Le script, cron, la machine ou le webhook sont peut-être en panne. D'ailleurs, la CRL expire au
bout de 30 jours : si personne ne l'a republiée, 6 mois sans alerte **prouvent** que la supervision ne
marche plus. Solution : vérifier à la main de temps en temps, ou envoyer un message régulier « tout va
bien » (*heartbeat*), dont l'absence signale une panne.
