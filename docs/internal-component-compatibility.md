# Internal component implementation reference

**Contributor/test material only.** This document describes the internal
implementation architecture in the precise libraries under
`package:trelis/src/`. Those libraries are intentionally absent from the
public barrel `package:trelis/trelis.dart`; they are not public API, carry no
compatibility promise, and must not be presented to package consumers as
supported authoring usage.

For supported usage, read [the README](../README.md) and
[the public migration guide](adaptive-theme-public-api-migration.md).

## Final ownership model

The legacy direct-component compatibility seam has been contracted. Internal
tests and contributors must not look for public-style constructors such as
`TextInput(...)`, `Select(...)`, `CronInput(...)`, `PathInput(...)`, or the
other removed component implementations. Those constructor implementations,
their per-invocation terminal ownership, and the migration prototype functions
have been deleted.

The retained architecture has three layers:

1. **Public composition** — structural theme instances composed with
   declarative `IoRecipe` values. Public prompt methods are parameterless;
   environment, interaction, colour, output and session ownership belong to
   the theme.
2. **Session adapters** — internal `promptProjection*WithSession` functions
   bind one environment-independent behavior object to terminal input,
   output, resize observation, modal help and feedback coordination through
   `TerminalSession`.
3. **Environment-independent behavior and projections** — internal
   `Projection*` configuration objects receive decoded prompt events and emit
   immutable presentation projections. They do not acquire terminals, write
   output, observe geometry, or know whether input came from a native console,
   scripted stream, custom adapter, or test fixture.

`TerminalSession`, `PromptSource`, `ScriptedInput`, transcript vocabulary,
native-console helpers, structural rendering helpers, and domain value types
remain internal implementation machinery because the session adapters still
use them. Their retention is not a restored direct-component API.

## Internal test seams

Internal tests use three distinct kinds of evidence:

- public theme evidence through `package:trelis/trelis.dart`;
- projection behavior evidence that constructs immutable `Projection*`
  objects and prompt surfaces without terminal ownership;
- session evidence that drives `promptProjection*WithSession` through
  `TerminalSession` and scripted input.

Constructor-shaped helper fixtures under `test/support/` are migration test
fixtures only. They preserve the structure of older evidence while routing
interactive cases through the canonical projection session implementation.
They are not compatibility APIs and must not be exported or documented as
consumer usage.

`ScriptedInput(..., transcript: TextInputTranscript())` remains an internal
recording seam for projection/session evidence. `TextInputTranscript`,
`TextInputPresentationEvent`, `TextInputPresentationEventKind` and
`TextInputCurrentView` are deliberately absent from the public barrel because
public composition has no recorder attachment point.

## Domain behavior retained after contraction

The contraction removed component ownership implementations, not the behavior
contracts they evidenced. Canonical evidence now lives in the projection,
public-theme, session, resize, modal-feedback, transcript and native-fixture
suites. In particular, those suites continue to cover:

- command-aware and literal single-line entry, validation recovery, paste
  provenance, grapheme segmentation and display-safe text;
- choice, tree, order and search navigation, unavailable facts, filtering and
  stable identities;
- formatted date, time, duration, cron, network, number, colour and timezone
  grammars and correction workflows;
- filesystem target inspection, completion, approval and failure recovery;
- key-capture declarations, ambiguity, provenance and cancellation;
- feedback coexistence, modal help, writer failure, session cleanup, resize
  repaint and terminal restoration;
- structural grammar, palette, width, glyph capability, screen-reader and
  rich/linear interaction differences.

When behavior changes are needed, extend these end-state seams rather than
reintroducing direct component constructors or invocation-level terminal
configuration.

## Native and custom adapters

`IoAdapter` remains the advanced embedded-terminal port. Theme ownership
acquires and restores adapter leases, selects the adapter's input and output,
and uses declared output-profile/resize facts when provided. A failing
acquisition or restoration is terminal-owner evidence, not component behavior.
Tests that need this evidence should use the retained terminal/session or
public native-fixture suites rather than constructing a deleted prompt family.

## Documentation boundary

This file is no longer a compatibility reference for removed constructors.
Historical migration notes may mention those constructors to explain the
cutover, but executable examples and contributor guidance must use the public
theme API or the internal projection/session seams described above.
