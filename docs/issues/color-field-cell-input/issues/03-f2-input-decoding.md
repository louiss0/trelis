# 03 F2 key decoding across POSIX and Windows console

Status: resolved

**Blocked by:** none

**What to build:** Add `PromptSurfaceKey.f2` (or `PromptSurfaceKey.toggleMode` — keep consistent with `PromptSurfaceKey` naming) in `lib/src/prompt_surface.dart` and decode `F2` in both transport decoders:

- POSIX byte-stream decoder (`lib/src/prompt_input_decoding.dart`): decode `\x1bOQ` (SS3) and `\x1b[12~` (CSI tilde) to the new `PromptSurfaceKey`.
- Windows native console acquisition (`lib/src/native_console_acquisition.dart`): map `VK_F2` (`0x71`) to the same logical key without disturbing `KeyCapture` raw gesture capture (where `F2` remains a capturable candidate).

## Acceptance criteria

- [ ] `PromptSurfaceKey` includes the logical `F2` key.
- [ ] POSIX `\x1bOQ` and `\x1b[12~` decode to the logical `F2` key for ordinary components.
- [ ] Windows native console `VK_F2` maps to the logical `F2` key for ordinary components.
- [ ] Existing components that ignore unknown keys continue to ignore `F2` safely; `Keypress` capture still captures `F2` as a candidate when armed.
- [ ] Decoder unit tests cover both POSIX spellings and native console mapping.

## Answer

PromptSurfaceKey.f2 added; POSIX OQ and [12~ decode in prompt_input_decoding.dart; Windows VK_F2 mapped in native_console_acquisition.dart. Tests extended in test/projection_input_decoding_test.dart.
