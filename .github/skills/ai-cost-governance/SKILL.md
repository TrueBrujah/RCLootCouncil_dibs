---
name: ai-cost-governance
description: "Gouvernance des coûts IA et optimisation des agents : routage L0–L4, délégation, contexte/cache, revues proportionnées, tests progressifs, budgets en crédits et télémétrie locale. À utiliser pour auditer ou configurer l'environnement d'agents, choisir un modèle, déléguer, ou cadrer une tâche coûteuse."
compatibility: "Language-agnostic. Requires no paid API; model names are indicative and must be mapped to the actually available catalog."
metadata:
  author: "dibs-project"
  source: "ai-cost-governance policy v1"
---

# AI Cost Governance & Agent Optimization

Politique transversale, indépendante du langage. Objectif : maximiser le
travail terminé, testé, sécurisé et validé par crédit consommé — pas le
nombre d'agents, de modèles ou de tokens.

## Interdictions absolues

- Ne jamais réactiver Azure AI Foundry (désactivé pour coûts).
- Aucune API facturée à l'usage, aucun dépassement payant, aucun nouveau
  service payant sans autorisation explicite.
- Ne jamais basculer silencieusement vers un fournisseur payant, augmenter
  un budget financier ou contourner une limite.
- Ne jamais exposer de secret dans les logs ou la télémétrie.
- Ne jamais réduire une protection de sécurité ou une validation exigée
  pour économiser des crédits.
- Coûts financiers toujours exprimés en **CAD**.

## L0 d'abord — outils déterministes

Avant tout modèle, vérifier si un outil local suffit : Git, ripgrep/grep,
`find`, `jq`/`yq`, Python, PowerShell/Bash, compilateurs, linters,
analyseurs statiques, scanners, frameworks de tests, couverture,
validateurs de schémas. L'IA interprète les résultats seulement si besoin.

## Routage des modèles (indicatif — adapter au catalogue réel)

| Niveau | Exemples indicatifs | Responsabilité |
|--------|---------------------|----------------|
| L0 | Outils locaux | Opérations déterministes (recherche, tests, lint, git) |
| L1 | Ollama local, modèle « flash/haiku » | Tâches simples et ciblées |
| L2 | Modèle standard | Analyse et développement standard |
| L3 | Codex (abonnement), modèle « sol/sonnet » | Développement complexe |
| L4 | Modèle « opus/astra » | Architecture, sécurité critique |

Règles : commencer au niveau le moins coûteux capable de réussir ; ne pas
utiliser systématiquement L3/L4 ; réserver L4 à l'architecture et aux
problèmes critiques justifiés ; ne pas payer L3/L4 pour lire des fichiers,
lancer des tests ou toucher de la documentation simple. Si la sélection
automatique n'existe pas dans l'environnement, définir les modèles au
niveau agent quand le format le permet et documenter les bascules manuelles
restantes — ne pas inventer un mécanisme de routage automatique.

## Escalade

Autorisée si : capacité insuffisante avérée, deux tentatives ciblées
échouent pour la même cause, décision architecturale importante,
vulnérabilité complexe, régression critique inexpliquée, ou risque
justifiant une expertise supérieure. Transmettre uniquement : objectif,
contraintes, fichiers pertinents, tentatives effectuées, erreurs
rencontrées, critères d'acceptation — jamais l'historique complet.
Éviter aussi l'escalade inverse absurde : si la complexité est manifeste,
aller directement au bon niveau plutôt que d'échouer deux fois.

## Délégation et sous-agents

- Maximum initial : 3 sous-agents simultanés, sauf justification.
- Une tâche simple s'exécute directement ; déléguer seulement si la valeur
  est mesurable. Pas de délégation récursive, pas de couches
  d'orchestration multiples pour une même tâche.
- Ne pas faire analyser le même problème par plusieurs agents, sauf besoin
  réel de validation indépendante (ex. revue de sécurité R3/R4).
- Chaque sous-agent reçoit un mandat ciblé, des critères de réussite et des
  fichiers distincts (jamais deux écritures simultanées sur les mêmes
  fichiers). Résultats retournés synthétiques.
- Niveaux indicatifs : orchestration L2–L3 ; recherche dépôt L0–L1 ;
  spécifications L1–L2 ; architecture L2–L4 ; développement standard
  L1–L2 ; complexe L3 ; documentation L1 ; Spec Kit L1 ; tests L0–L2 ;
  checkpoints L0–L1 ; sécurité L2–L4 ; revue de code L2–L3.
- Copilot Fusion (High/Max) : réservé aux cas justifiés ; vérifier
  l'absence de double orchestration avec les agents spécialisés.

