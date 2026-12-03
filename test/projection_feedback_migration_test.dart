import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/src/color_resolution.dart';
import 'package:trelis/src/feedback_surface.dart';
import 'package:trelis/src/interaction_resolution.dart';
import 'package:trelis/src/projection_feedback.dart';
import 'package:trelis/src/feedback.dart';
import 'package:trelis/src/output_profile.dart';
import 'package:trelis/src/prompt_structure.dart';
import 'package:trelis/src/terminal_io.dart';
import 'package:trelis/src/text_input.dart';
import 'package:trelis/src/theme_feedback_tracer.dart';
import 'package:trelis/src/theme_session.dart';
import 'package:trelis/trelis.dart' as public_api;

/// Migration evidence for ticket 16: feedback behavior on the output-only
/// projection surface.
///
/// - Behavior-level tests record the exact semantic projections each
///   behavior submits through a fake [FeedbackSurface].
/// - Parity tests run identical deterministic scenarios through the legacy
///   themed components and the migrated projection tracer, comparing bytes.
/// - Public structural-theme tests exercise the barrel-only composition seam.
void main() {
  group('projection feedback behavior', () {
    test('progress throttles counts and reports phases and outcomes', () {
      final surface = _RecordingSurface();
      final clock = _FakeClock();
      final progress = ProjectionProgress('Upload', total: 10, clock: clock)
        ..start(surface);

      expect(surface.projections, hasLength(1));
      final initial = surface.projections.single as FeedbackProgressProjection;
      expect(initial.kind, FeedbackProgressKind.running);
      expect(initial.completed, 0);
      expect(initial.total, 10);

      // The first milestone-crossing update flushes immediately because no
      // batch window has started yet.
      progress.update(1);
      expect(surface.projections, hasLength(2));
      // Further progress inside the same window waits for the interval.
      progress.update(3);
      expect(surface.projections, hasLength(2));
      clock.elapse(const Duration(seconds: 5));
      expect(surface.projections, hasLength(3));
      final flushed = surface.projections.last as FeedbackProgressProjection;
      expect(flushed.completed, 3);

      progress.phase('hashing');
      final phase = surface.projections.last as FeedbackProgressProjection;
      expect(phase.kind, FeedbackProgressKind.phase);
      expect(phase.phase!.value, 'hashing');

      progress.finish(FeedbackOutcome.completed, detail: 'done');
      final outcome = surface.projections.last as FeedbackProgressProjection;
      expect(outcome.kind, FeedbackProgressKind.outcome);
      expect(outcome.outcome, FeedbackOutcome.completed);
      expect(outcome.detail!.value, 'done');
      expect(surface.completions, 1);
    });

    test('immediate progress reports every distinct count', () {
      final surface = _RecordingSurface();
      final progress = ProjectionProgress(
        'Upload',
        total: 4,
        immediateReports: true,
      )..start(surface);
      progress.update(1);
      progress.update(1);
      progress.update(2);
      final counts = surface.projections
          .whereType<FeedbackProgressProjection>()
          .map((projection) => projection.completed)
          .toList();
      expect(counts, [0, 1, 2]);
    });

    test('progress validation and lifecycle errors survive migration', () {
      final surface = _RecordingSurface();
      final progress = ProjectionProgress('Upload', total: 2);
      expect(() => progress.update(1), throwsStateError);
      expect(
        () => progress.finish(FeedbackOutcome.completed),
        throwsStateError,
      );
      progress.start(surface);
      expect(() => progress.start(surface), throwsStateError);
      expect(() => progress.update(3), throwsArgumentError);
      expect(() => progress.update(-1), throwsArgumentError);
      expect(() => ProjectionProgress('Bad', total: 0), throwsArgumentError);
      expect(
        () => ProjectionProgress('Bad', total: 2, milestone: 0),
        throwsArgumentError,
      );
      progress.dispose();
      expect(surface.completions, 1);
      // Disposed progress invents no outcome.
      expect(
        surface.projections.whereType<FeedbackProgressProjection>().where(
          (projection) => projection.kind == FeedbackProgressKind.outcome,
        ),
        isEmpty,
      );
    });

    test('spinner frames advance and completion is exact once', () {
      final surface = _RecordingSurface();
      final clock = _FakeClock();
      var closed = 0;
      final spinner = ProjectionSpinner(
        'Index',
        animateFrames: true,
        clock: clock,
        onClosed: () => closed++,
      )..start(surface);

      final frames = <int>[];
      void record() => frames.addAll(
        surface.projections
            .whereType<FeedbackSpinnerProjection>()
            .where(
              (projection) => projection.kind == FeedbackSpinnerKind.running,
            )
            .map((projection) => projection.frame),
      );

      spinner.update('reading cache');
      clock.elapse(const Duration(milliseconds: 125));
      clock.elapse(const Duration(milliseconds: 125));
      record();
      // Frames form one strictly increasing animation sequence from zero:
      // start, semantic update, then two due frame ticks.
      expect(frames, [0, 1, 2, 3]);

      spinner.finish(FeedbackOutcome.failed, detail: 'offline');
      expect(closed, 1);
      expect(surface.completions, 1);
      // Later disposal cannot recomplete or invent outcomes.
      spinner.dispose();
      expect(closed, 1);
      expect(surface.completions, 1);
      // The pending frame timer is cancelled at finish; timers that already
      // fired remain in the fake clock's history by construction.
      expect(clock.timers.last.cancelled, isTrue);
    });

    test('spinner without frame animation keeps semantic cadence only', () {
      final surface = _RecordingSurface();
      final clock = _FakeClock();
      ProjectionSpinner('Index', clock: clock).start(surface);
      expect(clock.timers, isEmpty);
      expect(surface.projections, hasLength(1));
    });

    test('multi-spinner batches, commits outcomes and summarizes', () {
      final surface = _RecordingSurface();
      final clock = _FakeClock();
      var closed = 0;
      final group = ProjectionMultiSpinner(
        const ['build', 'test'],
        clock: clock,
        onClosed: () => closed++,
      )..start(surface);

      // The opening snapshot shows both tasks waiting.
      final opening = surface.projections.single as FeedbackTaskGroupProjection;
      expect(opening.tasks, hasLength(2));
      expect(
        opening.tasks.every((task) => task.activity == TaskActivity.waiting),
        isTrue,
      );

      group.update('build', TaskActivity.running, phase: 'compiling');
      clock.elapse(const Duration(seconds: 5));
      final batch = surface.projections.last as FeedbackTaskGroupProjection;
      final build = batch.tasks.firstWhere(
        (task) => task.name.value == 'build',
      );
      expect(build.activity, TaskActivity.running);
      expect(build.phase!.value, 'compiling');

      group.finishTask('build', FeedbackOutcome.completed);
      final outcome = surface.projections
          .whereType<FeedbackTaskOutcomeProjection>()
          .single;
      expect(outcome.task.outcome, FeedbackOutcome.completed);
      // The group stays open while a task is unfinished: no summary yet.
      expect(
        surface.projections.whereType<FeedbackSummaryProjection>(),
        isEmpty,
      );
      expect(closed, 0);

      group.finishTask('test', FeedbackOutcome.failed, detail: 'offline');
      final summary = surface.projections
          .whereType<FeedbackSummaryProjection>()
          .single;
      expect(summary.tasks, hasLength(2));
      expect(closed, 1);
      expect(surface.completions, 1);
      expect(clock.timers.every((timer) => timer.cancelled), isTrue);
    });

    test('multi-spinner marks live-only cadence snapshots as repaint-only', () {
      final surface = _RecordingSurface();
      final clock = _FakeClock();
      final group = ProjectionMultiSpinner(
        const ['build', 'test'],
        animateFrames: true,
        clock: clock,
      )..start(surface);

      // The first semantic update crosses no prior batch window and commits.
      group.update('build', TaskActivity.running, phase: 'initial');
      // A second update inside the window is pending. The animation tick may
      // repaint it on a live screen, but must identify that repaint as
      // non-transcript state so a prompt/modal/linear fallback cannot flush
      // the batch early.
      group.update('build', TaskActivity.running, phase: 'compile');
      clock.elapse(const Duration(milliseconds: 125));
      final repaint = surface.projections.last as FeedbackTaskGroupProjection;
      expect(repaint.repaintOnly, isTrue);

      group.finishTask('build', FeedbackOutcome.completed);
      final afterOutcome =
          surface.projections.last as FeedbackTaskGroupProjection;
      expect(afterOutcome.repaintOnly, isTrue);
      expect(afterOutcome.tasks.single.name.value, 'test');
    });

    test('multi-spinner disposal summarizes without inventing outcomes', () {
      final surface = _RecordingSurface();
      final group = ProjectionMultiSpinner(const ['build'])..start(surface);
      group.dispose();
      final summary = surface.projections
          .whereType<FeedbackSummaryProjection>()
          .single;
      expect(summary.tasks.single.outcome, isNull);
      expect(summary.tasks.single.isComplete, isFalse);
      expect(surface.completions, 1);
      expect(group.isClosed, isTrue);
    });

    test('multi-spinner constructor validation survives migration', () {
      expect(() => ProjectionMultiSpinner(const []), throwsArgumentError);
      expect(
        () => ProjectionMultiSpinner(const ['a', 'a']),
        throwsArgumentError,
      );
      expect(() => ProjectionMultiSpinner(const ['']), throwsArgumentError);
    });

    test('one-shot text submits its message and completes exactly once', () {
      final surface = _RecordingSurface();
      ProjectionFeedbackText('Ready', kind: TextKind.success).present(surface);
      final message = surface.projections.single as FeedbackMessageProjection;
      expect(message.message.value, 'Ready');
      expect(message.kind, TextKind.success);
      expect(surface.completions, 1);
    });

    test('feedback behavior has no input or ownership seam', () {
      // Source scan: the behavior library must not import input, session,
      // environment, ownership, geometry, colour or writer machinery.
      final file = _readBehaviorSource();
      expect(file, isNot(contains('text_input.dart')));
      expect(file, isNot(contains('terminal_io.dart')));
      expect(file, isNot(contains('theme_session.dart')));
      expect(file, isNot(contains('output_profile.dart')));
      expect(file, isNot(contains('color_theme.dart')));
      expect(file, isNot(contains('TerminalSession')));
      expect(file, isNot(contains('nextEvent')));
      expect(file, isNot(contains('Platform.environment')));
      expect(file, isNot(contains('StringSink')));
      expect(file, isNot(contains('stdout')));
    });
  });

  group('scripted parity with the legacy themed seam', () {
    test('one-shot text kinds are byte-identical', () async {
      Future<String> run(bool projection) => _runTextScenario(projection);
      expect(await run(true), await run(false));
    });

    test('throttled linear progress is byte-identical', () async {
      Future<String> run(bool projection) => _runProgressScenario(projection);
      expect(await run(true), await run(false));
    });

    test('linear spinner lifecycle is byte-identical', () async {
      Future<String> run(bool projection) => _runSpinnerScenario(projection);
      expect(await run(true), await run(false));
    });

    test('linear multi-spinner lifecycle is byte-identical', () async {
      Future<String> run(bool projection) =>
          _runMultiSpinnerScenario(projection);
      expect(await run(true), await run(false));
    });

    test('rich immediate progress values are byte-identical', () async {
      Future<String> run(bool projection) =>
          _runRichProgressScenario(projection);
      expect(await run(true), await run(false));
    });

    test('rich spinner live-region lifecycle is byte-identical', () async {
      Future<String> run(bool projection) =>
          _runRichSpinnerScenario(projection);
      expect(await run(true), await run(false));
    });

    test(
      'rich multi-spinner live-region lifecycle is byte-identical',
      () async {
        Future<String> run(bool projection) =>
            _runRichMultiSpinnerScenario(projection);
        expect(await run(true), await run(false));
      },
    );
  });

  group('public structural theme seam', () {
    test('feedback coexists with a prompt in a coherent order', () async {
      final output = StringBuffer();
      final input = StreamController<String>();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(input: input.stream, output: output),
      );
      final spinner = await theme.spinner('Index').start();
      spinner.update('reading cache');
      final prompt = theme.textInput('Name').prompt();
      input.add('Ada\n');
      await input.close();
      final result = await prompt;
      expect(result, isA<public_api.Accepted<String>>());
      await spinner.finish(public_api.FeedbackOutcome.completed);

      final text = output.toString();
      expect(text, contains('Index: running'));
      expect(text, contains('Index: reading cache'));
      expect(text, contains('Success: Index: completed'));
    });

    test(
      'repeated feedback lifecycles reacquire and restore in balance',
      () async {
        final output = StringBuffer();
        var acquired = 0;
        var restored = 0;
        final theme = public_api.PlainTheme(
          io: public_api.IoRecipe.custom(
            createAdapter: () => _CountingAdapter(
              output,
              onAcquire: () => acquired++,
              onRestore: () => restored++,
            ),
          ),
        );

        await theme.text('First').present();
        await theme.text('Second').present();
        final progress = await theme.progress('Job', total: 2).start();
        progress.update(2);
        await progress.finish(public_api.FeedbackOutcome.completed);
        final again = await theme.progress('Job', total: 2).start();
        await again.finish(public_api.FeedbackOutcome.completed);

        expect(acquired, greaterThan(0));
        expect(acquired, restored);
        final text = output.toString();
        expect(text, contains('First'));
        expect(text, contains('Second'));
        expect('Success: Job: completed'.allMatches(text), hasLength(2));
      },
    );

    test('a writer failure retires feedback and reaches the caller', () async {
      final sink = _SwitchableSink();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.custom(
          createAdapter: () => _CountingAdapter(sink),
        ),
      );
      final spinner = await theme.spinner('Unreachable').start();
      sink.failure = StateError('writer failed');
      Object? caught;
      try {
        spinner.update('boom');
        await _pump();
        await spinner.finish(public_api.FeedbackOutcome.completed);
      } catch (error) {
        caught = error;
      }
      expect(caught, isNotNull);
    });

    test(
      'modal help defers feedback and restores it in order after dismissal',
      () async {
        final output = StringBuffer();
        final input = StreamController<String>();
        final theme = public_api.PlainTheme(
          io: public_api.IoRecipe.scripted(input: input.stream, output: output),
        );
        final spinner = await theme.spinner('Index').start();
        final prompt = theme
            .textInput('Name', supplementaryHelp: const ['More about names'])
            .prompt();
        await _pump();
        input.add('ab\x1bOP');
        await _pump();
        spinner.update('reading cache');
        await _pump();
        input.add('\x1bok\r');
        await input.close();
        final result = await prompt;
        expect(result, isA<public_api.Accepted<String>>());
        expect((result as public_api.Accepted<String>).value, 'abok');
        await spinner.finish(public_api.FeedbackOutcome.completed);

        final text = output.toString();
        expect(text, contains('More about names'));
        expect(text, contains('Index: reading cache'));
        // The deferred feedback update is published after the help content,
        // never inside the modal frame.
        expect(
          text.indexOf('More about names'),
          lessThan(text.indexOf('Index: reading cache')),
        );
      },
    );

    test(
      'capable screen-reader feedback stays linear transcript output',
      () async {
        final output = StringBuffer();
        final theme = public_api.PlainTheme(
          io: public_api.IoRecipe.scripted(
            input: const Stream<String>.empty(),
            output: output,
            profile: public_api.OutputProfile(
              cursor: public_api.CapabilitySupport.supported,
              styles: public_api.CapabilitySupport.supported,
              colorDepth: public_api.ColorDepth.none,
              glyphs: public_api.GlyphSet.ascii,
              geometry: public_api.OutputGeometry.fixed(columns: 40, rows: 8),
            ),
            supportsRich: true,
          ),
          interaction: const public_api.InteractionPreferences(
            mode: public_api.PromptMode.automatic,
            screenReader: public_api.ScreenReaderPreference.on,
          ),
        );

        final spinner = await theme.spinner('Index').start();
        spinner.update('reading cache');
        await spinner.finish(public_api.FeedbackOutcome.completed);

        final text = output.toString();
        expect(text, contains('Running: Index: running\n'));
        expect(text, contains('Running: Index: reading cache\n'));
        expect(text, contains('Success: Index: completed\n'));
        expect(text, isNot(contains('\x1b[0J')));
        expect(text, isNot(contains('\r')));
      },
    );

    test('multi-spinner animation does not flush a batch early while a rich prompt owns the screen', () async {
      final output = StringBuffer();
      final input = StreamController<String>();
      final clock = _FakeClock();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(
          input: input.stream,
          output: output,
          profile: public_api.OutputProfile(
            cursor: public_api.CapabilitySupport.supported,
            styles: public_api.CapabilitySupport.supported,
            colorDepth: public_api.ColorDepth.none,
            glyphs: public_api.GlyphSet.ascii,
            geometry: public_api.OutputGeometry.fixed(columns: 40, rows: 8),
          ),
          supportsRich: true,
        ),
        interaction: const public_api.InteractionPreferences(
          mode: public_api.PromptMode.rich,
        ),
        colors: const public_api.ColorPreferences(allowBackgroundQuery: false),
      );
      final group = await theme
          .multiSpinner(
            const ['build'],
            interval: const Duration(seconds: 5),
            clock: clock,
          )
          .start();
      group.update('build', public_api.TaskActivity.running, phase: 'initial');
      final prompt = theme.textInput('Name').prompt();
      await _pump();

      group.update('build', public_api.TaskActivity.running, phase: 'compile');
      clock.elapse(const Duration(milliseconds: 125));
      await _pump();
      expect(output.toString(), isNot(contains('compile')));

      clock.elapse(const Duration(seconds: 5));
      await _pump();
      expect(output.toString(), contains('compile'));

      input.add('Ada\n');
      await input.close();
      expect(await prompt, isA<public_api.Accepted<String>>());
      group.finishTask('build', public_api.FeedbackOutcome.completed);
      await _pump();
    });

    test('active-period retirement releases a finished group', () async {
      final output = StringBuffer();
      final input = StreamController<String>();
      final theme = public_api.PlainTheme(
        io: public_api.IoRecipe.scripted(input: input.stream, output: output),
      );
      final group = await theme.multiSpinner(const ['build', 'test']).start();
      group.update('build', public_api.TaskActivity.running);
      group.finishTask('build', public_api.FeedbackOutcome.completed);
      group.finishTask('test', public_api.FeedbackOutcome.failed, detail: 'x');
      await _pump();

      final text = output.toString();
      expect(text, contains('build: completed'));
      expect(text, contains('test: failed: x'));
      expect(text, contains('Summary:'));
    });
  });
}

