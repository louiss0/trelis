# Component terminal ownership dependency index

This index implements [the component/terminal ownership specification](spec.md). Tickets are unblocked only when every numbered dependency is resolved. Work the frontier rather than treating this table as a sequential checklist.

| Ticket | Blocked by |
|---|---|
| [01: Extend the prompt event vocabulary and shared projection runtime](issues/01-prompt-event-vocabulary-and-runtime.md) | None |
| [02: Create the output-only feedback projection surface](issues/02-feedback-projection-surface.md) | None |
| [03: Harden ownership coordination and environment lifecycle](issues/03-ownership-coordination-hardening.md) | None |
| [04: Centralize projection resize and modal-help rendering ownership](issues/04-projection-rendering-session-consolidation.md) | 01 |
| [05: Migrate Password and secret entry to projections](issues/05-password-secret-projection-migration.md) | 04 |
| [06: Migrate Multiline input to projections](issues/06-multiline-projection-migration.md) | 04 |
| [07: Migrate Confirm, Checkbox and Toggle to projections](issues/07-boolean-projection-migration.md) | 04 |
| [08: Migrate Select, Radio and MultiSelect to projections](issues/08-choice-projection-migration.md) | 07 |
| [09: Migrate tree, ordering, search and autocomplete prompts to projections](issues/09-tree-search-order-projection-migration.md) | 08 |
| [10: Migrate formatted text-like inputs to projections](issues/10-formatted-text-projection-migration.md) | 05 |
| [11: Migrate Slider and RangeSlider to projections](issues/11-slider-range-projection-migration.md) | 04 |
| [12: Migrate DateInput, TimeInput and DurationInput to projections](issues/12-date-time-duration-projection-migration.md) | 04 |
| [13: Migrate CronInput to projections](issues/13-cron-projection-migration.md) | 04 |
| [14: Migrate path entry and filesystem browsing to projections](issues/14-filesystem-projection-migration.md) | 08 |
| [15: Migrate Keypress and Keybind capture to projections](issues/15-key-capture-projection-migration.md) | 01, 04 |
| [22: Migrate TimezoneSelect to projections](issues/22-timezone-projection-migration.md) | 09 |
| [16: Migrate feedback components to output-only projections](issues/16-feedback-projection-migration.md) | 02, 04 |
| [17: Consolidate native ownership in the I/O environment](issues/17-native-ownership-consolidation.md) | 03, 04, 05, 06, 07, 08, 09, 10, 11, 12, 13, 14, 15, 16, 21, 22 |
| [20: Establish declarative recipe, custom adapter and transcript evidence baseline](issues/20-declarative-recipe-evidence-baseline.md) | None |
| [21: Complete TextInput vertical-slice migration evidence](issues/21-textinput-vertical-slice-evidence-completion.md) | 01, 04, 20 |
| [18: Re-establish public native evidence and compile boundaries](issues/18-public-evidence-and-compile-gate.md) | 17 |
| [19: Contract the legacy seam and complete the I/O environment rename](issues/19-legacy-contraction-and-domain-rename.md) | 18 |

## Frontier notes

Tickets 01, 02, 03 and 20 form the initial frontier. Ticket 04 unlocks most interactive migrations; tickets 08 and 05 unlock their dependent families. TimezoneSelect is split into ticket 22 because it is implemented through SearchSelect; this keeps the date/time/duration migration parallel while preserving the real choice/search dependency. Migrations may proceed in parallel when their files do not overlap, but each must preserve scripted parity evidence before becoming default and must merge the integration tip before completion. Tickets 17-19 are gates and must not start early.
