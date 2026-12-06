import 'package:test/test.dart';
import 'package:trelis/src/projection_boolean.dart';
import 'package:trelis/src/projection_choice.dart';
import 'package:trelis/src/projection_multiline.dart';
import 'package:trelis/src/projection_text_input.dart';
import 'package:trelis/src/projection_time_input.dart';
import 'package:trelis/src/projection_tree_search.dart';
import 'package:trelis/src/prompt_surface.dart';

final class _RecordingSurface implements PromptSurface {
  _RecordingSurface(this.interaction, List<PromptInputEvent> events)
    : events = List<PromptInputEvent>.of(events);

  @override
  final PromptSurfaceInteraction interaction;
  final List<PromptInputEvent> events;
  final projections = <PresentationProjection>[];

  @override
  Future<PromptInputEvent> nextEvent() async {
    if (events.isEmpty) return const PromptInputEndedEvent();
    return events.removeAt(0);
  }

  @override
  void present(PresentationProjection projection) {
    projections.add(projection);
  }
}

const _f1AndCancel = <PromptInputEvent>[
  PromptKeyEvent(PromptSurfaceKey.help),
  PromptKeyEvent(PromptSurfaceKey.escape),
  PromptKeyEvent(PromptSurfaceKey.escape),
];

const _slashHelpAndCancel = <PromptInputEvent>[
  PromptTextEvent('/help'),
  PromptKeyEvent(PromptSurfaceKey.enter),
  PromptKeyEvent(PromptSurfaceKey.escape),
];

String _linesOf(List<dynamic> lines) =>
    lines.map((line) => (line as dynamic).value as String).join('\n');

