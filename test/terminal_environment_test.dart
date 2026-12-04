import 'dart:async';

import 'package:trelis/src/color_theme.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
import 'package:test/test.dart';

import 'support/projection_text_input_fixture.dart';

void main() {
  test(
    'distinct environments route rendering and identity to their outputs',
    () async {
      final richOutput = StringBuffer();
      final linearOutput = StringBuffer();
      final rich = IoEnvironment.scripted(
        input: Stream.value('Ada\r'),
        output: richOutput,
        profile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
          glyphs: GlyphSet.unicode,
        ),
        ownershipIdentity: 'rich-output',
      );
      final linear = IoEnvironment.scripted(
        input: Stream.value('Grace\r'),
        output: linearOutput,
        profile: const OutputProfile(glyphs: GlyphSet.ascii),
        ownershipIdentity: 'linear-output',
      );

      final richResult = await projectionTextInput('Name')
          .prompt(terminal: rich, mode: PromptMode.rich);
      final linearResult = await projectionTextInput('Name')
          .prompt(terminal: linear, mode: PromptMode.linear);

      expect((richResult as Accepted<String>).value, 'Ada');
      expect((linearResult as Accepted<String>).value, 'Grace');
      expect(richOutput.toString(), contains('\x1b[2K'));
      expect(linearOutput.toString(), isNot(contains('\x1b[2K')));
      expect(rich.ownershipIdentity, 'rich-output');
      expect(linear.ownershipIdentity, 'linear-output');
      expect(rich.output, same(richOutput));
      expect(linear.output, same(linearOutput));
    },
  );

  test(
    'caller stream stays open by default and reports cancellation',
    () async {
      var cancellations = 0;
      final input = StreamController<String>(onCancel: () => cancellations++);
      final output = StringBuffer();
      input.add('Ada\r');
      final environment = IoEnvironment.scripted(
        input: input.stream,
        output: output,
      );

      final result = await projectionTextInput('Name')
          .prompt(terminal: environment, mode: PromptMode.linear);

      expect((result as Accepted<String>).value, 'Ada');
      expect(input.isClosed, isFalse, reason: 'the caller owns the stream');
      expect(
        cancellations,
        1,
        reason: 'reader cancellation still reaches the caller stream',
      );
      await input.close();
    },
  );

  test('explicit ownership transfer closes the caller stream once', () async {
    var cancellations = 0;
    final input = StreamController<String>(onCancel: () => cancellations++);
    final environment = IoEnvironment.scripted(
      input: input.stream,
      output: StringBuffer(),
      closeInput: input.close,
    );
    input.add('Ada\r');

    final result = await projectionTextInput('Name')
        .prompt(terminal: environment, mode: PromptMode.linear);

    expect((result as Accepted<String>).value, 'Ada');
    expect(input.isClosed, isTrue);
    expect(cancellations, 1);
  });

  test(
    'failed acquisition closes transferred input and reports the error',
    () async {
      final input = StreamController<String>();
      final acquisitionFailure = StateError('cannot acquire');
      final adapter = FailingTerminalIo(
        input: input.stream,
        output: StringBuffer(),
        acquireError: acquisitionFailure,
      );
      final environment = IoEnvironment.custom(
        adapter: adapter,
        closeInput: input.close,
      );

      await expectLater(
        projectionTextInput('Name')
            .prompt(terminal: environment, mode: PromptMode.linear),
        throwsA(same(acquisitionFailure)),
      );

      expect(adapter.events, ['acquire']);
      expect(input.isClosed, isTrue);
    },
  );

  test(
    'failed restoration closes transferred input and reports the error',
    () async {
      final input = StreamController<String>();
      final restorationFailure = StateError('cannot restore');
      final adapter = FailingTerminalIo(
        input: input.stream,
        output: StringBuffer(),
        restoreError: restorationFailure,
      );
      final environment = IoEnvironment.custom(
        adapter: adapter,
        closeInput: input.close,
      );
      input.add('Grace\r');

      await expectLater(
        projectionTextInput('Name')
            .prompt(terminal: environment, mode: PromptMode.linear),
        throwsA(same(restorationFailure)),
      );

      expect(adapter.events, ['acquire', 'restore']);
      expect(input.isClosed, isTrue);
    },
  );

  test('native output resolves a declared 256-colour terminal', () {
    final profile = IoEnvironment.nativeProfile(
      hasTerminal: true,
      supportsRich: true,
      term: 'xterm-256color',
    );

    expect(profile.colorDepth, ColorDepth.indexed256);
  });

  test(
    'native output resolves observed colour support independently of rich',
    () {
      for (final rich in [false, true]) {
        for (final observation in [
          (
            term: '',
            colorTerm: 'truecolor',
            wt: false,
            ansi: false,
            depth: ColorDepth.rgb,
          ),
          (
            term: '',
            colorTerm: '24bit',
            wt: false,
            ansi: false,
            depth: ColorDepth.rgb,
          ),
          (
            term: '',
            colorTerm: '',
            wt: true,
            ansi: false,
            depth: ColorDepth.rgb,
          ),
          (
            term: 'xterm-direct',
            colorTerm: '',
            wt: false,
            ansi: false,
            depth: ColorDepth.rgb,
          ),
          (
            term: 'xterm-256color',
            colorTerm: 'truecolor',
            wt: false,
            ansi: false,
            depth: ColorDepth.rgb,
          ),
          (
            term: 'xterm',
            colorTerm: '',
            wt: false,
            ansi: false,
            depth: ColorDepth.ansi16,
          ),
          (
            term: '',
            colorTerm: '',
            wt: false,
            ansi: true,
            depth: ColorDepth.ansi16,
          ),
          (
            term: 'unknown',
            colorTerm: '',
            wt: false,
            ansi: false,
            depth: ColorDepth.none,
          ),
        ]) {
          final profile = IoEnvironment.nativeProfile(
            hasTerminal: true,
            supportsRich: rich,
            term: observation.term,
            colorTerm: observation.colorTerm,
            windowsTerminal: observation.wt,
            supportsAnsiEscapes: observation.ansi,
          );
          expect(
            profile.colorDepth,
            observation.depth,
            reason: '$observation rich=$rich',
          );
        }
      }
    },
  );

  test('native colour observations cannot override output restrictions', () {
    for (final restriction in [
      (hasTerminal: false, term: 'xterm-256color', disabled: false),
      (hasTerminal: true, term: 'dumb', disabled: false),
      (hasTerminal: true, term: 'xterm-256color', disabled: true),
    ]) {
      final profile = IoEnvironment.nativeProfile(
        hasTerminal: restriction.hasTerminal,
        supportsRich: true,
        term: restriction.term,
        colorTerm: 'truecolor',
        windowsTerminal: true,
        supportsAnsiEscapes: true,
        colorDisabled: restriction.disabled,
      );
      expect(profile.colorDepth, ColorDepth.none);
    }
  });

  test('redirected native output declares no unsuitable capabilities', () {
    final profile = IoEnvironment.nativeProfile(
      hasTerminal: false,
      supportsRich: true,
      term: 'xterm-256color',
      columns: 120,
      rows: 40,
    );

    expect(profile.cursor, CapabilitySupport.unsupported);
    expect(profile.alternateScreen, CapabilitySupport.unsupported);
    expect(profile.geometry.isAutomatic, isTrue);
    expect(profile.colorDepth, ColorDepth.none);
  });

  test(
    'an explicit scripted profile override changes rich capability',
    () async {
      final output = StringBuffer();
      final base = IoEnvironment.scripted(
        input: Stream.value('Ada\r'),
        output: output,
        profile: const OutputProfile(cursor: CapabilitySupport.unsupported),
      );
      final overridden = IoEnvironment.custom(
        adapter: base,
        profile: OutputProfile(
          cursor: CapabilitySupport.supported,
          geometry: OutputGeometry.fixed(columns: 80, rows: 24),
        ),
      );

      final result = await projectionTextInput('Name')
          .prompt(terminal: overridden, mode: PromptMode.rich);

      expect((result as Accepted<String>).value, 'Ada');
      expect(output.toString(), contains('\x1b[2K'));
      expect(base.profile.cursor, CapabilitySupport.unsupported);
    },
  );

  test('a redirected native profile makes rich output unavailable', () async {
    final output = StringBuffer();
    final environment = IoEnvironment.scripted(
      input: Stream.value('Ada\r'),
      output: output,
      profile: IoEnvironment.nativeProfile(
        hasTerminal: false,
        supportsRich: true,
      ),
    );

    final result = await projectionTextInput('Name')
        .prompt(terminal: environment, mode: PromptMode.rich);

    expect(result, isA<Unavailable<String>>());
    expect(output.toString(), isEmpty);
  });

  test('an identified adapter shares a stable ownership identity', () {
    final shared = Object();
    final adapter = FailingTerminalIo(
      input: const Stream<String>.empty(),
      output: StringBuffer(),
      ownershipIdentity: shared,
    );
    final first = IoEnvironment.custom(adapter: adapter);
    final second = IoEnvironment.custom(adapter: adapter);

    expect(first.ownershipIdentity, same(shared));
    expect(second.ownershipIdentity, same(shared));
    expect(
      IoEnvironment.custom(
        adapter: adapter,
        ownershipIdentity: 'override',
      ).ownershipIdentity,
      'override',
    );
  });

  test('feedback does not invent a colour profile for unprofiled output', () {
    final colors = ColorTheme(
      foreground: TerminalColor.rgb(220, 20, 40),
      background: const TerminalColor.terminalDefault(),
      muted: const TerminalColor.terminalDefault(),
      accent: const TerminalColor.terminalDefault(),
      selectionForeground: const TerminalColor.terminalDefault(),
      selectionBackground: const TerminalColor.terminalDefault(),
      success: const TerminalColor.terminalDefault(),
      warning: const TerminalColor.terminalDefault(),
      error: const TerminalColor.terminalDefault(),
      border: const TerminalColor.terminalDefault(),
    );
    final declaredOutput = StringBuffer();
    final undeclaredOutput = StringBuffer();

    Text('Ready', colors: colors).present(
      terminal: IoEnvironment.scripted(
        input: const Stream<String>.empty(),
        output: declaredOutput,
        profile: const OutputProfile(colorDepth: ColorDepth.rgb),
      ),
    );
    Text('Ready', colors: colors).present(
      terminal: FailingTerminalIo(
        input: const Stream<String>.empty(),
        output: undeclaredOutput,
      ),
    );

    expect(declaredOutput.toString(), contains('\x1b['));
    expect(undeclaredOutput.toString(), 'Ready\n');
  });

  test('a declared colour profile cannot override NO_COLOR', () {
    final output = StringBuffer();
    Text(
      'Ready',
      colors: ColorTheme(
        foreground: TerminalColor.rgb(220, 20, 40),
        background: const TerminalColor.terminalDefault(),
        muted: const TerminalColor.terminalDefault(),
        accent: const TerminalColor.terminalDefault(),
        selectionForeground: const TerminalColor.terminalDefault(),
        selectionBackground: const TerminalColor.terminalDefault(),
        success: const TerminalColor.terminalDefault(),
        warning: const TerminalColor.terminalDefault(),
        error: const TerminalColor.terminalDefault(),
        border: const TerminalColor.terminalDefault(),
      ),
    ).present(
      terminal: IoEnvironment.scripted(
        input: const Stream<String>.empty(),
        output: output,
        profile: const OutputProfile(colorDepth: ColorDepth.rgb),
        environment: const {'NO_COLOR': '1'},
      ),
    );

    expect(output.toString(), 'Ready\n');
  });

  test(
    'the native input relay buffers and accepts sequential readers',
    () async {
      final relay = NativeConsoleInputRelay();

      final firstInput = StreamController<String>();
      relay.attach(firstInput.stream);
      firstInput.add('early');
      await pumpEventQueue();
      final firstValues = <String>[];
      final first = relay.stream.listen(firstValues.add);
      await pumpEventQueue();
      expect(firstValues, ['early']);
      await first.cancel();
      await firstInput.close();

      final secondInput = StreamController<String>();
      final secondValues = <String>[];
      final second = relay.stream.listen(secondValues.add);
      relay.attach(secondInput.stream);
      secondInput.add('late');
      await pumpEventQueue();
      expect(secondValues, ['late']);
      await second.cancel();
      await secondInput.close();
    },
  );
}

final class FailingTerminalIo implements IoAdapter, TerminalOwnershipIdentity {
  FailingTerminalIo({
    required this.input,
    required this.output,
    this.acquireError,
    this.restoreError,
    this.ownershipIdentity,
  });

  @override
  final Stream<String> input;

  @override
  final StringSink output;

  @override
  bool get supportsRich => false;

  @override
  Map<String, String?> get environment => const {};

  @override
  final Object? ownershipIdentity;

  final Object? acquireError;
  final Object? restoreError;
  final List<String> events = [];

  @override
  TerminalLease acquire() {
    events.add('acquire');
    if (acquireError != null) throw acquireError!;
    return TerminalLease(() {
      events.add('restore');
      if (restoreError != null) throw restoreError!;
    });
  }
}
