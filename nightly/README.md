# Tâche de nuit : préparer les brouillons du blog

Ollama relit quelques brouillons de `.unpublished/` pendant la nuit et écrit une note par brouillon
dans `.prep/<slug>.md`, à la racine du dépôt du blog. Il ne modifie aucun article. Claude Code lit la
note le matin, vérifie chaque point et propose les corrections.

## Essayer

Sur l'hôte (WSL), avec la stack démarrée :

```bash
python3 ~/tools/ollama/nightly/blog_prep.py ~/chemin/vers/blog --count 1
```

Puis, dans Claude Code, depuis le dépôt du blog :

> Lis `.prep/<slug>.md`, vérifie chaque point en exécutant les commandes ou en ouvrant la
> documentation, puis propose-moi les corrections du brouillon.

## Planifier

Cron ne tourne que si WSL est démarré. Le planificateur de Windows, lui, démarre WSL. Dans PowerShell,
en adaptant le nom de la distribution (`wsl -l`) et le chemin du blog :

```powershell
schtasks /Create /TN "Ollama blog prep" /SC DAILY /ST 02:00 /TR "wsl.exe -d Ubuntu-22.04 -- bash -lc 'python3 ~/tools/ollama/nightly/blog_prep.py ~/chemin/vers/blog >> ~/blog_prep.log 2>&1'"
```

Le PC doit être allumé et ta session Windows ouverte, avec Docker Desktop démarré.
Pour arrêter : `schtasks /Delete /TN "Ollama blog prep"`.

## À savoir

- 4 à 8 minutes par brouillon, 3 par nuit (`--count`). Le brouillon modifié en dernier passe en premier.
- Un brouillon inchangé n'est pas refait ; `--force` l'impose, `--slug` en choisit un.
- `.prep/` s'ignore lui-même dans git.
- La tâche charge `code-quality`, donc `code-fast` est déchargé : sa première réponse du matin est plus lente.
- Les remarques viennent d'un modèle local. Le script contrôle les citations, pas le raisonnement.

## Ce que le premier essai a montré (2026-12-31)

Quatre brouillons préparés sur une copie du blog. Trois points de `oha-http-load-testing` contrôlés avec le vrai `oha` 1.17.0 :

- « Success rate = réponses 2xx ou 3xx » est **faux** : 20 réponses 404 donnent 100 %. Signalé par Ollama.
- La version 0.6.4 citée est dépassée. Signalé par Ollama.
- `--json result.json` **n'existe pas** : c'est `--output-format json -o result.json`. **Manqué par Ollama.** Le script liste
  donc maintenant toutes les commandes du brouillon, sans passer par le modèle.

Ces corrections ne sont pas faites dans le brouillon. Les liens internes proposés sont souvent faibles.

Reste à mesurer : Claude Code gagne-t-il du temps ? Relire deux brouillons avec la note et deux sans, puis comparer.
