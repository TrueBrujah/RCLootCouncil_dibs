# Research: Categorized UI Sub-Tabs

**Date**: 2026-12-01
**Feature**: [spec.md](./spec.md)

## Decisions

### Reuse the embedded AceGUI TabGroup

- **Decision**: Use the existing AceGUI-3.0 `TabGroup` through `Dibs.AceGUI`, adding support for a caller-provided page parent while keeping the current window parent as the default.
- **Rationale**: The repository already embeds the widget and has a shared `Adapter.AddTabs` helper. Its `OnGroupSelected` callback and value-based tab descriptors fit page-local category navigation. The existing top-level callers can remain unchanged.
- **Alternatives considered**: New tab controls or another UI library were rejected because they would duplicate existing infrastructure and risk creating a second visual system.

### Keep nested tabs separate from the primary TreeGroup

- **Decision**: Keep Player and Officer main navigation in the existing left TreeGroup; use horizontal tabs only for task categories within the five selected routes.
- **Rationale**: Both route controllers already mount a selected page in the shared content host. Replacing the main tree would change navigation scope and user expectations when only the page contents need categorization.
- **Alternatives considered**: Reorganizing or replacing the main navigation was rejected; it would affect every route and the established access-filtered navigation contract.

### Render one selected category and keep its tab row visible

- **Decision**: Mount the tab group at the selected page root and render only the active category's bounded body beneath it. Keep essential selected-season/status context visible outside the category body.
- **Rationale**: Several targeted routes currently create a route-level scroll frame containing all sections. Putting the tab row inside that frame could scroll it out of view, while rendering every tab body would preserve the original long-page problem.
- **Alternatives considered**: Keeping all category bodies in one scrollable view and merely adding anchor buttons was rejected because it would not reduce information density.

### Keep selection and unfinished values local to the open page

- **Decision**: Store each route's selected category in its existing UI frame and retain the current frame-local form fields across refreshes and category changes.
- **Rationale**: Existing refreshes rebuild the UI from frame state. A category selection is a presentation choice, not a preference that needs SavedVariables or cross-character synchronization.
- **Alternatives considered**: Persisting selected categories was rejected because the user did not request persistent preferences and it would expand saved-data behavior.

### Limit rollout to five strong candidates

- **Decision**: Implement the three user-selected pages plus Officer Loot Eligibility and Announcements, which the bounded audit found to contain clearly distinct task groups.
- **Rationale**: Eligibility combines policy, character-link review, and balance correction; Announcements combines templates, delivery channels, and preview. Both map directly to separate task categories without changing business rules.
- **Alternatives considered**: Module Policy, Raid Readiness/Guild Setup Checks, and technical diagnostics were deferred. Module Policy has governance and save-state concerns; readiness and diagnostics must keep important warnings and status discoverable rather than hide them behind a category.

### Classify seasonal Officer navigation consistently

- **Decision**: Place the seasonal workspace route and Season calendar under Guild Rules; retain Guided Setup, Guild Setup Checks, and Guild Ledgers under Guild Setup. Localize every Officer navigation section heading in English and French.
- **Rationale**: The seasonal workspace and calendar belong beside legacy Seasons and Rank Rules, and should not move between categories as workspace state changes. Guild setup remains limited to the guided and foundational configuration routes.
- **Compatibility**: Keep route values, authorization and visibility conditions, selection behavior, and the empty/disabled/inaccessible legacy fallbacks unchanged. TreeGroup section values continue to derive from the existing stable internal section identifiers, not localized labels.

## Repository Evidence

- `src/ui/AceGUI.lua` defines `Adapter.AddTabs` with `OnGroupSelected`; the current helper parents the TabGroup to `shell.window`.
- `src/libs/AceGUI-3.0/widgets/AceGUIContainer-TabGroup.lua` supports value-based selection, wraps tabs across rows when the available width is insufficient, and emits `OnTabEnter` / `OnTabLeave`.
- `Adapter.AttachHelp` in `src/ui/AceGUI.lua` preserves prior enter/leave scripts, so tab help can use the existing tooltip mechanism without replacing selection behavior.
- `src/ui/OfficerUI.lua` and `src/ui/PlayerUI.lua` mount routes in the shared TreeGroup and hold route state on the open frame.
- `tests/integration/retail_navigation_spec.lua` covers route selection and single page-root behavior; existing UI suites provide fixtures for the selected routes.

## Unresolved Questions

None. The selected pages, nested horizontal-tab pattern, and out-of-scope candidates were confirmed or bounded by the user and repository evidence.
