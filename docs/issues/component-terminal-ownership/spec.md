# Component and terminal ownership separation

Status: ready-for-agent
Labels: ready-for-agent

## Problem Statement

Application authors need prompts that can run on a native console, scripted input, redirected output, or an embedded terminal adapter without every component understanding how that terminal was acquired, measured, restored, or written to. Today too much component behavior is coupled to terminal ownership machinery: component implementations can observe or influence terminal facts, legacy wrappers can participate in composition, feedback and prompts coordinate terminal writes through different mechanisms, and migration evidence is split between public theme behavior and internal implementation details.

This coupling makes the library harder to evolve safely. It obscures who owns acquisition and restoration, makes resize/modal-help/live-region coordination depend on component internals, and makes scripted or embedded terminals feel like second-class versions of the native path. It also prevents the public API from having one clear composition rule: the application supplies an I/O recipe, while the theme creates and owns the resulting I/O environment.

## Solution

Trelis will finish separating component behavior from terminal ownership. An application composes a structural theme with an I/O recipe. The theme creates and owns the concrete I/O environment for its lifetime. Component instances are immutable task blueprints; when invoked, their behavior receives decoded prompt input events through an internal prompt surface and submits immutable typed presentation projections. Theme-owned session and rendering machinery interprets those projections using the structural theme, output profile, geometry, colour facts, modal-help state, live regions, acquisition, restoration, and cleanup rules.

Native, scripted, and custom terminal composition remain explicit. `IoRecipe` is the narrow public composition type; `IoAdapter` is the advanced port for embedded or synthetic transports. Internal implementation names such as the concrete environment, prompt surface, input events, and projections are not public authoring APIs. Migration proceeds expand-migrate-contract: implement the projection architecture beside the legacy path, migrate every interactive and feedback component family with behavioral evidence, then contract and delete the legacy compatibility seam only after scripted and native evidence are re-established.

## User Stories

