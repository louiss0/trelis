# 04: Centralize projection resize and modal-help rendering ownership

**Parent:** [Component and terminal ownership separation](../spec.md)

Type: task
Status: ready-for-agent
Blocked by: 01

**What to build:** Move projection interpretation responsibilities that currently sit in the TextInput adapter or legacy component loops into theme-owned session/rendering machinery. This is the shared rendering foundation used by subsequent family migrations.

## Acceptance criteria

- [ ] Resize observation subscription, dimension validation, fallback polling, cancellation on prompt exit, repaint scheduling, observer-error handling, and writer-failure propagation are owned centrally rather than duplicated per component behavior.
- [ ] Modal-help open, dismissal, abort, alternate-screen use, deferred-feedback ordering, EOF/interruption cleanup, and rich/linear coordination are interpreted by shared session/rendering machinery rather than component behavior.
- [ ] The existing projection TextInput path uses the centralized machinery and preserves its behavior, transcript, resize, modal-feedback, and byte-parity evidence.
- [ ] Rich repaint decisions use terminal facts carried through the environment/adapter; component behavior does not receive geometry, glyphs, colour depth, measurement, acquisition, restoration, ownership identity, or cleanup facts.
- [ ] Coverage includes positive repaint, unchanged dimensions, invalid dimensions, observer errors, writer failure, fallback polling, cancellation of observation, modal dismissal/abort, deferred ordering, EOF and interruption while help is open.
- [ ] Record actual public-behavior verification, source revision, environment, results, and evidence limitations in the Answer; do not treat implementation or publication alone as a test pass.
