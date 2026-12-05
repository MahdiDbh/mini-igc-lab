# Étape 0 : mise en place du dépôt

## Ce qui a été fait

| Élément           | Rôle                                                                                  |
|-------------------|---------------------------------------------------------------------------------------|
| `git init -b main`| Dépôt Git local, branche principale `main`                                            |
| `.gitignore`      | Empêche de versionner les clés privées (`*.key`, `private/`), les `.p12` et les secrets (`.env`) |
| `.gitattributes`  | Force les fins de ligne Unix (LF) sur les scripts : un script en CRLF ne s'exécute pas |
| `.env.example`    | Modèle des variables d'environnement. Le vrai `.env` n'est jamais versionné           |
| Dossiers + `.gitkeep` | Git ne versionne pas les dossiers vides. Un fichier `.gitkeep` vide les rend visibles |
| `guide/`          | Documentation pas à pas, une page par étape                                           |

## Pourquoi la sécurité du dépôt passe en premier

Dans une IGC, **la clé privée d'une AC est l'actif le plus sensible**. Celui qui la possède peut émettre
des certificats auxquels tout le monde fera confiance. Une clé poussée sur GitHub, même une seconde,
doit être considérée comme compromise : des robots parcourent GitHub en continu à la recherche de secrets,
et l'historique Git conserve tout, même après suppression du fichier.

D'où la règle : on écrit le `.gitignore` **avant** de générer la moindre clé.

## Le réflexe avant chaque commit

```bash
git status                       # que va-t-on commiter ?
git check-ignore -v root-ca/private/root.key   # cette clé est-elle bien ignorée ?
```

`git check-ignore -v` affiche la règle du `.gitignore` qui ignore le fichier. S'il n'affiche rien,
le fichier **n'est pas** ignoré : ne pas commiter.