1. As an application author, I want to construct a theme without supplying terminal details, so that ordinary native console use works with minimal configuration.
2. As an application author, I want to select standard output or standard error through a native I/O recipe, so that prompts respect my application's output routing.
3. As an application author, I want terminal configuration attached to the theme rather than each prompt invocation, so that reusable prompts have simple parameterless invocation methods.
4. As an application author, I want component methods to describe only the task being asked, so that terminal composition cannot leak into business logic.
5. As an application author, I want prompts to acquire terminal state only while active, so that my application regains a restored terminal after the prompt finishes.
6. As an application author, I want terminal restoration to happen after success, cancellation, interruption, EOF, validation recovery, and failure, so that my console is not left in raw or hidden-input mode.
7. As an application author, I want concurrent use of one output to be coordinated or refused predictably, so that independent prompts do not fight over the same terminal.
8. As an application author, I want theme-owned feedback to coexist with a prompt, so that progress and status can update without corrupting the prompt presentation.
9. As an application author, I want a writer failure to retire participating prompts and feedback consistently, so that the library does not continue writing to a dead output.
10. As an application author, I want native interaction capability to be observed from the selected output at use time, so that redirected or resized output is handled accurately.
11. As an application author, I want explicit rich interaction on a non-capable output to produce an unavailable outcome, so that the failure is understandable rather than emitting broken escape sequences.
12. As an application author, I want automatic interaction selection to fall back to linear interaction when rich output is unavailable, so that the task can still be completed.
13. As an application author, I want linear interaction to remain reviewable and command-aware, so that redirected output and screen-reader use remain understandable.
14. As an application author, I want validated input errors to preserve the draft where the component contract requires it, so that users can correct mistakes without retyping everything.
15. As an application author, I want cancellation, interruption, input end, unavailability, and acceptance to remain distinct outcomes, so that my application can react appropriately.
16. As an application author, I want paste and literal entry provenance preserved, so that command-like text can be treated as answer data when the component contract requires it.
17. As an application author, I want supplementary help to be application configuration rather than terminal behavior, so that guidance remains independent of the selected I/O environment.
18. As an application author, I want modal help dismissal to restore deferred feedback in the correct order, so that users see coherent output.
19. As an application author, I want EOF or interruption while modal help is open to restore terminal ownership correctly, so that cleanup is not dependent on the user dismissing help first.
20. As a test author, I want a scripted I/O recipe, so that prompt behavior can be tested deterministically without a physical terminal.
21. As a test author, I want scripted input to remain a stream rather than a supplied answer shortcut, so that parsing, validation, help, commands, EOF, and editing behavior are still exercised.
22. As a test author, I want to declare output profile facts in a scripted recipe, so that rich, linear, colour, geometry, and capability behavior can be tested without native terminal detection.
23. As a test author, I want scripted resize observations to reach theme-owned rendering, so that rich repaint behavior can be tested deterministically.
24. As a test author, I want byte-for-byte scripted comparisons during migration, so that projection-based behavior can be proven equivalent before the legacy path disappears.
25. As a test author, I want transcript evidence for openings, current editable views, submission attempts, validation, help, cancellation, interruption, and input end, so that meaningful interaction evidence is not lost in the new architecture.
26. As a test author, I want public API compile fixtures, so that the intended composition surface is tested from outside the package rather than only by internal imports.
27. As a test author, I want negative compile checks for hidden internal machinery, so that prompt surfaces, environment instantiation, direct component constructors, and invocation-level I/O do not become accidental public API.
28. As an embedded terminal integrator, I want an advanced I/O adapter port, so that I can connect Trelis to a synthetic or embedded terminal transport.
29. As an embedded terminal integrator, I want adapter factories in custom recipes, so that each theme owner receives a fresh adapter rather than sharing accidental mutable transport state.
30. As an embedded terminal integrator, I want adapters to declare input, output, rich capability, environment observations, and acquisition behavior, so that the theme can treat custom transports as first-class composition.
31. As an embedded terminal integrator, I want optional adapter interfaces for output profile, ownership identity, and resize observation, so that advanced transports can supply terminal facts without changing the base adapter contract.
32. As an embedded terminal integrator, I want acquisition and restoration leases to be balanced, so that custom terminal state is reliably cleaned up.
33. As an embedded terminal integrator, I want unidentifiable adapters to fail coordination conservatively, so that two wrappers cannot silently corrupt one shared terminal.
34. As a component maintainer, I want component instances to be immutable blueprints, so that their configuration cannot change unpredictably while a prompt is running.
35. As a component maintainer, I want runtime component behavior to consume decoded prompt input events, so that it does not parse terminal-specific byte or escape-sequence ownership rules.
36. As a component maintainer, I want behavior to submit typed immutable presentation projections, so that interaction semantics are separated from rendering mechanics.
37. As a component maintainer, I want behavior to remain unaware of output-profile facts such as geometry, glyphs, colour depth, acquisition, restoration, and cleanup, so that components are portable across terminal environments.
38. As a component maintainer, I want validation and interaction outcomes to remain component responsibilities, so that task semantics are not pushed into the renderer.
39. As a component maintainer, I want rich, linear, and screen-reader presentations to come from the same behavioral state, so that component logic does not fork by terminal capability.
40. As a component maintainer, I want fragmented Unicode input resegmented as grapheme-correct text where the component requires it, so that behavior is independent of stream chunking.
41. As a component maintainer, I want narrow-terminal scrolling, measurement, and placement to be renderer responsibilities, so that behavior does not depend on geometry.
42. As a component maintainer, I want modal help ownership coordinated by the shared session, so that components do not compete with feedback or output rendering.
43. As a feedback maintainer, I want feedback to use the same projection-based model as prompts, so that output-only presentation does not retain a separate terminal-coupled architecture.
44. As a feedback maintainer, I want feedback projections to use an output-only role surface, so that feedback cannot read prompt input or accidentally participate in input ownership.
45. As a structural theme maintainer, I want themes to supply immutable declarations interpreted by shared rendering machinery, so that structural themes do not implement per-component terminal behavior.
46. As a structural theme maintainer, I want output profile interpretation centralized in theme-owned rendering, so that glyphs, measurement, width, colour, and geometry policy remain consistent across themes.
47. As a package maintainer, I want one primary public composition seam, so that native, scripted, and custom use do not diverge into incompatible APIs.
48. As a package maintainer, I want concrete environment construction hidden behind the theme boundary, so that ownership lifetime is unambiguous.
49. As a package maintainer, I want the legacy concrete environment accepted temporarily as its own recipe, so that existing consumers and tests can migrate without a flag day.
50. As a package maintainer, I want the legacy name eventually replaced by the domain term I/O environment, so that implementation language does not permanently define the public domain model.
51. As a package maintainer, I want low-level native fact overrides excluded from the narrow recipe, so that native capability remains observed rather than caller-invented.
52. As a package maintainer, I want migration to proceed expand-migrate-contract, so that the legacy implementation remains available as evidence until parity is established.
53. As a package maintainer, I want TextInput proven first as a vertical slice, so that architectural mistakes are found before migrating dozens of component families.
54. As a package maintainer, I want every interactive component family eventually migrated, so that the architecture does not remain a TextInput-only exception.
55. As a package maintainer, I want native behavioral evidence re-established before legacy deletion, so that scripted parity does not hide native console integration failures.
56. As a release maintainer, I want migration documentation to distinguish stable public composition from temporary compatibility seams, so that users know what to depend on.
57. As a release maintainer, I want the package barrel to expose only intentional composition and result types, so that internal architectural machinery cannot become a compatibility burden.
58. As a release maintainer, I want deletion of the legacy direct-component/session seam to be a separate gate, so that migration evidence is reviewed before compatibility is removed.
59. As a prompt user, I want the same task outcome available in rich and linear interaction, so that terminal capability does not determine whether I can complete the task.
60. As a prompt user, I want modal help, validation, and feedback to appear in a coherent order, so that I can understand what the prompt is asking even when output changes dynamically.

