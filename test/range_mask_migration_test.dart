import 'dart:async';

import 'package:characters/characters.dart';
import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_masked_input.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 40, rows: 8),
);

final _narrowProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 18, rows: 6),
);

final class _ResizeObserver implements TerminalResizeObserver {
  _ResizeObserver(this.notifications, this._dimensions);

  @override
  final Stream<void> notifications;
  final ({int columns, int rows})? Function() _dimensions;

  @override
  ({int columns, int rows})? readDimensions() => _dimensions();

  @override
  Duration get fallbackInterval => const Duration(days: 1);
}

/// Renders the emitted transcript as physical terminal lines: a carriage
/// return followed by an erase-line sequence leaves only the rewritten tail of
/// that line, so a repainted editable line is measured once.
Iterable<String> _visibleLines(String text) => text
    .split('\n')
    .map(
      (line) => line
          .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
          .split('\r')
          .last,
    )
    .where((line) => line.isNotEmpty);

final class _ProjectionMaskedPrompt {
  _ProjectionMaskedPrompt(
    this.label, {
    required this.templates,
    this.initialValue,
    this.interpretation = MaskInterpretation.automatic,
  });

  final String label;
  final List<MaskTemplate> templates;
  final MaskedValue? initialValue;
  final MaskInterpretation interpretation;

  List<MaskedValue> decode(String text) => ProjectionMaskedInput(
    label,
    templates: templates,
    initialValue: initialValue,
    interpretation: interpretation,
  ).decode(text);

  Future<PromptResult<MaskedValue>> prompt({
    required ScriptedInput source,
    PromptMode? mode,
  }) => TerminalSession.run(
    (session) => promptInSession(session),
    source: source,
    mode: mode,
  );

  Future<PromptResult<MaskedValue>> promptInSession(TerminalSession session) =>
      promptProjectionMaskedInputWithSession(
        session,
        label: label,
        templates: templates,
        initialValue: initialValue,
        interpretation: interpretation,
        colors: ColorThemes.terminalDefault,
        structure: PromptStructure.plain,
      );
}

_ProjectionMaskedPrompt _maskedInput(
  String label, {
  required List<MaskTemplate> templates,
  MaskedValue? initialValue,
  MaskInterpretation interpretation = MaskInterpretation.automatic,
}) => _ProjectionMaskedPrompt(
  label,
  templates: templates,
  initialValue: initialValue,
  interpretation: interpretation,
);

