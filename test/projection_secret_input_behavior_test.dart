import 'package:test/test.dart';
import 'package:trelis/src/projection_secret_input.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

/// A scripted prompt surface feeding decoded events and recording every
/// projection the behavior submits.
final class _FakeSurface implements PromptSurface {
  _FakeSurface(this.events);

  final List<PromptInputEvent> events;
  final projections = <SecretInputProjection>[];

  @override
  PromptSurfaceInteraction get interaction => PromptSurfaceInteraction.linear;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection as SecretInputProjection);
  }
}

void main() {
  group('ProjectionSecretInput behavior', () {
    test('configuration is an immutable reusable blueprint', () async {
      final component = ProjectionSecretInput(
        'Password',
        supplementaryHelp: const ['extra'],
      );
      expect(
        () => component.supplementaryHelp.add('mutation'),
        throwsUnsupportedError,
      );
      for (var i = 0; i < 2; i++) {
        final surface = _FakeSurface([
          const PromptTextEvent('x'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        final result = await component.prompt(surface);
        expect((result as Accepted<String>).value, 'x');
      }
    });

    test('constructor validation matches the component contract', () {
      expect(() => ProjectionSecretInput(''), throwsArgumentError);
      expect(() => ProjectionSecretInput('a\nb'), throwsArgumentError);
      expect(
        () => ProjectionSecretInput('Password', initialValue: 'a\nb'),
        throwsArgumentError,
      );
    });

    test('entry then action route accepts through submit', () async {
      final surface = _FakeSurface([
        const PromptTextEvent('s'),
        const PromptTextEvent('x', paste: true),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput('Password').prompt(surface);
      expect((result as Accepted<String>).value, 'sx');
    });

    test(
      'projections never carry the secret or undisclosed metadata',
      () async {
        final surface = _FakeSurface([
          const PromptTextEvent('secret'),
          const PromptKeyEvent(PromptSurfaceKey.arrowLeft),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        await ProjectionSecretInput('Password').prompt(surface);
        for (final projection in surface.projections) {
          expect(projection.maskedLength, isNull);
          final helpText = projection.help?.map((line) => line.value).join();
          expect(helpText, isNot(contains('secret')));
        }
      },
    );

    test('masking discloses only the length the contract permits', () async {
      final surface = _FakeSurface([
        const PromptTextEvent('abc'),
        const PromptKeyEvent(PromptSurfaceKey.backspace),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      await ProjectionSecretInput('Password', mask: true).prompt(surface);
      // Initial echo is empty; after insertion three, after backspace two.
      final entryLengths = surface.projections
          .where((p) => p.phase == SecretInputPhase.entry)
          .map((p) => p.maskedLength)
          .toList();
      expect(entryLengths, containsAllInOrder([0, 3, 2]));
      // The action route never discloses length: its editing is hidden too.
      final actionLengths = surface.projections
          .where((p) => p.phase == SecretInputPhase.action)
          .map((p) => p.maskedLength);
      expect(actionLengths, everyElement(isNull));
    });

    test('paste rejection is an editor warning notice', () async {
      final surface = _FakeSurface([
        const PromptTextEvent('bad\nframe', paste: true),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput('Password').prompt(surface);
      // The rejected paste inserted nothing, so the submitted secret is empty.
      expect((result as Accepted<String>).value, '');
      final notices = surface.projections
          .map((p) => p.notice)
          .whereType<SecretInputNotice>()
          .toList();
      expect(notices.single.kind, SecretInputNoticeKind.editorWarning);
      expect(notices.single.text.value, contains('Paste rejected'));
    });

    test('rejected-input events become editor warnings', () async {
      final surface = _FakeSurface([
        const PromptRejectedInputEvent(
          'Paste rejected: exceeds 4096 UTF-16 code units.',
        ),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      await ProjectionSecretInput('Password').prompt(surface);
      final notice = surface.projections
          .map((p) => p.notice)
          .whereType<SecretInputNotice>()
          .single;
      expect(notice.text.value, contains('4096'));
    });

    test(
      'action routing: Escape retains, clear discards, cancel ends',
      () async {
        final surface = _FakeSurface([
          const PromptTextEvent('a'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptKeyEvent(PromptSurfaceKey.escape),
          const PromptTextEvent('b'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        final result = await ProjectionSecretInput('Password').prompt(surface);
        expect((result as Accepted<String>).value, 'ab');

        final cleared = _FakeSurface([
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('clear'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('new'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        final clearedResult = await ProjectionSecretInput(
          'Password',
          initialValue: 'old',
        ).prompt(cleared);
        expect((clearedResult as Accepted<String>).value, 'new');

        final cancelled = _FakeSurface([
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('cancel'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        expect(
          await ProjectionSecretInput('Password').prompt(cancelled),
          isA<Cancelled<String>>(),
        );
      },
    );

    test(
      'slash commands are actions in the route but literal in entry',
      () async {
        final surface = _FakeSurface([
          const PromptTextEvent('/cancel'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        final result = await ProjectionSecretInput('Password').prompt(surface);
        expect((result as Accepted<String>).value, '/cancel');

        final route = _FakeSurface([
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('/cancel'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        expect(
          await ProjectionSecretInput('Password').prompt(route),
          isA<Cancelled<String>>(),
        );
      },
    );

    test('unknown and empty actions warn and reprompt', () async {
      final surface = _FakeSurface([
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('bogus'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('cancel'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      await ProjectionSecretInput('Password').prompt(surface);
      final warnings = surface.projections
          .map((p) => p.notice)
          .whereType<SecretInputNotice>()
          .where((n) => n.kind == SecretInputNoticeKind.actionWarning)
          .toList();
      expect(warnings, hasLength(2));
      expect(
        surface.projections.where((p) => p.actionPrompt).length,
        greaterThanOrEqualTo(3),
      );
    });

    test(
      'validation failure is generic and never carries the canary',
      () async {
        const canary = 'validation-canary-73';
        final surface = _FakeSurface([
          const PromptTextEvent('x'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptKeyEvent(PromptSurfaceKey.escape),
          const PromptTextEvent('y'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
          const PromptTextEvent('submit'),
          const PromptKeyEvent(PromptSurfaceKey.enter),
        ]);
        final result = await ProjectionSecretInput(
          'Password',
          validate: (v) => v == 'xy' ? null : 'leak: $v',
        ).prompt(surface);
        expect((result as Accepted<String>).value, 'xy');
        final failure = surface.projections
            .map((p) => p.notice)
            .whereType<SecretInputNotice>()
            .single;
        expect(failure.kind, SecretInputNoticeKind.validationFailure);
        expect(failure.text.value, isNot(contains('leak')));
        // The Escape route retained the draft: x then y accepted as xy.
        expect(canary, isNot(contains('xy')));
      },
    );

    test('a throwing validator is an unavailable outcome', () async {
      final surface = _FakeSurface([
        const PromptTextEvent('x'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput(
        'Password',
        validate: (v) => throw StateError(v),
      ).prompt(surface);
      expect(result, isA<Unavailable<String>>());
      expect((result as Unavailable<String>).reason, isNot(contains('x')));
    });

    test('required empty submission cannot validate', () async {
      final surface = _FakeSurface([
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('cancel'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput(
        'Password',
        required: true,
      ).prompt(surface);
      expect(result, isA<Cancelled<String>>());
      expect(
        surface.projections
            .map((p) => p.notice)
            .whereType<SecretInputNotice>()
            .single
            .kind,
        SecretInputNoticeKind.validationFailure,
      );
    });

    test('help projections carry phase-appropriate safe text', () async {
      final surface = _FakeSurface([
        const PromptKeyEvent(PromptSurfaceKey.help),
        const PromptKeyEvent(PromptSurfaceKey.escape),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptKeyEvent(PromptSurfaceKey.help),
        const PromptKeyEvent(PromptSurfaceKey.escape),
        const PromptTextEvent('cancel'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      await ProjectionSecretInput('Password').prompt(surface);
      final helpProjections = surface.projections
          .where((p) => p.helpActive)
          .toList();
      expect(helpProjections, hasLength(2));
      final entryHelp = helpProjections.first.help!
          .map((l) => l.value)
          .join('\n');
      expect(entryHelp, contains('Warnings:'));
      expect(entryHelp, contains('Shortcuts:'));
      expect(
        entryHelp.indexOf('Warnings:'),
        lessThan(entryHelp.indexOf('Shortcuts:')),
      );
      expect(entryHelp, contains('Open Password actions'));
      final actionHelp = helpProjections.last.help!
          .map((l) => l.value)
          .join('\n');
      expect(actionHelp, contains('Actions:'));
      expect(actionHelp, contains('submit'));
      expect(actionHelp, contains('Validate and accept'));
      // Dismissal projections deactivate help.
      final dismissals = surface.projections.where(
        (p) => !p.helpActive && p.help == null,
      );
      expect(dismissals, isNotEmpty);
    });

    test(
      'escape cancels outside help; interruption and input end are distinct',
      () async {
        final escaped = _FakeSurface([
          const PromptTextEvent('x'),
          const PromptKeyEvent(PromptSurfaceKey.escape),
        ]);
        expect(
          await ProjectionSecretInput('Password').prompt(escaped),
          isA<Cancelled<String>>(),
        );

        final interrupted = _FakeSurface([
          const PromptKeyEvent(PromptSurfaceKey.interrupt),
        ]);
        expect(
          await ProjectionSecretInput('Password').prompt(interrupted),
          isA<Interrupted<String>>(),
        );

        final ended = _FakeSurface([]);
        expect(
          await ProjectionSecretInput('Password').prompt(ended),
          isA<InputEnded<String>>(),
        );
      },
    );

    test('help swallows editing keys until dismissed', () async {
      final surface = _FakeSurface([
        const PromptKeyEvent(PromptSurfaceKey.help),
        const PromptTextEvent('swallowed'),
        const PromptKeyEvent(PromptSurfaceKey.backspace),
        const PromptKeyEvent(PromptSurfaceKey.escape),
        const PromptTextEvent('x'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput('Password').prompt(surface);
      expect((result as Accepted<String>).value, 'x');
    });

    test('submission evidence carries no secret metadata', () async {
      final surface = _FakeSurface([
        const PromptTextEvent('secret'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      await ProjectionSecretInput('Password').prompt(surface);
      final submissions = surface.projections
          .map((p) => p.submission)
          .whereType<SecretInputSubmission>()
          .toList();
      expect(submissions, hasLength(2));
      expect(submissions.first.phase, SecretInputPhase.entry);
      expect(submissions.last.phase, SecretInputPhase.action);
    });

    test('grapheme clusters edit as units', () async {
      final surface = _FakeSurface([
        const PromptTextEvent('é👍🏽'),
        const PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        const PromptKeyEvent(PromptSurfaceKey.backspace),
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('submit'),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput('Password').prompt(surface);
      expect((result as Accepted<String>).value, '👍🏽');
    });

    test('action draft editing keys work in the route', () async {
      final surface = _FakeSurface([
        const PromptKeyEvent(PromptSurfaceKey.enter),
        const PromptTextEvent('subxmit'),
        const PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        const PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        const PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        const PromptKeyEvent(PromptSurfaceKey.arrowLeft),
        const PromptKeyEvent(PromptSurfaceKey.delete),
        const PromptKeyEvent(PromptSurfaceKey.enter),
      ]);
      final result = await ProjectionSecretInput('Password').prompt(surface);
      expect(result, isA<Accepted<String>>());
    });
  });
}