Future<void> _pump([int rounds = 4]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String _readBehaviorSource() =>
    File('lib/src/projection_feedback.dart').readAsStringSync();

final class _RecordingSurface implements FeedbackSurface {
  final List<FeedbackProjection> projections = [];
  int completions = 0;

  @override
  void present(FeedbackProjection projection) {
    if (completions > 0) {
      throw StateError('present after complete');
    }
    projections.add(projection);
  }

  @override
  void complete() {
    completions++;
  }
}

final class _FakeClock implements FeedbackClock {
  Duration _elapsed = Duration.zero;
  final List<_FakeTimer> timers = [];

  @override
  Duration get elapsed => _elapsed;

  @override
  FeedbackTimer schedule(Duration delay, void Function() callback) {
    final timer = _FakeTimer(_elapsed + delay, callback);
    timers.add(timer);
    return timer;
  }

  void elapse(Duration duration) {
    final target = _elapsed + duration;
    while (true) {
      final due =
          timers
              .where(
                (timer) =>
                    !timer.cancelled && !timer.fired && timer.due <= target,
              )
              .toList()
            ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final timer = due.first;
      _elapsed = timer.due;
      timer.fired = true;
      timer.callback();
    }
    _elapsed = target;
  }
}

final class _FakeTimer implements FeedbackTimer {
  _FakeTimer(this.due, this.callback);

  final Duration due;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  @override
  void cancel() => cancelled = true;
}

final class _CountingAdapter
    implements public_api.IoAdapter, public_api.IoAdapterOwnershipIdentity {
  _CountingAdapter(this._sink, {this.onAcquire, this.onRestore});

  final StringSink _sink;
  final void Function()? onAcquire;
  final void Function()? onRestore;

  @override
  Stream<String> get input => const Stream<String>.empty();

  @override
  StringSink get output => _sink;

  @override
  bool get supportsRich => false;

  @override
  Map<String, String?> get environment => const {};

  @override
  Object get ownershipIdentity => this;

  @override
  public_api.TerminalLease acquire() {
    onAcquire?.call();
    return public_api.TerminalLease(() => onRestore?.call());
  }
}

final class _SwitchableSink implements StringSink {
  final StringBuffer transcript = StringBuffer();
  Object? failure;

  void _write(Object? value) {
    final armed = failure;
    if (armed != null) {
      Error.throwWithStackTrace(armed, StackTrace.current);
    }
    transcript.write(value);
  }

  @override
  void write(Object? object) => _write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => _write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => _write('$object\n');
}

// ---------------------------------------------------------------------------
// Scripted parity harness: the legacy themed seam beside the projection
// tracer, driven through identical deterministic scenarios.
// ---------------------------------------------------------------------------

IoEnvironment _environment(
  StringSink output, {
  OutputProfile profile = const OutputProfile(glyphs: GlyphSet.ascii),
  bool supportsRich = false,
}) => IoEnvironment.custom(
  adapter: _SimpleTerminal(output),
  profile: profile,
  supportsRich: supportsRich,
);

final class _SimpleTerminal implements TerminalIo {
  _SimpleTerminal(this.output);

  @override
  Stream<String> get input => const Stream<String>.empty();

  @override
  final StringSink output;

  @override
  bool get supportsRich => false;

  @override
  Map<String, String?> get environment => const {};

  @override
  TerminalLease acquire() => TerminalLease(() {});
}

ThemeSession _owner(StringSink output, {bool rich = false}) => ThemeSession(
  environment: _environment(
    output,
    supportsRich: rich,
    profile: rich
        ? OutputProfile(
            cursor: CapabilitySupport.supported,
            styles: CapabilitySupport.supported,
            colorDepth: ColorDepth.rgb,
            glyphs: GlyphSet.ascii,
            geometry: OutputGeometry.fixed(columns: 40, rows: 8),
          )
        : const OutputProfile(glyphs: GlyphSet.ascii),
  ),
  interaction: InteractionPreferences(
    mode: rich ? PromptMode.rich : PromptMode.linear,
  ),
  colors: const ColorPreferences(allowBackgroundQuery: false),
);

Future<String> _runTextScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output);
  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    await feedback.text('Ready');
    await feedback.text('Careful', kind: TextKind.warning);
    await feedback.text('Broken', kind: TextKind.error);
  } else {
    for (final (content, kind) in [
      ('Ready', TextKind.ordinary),
      ('Careful', TextKind.warning),
      ('Broken', TextKind.error),
    ]) {
      await owner.feedback((handle) {
        final renderer = ThemeFeedbackRenderer(
          PromptStructure.plain,
          const ComponentColors(),
        )..attach(handle);
        Text.themed(
          content,
          kind: kind,
          themeRenderer: renderer,
        ).present(session: handle.session);
      });
    }
  }
  return output.toString();
}

