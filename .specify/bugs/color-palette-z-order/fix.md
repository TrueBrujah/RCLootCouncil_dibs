# Bug Fix: Palette de couleur masquée derrière la fenêtre Officer

- **Slug**: color-palette-z-order
- **Fixed**: 2026-12-06
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

Le premier correctif, qui copiait la strata du contrôle déclencheur, n’a pas
résolu le symptôme confirmé dans Retail. La palette utilise maintenant
temporairement la strata `TOOLTIP` pendant son affichage, conserve un frame
level supérieur au contrôle actif, puis restaure `DIALOG` à la fermeture,
y compris lorsqu’elle est masquée directement par Escape.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `src/LibRichTextEditor-1.0/Widgets/WidgetSupport.lua` | modified | Applique `TOOLTIP` à chaque ouverture et restaure `DIALOG` lors des fermetures gérées ou d’un `OnHide` direct. |
| `tests/helpers/rich_text_library.lua` | modified | Simule l’événement `OnHide` sur la frame masquée. Les doubles de strata/frame level existaient déjà. |
| `tests/unit/rich_text_editor_spec.lua` | modified | Vérifie strata/frame level, réutilisation entre éditeurs, fermeture par swatch/bouton et masquage direct simulant Escape. |
| `specs/031-rich-text-editor/quickstart.md` | modified | Ajoute le contrôle Retail de la restauration de strata, y compris après Escape. |
| `CHANGELOG.md` | modified | Note datée de l’approche TOOLTIP temporaire dans le candidat non publié. |
| `src/LibRichTextEditor-1.0/CHANGELOG.md` | modified | Note le comportement de la palette partagée et sa restauration. |

## Diff Highlights

Avant `Show()`, la palette applique la strata `TOOLTIP` et un frame level
supérieur à celui de l’ancre active. Une fonction commune restaure son état et
la strata `DIALOG` à la fermeture; le script `OnHide` couvre aussi les
fermetures directes, notamment Escape.

## Tests Added or Updated

- `tests/unit/rich_text_editor_spec.lua` — vérifie la strata `TOOLTIP` au-dessus
  d’ancres de stratas différentes, le frame level, la réutilisation et le retour
  à `DIALOG` après fermeture par swatch, bouton ou masquage direct.

## Local Verification

- Commande : `tests\unit\rich_text_editor_spec.lua` via Fengari →
  **12 réussis, 0 échec**.
- Suites ciblées de régression texte enrichi via Fengari →
  **65 réussis, 0 échec, 9 fichiers**.
- `git diff --check` → réussi; Git a signalé des avertissements de conversion
  LF/CRLF sur des fichiers préexistants.
- Vérification manuelle Retail avec la nouvelle approche → non exécutée; à faire
  après `/reload`. Le client n’est pas disponible dans cet environnement.

## Deviations from Assessment

- Ajout de notes dans `CHANGELOG.md` et le changelog de la bibliothèque, en plus
  des fichiers envisagés par l’évaluation, pour documenter ce changement
  d’interface selon la convention de changement daté du dépôt.
- Aucun autre écart; la fenêtre Officer et son comportement général ne sont pas
  modifiés.

## Follow-ups

- Vérifier dans Retail que la palette est visible par-dessus la fenêtre Officer,
  reste interactive et restaure sa strata après swatch, fermeture et Escape,
  puis fonctionne après réutilisation depuis différents éditeurs.
