# 17: Consolidate native ownership in the I/O environment

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 03, 04, 05, 06, 07, 08, 09, 10, 11, 12, 13, 14, 15, 16, 21, 22

**What to build:** Move native console acquisition, input observation, geometry/resize facts and restoration behind the theme-owned I/O environment rather than per-prompt legacy machinery, while preserving the narrow public native recipe.

## Acceptance criteria

- [ ] The native recipe creates an environment whose acquisition/restoration, selected output, input observation, output-profile observation and resize facts are owned at the theme/environment boundary.
- [ ] The usesNativeConsole special case and per-component native acquisition duplication are removed or reduced to internal compatibility implementation details with no behavioral bypass of environment ownership.
- [ ] Native capability is observed from the selected output at use time; redirected output, dumb terminal, resize and standard-output/standard-error selection behave accurately.
- [ ] Explicit rich interaction on a non-capable output produces an unavailable outcome, while automatic interaction falls back to linear interaction.
- [ ] Native fixtures exercise public theme instances and native recipes rather than direct constructors or internal session relabelling.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
