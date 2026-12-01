# Separate component behavior from terminal ownership

Trelis component wrappers could previously reach through theme/session objects into terminal-environment facts, and some wrappers could instantiate their own terminal owner. We decided that themes compose and own I/O environments while component behavior remains environment-agnostic: callers supply an `IoRecipe`, the theme creates and owns a theme-lifetime `IoEnvironment`, and active-period prompt or feedback surfaces mediate decoded input and immutable presentation projections. This keeps native, scripted and custom terminal composition explicit without letting components depend on acquisition, restoration, ownership identity, output detection or cleanup.

Status: accepted

## Considered options

- Keeping surface-mediated terminal writes as the end state was rejected because components would still own rendering details even if the concrete terminal were hidden.
- Removing public I/O composition entirely was rejected because deterministic scripting, selected-output use and embedded-terminal adapters are real use cases.
- A pure reducer or stream-transformer execution model was rejected as too disruptive for the existing asynchronous component behaviors; the selected end state uses an imperative projection loop.
- A universal projection object was rejected in favour of typed family projections, matching the existing declarative-presentation direction.

## Consequences

- The theme constructor keeps the concise `io` argument, but its public value is an `IoRecipe` rather than a concrete environment. `IoRecipe` is sealed with native, scripted and custom variants; custom composition uses a factory for a public advanced `IoAdapter` port. Native output selection, scripted facts and custom adapter factories remain supported, while low-level native fact overrides are not part of the narrow recipe.
- `IoEnvironment`, prompt and feedback surfaces, prompt input events and presentation projections are internal implementation modules. Public custom component authoring is not implied.
- Component instances are immutable blueprints. A run uses an active-period-ephemeral prompt surface, pulls sealed prompt input events, and submits typed immutable projections or outcomes. Behavior may know interaction semantics, but not output-profile details such as geometry, glyphs or colour depth.
- Feedback uses the same projection-based model as prompts, with a separate output-only role surface. Structural themes supply immutable declarations interpreted by shared rendering machinery rather than implementing per-theme component behavior.
- The implementation type currently named `TerminalEnvironment` is renamed to `IoEnvironment`. Scripted recipes keep `Stream<String>` input during migration; byte-level scripting is a separate decision.
- The first slice is a new-library TextInput vertical slice proved by scripted rich, linear and screen-reader parity through the public theme API. Migration then proceeds expand-migrate-contract, in parallel with the legacy path, across all interactive and feedback families. Native and behavioral evidence must be re-established before the legacy direct-component/session compatibility seam is deleted.