Future<String> _runProgressScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output);
  final clock = _FakeClock();
  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    final progress = await feedback.progress('Upload', total: 10, clock: clock);
    progress.component.update(1);
    clock.elapse(const Duration(seconds: 5));
    progress.component.update(3);
    clock.elapse(const Duration(seconds: 5));
    progress.component.phase('hashing');
    progress.component.setTotal(8, completed: 2);
    await progress.finish(FeedbackOutcome.completed, detail: 'done');
  } else {
    Progress? component;
    ThemeFeedbackHandle? handle;
    final renderer = ThemeFeedbackRenderer(
      PromptStructure.plain,
      const ComponentColors(),
    );
    handle = await owner.startFeedback((period) {
      renderer.attach(period);
      component = Progress.themed(
        'Upload',
        total: 10,
        clock: clock,
        themeRenderer: renderer,
        onClosed: () => unawaited(handle!.finish()),
      );
      component!.start(session: period.session);
    }, stop: () => component?.dispose());
    component!.update(1);
    clock.elapse(const Duration(seconds: 5));
    component!.update(3);
    clock.elapse(const Duration(seconds: 5));
    component!.phase('hashing');
    component!.setTotal(8, completed: 2);
    await handle.finish(
      () => component!.finish(FeedbackOutcome.completed, detail: 'done'),
    );
  }
  return output.toString();
}