void main() {
  group('Batch 1 structured help menus', () {
    test(
      'TextInput linear F1 matches /help and puts Restrictions first',
      () async {
        final f1Surface = _RecordingSurface(
          PromptSurfaceInteraction.linear,
          _f1AndCancel,
        );
        await ProjectionTextInput(
          'Name',
          required: true,
          maxLength: 10,
        ).prompt(f1Surface);
        final f1Help = _linesOf(
          f1Surface.projections
              .whereType<TextInputProjection>()
              .firstWhere((p) => p.helpActive)
              .help!,
        );

        final cmdSurface = _RecordingSurface(
          PromptSurfaceInteraction.linear,
          _slashHelpAndCancel,
        );
        await ProjectionTextInput(
          'Name',
          required: true,
          maxLength: 10,
        ).prompt(cmdSurface);
        final cmdHelp = _linesOf(
          cmdSurface.projections
              .whereType<TextInputProjection>()
              .firstWhere((p) => p.help != null)
              .help!,
        );

        expect(f1Help, equals(cmdHelp));
        expect(f1Help, contains('Restrictions:'));
        expect(f1Help, contains('Commands:'));
        expect(f1Help, isNot(contains('\n\n')));
        expect(
          f1Help.indexOf('Restrictions:'),
          lessThan(f1Help.indexOf('Commands:')),
        );
      },
    );

    test(
      'Boolean linear F1 matches /help and puts Restrictions first',
      () async {
        final f1Surface = _RecordingSurface(
          PromptSurfaceInteraction.linear,
          _f1AndCancel,
        );
        await ProjectionBoolean(
          'Continue',
          kind: BooleanProjectionKind.confirm,
          initialValue: true,
        ).prompt(f1Surface);
        final f1Help = _linesOf(
          f1Surface.projections
              .whereType<BooleanProjection>()
              .firstWhere((p) => p.helpActive)
              .help!,
        );

        final cmdSurface = _RecordingSurface(
          PromptSurfaceInteraction.linear,
          _slashHelpAndCancel,
        );
        await ProjectionBoolean(
          'Continue',
          kind: BooleanProjectionKind.confirm,
          initialValue: true,
        ).prompt(cmdSurface);
        final cmdHelp = _linesOf(
          cmdSurface.projections
              .whereType<BooleanProjection>()
              .firstWhere((p) => p.transcriptHelp != null)
              .transcriptHelp!,
        );

        expect(f1Help, equals(cmdHelp));
        expect(f1Help, contains('Commands:'));
        expect(f1Help, contains('Format:'));
        expect(f1Help, isNot(contains('\n\n')));
      },
    );

    test('Multiline linear F1 matches /help', () async {
      final f1Surface = _RecordingSurface(
        PromptSurfaceInteraction.linear,
        _f1AndCancel,
      );
      await ProjectionMultiline('Notes', required: true).prompt(f1Surface);
      final f1Help = _linesOf(
        f1Surface.projections
            .whereType<MultilineProjection>()
            .firstWhere((p) => p.helpActive)
            .help!,
      );

      expect(f1Help, contains('Restrictions:'));
      expect(f1Help, contains('Commands:'));
      expect(f1Help, contains('/done'));
      expect(f1Help, isNot(contains('\n\n')));
    });
  });

  group('Batch 2 structured help menus', () {
    test('Select & MultiSelect put Restrictions before Shortcuts/Commands and linear F1 matches /help', () async {
      final choices = [
        (value: 'a', label: 'Alpha', disabledReason: null),
        (value: 'b', label: 'Beta', disabledReason: 'locked'),
      ];
      final richSelect = _RecordingSurface(
        PromptSurfaceInteraction.rich,
        _f1AndCancel,
      );
      await ProjectionSingleChoice<String>(
        'Pick',
        choices,
        kind: ChoiceProjectionKind.select,
      ).prompt(richSelect);
      final richText = _linesOf(
        richSelect.projections
            .whereType<ChoiceProjection<String>>()
            .firstWhere((p) => p.helpActive)
            .help!,
      );
      expect(richText, contains('Restrictions:'));
      expect(richText, contains('Shortcuts:'));
      expect(
        richText.indexOf('Restrictions:'),
        lessThan(richText.indexOf('Shortcuts:')),
      );
      expect(richText, isNot(contains('\n\n')));

      final f1Multi = _RecordingSurface(
        PromptSurfaceInteraction.linear,
        _f1AndCancel,
      );
      await ProjectionMultiSelect<String>(
        'Pick',
        choices,
        min: 1,
        max: 2,
      ).prompt(f1Multi);
      final f1Text = _linesOf(
        f1Multi.projections
            .whereType<ChoiceProjection<String>>()
            .firstWhere((p) => p.helpActive)
            .help!,
      );

      final cmdMulti = _RecordingSurface(
        PromptSurfaceInteraction.linear,
        _slashHelpAndCancel,
      );
      await ProjectionMultiSelect<String>(
        'Pick',
        choices,
        min: 1,
        max: 2,
      ).prompt(cmdMulti);
      final cmdText = _linesOf(
        cmdMulti.projections
            .whereType<ChoiceProjection<String>>()
            .firstWhere((p) => p.transcriptHelp != null)
            .transcriptHelp!,
      );

      expect(f1Text, equals(cmdText));
      expect(f1Text, contains('Restrictions:'));
      expect(f1Text, contains('Commands:'));
      expect(f1Text, isNot(contains('Exact commands:')));
      expect(
        f1Text.indexOf('Restrictions:'),
        lessThan(f1Text.indexOf('Commands:')),
      );
    });

    test(
      'TreeSelect, SortableSelect, and Autocomplete emit structured help',
      () async {
        final treeSurface = _RecordingSurface(
          PromptSurfaceInteraction.linear,
          _f1AndCancel,
        );
        await ProjectionTreeSelect<String>('Node', [
          ProjectionTreeNode('a', 'Alpha', disabledReason: 'read-only'),
        ]).prompt(treeSurface);
        final treeHelp = _linesOf(
          treeSurface.projections
              .whereType<TreeProjection<String>>()
              .firstWhere((p) => p.helpActive)
              .help!,
        );
        expect(treeHelp, contains('Restrictions:'));
        expect(treeHelp, contains('Commands:'));
        expect(treeHelp, contains('/open'));
        expect(
          treeHelp.indexOf('Restrictions:'),
          lessThan(treeHelp.indexOf('Commands:')),
        );

        final orderSurface = _RecordingSurface(
          PromptSurfaceInteraction.linear,
          _f1AndCancel,
        );
        await ProjectionSortableSelect<String>('Order', const [
          (value: 'a', label: 'Alpha', disabledReason: 'pinned'),
          (value: 'b', label: 'Beta', disabledReason: null),
        ]).prompt(orderSurface);
        final orderHelp = _linesOf(
          orderSurface.projections
              .whereType<OrderProjection<String>>()
              .firstWhere((p) => p.helpActive)
              .help!,
        );
        expect(orderHelp, contains('Restrictions:'));
        expect(orderHelp, contains('Commands:'));
        expect(orderHelp, contains('/move'));
        expect(
          orderHelp.indexOf('Restrictions:'),
          lessThan(orderHelp.indexOf('Commands:')),
        );

        final autoSurface = _RecordingSurface(
          PromptSurfaceInteraction.rich,
          _f1AndCancel,
        );
        await ProjectionAutocomplete(
          'Name',
          suggestions: (_) => const ['Ada'],
          maxLength: 5,
        ).prompt(autoSurface);
        final autoHelp = _linesOf(
          autoSurface.projections
              .whereType<QueryProjection>()
              .firstWhere((p) => p.helpActive)
              .help!,
        );
        expect(autoHelp, contains('Warnings:'));
        expect(autoHelp, contains('Restrictions:'));
        expect(autoHelp, contains('Shortcuts:'));
        expect(
          autoHelp.indexOf('Warnings:'),
          lessThan(autoHelp.indexOf('Shortcuts:')),
        );
      },
    );
  });

  group('TimeInput linear F1 parity', () {
    test('TimeInput linear F1 matches /help and puts Warnings first', () async {
      final f1Surface = _RecordingSurface(
        PromptSurfaceInteraction.linear,
        _f1AndCancel,
      );
      await ProjectionTimeInput('Departure').prompt(f1Surface);
      final f1Help = _linesOf(
        f1Surface.projections
            .whereType<TimeInputProjection>()
            .firstWhere((p) => p.helpActive)
            .help!,
      );

      final cmdSurface = _RecordingSurface(
        PromptSurfaceInteraction.linear,
        _slashHelpAndCancel,
      );
      await ProjectionTimeInput('Departure').prompt(cmdSurface);
      final cmdHelp = _linesOf(
        cmdSurface.projections
            .whereType<TimeInputProjection>()
            .firstWhere((p) => p.help != null)
            .help!,
      );

      expect(f1Help, equals(cmdHelp));
      expect(f1Help, contains('Warnings:'));
      expect(f1Help, contains('Commands:'));
      expect(
        f1Help.indexOf('Warnings:'),
        lessThan(f1Help.indexOf('Commands:')),
      );
    });
  });
}
