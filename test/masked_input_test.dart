import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/masked_value_decoding.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/projection_masked_input.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/text_input.dart';
import 'package:characters/characters.dart';
import 'package:test/test.dart';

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

  Future<PromptResult<MaskedValue>> prompt({
    required ScriptedInput source,
    PromptMode? mode,
  }) => TerminalSession.run(
    (session) => promptProjectionMaskedInputWithSession(
      session,
      label: label,
      templates: templates,
      initialValue: initialValue,
      interpretation: interpretation,
      colors: ColorThemes.terminalDefault,
      structure: PromptStructure.plain,
    ),
    source: source,
    mode: mode,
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
  test('template rejects invalid names and missing slots at construction', () {
    final slot = MaskSlot('digit', (s) => true);
    expect(() => MaskTemplate('', [slot]), throwsArgumentError);
    expect(() => MaskTemplate('bad\nname', [slot]), throwsArgumentError);
    expect(
      () => MaskTemplate('literal', [MaskLiteral('-')]),
      throwsArgumentError,
    );
  });
  test('fixed template decoding accepts raw and formatted values', () {
    bool digit(String value) => '0123456789'.contains(value);
    final input = ProjectionMaskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', digit),
          MaskLiteral('-'),
          MaskSlot('digit', digit),
        ]),
      ],
    );
    for (final text in ['12', '1-2']) {
      final matches = input.decode(text);
      expect(matches, hasLength(1));
      final value = matches.single;
      expect(value.template, 'code');
      expect(value.raw, '12');
      expect(value.formatted, '1-2');
      expect(
        value.interpretation,
        text == '12' ? MaskInterpretation.raw : MaskInterpretation.formatted,
      );
    }
  });

  test('declared raw and formatted interpretations retain provenance', () {
    bool digit(String value) => '0123456789'.contains(value);
    final templates = [
      MaskTemplate('code', [
        MaskSlot('digit', digit),
        MaskLiteral('-'),
        MaskSlot('digit', digit),
      ]),
    ];
    final rawInput = ProjectionMaskedInput(
      'Code',
      templates: templates,
      interpretation: MaskInterpretation.raw,
    );
    final raw = rawInput.decode('12');
    expect(raw, hasLength(1));
    expect(raw.single.interpretation, MaskInterpretation.raw);
    expect(rawInput.decode('1-2'), isEmpty);

    final formattedInput = ProjectionMaskedInput(
      'Code',
      templates: templates,
      interpretation: MaskInterpretation.formatted,
    );
    final formatted = formattedInput.decode('1-2');
    expect(formatted, hasLength(1));
    expect(formatted.single.interpretation, MaskInterpretation.formatted);
    expect(formattedInput.decode('12'), isEmpty);
  });

  test('raw decoding may omit optional trailing and middle slots', () {
    bool digit(String value) => '0123456789'.contains(value);
    bool letter(String value) => 'abc'.contains(value);
    final trailing = ProjectionMaskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', digit),
          MaskSlot('letter', letter, required: false),
        ]),
      ],
    );
    expect(trailing.decode('1'), hasLength(1));
    expect(trailing.decode('1').single.slots, ['1', '']);

    final middle = ProjectionMaskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', digit),
          MaskSlot('letter', letter, required: false),
          MaskSlot('digit', digit),
        ]),
      ],
    );
    expect(middle.decode('12'), hasLength(1));
    expect(middle.decode('12').single.slots, ['1', '', '2']);
  });

  test('optional slots do not consume required slot data', () {
    bool digit(String value) => '0123456789'.contains(value);
    final input = ProjectionMaskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('optional digit', digit, required: false),
          MaskSlot('required digit', digit),
        ]),
      ],
    );
    expect(input.decode('1'), hasLength(1));
    expect(input.decode('1').single.slots, ['', '1']);
  });

  test('ambiguous optional slot positions remain explicit choices', () {
    bool digit(String value) => '0123456789'.contains(value);
    final input = ProjectionMaskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('first', digit, required: false),
          MaskSlot('second', digit, required: false),
        ]),
      ],
    );
    final matches = input.decode('1');
    expect(matches, hasLength(2));
    expect(matches.map((value) => value.slots), [
      ['', '1'],
      ['1', ''],
    ]);
  });

  test('mask decoding reports exhausted work rather than partial choices', () {
    bool digit(String value) => '0123456789'.contains(value);
    final input = ProjectionMaskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          for (var i = 0; i < 18; i++)
            MaskSlot('digit', digit, required: false),
        ]),
      ],
    );
    expect(
      () => input.decode('123456789'),
      throwsA(isA<MaskDecodingWorkLimit>()),
    );
  });

  test(
    'adaptive ambiguity requires explicit linear template selection',
    () async {
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskLiteral('-'),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: ScriptedInput(Stream.value('12\r/template\r2\r/done\r'), out),
        mode: PromptMode.linear,
      );
      expect((result as Accepted<MaskedValue>).value.template, 'dash');
      expect(out.toString(), contains('1. pair'));
      expect(out.toString(), contains('2. dash'));
    },
  );

  test(
    'adaptive rich ambiguity preserves draft and selects by number',
    () async {
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskLiteral('-'),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('12\r2\r\r'), out),
        mode: PromptMode.rich,
      );
      expect((result as Accepted<MaskedValue>).value.formatted, '1-2');
      expect(out.toString(), contains('Draft preserved: 12'));
      expect(out.toString(), contains('Selected template: dash'));
    },
  );

  test(
    'adaptive rich unique selection supports stable grapheme editing',
    () async {
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskLiteral('-'),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('1-2\r\x7f3\r2\r\r'), out),
        mode: PromptMode.rich,
      );
      expect(out.toString(), isNot(contains('Invalid')));
      expect((result as Accepted<MaskedValue>).value.formatted, '1-3');
    },
  );

  test(
    'adaptive slot correction reopens ambiguity without losing data',
    () async {
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskLiteral('-'),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
        ],
        initialValue: MaskedValue('dash', ['1', '2'], '1-2'),
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: ScriptedInput(
          Stream.value('/edit\r2\r3\r/template\r1\r/done\r'),
          out,
        ),
        mode: PromptMode.linear,
      );
      final value = (result as Accepted<MaskedValue>).value;
      expect(value.template, 'pair');
      expect(value.raw, '13');
      expect(out.toString(), contains('Ambiguity reopened'));
    },
  );

  test(
    'adaptive linear cannot submit after clearing a required slot',
    () async {
      final templates = [
        MaskTemplate('pair', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
        MaskTemplate('single', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ];
      final input = _maskedInput(
        'Code',
        templates: templates,
        initialValue: MaskedValue('pair', ['1', '2'], '12'),
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: ScriptedInput(Stream.value('/edit\r2\r\r/done\r'), out),
        mode: PromptMode.linear,
      );
      expect(result, isA<InputEnded<MaskedValue>>());
      expect(out.toString(), contains('Required slots are incomplete'));
    },
  );

  test(
    'adaptive rich paste fitting another template preserves the active draft',
    () async {
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('digits', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
          MaskTemplate('letters', [
            MaskSlot('letter', (s) => 'abc'.contains(s)),
            MaskSlot('letter', (s) => 'abc'.contains(s)),
            MaskSlot('letter', (s) => 'abc'.contains(s)),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('12\r\x1b[200~abc\x1b[201~\r\r'), out),
        mode: PromptMode.rich,
      );
      expect((result as Accepted<MaskedValue>).value.raw, '12');
      expect(_transcript(out), contains('Draft preserved: abc'));
    },
  );

  test(
    'adaptive rich ambiguous paste does not silently select active template',
    () async {
      bool digit(String s) => '0123456789'.contains(s);
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', digit),
            MaskSlot('digit', digit),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', digit),
            MaskLiteral('-'),
            MaskSlot('digit', digit),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('1-2\r\x1b[200~34\x1b[201~\r\r'), out),
        mode: PromptMode.rich,
      );
      expect((result as Accepted<MaskedValue>).value.raw, '12');
      expect(_transcript(out), contains('Draft preserved: 34'));
    },
  );

  test(
    'adaptive rich ambiguous paste can select a different template',
    () async {
      bool digit(String s) => '0123456789'.contains(s);
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', digit),
            MaskSlot('digit', digit),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', digit),
            MaskLiteral('-'),
            MaskSlot('digit', digit),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(
          Stream.value('1-2\r\x1b[200~34\x1b[201~1\r\r'),
          out,
        ),
        mode: PromptMode.rich,
      );
      final value = (result as Accepted<MaskedValue>).value;
      expect(value.template, 'pair');
      expect(value.raw, '34');
      expect(out.toString(), contains('Selected template: pair'));
    },
  );

  test('adaptive rich slot edit reopens template ambiguity', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('pair', [
          MaskSlot('digit', digit),
          MaskSlot('digit', digit),
        ]),
        MaskTemplate('dash', [
          MaskSlot('digit', digit),
          MaskLiteral('-'),
          MaskSlot('digit', digit),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(Stream.value('1-2\r\x7f3\r1\r\r'), out),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.template, 'pair');
    expect(result.value.raw, '13');
    expect(out.toString(), contains('Ambiguity reopened'));
  });

  test(
    'adaptive rich announces reopened ambiguity before submission',
    () async {
      bool digit(String s) => '0123456789'.contains(s);
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', digit),
            MaskSlot('digit', digit),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', digit),
            MaskLiteral('-'),
            MaskSlot('digit', digit),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('1-2\r\x7f3'), out),
        mode: PromptMode.rich,
      );
      expect(result, isA<InputEnded<MaskedValue>>());
      expect(out.toString(), contains('Ambiguity reopened'));
    },
  );

  test('linear fixed mask offers ambiguous optional slot placements', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('first', digit, required: false),
          MaskSlot('second', digit, required: false),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: ScriptedInput(Stream.value('1\r2\r/done\r'), out),
      mode: PromptMode.linear,
    );
    expect((result as Accepted<MaskedValue>).value.slots, ['1', '']);
    expect(out.toString(), contains('Choose an interpretation'));
  });

  test('rich paste presents distinct optional slot choices', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('first', digit, required: false),
          MaskSlot('second', digit, required: false),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(Stream.value('\x1b[200~1\x1b[201~2\r\r'), out),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.slots, ['1', '']);
    expect(out.toString(), contains('slot 1: empty, slot 2: 1'));
    expect(out.toString(), contains('slot 1: 1, slot 2: empty'));
  });

  test('linear decoding work limit retains draft for correction', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          for (var i = 0; i < 18; i++)
            MaskSlot('digit', digit, required: false),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: ScriptedInput(
        Stream.value('123456789\r/value\r${'\x7f' * 9}1\r1\r/done\r'),
        out,
      ),
      mode: PromptMode.linear,
    );
    expect(result, isA<Accepted<MaskedValue>>());
    expect((result as Accepted<MaskedValue>).value.raw, '1');
    expect(out.toString(), contains('work limit'));
    expect(out.toString(), contains('123456789'));
  });

  test('linear work limit cannot submit stale mask value', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          for (var i = 0; i < 18; i++)
            MaskSlot('digit', digit, required: false),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: ScriptedInput(Stream.value('123456789\r/done\r'), out),
      mode: PromptMode.linear,
    );
    expect(result, isA<InputEnded<MaskedValue>>());
    expect(out.toString(), contains('Resolve the preserved draft'));
  });

  test(
    'adaptive linear work limit keeps draft available for correction',
    () async {
      bool digit(String s) => '0123456789'.contains(s);
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('many', [
            for (var i = 0; i < 18; i++)
              MaskSlot('digit', digit, required: false),
          ]),
          MaskTemplate('letter', [MaskSlot('letter', (s) => s == 'x')]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: ScriptedInput(
          Stream.value('123456789\r/value\r${'\x7f' * 9}x\r/done\r'),
          out,
        ),
        mode: PromptMode.linear,
      );
      expect((result as Accepted<MaskedValue>).value.raw, 'x');
      expect(out.toString(), contains('work limit'));
    },
  );

  test('rich paste exceeding decoding work remains editable', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('many', [
          for (var i = 0; i < 18; i++)
            MaskSlot('digit', digit, required: false),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(
        Stream.value('\x1b[200~123456789\x1b[201~${'\x7f' * 9}1\r1\r\r'),
        out,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.raw, '1');
    expect(out.toString(), contains('work limit'));
  });

  test('adaptive rich work limit retains draft for correction', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('many', [
          for (var i = 0; i < 18; i++)
            MaskSlot('digit', digit, required: false),
        ]),
        MaskTemplate('letter', [MaskSlot('letter', (s) => s == 'x')]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(Stream.value('123456789\r${'\x7f' * 9}x\r\r'), out),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.raw, 'x');
    expect(out.toString(), contains('work limit'));
  });

  test('rich adaptive work limit keeps edited slots correctable', () async {
    bool digit(String s) => '0123456789'.contains(s);
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('many', [
          MaskLiteral('#'),
          MaskSlot('digit', digit),
          for (var i = 0; i < 17; i++)
            MaskSlot('optional', digit, required: false),
        ]),
        MaskTemplate('letter', [MaskSlot('letter', (s) => s == 'x')]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(
        Stream.value('#1\r${'\x1b[D' * 17}23456789${'\x7f' * 8}\r'),
        out,
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.raw, '1');
    expect(out.toString(), contains('work limit'));
  });

  test(
    'rich adaptive ambiguity choice enters editable slots before submission',
    () async {
      bool digit(String s) => '0123456789'.contains(s);
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('pair', [
            MaskSlot('digit', digit),
            MaskSlot('digit', digit),
          ]),
          MaskTemplate('dash', [
            MaskSlot('digit', digit),
            MaskLiteral('-'),
            MaskSlot('digit', digit),
          ]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('12\r2\r\x7f3\r2\r\r'), out),
        mode: PromptMode.rich,
      );
      final value = (result as Accepted<MaskedValue>).value;
      expect(value.formatted, '1-3');
      expect(out.toString(), contains('Ambiguity reopened'));
    },
  );

  test(
    'adaptive initial rich ambiguity identifies optional slot positions',
    () async {
      bool digit(String s) => '0123456789'.contains(s);
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('optional', [
            MaskSlot('first', digit, required: false),
            MaskSlot('second', digit, required: false),
          ]),
          MaskTemplate('letter', [MaskSlot('letter', (s) => s == 'x')]),
        ],
      );
      final out = StringBuffer();
      final result = await input.prompt(
        source: _richSource(Stream.value('1\r2\r\r'), out),
        mode: PromptMode.rich,
      );
      expect((result as Accepted<MaskedValue>).value.slots, ['1', '']);
      expect(out.toString(), contains('slot 1: empty, slot 2: 1'));
      expect(out.toString(), contains('slot 1: 1, slot 2: empty'));
    },
  );

  test('rich typing fills stable slots', () async {
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral('-'),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(Stream.value('12\r'), out),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.formatted, '1-2');
  });
  test('rich delete clears a slot without shifting the next slot', () async {
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral('-'),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ],
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(Stream.value('123\x1b[D\x1b[D\x1b[3~\r9\r'), out),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.formatted, '1-93');
    expect(_transcript(out), contains('1-[]3'));
    expect(_transcript(out), contains('1-9[3]'));
  });
  test('accepted default is editable in rich and linear modes', () async {
    final templates = [
      MaskTemplate('code', [
        MaskSlot('digit', (s) => '0123456789'.contains(s)),
        MaskLiteral('-'),
        MaskSlot('digit', (s) => '0123456789'.contains(s)),
      ]),
    ];
    final input = _maskedInput(
      'Code',
      templates: templates,
      initialValue: MaskedValue('code', ['1', '2'], '1-2'),
    );
    for (final mode in [PromptMode.rich, PromptMode.linear]) {
      final result = await input.prompt(
        source: _richSource(
          Stream.value(
            mode == PromptMode.rich ? '\x7f3\r' : '/value\r\x7f3\r/done\r',
          ),
          StringBuffer(),
        ),
        mode: mode,
      );
      expect((result as Accepted<MaskedValue>).value.formatted, '1-3');
    }
  });
  test('linear slot correction preserves other slots', () async {
    final templates = [
      MaskTemplate('code', [
        MaskSlot('digit', (s) => '0123456789'.contains(s)),
        MaskLiteral('-'),
        MaskSlot('digit', (s) => '0123456789'.contains(s)),
        MaskSlot('digit', (s) => '0123456789'.contains(s)),
      ]),
    ];
    final input = _maskedInput(
      'Code',
      templates: templates,
      initialValue: MaskedValue('code', ['1', '2', '3'], '1-23'),
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: ScriptedInput(Stream.value('/edit\r2\r9\r/done\r'), out),
      mode: PromptMode.linear,
    );
    expect((result as Accepted<MaskedValue>).value.formatted, '1-93');
    expect(out.toString(), contains('Slot 3: 3'));
  });
  test('rich oversized paste is atomic and preserves its draft', () async {
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral('-'),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ],
      initialValue: MaskedValue('code', ['1', '2'], '1-2'),
    );
    final out = StringBuffer();
    final result = await input.prompt(
      source: _richSource(Stream.value('\x1b[200~9-8-7\x1b[201~\r'), out),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.formatted, '1-2');
    expect(
      out.toString(),
      contains('Paste rejected: exceeds template capacity.'),
    );
    expect(out.toString(), contains('Draft preserved: 9-8-7'));
  });

  test('rich combining mark joins the prior grapheme slot', () async {
    final input = _maskedInput(
      'Text',
      templates: [
        MaskTemplate('text', [
          MaskSlot('grapheme', (s) => s.characters.length == 1),
          MaskSlot('grapheme', (s) => s.characters.length == 1),
        ]),
      ],
    );
    final result = await input.prompt(
      source: _richSource(Stream.value('e\u0301x\r'), StringBuffer()),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.slots, ['e\u0301', 'x']);
  });
  test(
    'rich formatted paste retains its interpretation on submission',
    () async {
      final input = _maskedInput(
        'Code',
        templates: [
          MaskTemplate('code', [
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
            MaskLiteral('-'),
            MaskSlot('digit', (s) => '0123456789'.contains(s)),
          ]),
        ],
      );
      final result = await input.prompt(
        source: _richSource(
          Stream.value('\x1b[200~1-2\x1b[201~\r'),
          StringBuffer(),
        ),
        mode: PromptMode.rich,
      );
      expect(
        (result as Accepted<MaskedValue>).value.interpretation,
        MaskInterpretation.formatted,
      );
    },
  );

  test('rich formatted paste fills slots atomically', () async {
    final input = _maskedInput(
      'Code',
      templates: [
        MaskTemplate('code', [
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
          MaskLiteral('-'),
          MaskSlot('digit', (s) => '0123456789'.contains(s)),
        ]),
      ],
    );
    final result = await input.prompt(
      source: _richSource(
        Stream.value('\x1b[200~1-2\x1b[201~\r'),
        StringBuffer(),
      ),
      mode: PromptMode.rich,
    );
    expect((result as Accepted<MaskedValue>).value.raw, '12');
  });
}

final _richProfile = OutputProfile(
  cursor: CapabilitySupport.supported,
  geometry: OutputGeometry.fixed(columns: 60, rows: 14),
);

/// A scripted source that declares the minimum facts for rich interaction.
ScriptedInput _richSource(
  Stream<String> input,
  StringSink output, {
  bool supportsRich = true,
}) => ScriptedInput(
  input,
  output,
  supportsRich: supportsRich,
  outputProfile: _richProfile,
);

/// Rejoins the physical transcript lines so a wrapped notice still matches.
String _transcript(StringBuffer output) => output
    .toString()
    .split('\n')
    .map(
      (line) => line
          .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
          .split('\r')
          .last,
    )
    .where((line) => line.isNotEmpty)
    .join();