## Implementation Decisions

### Composition and ownership

- The public composition input is an I/O recipe, not a live I/O environment.
- The I/O recipe is sealed with native, scripted, and custom variants.
- Native recipes support selected native output. They do not expose low-level native fact overrides; native capability must be observed rather than invented by the caller.
- Scripted recipes bind an input stream, selected output, declared output profile, environment observations, rich-capability declaration, optional ownership identity, optional resize observation, and optional input-close ownership.
- Custom recipes contain a factory for an advanced I/O adapter. The factory runs for each theme owner so one recipe does not force multiple themes to share one mutable adapter instance.
- A custom I/O adapter exposes input, selected output, rich capability, environment observations, and acquisition. Optional adapter interfaces supply declared output profile, ownership identity, and resize observation.
- A structural theme creates and owns one concrete I/O environment for its lifetime. The concrete environment is not constructed by component behavior.
- During compatibility migration, the existing concrete environment type is accepted as its own recipe. New composition should use declarative recipes.
- The concrete implementation currently named terminal environment will be renamed to the domain term I/O environment when compatibility contraction permits.
- Environment instantiation is internal and must not be exported from the public package barrel.
- The concise public theme constructor argument remains `io`; its type is the recipe rather than invocation-level I/O configuration.

### Component execution model

- Component instances are immutable blueprints. Runtime behavior is created per invocation and does not mutate the blueprint.
- Runtime component behavior uses an imperative loop over decoded prompt input events. A pure reducer or stream-transformer model was rejected as too disruptive for the existing asynchronous behaviors.
- Prompt input events are sealed and typed. They represent text or line entry, paste, logical key gestures, end of input, ignored or rejected input, and input failure rather than raw terminal byte sequences.
- Component behavior submits typed immutable presentation projections through an internal prompt surface. A universal projection type was rejected; each component family owns the projection shape appropriate to its task.
- Submission attempts carry enough internal outcome metadata for transcript and evidence recording, including submitted value, literal-entry status, and paste provenance where relevant.
- Component behavior may know validation, workflow stages, cancellation semantics, command-aware entry, and task outcome rules.
- Component behavior must not know output-profile details such as geometry, glyphs, colour depth, measurement, acquisition, restoration, ownership identity, stream cleanup, or terminal detection.
- Display-safe encoding, physical width, caret display mapping, narrow-terminal scrolling, cursor placement, alternate-screen use, modal-help presentation, and live-region composition belong to theme-owned rendering and session machinery.
- The prompt surface is active-period ephemeral. It is not a public component-authoring API.

