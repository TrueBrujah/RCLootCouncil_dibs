# Bug Verification: Palette de couleur masquée derrière la fenêtre Officer

- **Slug**: color-palette-z-order
- **Tested**: 2026-12-06
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Summary

Les tests automatisés confirment que la palette utilise temporairement la strata
`TOOLTIP`, restaure `DIALOG` à la fermeture (y compris lors d’un masquage direct)
et reste correctement réutilisable entre éditeurs. Le nouveau comportement n’a
pas encore été vérifié visuellement dans WoW Retail.

## Checks Performed

| Check | Command / Action | Result | Notes |
|-------|------------------|--------|-------|
| Reproduction (post-fix) | Rejouer les étapes dans WoW Retail après `/reload` avec la nouvelle approche | not-run | Client Retail non disponible; la confirmation utilisateur concernait le correctif précédent et ne valide pas cette version. |
| New / updated tests | Fengari avec `DIBS_TEST_FILES` ciblant `tests\unit\rich_text_editor_spec.lua` | pass | Vérifie la strata `TOOLTIP`, le frame level, la réutilisation et la restauration `DIALOG` par swatch, bouton de fermeture et masquage direct. |
| Regression suite | Fengari sur les neuf suites ciblées du quickstart RichTextEditor | pass | 65 tests réussis, 0 échec, 9 fichiers. |
| Lint / type-check | Aucun outil de lint/type-check exécuté | not-run | La validation de ce changement Lua a été faite avec les suites Fengari. |
| Diff hygiene | `git diff --check` | pass | Aucun problème de whitespace; Git signale seulement des avertissements LF/CRLF sur des fichiers préexistants. |

## Output Excerpts

```text
12 passed, 0 failed (1 files)
65 passed, 0 failed (9 files)
git diff --check: exit 0
```

## Residual Risks

- Les doubles Fengari vérifient les appels strata/frame level, mais pas le
  rendu et l’ordre réel des frames dans WoW Retail.
- La strata `TOOLTIP` peut recouvrir d’autres fenêtres ou info-bulles tant que la
  palette est ouverte; la restauration `DIALOG` est couverte par les tests.
- L’ouverture de la palette au-dessus de la fenêtre Officer doit encore être
  confirmée en jeu, notamment après plusieurs ouvertures et une fermeture Escape.

## Recommendation

Garder le résultat **partial** jusqu’à la vérification Retail. Après `/reload`,
ouvrir la palette depuis l’éditeur Officer sans déplacer la fenêtre, puis fermer
la palette par swatch, bouton et Escape; la réouvrir depuis un autre éditeur.
Si elle reste visible et interactive, clore le bug; si elle demeure masquée,
documenter le résultat et relancer `/speckit-bug-assess`.