## Contexte et cache

- Recherches ciblées avant lectures ; lire uniquement les sections
  pertinentes (symboles, diffs Git) ; éviter les lectures complètes
  répétitives et les fichiers binaires/logs volumineux.
- Une session par objectif cohérent ; préserver le cache pendant les
  travaux liés ; checkpoint compact avant changement de phase ; nouvelle
  session si le contexte devient disproportionné ou si l'objectif change.
- Éviter les changements inutiles de modèle, d'effort de raisonnement et
  de configuration MCP (invalidation de cache).
- Sorties d'outils synthétiques : compteurs pour les succès, erreurs
  pertinentes pour les échecs ; détails stockés localement, pas retransmis
  intégralement.
- Minimiser le coût total du contexte, pas seulement maximiser le taux de
  cache (les lectures/écritures de cache peuvent être facturées).

## Spec Kit

Préserver constitution et spécifications ; ne régénérer que ce qu'une
modification ciblée ne suffit pas à couvrir ; lire les sections concernées,
réutiliser les identifiants et dépendances de tâches existants ; ne pas
relancer toutes les commandes Spec Kit à chaque correction ; éviter les
analyses globales répétitives sans changement significatif.

## Revues de code — proportionnées au risque

| Niveau | Modification | Validation |
|--------|--------------|------------|
| R0 | Documentation, trivial | Validation locale |
| R1 | Standard | Lint + tests ciblés |
| R2 | Fonctionnalité significative | Tests + revue ciblée |
| R3 | Auth, permissions, données sensibles | Revue de sécurité indépendante |
| R4 | Architecture critique, sécurité majeure | Revue approfondie + régression complète |

Outils locaux avant revues IA ; ne pas relire le même diff inchangé ;
préférer Codex (abonnement) pour les revues indépendantes quand disponible ;
identifier les revues automatiques par push et les doublons GitHub/VS Code/
agents. Ne désactiver aucune protection obligatoire.

## Tests — stratégie progressive

1. Syntaxe → 2. Lint ciblé → 3. Tests unitaires concernés → 4. Intégration
concernée → 5. Sécurité → 6. Régression complète si le périmètre/risque le
justifie. Ne pas relancer la suite complète après chaque modification
mineure, mais ne jamais baisser la couverture exigée, désactiver un test
échoué, masquer une erreur ou contourner une condition de release.

## Budgets expérimentaux (crédits par tâche)

Documentation 20 · Analyse simple 30 · Bug 50 · Développement standard 100 ·
Revue sécurité ciblée 150 · Fonctionnalité complexe 200 · Architecture
majeure 300 · Incident critique : justification spécifique. Le budget
Copilot global (ex. 20 000/mois) est partagé entre tous les projets — ne
pas le dupliquer par dépôt. Limites souples ≠ plafonds financiers garantis.
Budget atteint : préserver le travail, checkpoint, poursuivre avec des
outils moins coûteux inclus aux abonnements, documenter les blocages,
n'activer aucun dépassement payant.

## Télémétrie légère et locale

Collecter seulement si réellement disponible, sans fabriquer de chiffres :
`task_id`, `agent_id`, `model`, `provider`, `input_tokens`,
`output_tokens`, `cache_read_tokens`, `cache_write_tokens`,
`credits_consumed`, `estimated_cost_cad`, `actual_cost_cad`,
`execution_duration`, `delegation_count`, `retry_count`,
`escalation_count`, `validation_status`, `task_completion_status`.
Séparer mesuré / estimé / indisponible. Aucun secret, code source ou donnée
personnelle. Pas de base de données ni de service permanent ajouté pour
cette seule fonctionnalité. Voir `scripts/ai-telemetry.ps1` dans ce dépôt
(exemple d'implémentation locale, JSONL gitignoré).

## Boucles coûteuses

Après deux échecs similaires, diagnostiquer la cause avant de poursuivre.
Interrompre : répétition d'analyse ou de commande sans changement,
corrections répétitives de la même erreur, escalades injustifiées,
réouverture de tâches validées, délégations circulaires, relectures
inutiles, revues identiques sur diff inchangé. Tâche bloquée : préserver
son état et poursuivre les tâches indépendantes.

## Validation de la politique

Après adaptation : vérifier chargement réel des instructions, disponibilité
du skill, sélection réelle des agents/modèles quand observable, absence de
délégation récursive, conservation des protections, compatibilité Spec Kit
et réussite des tests. Ne présenter aucune économie comme démontrée sans
mesures comparables ; ne pas lancer de campagne de benchmarks coûteuse.