### Rendering, feedback, and shared sessions

- Structural themes supply immutable declarations interpreted by shared rendering machinery rather than implementing terminal behavior per component family.
- The shared session remains responsible for coordinated active periods, ownership conflict handling, live regions, modal help, deferred feedback, writer failure propagation, and final restoration.
- Feedback migrates to the same projection-based model as prompts, but uses an output-only role surface so it cannot consume prompt input.
- Modal help open, dismissal, abort, and deferred-feedback restoration are session-coordinated for both rich and linear interaction.
- Resize observations are terminal facts carried through the I/O environment or adapter. Rich repaint decisions are made by rendering machinery, not component behavior.
- Writer failure while observing or repainting stops observation and propagates failure through the active prompt rather than repeatedly writing to a dead output.
- Acquisition and restoration leases must be balanced for native, scripted, and custom adapters.

### Migration order and compatibility

- Migration follows expand-migrate-contract. The legacy implementation remains available as comparison evidence during migration and is deleted only by a separate gate.
- TextInput is the first vertical slice because it exercises editing, validation, command-aware entry, paste, help, Unicode segmentation, narrow-terminal scrolling, transcript evidence, resize repaint, cancellation, interruption, EOF, and modal feedback.
- The projection TextInput path is now the default internal implementation for ordinary theme-level single-line TextInput. The legacy path remains for comparison and compatibility until contraction.
- Password, multiline, choice, selection, formatted, filesystem, key capture, and all other interactive families migrate after TextInput using the same architectural rules.
- Feedback families migrate after or alongside the remaining interactive families using output-only projections.
- Compatibility aliases for prior adapter names remain during migration. They are not the preferred domain vocabulary.
- Scripted recipes keep string-stream input during this migration. Byte-level scripting is a separate future decision.
- Public custom component authoring is not implied by internal prompt surfaces or projections.

## Testing Decisions

### Primary seam and test quality

The primary behavioral seam is the public structural theme API consumed through the public package barrel and composed with native, scripted, or custom I/O recipes. Tests at this seam should invoke parameterless prompt or feedback methods and assert externally visible outcomes, output, transcript evidence, acquisition/restoration balance, or compile-time API shape. They must not construct legacy components directly, reach into private renderer state, or assert incidental implementation ordering unless that ordering is part of documented external behavior.

A good test proves behavior a user, application author, embedded terminal integrator, or release maintainer can rely on. It should survive refactors of internal projection and rendering structure. Migration-only byte comparisons may use the legacy implementation as an oracle, but they are temporary evidence rather than permanent end-state architecture.

### Seams

- Public theme behavior seam: scripted recipes drive deterministic rich, linear, automatic, and screen-reader interaction through public theme instances. This is the preferred and highest seam.
- Public custom-adapter seam: custom recipes verify fresh adapter creation, declared output facts, resize propagation, acquisition, restoration, unavailable outcomes, and ownership behavior through public theme instances.
- Public native fixture seam: native scenarios run through exported theme instances and native recipes rather than direct component constructors or internal session relabelling.
- External compile seam: positive and negative public API fixtures verify what application authors can and cannot name from the public barrel.
- Internal prompt-surface seam: focused tests may exercise environment-agnostic behavior with in-memory prompt surfaces where public tests cannot economically represent fragmented input, exact event ordering, or failure injection. These tests supplement rather than replace public-seam evidence.
- Internal legacy-comparison seam: migration-only tests may compare projection and legacy output byte-for-byte until the legacy implementation is removed.