Future<String> _runSpinnerScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output);
  final clock = _FakeClock();
  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    final spinner = await feedback.spinner('Index', clock: clock);
    spinner.component.update('reading cache');
    clock.elapse(const Duration(seconds: 1));
    await spinner.finish(FeedbackOutcome.completed);
  } else {
    Spinner? component;
    ThemeFeedbackHandle? handle;
    final renderer = ThemeFeedbackRenderer(
      PromptStructure.plain,
      const ComponentColors(),
    );
    handle = await owner.startFeedback((period) {
      renderer.attach(period);
      component = Spinner.themed(
        'Index',
        clock: clock,
        themeRenderer: renderer,
        onClosed: () => unawaited(handle!.finish()),
      );
      component!.start(session: period.session);
    }, stop: () => component?.dispose());
    component!.update('reading cache');
    clock.elapse(const Duration(seconds: 1));
    await handle.finish(() => component!.finish(FeedbackOutcome.completed));
  }
  return output.toString();
}

Future<String> _runMultiSpinnerScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output);
  final clock = _FakeClock();
  Future<void> drive(
    void Function(String task, TaskActivity activity, {String? phase}) update,
    void Function(String task, FeedbackOutcome outcome, {String? detail})
    finish,
  ) async {
    update('build', TaskActivity.running, phase: 'compiling');
    update('test', TaskActivity.running, phase: 'running tests');
    clock.elapse(const Duration(seconds: 5));
    finish('build', FeedbackOutcome.completed);
    finish('test', FeedbackOutcome.failed, detail: 'offline');
    await _pump();
  }

  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    final group = await feedback.multiSpinner(const [
      'build',
      'test',
    ], clock: clock);
    await drive(
      (task, activity, {phase}) =>
          group.component.update(task, activity, phase: phase),
      (task, outcome, {detail}) =>
          group.component.finishTask(task, outcome, detail: detail),
    );
  } else {
    MultiSpinner? component;
    ThemeFeedbackHandle? handle;
    final renderer = ThemeFeedbackRenderer(
      PromptStructure.plain,
      const ComponentColors(),
    );
    handle = await owner.startFeedback((period) {
      renderer.attach(period);
      component = MultiSpinner.themed(
        const ['build', 'test'],
        clock: clock,
        themeRenderer: renderer,
        onClosed: () => unawaited(handle!.finish()),
      );
      component!.start(session: period.session);
    }, stop: () => component?.dispose());
    await drive(
      (task, activity, {phase}) =>
          component!.update(task, activity, phase: phase),
      (task, outcome, {detail}) =>
          component!.finishTask(task, outcome, detail: detail),
    );
  }
  return output.toString();
}

