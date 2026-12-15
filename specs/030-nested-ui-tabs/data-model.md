# View State: Categorized UI Sub-Tabs

**Feature**: [spec.md](./spec.md)

This feature introduces no domain entities, SavedVariables, synchronization data, or migrations. The tab state is presentation-only and exists only while its page frame is open.

## Existing state retained by the route frame

| State | Meaning | Invariant |
|---|---|---|
| Current route | Existing Player or Officer page selected in the left navigation | Nested tabs never change the route or its access filtering |
| Selected category | Active task category within one of the five routes | Defaults to the route's primary category and remains valid after refresh |
| Selected season/context | Existing season, player, or policy context used by the page | Category changes do not silently replace the selected context |
| Local draft values | Existing unsaved form entries and review reasons | Moving between categories does not submit or discard them |

## Category selection invariants

- Only the selected category's content is rendered in the page body.
- Changing categories invokes no domain mutation, announcement, publication, lifecycle action, or network write.
- Route-level feature gates and permissions are evaluated as before; category selection does not grant access.
- Essential route context and status remain visible when the user changes categories.
- If a category is no longer available for the current route state, the page selects its safe default and shows the existing explicit empty, unavailable, or denied state.
- No category or draft value is added to SavedVariables.