No new public testing seam should be introduced. In particular, environment instantiation, prompt surfaces, input event types, presentation projections, resolver internals, direct component constructors, and invocation-level I/O must remain hidden.

### Coverage expectations

- TextInput migration evidence must cover rich, linear, automatic, and screen-reader interaction; initial values; required input; validation recovery; maximum length; instruction display; command-aware and literal entry; paste provenance; Unicode graphemes and fragmented input; narrow-terminal scrolling; help and supplementary help; resize repaint; modal feedback ordering; cancellation; interruption; EOF; and input failure.
- Transcript evidence must cover opening, current editable view, distinct submission and validation occurrences, paste provenance, help, cancellation, interruption, and input end.
- Resize tests must cover positive repaint, unchanged dimensions, invalid dimensions, observer errors, writer failure, fallback polling, and cancellation of observation on prompt exit.
- Modal-help tests must cover linear and rich coordination, alternate-screen behavior where applicable, deferred feedback ordering, dismissal, abort, EOF, interruption, and cleanup.
- Custom adapter tests must cover fresh factory invocation per theme owner, output profile contribution, ownership identity where relevant, resize observation, acquisition failure, restoration failure, and balanced lease restoration.
- Migration of each additional component family must include scripted parity before becoming default, then full-suite migration-gate evidence after becoming default.
- Feedback migration must cover coexistence with prompts, independent live-region updates, writer failure, modal-help deferral, active-period retirement, and cleanup ordering.
- Public API tests must cover positive use of recipes and adapter interfaces from the external package, plus negative rejection of hidden implementation names and invocation-level configuration.
- Native evidence must exercise correct rich/linear selection, acquisition and restoration, redirected output, dumb-terminal behavior, resize behavior, password or protected entry where applicable, cancellation/interruption/EOF outcomes, feedback coexistence, writer failure, and repeated active periods.
- The full suite and static analysis must remain green before each migration checkpoint is committed.

### Prior art

The migration should reuse the existing public theme instance tests, theme session tests, projection TextInput behavior and parity tests, modal-feedback tests, resize tests, transcript tests, native fixture routes, external public API fixture, structural-theme acceptance matrices, and release-readiness native evidence gates. These tests already embody the preferred high-level seams and should be extended rather than replaced by narrower implementation-specific tests.

## Out of Scope

- Public authoring of custom component types through prompt surfaces or projections.
- Byte-level scripted input as a replacement for the current string-stream migration seam.
- A pure reducer, stream-transformer, or otherwise fully declarative component execution model.
- A single universal presentation projection shared by every component family.
- Removal of the legacy compatibility implementation before migration and native evidence gates pass.
- New component tasks, interaction modes, structural themes, colour systems, or accessibility features not required for ownership separation.
- A whole-library accessibility qualification claim. Existing accessibility-baseline evidence obligations remain relevant, but this migration alone does not create that claim.
- Terminal emulator implementation, GUI embedding, or platform window management beyond the advanced I/O adapter contract.
- Rewriting historical issue specifications that describe earlier implementation states.

## Further Notes

This specification consolidates the direction already recorded in ADR-0001 and the project glossary. It is intentionally written after the first implementation checkpoints because those checkpoints established real constraints: the TextInput projection slice is already default-on, its transcript/resize/modal-feedback evidence gaps are closed, and the public I/O recipe composition boundary is implemented with compatibility preserved.

The remaining migration is therefore not a request to redesign the boundary. It is a request to finish it: complete the I/O environment rename, migrate all remaining prompt families, migrate feedback to output-only projections, maintain public compile boundaries, gather native behavioral evidence, and only then contract the legacy direct-component/session compatibility seam.
