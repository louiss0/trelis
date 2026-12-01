# 20: Establish declarative recipe, custom adapter and transcript evidence baseline

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: None

**What to build:** Move migration evidence toward the spec's primary public composition seam: declarative native, scripted and custom I/O recipes consumed through public structural themes. Resolve how transcript evidence is observed, extend compile evidence for recipe/adapter use, and close custom adapter contract evidence gaps without deleting compatibility yet.

## Acceptance criteria

- [ ] Public behavior and projection tests use `IoRecipe.scripted` or `IoRecipe.custom` rather than concrete `TerminalEnvironment` composition except where a test intentionally exercises the temporary compatibility recipe seam.
- [ ] External positive compile coverage uses native and custom recipes plus `IoAdapter`, output-profile, ownership-identity, resize-observer, resize observation and lease types as intentional public API.
- [ ] Negative compile coverage rejects prompt surfaces, prompt input events, presentation projections, projection implementation/session-adapter names and other internal machinery; the legacy-component inventory comment accurately describes its count.
- [ ] The transcript evidence seam is decided explicitly: either a deliberate public observation mechanism exists and is compile/behavior tested, or transcript types are internal-only and the barrel/documentation are adjusted accordingly.
- [ ] Public custom-recipe evidence covers fresh factory invocation, output profile contribution, ownership identity conflict and sequential reuse, resize observation, acquisition failure, restoration failure, unavailable outcomes, close-input ownership, environment observations and balanced lease restoration.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
