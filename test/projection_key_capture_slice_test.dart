import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_key_capture_components.dart'
    show projectionKeyCaptureSliceEnabled;
import 'package:trelis/trelis.dart';

/// Byte-for-byte scripted parity evidence for the key-capture projection
/// migration. Every case runs the same scripted input through the public
/// structural theme twice — once with the projection implementation and once
/// with the legacy compatibility implementation — and requires identical
/// outcome types and output bytes. The comparison hook is internal and
/// temporary; it disappears with the compatibility seam.
void main() {
  final richProfile = OutputProfile(
    cursor: CapabilitySupport.supported,
    geometry: OutputGeometry.fixed(columns: 80, rows: 24),
  );
  const linear = InteractionPreferences(mode: PromptMode.linear);
  const rich = InteractionPreferences(mode: PromptMode.rich);
  const screenReader = InteractionPreferences(
    screenReader: ScreenReaderPreference.on,
  );

  Future<String> transcriptFor({
    required bool projection,
    required InteractionPreferences interaction,
    OutputProfile profile = const OutputProfile(),
    required String input,
    required String kind,
    bool requireObservation = false,
  }) async {
    projectionKeyCaptureSliceEnabled = projection;
    final output = StringBuffer();
    final theme = PlainTheme(
      io: IoRecipe.scripted(
        input: Stream.value(input),
        output: output,
        profile: profile,
      ),
      interaction: interaction,
    );
    final result = await switch (kind) {
      'keypress' =>
        theme
            .keypress('Shortcut', requireObservation: requireObservation)
            .prompt(),
      'joined' => theme.joinedKeybind('Binding').prompt(),
      _ => theme.keybind('Binding').prompt(),
    };
    return '${result.runtimeType}::${output.toString()}';
  }

  Future<void> expectParity(
    InteractionPreferences interaction,
    String input,
    String kind, {
    OutputProfile? profile,
    bool requireObservation = false,
  }) async {
    final projected = await transcriptFor(
      projection: true,
      interaction: interaction,
      input: input,
      kind: kind,
      profile: profile ?? const OutputProfile(),
      requireObservation: requireObservation,
    );
    final legacy = await transcriptFor(
      projection: false,
      interaction: interaction,
      input: input,
      kind: kind,
      profile: profile ?? const OutputProfile(),
      requireObservation: requireObservation,
    );
    expect(projected, legacy);
  }

  group('keypress linear parity', () {
    test('capture, declare and explicit submission match', () async {
      await expectParity(linear, '/capture\ra\r/done\r', 'keypress');
      await expectParity(linear, '/declare\rCtrl+C\r/done\r', 'keypress');
      await expectParity(linear, '/declare\rCtrl+T\r/done\r', 'keypress');
    });

    test('refusals, editing commands and cancellation match', () async {
      await expectParity(linear, '/done\r/capture\rb\r/done\r', 'keypress');
      await expectParity(linear, '/cancel\r', 'keypress');
      await expectParity(linear, '', 'keypress');
      await expectParity(
        linear,
        '/capture\ra\r/remove\r/capture\rb\r/clear\r/cancel\r',
        'keypress',
      );
      await expectParity(
        linear,
        'hello\r\x7f\x7f\x7f\x7f\x7f/cancel\r',
        'keypress',
      );
    });

    test('help interactions match', () async {
      await expectParity(linear, '/help\r/cancel\r', 'keypress');
      await expectParity(linear, '/declare\r/help\r\x1b/cancel\r', 'keypress');
    });

    test('observation policy matches', () async {
      await expectParity(
        linear,
        '/capture\ra\r/done\r',
        'keypress',
        requireObservation: true,
      );
      await expectParity(
        linear,
        '/declare\rCtrl+A\r/cancel\r',
        'keypress',
        requireObservation: true,
      );
    });

    test('interruption, paste and armed cancellation match', () async {
      await expectParity(linear, '\x03', 'keypress');
      await expectParity(
        linear,
        '\x1b[200~/done\x1b[201~\r/cancel\r',
        'keypress',
      );
      await expectParity(linear, '/capture\r\x03', 'keypress');
      await expectParity(linear, '/capture\r\x1b\x1b/cancel\r', 'keypress');
    });

    test('declaration validation matches', () async {
      await expectParity(linear, '/declare\rfoo\rCtrl+A\r/done\r', 'keypress');
    });
  });

  group('keypress rich parity', () {
    test('capture and submission match', () async {
      await expectParity(rich, 'ca\r', 'keypress', profile: richProfile);
      await expectParity(rich, '\rca\r', 'keypress', profile: richProfile);
    });

    test('declaration rounds match', () async {
      await expectParity(rich, 'dCtrl+A\r\r', 'keypress', profile: richProfile);
      await expectParity(
        rich,
        'dfoo\r\x1bca\r',
        'keypress',
        profile: richProfile,
      );
      await expectParity(rich, 'd\x1bca\r', 'keypress', profile: richProfile);
    });

    test('cancellation, interruption and EOF match', () async {
      await expectParity(rich, '\x1b', 'keypress', profile: richProfile);
      await expectParity(rich, '', 'keypress', profile: richProfile);
      await expectParity(rich, 'c\x03', 'keypress', profile: richProfile);
      await expectParity(
        rich,
        'c\x1b\x1bca\r',
        'keypress',
        profile: richProfile,
      );
    });

    test('help and editing match', () async {
      await expectParity(
        rich,
        '\x1bOP\x1bca\r',
        'keypress',
        profile: richProfile,
      );
      await expectParity(rich, '\x14ca\r', 'keypress', profile: richProfile);
      await expectParity(rich, 'car\x1b', 'keypress', profile: richProfile);
    });

    test('observation refusal and unavailable candidates match', () async {
      await expectParity(
        rich,
        'ca\r',
        'keypress',
        profile: richProfile,
        requireObservation: true,
      );
      await expectParity(
        rich,
        'c\x1b[200~ab\x1b[201~ca\r',
        'keypress',
        profile: richProfile,
      );
      await expectParity(
        rich,
        'c\x1bOP\x1b\r',
        'keypress',
        profile: richProfile,
      );
    });
  });

  group('keypress screen-reader parity', () {
    test('capture and help match', () async {
      await expectParity(screenReader, '/capture\ra\r/done\r', 'keypress');
      await expectParity(screenReader, '/help\r/cancel\r', 'keypress');
    });
  });

  group('keybind linear parity', () {
    test('declaration entry matches', () async {
      await expectParity(linear, 'Ctrl,b\r', 'keybind');
      await expectParity(linear, 'Ctrl,a,b\r', 'keybind');
      await expectParity(linear, 'Ctrl,b\r', 'joined');
    });

    test('validation, help and cancellation match', () async {
      await expectParity(linear, 'foo\rCtrl,b\r', 'keybind');
      await expectParity(linear, 'Ctrl,Ctrl,b\rCtrl,b\r', 'keybind');
      await expectParity(linear, '/help\rCtrl,b\r', 'keybind');
      await expectParity(linear, '/cancel\r', 'keybind');
      await expectParity(linear, '/cancel\r', 'joined');
    });
  });

  group('keybind rich parity', () {
    test('cell selection and submission match', () async {
      await expectParity(
        rich,
        '\x1b[B\t\x1b[B\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
      await expectParity(
        rich,
        '\x1b[B\t\x1b[B\r',
        'joined',
        profile: richProfile,
      );
    });

    test('cell growth, removal and limits match', () async {
      await expectParity(
        rich,
        '\x1b[B+\x1b[B-\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
      await expectParity(
        rich,
        '\x1b[B\t+\x1b[B\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
      await expectParity(rich, '++++\r', 'keybind', profile: richProfile);
      await expectParity(rich, '-\x1b', 'keybind', profile: richProfile);
    });

    test('refusals and duplicate rejection match', () async {
      await expectParity(
        rich,
        '\r\x1b[B\x1b[B\t\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
      await expectParity(
        rich,
        '\x1b[B\x1b[B\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
    });

    test('paste acceptance and rejection match', () async {
      await expectParity(
        rich,
        '\x1b[200~Ctrl,b\x1b[201~\r',
        'keybind',
        profile: richProfile,
      );
      await expectParity(
        rich,
        '\x1b[200~zz\x1b[201~\x1b[B\t\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
    });

    test('help, cancellation, interruption and EOF match', () async {
      await expectParity(
        rich,
        '\t\x1bOP\x1b\x1b[B\x02\x1b[B\r',
        'keybind',
        profile: richProfile,
      );
      await expectParity(rich, '\x1b', 'keybind', profile: richProfile);
      await expectParity(rich, '', 'keybind', profile: richProfile);
      await expectParity(rich, '\x03', 'keybind', profile: richProfile);
    });
  });

  group('keybind screen-reader parity', () {
    test('declaration entry and help match', () async {
      await expectParity(screenReader, 'Ctrl,b\r', 'keybind');
      await expectParity(screenReader, '/help\rCtrl,b\r', 'keybind');
    });
  });
}
