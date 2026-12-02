import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:trelis/src/projection_tree_search.dart';
import 'package:trelis/src/prompt_result.dart';
import 'package:trelis/src/prompt_surface.dart';

/// A scripted prompt surface fed by a fixed event list. Once the list runs
/// out the surface reports input end, exactly like a closed terminal.
final class _FakeSurface implements PromptSurface {
  _FakeSurface(
    List<PromptInputEvent> events, {
    this.interaction = PromptSurfaceInteraction.rich,
  }) : _events = List.of(events);

  final List<PromptInputEvent> _events;
  final projections = <PresentationProjection>[];

  @override
  final PromptSurfaceInteraction interaction;

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (_events.isEmpty) return const PromptInputEndedEvent();
    return _events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection);
  }
}

/// A prompt surface fed live by the test, so asynchronous search responses
/// can complete while the behavior is waiting for input.
final class _LiveSurface implements PromptSurface {
  final _pending = <PromptInputEvent>[];
  final _waiting = <Completer<PromptInputEvent>>[];
  final projections = <PresentationProjection>[];

  @override
  final interaction = PromptSurfaceInteraction.linear;

  void add(PromptInputEvent event) {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete(event);
    } else {
      _pending.add(event);
    }
  }

  @override
  Future<PromptInputEvent> nextEvent() {
    if (_pending.isNotEmpty) return Future.value(_pending.removeAt(0));
    final completer = Completer<PromptInputEvent>();
    _waiting.add(completer);
    return completer.future;
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection);
  }
}

List<ProjectionTreeNode<String>> treeNodes() => [
  ProjectionTreeNode(
    'branch',
    'Branch',
    children: [ProjectionTreeNode('child', 'Child')],
    selectable: true,
  ),
  ProjectionTreeNode('blocked', 'Blocked', disabledReason: 'offline'),
  ProjectionTreeNode(
    'branchOnly',
    'Branch only',
    children: [ProjectionTreeNode('leaf', 'Leaf')],
    selectable: false,
  ),
];

const orderChoices = [
  (value: 'a', label: 'Alpha', disabledReason: null),
  (value: 'b', label: 'Beta', disabledReason: null),
  (value: 'anchor', label: 'Anchor', disabledReason: 'protected'),
];