void main() {
  test('masked input honours declared rich facts and refuses undeclared rich output', () async {
    _ProjectionMaskedPrompt code() => _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral('-'),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ],
    );

    final rich = await code().prompt(
      source: ScriptedInput(
        Stream.value('12\r'),
        StringBuffer(),
        supportsRich: false,
        outputProfile: _richProfile,
      ),
      mode: PromptMode.rich,
    );
    expect((rich as Accepted<MaskedValue>).value.formatted, '1-2');

    expect(
      await code().prompt(
        source: ScriptedInput(Stream.value('12\r'), StringBuffer()),
        mode: PromptMode.rich,
      ),
      isA<Unavailable<MaskedValue>>(),
    );

    final linear = await code().prompt(
      source: ScriptedInput(Stream.value('12\r/done\r'), StringBuffer()),
      mode: PromptMode.automatic,
    );
    expect((linear as Accepted<MaskedValue>).value.formatted, '1-2');
  });

  test('masked input shares one session with coordinated feedback', () async {
    final output = StringBuffer();
    final input = StreamController<String>();

    final result = await TerminalSession.run(
      (session) async {
        final spinner = Spinner('Code');
        spinner.start(session: session);
        final pending = _maskedInput(
          'Code',
          templates: [
            MaskTemplate('code', [
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
              MaskLiteral('-'),
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
            ]),
          ],
        ).promptInSession(session);
        await pumpEventQueue();
        spinner.update('checking');
        await pumpEventQueue();
        input.add('12\r');
        await input.close();
        final answer = await pending;
        spinner.finish(FeedbackOutcome.completed);
        return answer;
      },
      source: ScriptedInput(input.stream, output, outputProfile: _richProfile),
      mode: PromptMode.rich,
    );

    expect((result as Accepted<MaskedValue>).value.formatted, '1-2');
    expect(output.toString(), contains('[status] - Code: checking'));
  });

  test(
    'narrow masked input keeps guidance inside the declared width',
    () async {
      for (final adaptive in [false, true]) {
        final templates = [
          MaskTemplate('pair', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
          if (adaptive)
            MaskTemplate('dash', [
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
              MaskLiteral('-'),
              MaskSlot('digit', (s) => '0123456789'.contains(s)),
            ]),
        ];
        for (final mode in [PromptMode.rich, PromptMode.linear]) {
          final output = StringBuffer();
          final result = await _maskedInput('Code', templates: templates)
              .prompt(
                source: ScriptedInput(
                  Stream.value(
                    !adaptive
                        ? (mode == PromptMode.rich ? '12\r' : '12\r/done\r')
                        : (mode == PromptMode.rich
                              ? '12\r2\r\r'
                              : '12\r/template\r2\r/done\r'),
                  ),
                  output,
                  outputProfile: _narrowProfile,
                ),
                mode: mode,
              );
          expect(result, isA<Accepted<MaskedValue>>());
          final lines = _visibleLines(output.toString()).toList();
          for (final line in lines) {
            expect(
              line.length,
              lessThanOrEqualTo(18),
              reason:
                  'adaptive=$adaptive ${mode.name} line exceeds the declared '
                  'width: "$line"',
            );
          }
        }
      }
    },
  );

  test(
    'fixed masked input rich help leads with the slot and submit stages',
    () async {
      final output = StringBuffer();
      final result =
          await _maskedInput(
            'Code',
            templates: [
              MaskTemplate('code', [
                MaskSlot('digit', (s) => '0123456789'.contains(s)),
                MaskLiteral('-'),
                MaskSlot('digit', (s) => '0123456789'.contains(s)),
              ]),
            ],
          ).prompt(
            source: ScriptedInput(
              Stream.value('\x1bOP\x1b1\x1bOP\x1b2\x1bOP\x1b\r'),
              output,
              outputProfile: _richProfile,
            ),
            mode: PromptMode.rich,
          );
      expect((result as Accepted<MaskedValue>).value.formatted, '1-2');
      final text = _visibleLines(output.toString()).join();
      expect(text, contains('Help: MaskedInput — Editing slot 1'));
      expect(text, contains('Help: MaskedInput — Editing slot 2'));
      expect(text, contains('Help: MaskedInput — Submitting'));
      expect(text, contains('Restrictions:'));
      expect(text, contains('Shortcuts:'));
      // Slot and literal rules stay visible in every help block.
      expect(text, contains('literal "-"'));
      expect(text, contains('slot 1 (digit, required)'));
      expect(text, contains('Help dismissed.'));
    },
  );

  test(
    'masked linear help keeps raw, formatted and correction rules',
    () async {
      final output = StringBuffer();
      final result =
          await _maskedInput(
            'Code',
            templates: [
              MaskTemplate('code', [
                MaskSlot('digit', (s) => '0123456789'.contains(s)),
                MaskLiteral('-'),
                MaskSlot('digit', (s) => '0123456789'.contains(s)),
              ]),
            ],
          ).prompt(
            source: ScriptedInput(Stream.value('/help\r/cancel\r'), output),
            mode: PromptMode.linear,
          );
      expect(result, isA<Cancelled<MaskedValue>>());
      final text = _visibleLines(output.toString()).join();
      expect(text, contains('Help: MaskedInput — Entering a masked value'));
      expect(text, contains('Restrictions:'));
      expect(text, contains('Commands:'));
      expect(text, contains('/edit'));
      expect(text, contains('/value'));
      expect(text, contains('literal "-"'));
      expect(text, contains('required slot'));
    },
  );

  test('masked rich layout clips and stacks around the focused slot', () async {
    _ProjectionMaskedPrompt code() => _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral(' (area) '),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral(' (local) '),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ],
    );
    final clippedOutput = StringBuffer();
    final clipped = await code().prompt(
      source: ScriptedInput(
        Stream.value('123\r'),
        clippedOutput,
        outputProfile: _narrowProfile,
      ),
      mode: PromptMode.rich,
    );
    expect(
      (clipped as Accepted<MaskedValue>).value.formatted,
      '1 (area) 2 (local) 3',
    );
    final clippedLines = _visibleLines(clippedOutput.toString()).toList();
    for (final line in clippedLines) {
      expect(line.length, lessThanOrEqualTo(18));
    }
    final clippedText = clippedLines.join();
    // The clipped window keeps the focused slot and marks the omitted cells.
    final draftLines = clippedLines
        .where((line) => line.startsWith('> '))
        .toList();
    expect(draftLines.any((line) => line.contains('<')), isTrue);
    expect(draftLines.any((line) => line.endsWith('>')), isTrue);
    expect(clippedText, contains('[]'));
    expect(draftLines.last, endsWith('3|'));

    final stackedOutput = StringBuffer();
    final stacked =
        await _maskedInput(
          'Glyph',
          templates: [
            MaskTemplate('pair', [
              MaskSlot('grapheme', (s) => s.characters.length == 1),
              MaskLiteral('-'),
              MaskSlot('grapheme', (s) => s.characters.length == 1),
            ]),
          ],
        ).prompt(
          source: ScriptedInput(
            Stream.value('漢x\r'),
            stackedOutput,
            outputProfile: OutputProfile(
              cursor: CapabilitySupport.supported,
              geometry: OutputGeometry.fixed(columns: 3, rows: 6),
            ),
          ),
          mode: PromptMode.rich,
        );
    expect((stacked as Accepted<MaskedValue>).value.slots, ['漢', 'x']);
    final stackedLines = _visibleLines(stackedOutput.toString()).toList();
    for (final line in stackedLines) {
      expect(line.length, lessThanOrEqualTo(4));
    }
    final stackedText = stackedLines.join();
    expect(stackedText, contains('literal "-"'));
    expect(stackedText, contains('[focused]'));
    expect(stackedText, contains('Slot 1: 漢'));
  });

  test(
    'masked rich layout repaints at new idle geometry with its slots intact',
    () async {
      final keys = StreamController<String>();
      var watcherCancelled = false;
      final resized = StreamController<void>.broadcast(
        onCancel: () => watcherCancelled = true,
      );
      final output = StringBuffer();
      final observer = _ResizeObserver(
        resized.stream,
        () => (columns: 16, rows: 6),
      );

      final pending =
          _maskedInput(
            'Code',
            templates: [
              MaskTemplate('code', [
                MaskSlot('digit', (s) => '0123456789'.contains(s)),
                MaskLiteral('-'),
                MaskSlot('digit', (s) => '0123456789'.contains(s)),
              ]),
            ],
          ).prompt(
            source: ScriptedInput(
              keys.stream,
              output,
              outputProfile: _richProfile,
              resizeObserver: observer,
            ),
            mode: PromptMode.rich,
          );
      await pumpEventQueue();
      keys.add('1');
      await pumpEventQueue();
      final beforeResize = output.length;

      resized.add(null);
      await pumpEventQueue();

      expect(output.length, greaterThan(beforeResize));
      final tail = _visibleLines(output.toString().substring(beforeResize))
          .toList();
      expect(tail.join(), contains('Focus: slot 2 of 2 (digit)'));
      for (final line in tail) {
        expect(line.length, lessThanOrEqualTo(16));
      }

      keys.add('2\r');
      expect((await pending as Accepted<MaskedValue>).value.formatted, '1-2');
      await keys.close();
      await resized.close();
      expect(watcherCancelled, isTrue);
    },
  );

  test(
    'masked input keeps partial drafts, validation and every terminal outcome',
    () async {
      _ProjectionMaskedPrompt code() => _maskedInput(
        'Code',
        templates: [
          MaskTemplate('code', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskLiteral('-'),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
        ],
      );
      final partialOut = StringBuffer();
      final partial = await code().prompt(
        source: ScriptedInput(
          Stream.value('1\r2\r'),
          partialOut,
          outputProfile: _richProfile,
        ),
        mode: PromptMode.rich,
      );
      expect((partial as Accepted<MaskedValue>).value.formatted, '1-2');
      expect(
        _visibleLines(partialOut.toString()).join(),
        contains('Required slots are incomplete'),
      );
      expect(
        await code().prompt(
          source: ScriptedInput(
            Stream.value('\x1bx'),
            StringBuffer(),
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        ),
        isA<Cancelled<MaskedValue>>(),
      );
      expect(
        await code().prompt(
          source: ScriptedInput(
            Stream.value('\x03'),
            StringBuffer(),
            outputProfile: _richProfile,
          ),
          mode: PromptMode.rich,
        ),
        isA<Interrupted<MaskedValue>>(),
      );
      expect(
        await code().prompt(
          source: ScriptedInput(const Stream.empty(), StringBuffer()),
          mode: PromptMode.linear,
        ),
        isA<InputEnded<MaskedValue>>(),
      );
      expect(code().decode('1-2-3'), isEmpty);
    },
  );
}
