# Bug Assessment: Palette de couleur masquée derrière la fenêtre Officer

- **Slug**: `color-palette-z-order`
- **Created**: 2026-12-06
- **Source**: Messages utilisateur et captures d’écran, avec confirmation post-correctif
- **Verdict**: valid
- **Severity**: medium

## Report (verbatim or summarized)

L’utilisateur indique que le sélecteur apparaît près du bouton Couleur, mais
reste derrière la fenêtre Officer et devient visible seulement après avoir
déplacé cette fenêtre. Après un premier correctif qui synchronisait la strata et
le frame level avec le bouton, l’utilisateur confirme que la palette reste
toujours masquée dans WoW Retail.

## Symptom

Après un clic sur Couleur dans l’éditeur de règles de saison, la palette est
positionnée à l’écran, mais est masquée par la fenêtre Officer. Elle devrait
rester visible et interactive au-dessus de l’éditeur sans devoir déplacer la
fenêtre.

## Reproduction

1. Ouvrir la fenêtre Officer et l’éditeur de règles de saison.
2. Cliquer sur le bouton Couleur.
3. Constater que la palette est cachée; déplacer la fenêtre Officer pour la
   découvrir à son emplacement précédent.

Les captures fournies montrent le comportement dans Retail; le message
post-correctif confirme que le défaut persiste.

## Suspected Code Paths

- `src/LibRichTextEditor-1.0/Widgets/WidgetSupport.lua:171-178` — crée la palette comme enfant de `UIParent` et lui assigne la strata `DIALOG`.
- `src/LibRichTextEditor-1.0/Widgets/WidgetSupport.lua:307-375` — positionne et affiche la palette, mais ne synchronise ni sa strata ni son frame level avec la fenêtre déclencheuse.
- `src/ui/AceGUI.lua:598-604` — assigne également la strata `DIALOG` à la fenêtre Officer/Player.
- `tests/unit/rich_text_editor_spec.lua:136-160` — vérifie la position et le placement de la palette, mais pas son ordre d’empilement.

## Root Cause Hypothesis

La palette est créée comme enfant de `UIParent`. Le premier correctif lui a
attribué la strata et le frame level du bouton déclencheur, mais l’utilisateur
confirme qu’elle reste derrière la fenêtre Officer. Cela indique que ces
propriétés du bouton ne suffisent pas à dépasser la couche effective de la
fenêtre dans ce contexte Retail; les valeurs réelles de strata et de frame level
de l’éditeur et de sa fenêtre parente n’ont pas été mesurées. **Confiance :
moyenne**.

## Proposed Remediation

**Preferred**: Pendant que la palette est ouverte, lui attribuer la strata
`TOOLTIP`, qui est au-dessus de la strata `DIALOG` de la fenêtre Officer, tout en
conservant un frame level supérieur à celui du bouton. Réappliquer ces valeurs
à chaque ouverture de la palette partagée et revenir à la strata `DIALOG` à sa
fermeture. Vérifier la visibilité et l’interactivité dans Retail après le
changement.

**Alternatives**:
- Parcourir les parents de l’ancre et placer la palette au-dessus de la fenêtre
  racine détectée; plus ciblé, mais dépend de la stabilité de la hiérarchie des
  frames AceGUI.
- Reparent la palette à la fenêtre de l’éditeur; cela peut rendre l’ordre
  d’empilement naturel, mais complique la réutilisation partagée et l’ancrage
  aux coordonnées de l’écran.

**Files likely to change**:
- `src/LibRichTextEditor-1.0/Widgets/WidgetSupport.lua`
- `tests/helpers/rich_text_library.lua`
- `tests/unit/rich_text_editor_spec.lua`
- `specs/031-rich-text-editor/quickstart.md`
- `CHANGELOG.md`
- `src/LibRichTextEditor-1.0/CHANGELOG.md`

**Tests to add or update**:
- Vérifier que la palette utilise `TOOLTIP` strata et un frame level supérieur
  à l’ancre sur chaque ouverture, indépendamment de la strata précédente.
- Couvrir la réutilisation depuis plusieurs éditeurs, le retour à `DIALOG` à la
  fermeture, ainsi que la position et le cycle de vie existants.

## Risks & Considerations

- `TOOLTIP` peut recouvrir d’autres fenêtres ou info-bulles pendant que la
  palette est visible; limiter cette strata à sa durée d’affichage.
- Ne pas dégrader le comportement de fermeture, de réutilisation ou l’ordre des
  autres popups; garder les contrôles de la palette interactifs.
- Les tests Fengari ne remplacent pas une vérification visuelle en client Retail.

## Open Questions

- Aucune décision produit en suspens. Vérifier visuellement la superposition
  dans Retail après le correctif.