void main() {
  group('supplemental internal prompt-surface evidence: projection tree/search behavior', () {
    test('tree rich disclosure and navigation consume decoded events without terminal facts', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.arrowRight), // expand Branch
        PromptKeyEvent(PromptSurfaceKey.arrowDown), // focus Child
        PromptKeyEvent(PromptSurfaceKey.enter),
      ]);

      final result = await ProjectionTreeSelect<String>(
        'Pick',
        treeNodes(),
      ).prompt(surface);

      expect((result as Accepted<String>).value, 'child');
      final submission = surface.projections.last as TreeProjection<String>;
      // Child is preorder reference 2 regardless of expansion state.
      expect(submission.submission?.reference, 2);
      expect(submission.submission?.accepted, isTrue);
      expect(
        surface.projections.whereType<TreeProjection<String>>().any(
          (projection) => projection.rows.any(
            (row) =>
                row.disclosure == TreeRowDisclosure.expanded &&
                row.reference == 1,
          ),
        ),
        isTrue,
        reason: 'disclosure state is semantic projection state',
      );
    });

    test('tree keeps source-stable references stable across expansion and collapse', () async {
      final surface = _FakeSurface(const [
        PromptKeyEvent(PromptSurfaceKey.arrowRight), // expand Branch
        PromptKeyEvent(PromptSurfaceKey.arrowRight), // enter first child
        PromptKeyEvent(PromptSurfaceKey.arrowLeft), // back to parent
        PromptKeyEvent(PromptSurfaceKey.arrowLeft), // collapse Branch
        PromptKeyEvent(PromptSurfaceKey.escape),
      ]);

      await ProjectionTreeSelect<String>('Pick', treeNodes()).prompt(surface);

      final frames = surface.projections.whereType<TreeProjection<String>>();
      for (final frame in frames) {
        final references = {
          for (final row in frame.rows)
            row.pathLabels.last.value: row.reference,
        };
        if (references.containsKey('Child')) expect(references['Child'], 2);
        expect(references['Blocked'], 3);
        expect(references['Branch only'], 4);
      }
      expect(frames.length, greaterThan(1));
    });

    test(
      'tree linear rejection evidence keeps reference, value and correction',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('/choose'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('3'), // blocked, disabled
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('/choose'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('1'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionTreeSelect<String>(
          'Pick',
          treeNodes(),
        ).prompt(surface);

        expect((result as Accepted<String>).value, 'branch');
        final frames = surface.projections.whereType<TreeProjection<String>>();
        expect(
          frames.any(
            (projection) =>
                projection.submission?.reference == 3 &&
                projection.submission?.accepted == false,
          ),
          isTrue,
          reason: 'a disabled node refusal is typed submission evidence',
        );
        expect(
          frames.any(
            (projection) =>
                projection.submission?.reference == 1 &&
                projection.submission?.accepted == true,
          ),
          isTrue,
        );
      },
    );

    test('order rich pickup move drop reorders while locked anchors block crossing', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent(' '), // pick up Alpha
        PromptKeyEvent(PromptSurfaceKey.arrowDown),
        PromptTextEvent(' '), // attempt drop across locked Anchor
        PromptKeyEvent(PromptSurfaceKey.enter), // drop where possible
        PromptKeyEvent(PromptSurfaceKey.enter), // submit
      ]);

      final result = await ProjectionSortableSelect<String>(
        'Order',
        orderChoices,
      ).prompt(surface);

      final accepted = (result as Accepted<List<String>>).value;
      expect(accepted.first, isNot('anchor'));
      expect(
        surface.projections.whereType<OrderProjection<String>>().any(
          (projection) =>
              projection.moving && projection.rows.any((row) => row.moving),
        ),
        isTrue,
        reason: 'the moving stage is typed projection state',
      );
      expect(
        surface.projections.whereType<OrderProjection<String>>().any(
          (projection) => projection.rows.any(
            (row) => row.reference == 3 && row.lockedReason != null,
          ),
        ),
        isTrue,
        reason: 'locked reasons stay on their source-stable reference',
      );
    });

    test(
      'order linear move validation corrects and submission preserves order',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('/move'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('9'), // no such reference
          PromptKeyEvent(PromptSurfaceKey.enter),
          // Linear rounds retain a rejected submission as the next round's
          // initial text; clear it before correcting.
          PromptKeyEvent(PromptSurfaceKey.backspace),
          PromptTextEvent('1'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('2'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('/done'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionSortableSelect<String>(
          'Order',
          orderChoices,
        ).prompt(surface);

        final value = (result as Accepted<List<String>>).value;
        expect(value, ['b', 'a', 'anchor']);
        expect(
          surface.projections.whereType<OrderProjection<String>>().any(
            (projection) => projection.occurrences.any(
              (line) =>
                  line.text == 'Enter a valid choice reference.' &&
                  line.tone == ProjectionLineTone.warning,
            ),
          ),
          isTrue,
          reason: 'a rejected reference round is typed warning evidence',
        );
        expect(
          surface.projections.lastOrNull is OrderProjection<String> &&
              (surface.projections.last as OrderProjection<String>)
                      .submission
                      ?.accepted ==
                  true,
          isTrue,
        );
      },
    );

    test(
      'search acceptance uses source-stable references across queries',
      () async {
        final surface = _FakeSurface(const [
          PromptTextEvent('ban'),
          PromptKeyEvent(PromptSurfaceKey.enter), // open results
          PromptTextEvent('2'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionSearchSelect<String>('Fruit', const [
          ProjectionSearchChoice(value: 'a', label: 'Apple'),
          ProjectionSearchChoice(value: 'b', label: 'Banana'),
          ProjectionSearchChoice(value: 'c', label: 'Cherry'),
        ]).prompt(surface);

        expect((result as Accepted<String>).value, 'b');
        final frames = surface.projections.whereType<QueryProjection<String>>();
        expect(
          frames.any(
            (projection) =>
                projection.submission?.reference == 2 &&
                projection.submission?.accepted == true,
          ),
          isTrue,
        );
      },
    );

    test('asynchronous search loading rejects acceptance until the future completes', () async {
      final surface = _LiveSurface();
      final completions =
          <String, Completer<List<ProjectionSearchChoice<String>>>>{};
      final behavior = ProjectionSearchSelect<String>('Fruit', const [
        ProjectionSearchChoice(value: 'a', label: 'Apple'),
        ProjectionSearchChoice(value: 'b', label: 'Banana'),
      ], search: (query) => (completions[query] ??= Completer()).future);

      final prompt = behavior.prompt(surface);
      await pumpEventQueue();
      surface.add(const PromptTextEvent('ban'));
      surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
      await pumpEventQueue();

      final loading = surface.projections
          .whereType<QueryProjection<String>>()
          .last;
      expect(
        loading.phase,
        QueryProjectionPhase.loading,
        reason: 'a pending non-sync future is typed asynchronous state',
      );

      // An acceptance attempt while the response is pending is refused.
      surface.add(const PromptTextEvent('2'));
      surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
      await pumpEventQueue();
      expect(
        surface.projections.whereType<QueryProjection<String>>().any(
          (projection) => projection.submission?.accepted == false,
        ),
        isTrue,
      );

      // Complete the asynchronous response out of band, then accept.
      completions['ban']!.complete(const [
        ProjectionSearchChoice(value: 'b', label: 'Banana'),
      ]);
      await pumpEventQueue();
      expect(
        surface.projections.whereType<QueryProjection<String>>().last.phase,
        QueryProjectionPhase.ready,
      );

      surface.add(const PromptTextEvent('2'));
      surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
      final result = await prompt.timeout(const Duration(seconds: 2));
      expect((result as Accepted<String>).value, 'b');
    });

    test(
      'obsolete asynchronous responses cannot be accepted after a newer query',
      () async {
        final surface = _LiveSurface();
        final requests =
            <(String, Completer<List<ProjectionSearchChoice<String>>>)>[];
        final behavior = ProjectionSearchSelect<String>(
          'Fruit',
          const [
            ProjectionSearchChoice(value: 'a', label: 'Apple'),
            ProjectionSearchChoice(value: 'b', label: 'Banana'),
          ],
          search: (query) {
            final completer = Completer<List<ProjectionSearchChoice<String>>>();
            requests.add((query, completer));
            return completer.future;
          },
        );

        final prompt = behavior.prompt(surface);
        await pumpEventQueue();
        // The opening round already fired its initial request; typing and
        // committing the query fires a second.
        expect(requests, hasLength(1));
        surface.add(const PromptTextEvent('app'));
        surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
        await pumpEventQueue();
        expect(requests, hasLength(2));
        // Re-edit the query before the response lands.
        surface.add(const PromptTextEvent('/search'));
        surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
        await pumpEventQueue();
        surface.add(const PromptTextEvent('ban'));
        surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
        await pumpEventQueue();
        expect(requests, hasLength(3));

        // The stale second response is superseded and must not install rows.
        requests[1].$2.complete(const [
          ProjectionSearchChoice(value: 'a', label: 'Apple'),
        ]);
        await pumpEventQueue();
        final current = surface.projections
            .whereType<QueryProjection<String>>()
            .last;
        expect(current.phase, isNot(QueryProjectionPhase.ready));
        expect(current.rows, isEmpty);

        requests.last.$2.complete(const [
          ProjectionSearchChoice(value: 'b', label: 'Banana'),
        ]);
        await pumpEventQueue();
        surface.add(const PromptTextEvent('2'));
        surface.add(const PromptKeyEvent(PromptSurfaceKey.enter));
        final result = await prompt.timeout(const Duration(seconds: 2));
        expect((result as Accepted<String>).value, 'b');
      },
    );

    test('autocomplete candidate acceptance is response-local evidence, not an outcome', () async {
      final surface = _FakeSurface(const [
        PromptTextEvent('ad'),
        PromptKeyEvent(PromptSurfaceKey.enter), // commit the query
        PromptTextEvent('1'), // copy first candidate into the answer
        PromptKeyEvent(PromptSurfaceKey.enter),
        PromptTextEvent('/submit'),
        PromptKeyEvent(PromptSurfaceKey.enter),
      ], interaction: PromptSurfaceInteraction.linear);

      final result = await ProjectionAutocomplete(
        'Name',
        suggestions: (query) => ['Ada', 'Adelaide'],
      ).prompt(surface);

      expect((result as Accepted<String>).value, 'Ada');
      final frames = surface.projections.whereType<QueryProjection<String>>();
      expect(
        frames.any(
          (projection) =>
              projection.candidateAcceptance?.text == 'Ada' &&
              projection.candidateAcceptance?.reference == null,
        ),
        isTrue,
        reason: 'response-local candidates never carry a source reference',
      );
      expect(
        frames.any(
          (projection) =>
              projection.submission?.accepted == true &&
              projection.submission?.value == 'Ada',
        ),
        isTrue,
      );
    });

    test(
      'autocomplete required validation rejects empty submission and recovers',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.enter), // commit an empty query
          PromptTextEvent('/submit'),
          PromptKeyEvent(PromptSurfaceKey.enter), // refused: required
          PromptTextEvent('/edit'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('Ada'),
          PromptKeyEvent(PromptSurfaceKey.enter),
          PromptTextEvent('/submit'),
          PromptKeyEvent(PromptSurfaceKey.enter),
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionAutocomplete(
          'Name',
          suggestions: (_) => const [],
          required: true,
        ).prompt(surface);

        expect((result as Accepted<String>).value, 'Ada');
        final frames = surface.projections.whereType<QueryProjection<String>>();
        expect(
          frames.any(
            (projection) =>
                projection.submission?.entry == '/submit' &&
                projection.submission?.accepted == false,
          ),
          isTrue,
          reason:
              'the refused required validation is typed submission evidence',
        );
        expect(
          frames.any(
            (projection) => projection.occurrences.any(
              (line) => line.text.contains('Required'),
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'autocomplete paste provenance makes command-shaped entry literal data',
      () async {
        final surface = _FakeSurface(const [
          PromptKeyEvent(PromptSurfaceKey.enter), // commit an empty query
          PromptTextEvent('/cancel', paste: true),
          PromptKeyEvent(PromptSurfaceKey.enter), // literal: not cancellation
          PromptTextEvent('/cancel'),
          PromptKeyEvent(PromptSurfaceKey.enter), // exact command cancels
        ], interaction: PromptSurfaceInteraction.linear);

        final result = await ProjectionAutocomplete(
          'Name',
          suggestions: (_) => const [],
        ).prompt(surface);

        expect(result, isA<Cancelled<String>>());
        final frames = surface.projections.whereType<QueryProjection<String>>();
        expect(
          frames.any(
            (projection) =>
                projection.submission?.entry == '/cancel' &&
                projection.submission?.containsPaste == true &&
                projection.submission?.isLiteral == true &&
                projection.submission?.accepted == false,
          ),
          isTrue,
          reason: 'pasted command-shaped text stays literal data',
        );
      },
    );

    test(
      'distinct cancellation interruption and input-end outcomes are preserved',
      () async {
        final cancelled = await ProjectionTreeSelect<String>(
          'Pick',
          treeNodes(),
        ).prompt(_FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.escape)]));
        expect(cancelled, isA<Cancelled<String>>());

        final interrupted =
            await ProjectionSortableSelect<String>(
              'Order',
              orderChoices,
            ).prompt(
              _FakeSurface(const [PromptKeyEvent(PromptSurfaceKey.interrupt)]),
            );
        expect(interrupted, isA<Interrupted<List<String>>>());

        final ended = await ProjectionSearchSelect<String>('Fruit', const [
          ProjectionSearchChoice(value: 'a', label: 'Apple'),
        ]).prompt(_FakeSurface(const []));
        expect(ended, isA<InputEnded<String>>());

        final autocompleteEnded = await ProjectionAutocomplete(
          'Name',
          suggestions: (_) => const [],
        ).prompt(_FakeSurface(const []));
        expect(autocompleteEnded, isA<InputEnded<String>>());
      },
    );

    test('constructor validation preserves the legacy family contracts', () {
      expect(
        () => ProjectionTreeSelect<String>('Pick', [
          ProjectionTreeNode('a', 'One'),
          ProjectionTreeNode('a', 'Duplicate identity'),
        ]),
        throwsArgumentError,
      );
      expect(
        () => ProjectionTreeSelect<String>('Pick', [
          ProjectionTreeNode('a', 'One'),
        ], defaultValue: 'missing'),
        throwsArgumentError,
      );
      expect(
        () => ProjectionTreeNode<String>('a', 'bad\nlabel'),
        throwsArgumentError,
      );
      expect(
        () => ProjectionTreeNode<String>(
          'a',
          'One',
          children: [ProjectionTreeNode('b', 'Two')],
          childrenUnavailableReason: 'offline',
        ),
        throwsArgumentError,
      );
      expect(
        () => ProjectionSortableSelect<String>('Order', [
          (value: 'a', label: 'One', disabledReason: null),
          (value: 'a', label: 'Two', disabledReason: null),
        ]),
        throwsArgumentError,
      );
      expect(
        () => ProjectionSortableSelect<String>('Order', [
          (value: 'a', label: ' ', disabledReason: null),
        ]),
        throwsArgumentError,
      );
      expect(
        () => ProjectionSearchSelect<String>('Fruit', const [
          ProjectionSearchChoice(value: 'a', label: 'Apple'),
          ProjectionSearchChoice(value: 'a', label: 'Apricot'),
        ]),
        throwsArgumentError,
      );
      expect(
        () => ProjectionSearchSelect<String>('Fruit', const [
          ProjectionSearchChoice(value: 'a', label: 'Apple'),
        ], defaultValue: 'missing'),
        throwsArgumentError,
      );
    });

    test('behavior and projection vocabulary do not import terminal ownership machinery', () {
      for (final path in [
        'lib/src/projection_tree_search.dart',
        'lib/src/prompt_surface.dart',
      ]) {
        final source = File(path).readAsStringSync();

        expect(source, isNot(contains('terminal_io.dart')), reason: path);
        expect(source, isNot(contains('text_input.dart')), reason: path);
        expect(source, isNot(contains('theme_session.dart')), reason: path);
        expect(source, isNot(contains('shared_terminal.dart')), reason: path);
        expect(source, isNot(contains('output_profile.dart')), reason: path);
      }
    });
  });
}