Future<String> _runRichSpinnerScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output, rich: true);
  final clock = _FakeClock();
  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    final spinner = await feedback.spinner('Index', clock: clock);
    spinner.component.update('reading cache');
    clock.elapse(const Duration(milliseconds: 125));
    await spinner.finish(FeedbackOutcome.completed);
  } else {
    Spinner? component;
    ThemeFeedbackHandle? handle;
    final renderer = ThemeFeedbackRenderer(
      PromptStructure.plain,
      const ComponentColors(),
    );
    handle = await owner.startFeedback((period) {
      renderer.attach(period);
      component = Spinner.themed(
        'Index',
        clock: clock,
        themeRenderer: renderer,
        onClosed: () => unawaited(handle!.finish()),
      );
      component!.start(session: period.session);
    }, stop: () => component?.dispose());
    component!.update('reading cache');
    clock.elapse(const Duration(milliseconds: 125));
    await handle.finish(() => component!.finish(FeedbackOutcome.completed));
  }
  return output.toString();
}

Future<String> _runRichMultiSpinnerScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output, rich: true);
  final clock = _FakeClock();
  Future<void> drive(
    void Function(String task, TaskActivity activity, {String? phase}) update,
    void Function(String task, FeedbackOutcome outcome, {String? detail})
    finish,
  ) async {
    update('build', TaskActivity.running, phase: 'compiling');
    update('test', TaskActivity.running, phase: 'running tests');
    clock.elapse(const Duration(milliseconds: 125));
    finish('build', FeedbackOutcome.completed);
    finish('test', FeedbackOutcome.failed, detail: 'offline');
    await _pump();
  }

  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    final group = await feedback.multiSpinner(const [
      'build',
      'test',
    ], clock: clock);
    await drive(
      (task, activity, {phase}) =>
          group.component.update(task, activity, phase: phase),
      (task, outcome, {detail}) =>
          group.component.finishTask(task, outcome, detail: detail),
    );
  } else {
    MultiSpinner? component;
    ThemeFeedbackHandle? handle;
    final renderer = ThemeFeedbackRenderer(
      PromptStructure.plain,
      const ComponentColors(),
    );
    handle = await owner.startFeedback((period) {
      renderer.attach(period);
      component = MultiSpinner.themed(
        const ['build', 'test'],
        clock: clock,
        themeRenderer: renderer,
        onClosed: () => unawaited(handle!.finish()),
      );
      component!.start(session: period.session);
    }, stop: () => component?.dispose());
    await drive(
      (task, activity, {phase}) =>
          component!.update(task, activity, phase: phase),
      (task, outcome, {detail}) =>
          component!.finishTask(task, outcome, detail: detail),
    );
  }
  return output.toString();
}

Future<String> _runRichProgressScenario(bool projection) async {
  final output = StringBuffer();
  final owner = _owner(output, rich: true);
  final clock = _FakeClock();
  if (projection) {
    final feedback = ThemeFeedbackTracer(owner);
    final progress = await feedback.progress('Upload', total: 4, clock: clock);
    progress.component.update(2);
    progress.component.update(3);
    await progress.finish(FeedbackOutcome.failed, detail: 'offline');
  } else {
    Progress? component;
    ThemeFeedbackHandle? handle;
    final renderer = ThemeFeedbackRenderer(
      PromptStructure.plain,
      const ComponentColors(),
    );
    handle = await owner.startFeedback((period) {
      renderer.attach(period);
      component = Progress.themed(
        'Upload',
        total: 4,
        clock: clock,
        themeRenderer: renderer,
        onClosed: () => unawaited(handle!.finish()),
      );
      component!.start(session: period.session);
    }, stop: () => component?.dispose());
    component!.update(2);
    component!.update(3);
    await handle.finish(
      () => component!.finish(FeedbackOutcome.failed, detail: 'offline'),
    );
  }
  return output.toString();
}
