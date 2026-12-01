# 19: Contract the legacy seam and complete the I/O environment rename

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 18

**What to build:** Perform the final contraction gate only after migration and public evidence are green: delete the legacy direct-component/session compatibility seam, remove temporary migration flags/aliases/comparison oracles, complete the TerminalEnvironment-to-IoEnvironment domain rename, and update migration documentation.

## Acceptance criteria

- [ ] The concrete implementation type is named IoEnvironment; legacy TerminalEnvironment naming and prior adapter aliases are removed or reduced to documented historical references outside executable compatibility API.
- [ ] The public barrel exposes only intentional composition, theme, result, choice, component-value and feedback-control types; concrete environment instantiation, prompt/feedback surfaces, input events, projections, direct constructors and invocation-level I/O remain hidden.
- [ ] Legacy direct-component/session compatibility implementations, projectionTextInputSliceEnabled-style temporary switches, migration-only byte-comparison oracles and internal compatibility test seams are deleted after equivalent public evidence is green.
- [ ] Migration documentation clearly distinguishes stable public composition from removed temporary compatibility seams and describes the final ownership model.
- [ ] All specifications, tracker answers, compile fixtures, static analysis, formatting, documentation-link checks, issue-tracker validation and the full test suite are green after contraction.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
