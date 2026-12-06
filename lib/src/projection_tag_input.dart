/// Environment-agnostic tag collection behavior.
///
/// The immutable blueprint composes the general command-aware line editor
/// with tag collection task semantics. It consumes decoded prompt events and
/// emits immutable projections; it does not know terminal acquisition,
/// geometry, glyphs, colour or output ownership.
library;

import 'package:characters/characters.dart';

import 'formatted_values.dart';
import 'help_menu.dart';
import 'presentation.dart';
import 'projection_line_editor.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable tag-input configuration; each invocation creates its own state.
final class ProjectionTagInput {
  ProjectionTagInput(
    this.label, {
    this.style = TagStyle.kebabCase,
    this.maxLength,
    this.validate,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    if (maxLength != null && maxLength! < 0) {
      throw ArgumentError.value(maxLength, 'maxLength');
    }
    if (label.trim().isEmpty || label.runes.any((c) => c < 32 || c == 127)) {
      throw ArgumentError.value(label, 'label');
    }
  }

  final String label;
  final TagStyle style;
  final int? maxLength;
  final String? Function(String)? validate;

  /// Retained as immutable configuration for contract compatibility. The
  /// pre-migration component accepted but did not present these rows, so this
  /// migration preserves that exact behavior.
  final List<String> supplementaryHelp;

  String canonicalOf(String text) {
    final value = text
        .replaceAllMapped(
          RegExp(r'(\p{Lu})(\p{Lu}\p{Ll})', unicode: true),
          (m) => '${m[1]}-${m[2]}',
        )
        .replaceAllMapped(
          RegExp(r'([\p{Ll}\p{Nd}]\p{M}*)(\p{Lu})', unicode: true),
          (m) => '${m[1]}-${m[2]}',
        )
        .replaceAll(RegExp(r'[\s_-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '')
        .toLowerCase();
    return style == TagStyle.snakeCase ? value.replaceAll('-', '_') : value;
  }

  String get _styleName =>
      style == TagStyle.snakeCase ? 'snake_case' : 'kebab-case';

  ({String title, String guidance}) openingParts({required bool linear}) => (
    title: '$label: $_styleName tags.',
    guidance:
        'Enter adds; Ctrl+X discards the draft. ${linear ? '/done finishes.' : 'Tab then Enter finishes; Backspace focuses a tag, arrows navigate, Enter edits, Delete removes.'}${maxLength == null ? '' : ' Maximum $maxLength graphemes per canonical tag.'} '
        '${linear ? '/help opens help.' : 'F1 opens help.'}',
  );

  /// Current-stage help, exactly preserving the pre-migration component's
  /// interaction-specific wording and constraints.
  String help({required bool linear}) {
    final restrictions = <String>[
      if (maxLength != null) 'Maximum $maxLength graphemes per canonical tag.',
      if (validate != null) 'Your validator runs on each canonical tag.',
      'Duplicate tags are rejected.',
    ];
    if (linear) {
      return HelpMenu(
        title: 'TagInput',
        restrictions: restrictions,
        shortcuts: [
          HelpEntry('Enter', 'Add canonical $_styleName tag and clear draft'),
          const HelpEntry('Ctrl+X', 'Discard draft'),
        ],
        commands: const [
          HelpEntry('/list', 'List accepted tags'),
          HelpEntry('/edit', 'Edit a tag by number'),
          HelpEntry('/remove', 'Remove a tag by number'),
          HelpEntry('/done', 'Finish with accepted tags only'),
          HelpEntry('/help', 'Show this help'),
          HelpEntry('/cancel', 'Cancel prompt'),
        ],
        commandNote: standardCommandQuotingNote,
        format: ['Tags are canonicalized to $_styleName.'],
      ).render();
    }
    return HelpMenu(
      title: 'TagInput',
      restrictions: restrictions,
      shortcuts: [
        HelpEntry(
          'Enter',
          'Add canonical $_styleName tag (or edit focused tag)',
        ),
        const HelpEntry('Tab', 'Focus Finish (Enter submits with empty draft)'),
        const HelpEntry(
          'Backspace',
          'Focus last accepted tag when draft is empty',
        ),
        const HelpEntry('Left/Right', 'Move between accepted tags'),
        const HelpEntry('Delete', 'Remove focused tag'),
        const HelpEntry('Ctrl+X', 'Discard draft'),
        const HelpEntry('F1', 'Open help'),
        const HelpEntry('Escape', 'Dismiss help or cancel'),
        const HelpEntry('Ctrl+C', 'Interrupt'),
      ],
      notes: const ['Preview shows the current canonical tag.'],
    ).render();
  }

  Future<PromptResult<List<String>>> prompt(PromptSurface surface) async {
    final tags = <String>[];
    var draft = '';
    var selectingRemoval = false;
    var selectingEdit = false;
    int? editing;
    int? focused;
    var finishFocused = false;
    final linear = surface.interaction != PromptSurfaceInteraction.rich;

    void emitOpening() {
      final parts = openingParts(linear: linear);
      surface.present(
        TagInputProjection(
          label: DisplayText.from(label),
          kind: TagInputProjectionKind.opening,
          tags: tags,
          title: DisplayText.from(parts.title),
          guidance: DisplayText.from(parts.guidance),
        ),
      );
    }

    void notice(TagInputNoticeKind kind, String text) {
      surface.present(
        TagInputProjection(
          label: DisplayText.from(label),
          kind: TagInputProjectionKind.notice,
          tags: tags,
          notice: TagInputNotice(kind, DisplayText.from(text)),
        ),
      );
    }

    void listEntry(int index) {
      surface.present(
        TagInputProjection(
          label: DisplayText.from(label),
          kind: TagInputProjectionKind.listEntry,
          tags: tags,
          tagIndex: index,
        ),
      );
    }

    ProjectionLineEditInterception? intercept(
      PromptInputEvent event,
      String text,
    ) {
      bool controlX() =>
          event is PromptGestureEvent &&
          event.key.toUpperCase() == 'X' &&
          event.modifiers.contains(PromptKeyModifier.control);
      if (controlX() && text.isNotEmpty) {
        return const ProjectionLineEditInterception.finish('discard-draft');
      }
      if (surface.interaction != PromptSurfaceInteraction.rich) return null;
      if (event is! PromptKeyEvent) {
        finishFocused = false;
        return null;
      }
      final key = event.key;
      if (key == PromptSurfaceKey.tab) {
        finishFocused = true;
        notice(
          TagInputNoticeKind.finishFocused,
          'Finish focused; Enter submits.',
        );
        return const ProjectionLineEditInterception.handled();
      }
      if (finishFocused && key == PromptSurfaceKey.enter) {
        if (text.isNotEmpty) {
          notice(
            TagInputNoticeKind.finishBlocked,
            'Add the draft or press Ctrl+X to discard it before finishing.',
          );
          finishFocused = false;
          return const ProjectionLineEditInterception.handled();
        }
        return const ProjectionLineEditInterception.finish('finish');
      }
      if (key == PromptSurfaceKey.backspace) {
        if (text.isEmpty && tags.isNotEmpty) {
          focused ??= tags.length - 1;
          notice(TagInputNoticeKind.focused, 'Focused: ${tags[focused!]}');
          return const ProjectionLineEditInterception.handled();
        }
      }
      if (text.isEmpty &&
          focused != null &&
          (key == PromptSurfaceKey.arrowLeft ||
              key == PromptSurfaceKey.arrowRight)) {
        focused = (focused! + (key == PromptSurfaceKey.arrowLeft ? -1 : 1))
            .clamp(0, tags.length - 1);
        notice(TagInputNoticeKind.focused, 'Focused: ${tags[focused!]}');
        return const ProjectionLineEditInterception.handled();
      }
      if (key == PromptSurfaceKey.enter && text.isEmpty && focused != null) {
        return const ProjectionLineEditInterception.finish('edit-focused');
      }
      if (key == PromptSurfaceKey.delete && text.isEmpty && focused != null) {
        final removed = tags.removeAt(focused!);
        focused = null;
        notice(TagInputNoticeKind.removed, 'Removed: $removed');
        return const ProjectionLineEditInterception.handled();
      }
      finishFocused = false;
      return null;
    }

    emitOpening();
    while (true) {
      final editor = ProjectionLineEditor(
        '',
        initialValue: draft,
        extraCommands: const {'/done', '/list', '/edit', '/remove'},
        richHelp: () => help(linear: false),
        linearHelp: () => help(linear: true),
        preview: surface.interaction == PromptSurfaceInteraction.rich
            ? (text) => TextInputPreview(
                rows: [DisplayText.from('Preview: ${canonicalOf(text)}')],
                unavailable: false,
              )
            : null,
        intercept: intercept,
      );
      final result = await editor.edit(surface);
      if (result.action == ProjectionLineEditAction.cancel) {
        return Cancelled();
      }
      if (result.action == ProjectionLineEditAction.interrupt) {
        return Interrupted();
      }
      if (result.action == ProjectionLineEditAction.custom &&
          result.customAction == 'finish') {
        return Accepted(List.unmodifiable(tags));
      }
      if (result.action == ProjectionLineEditAction.custom &&
          result.customAction == 'discard-draft') {
        draft = '';
        editing = null;
        finishFocused = false;
        notice(TagInputNoticeKind.draftDiscarded, 'Draft discarded.');
        continue;
      }
      if (result.action == ProjectionLineEditAction.custom &&
          result.customAction == 'edit-focused') {
        editing = focused;
        draft = tags[editing!];
        notice(TagInputNoticeKind.editing, 'Editing: $draft');
        focused = null;
        continue;
      }
      if (result.action != ProjectionLineEditAction.submit &&
          result.action != ProjectionLineEditAction.command) {
        return InputEnded();
      }
      if (selectingRemoval || selectingEdit) {
        final index = int.tryParse(result.value);
        if (index == null || index < 1 || index > tags.length) {
          notice(
            TagInputNoticeKind.invalidSelection,
            'Select a listed tag number.',
          );
          continue;
        }
        if (selectingRemoval) {
          final removed = tags.removeAt(index - 1);
          selectingRemoval = false;
          notice(TagInputNoticeKind.removed, 'Removed: $removed');
        } else {
          editing = index - 1;
          draft = tags[editing];
          selectingEdit = false;
        }
        continue;
      }
      if (result.action == ProjectionLineEditAction.command &&
          result.value == '/done') {
        return Accepted(List.unmodifiable(tags));
      }
      if (result.action == ProjectionLineEditAction.command &&
          (result.value == '/list' ||
              result.value == '/remove' ||
              result.value == '/edit')) {
        for (var i = 0; i < tags.length; i++) {
          listEntry(i);
        }
        if (result.value == '/remove' && tags.isNotEmpty) {
          selectingRemoval = true;
          notice(
            TagInputNoticeKind.selectionPrompt,
            'Enter the number of the tag to remove.',
          );
        } else if (result.value == '/edit' && tags.isNotEmpty) {
          selectingEdit = true;
          notice(
            TagInputNoticeKind.selectionPrompt,
            'Enter the number of the tag to edit.',
          );
        }
        continue;
      }
      if (RegExp(
        r'[^\p{L}\p{M}\p{N}\s_-]',
        unicode: true,
      ).hasMatch(result.value)) {
        notice(
          TagInputNoticeKind.unsupportedPunctuation,
          'Unsupported punctuation; edit the draft.',
        );
        draft = result.value;
        continue;
      }
      if (!RegExp(
        r'^(?:[\p{L}\p{Nd}]\p{M}*|[\s_-])*$',
        unicode: true,
      ).hasMatch(result.value)) {
        notice(
          TagInputNoticeKind.invalidCombiningMark,
          'Combining marks must follow a letter or digit; edit the draft.',
        );
        draft = result.value;
        continue;
      }
      final value = canonicalOf(result.value);
      if (value.isEmpty) {
        notice(
          TagInputNoticeKind.emptyTag,
          'Enter a tag, or use Finish (/done).',
        );
        draft = result.value;
        continue;
      }
      final canonical = style == TagStyle.snakeCase
          ? value.replaceAll('-', '_')
          : value;
      if (maxLength != null && canonical.characters.length > maxLength!) {
        notice(
          TagInputNoticeKind.tooLong,
          'Maximum $maxLength graphemes; edit the draft.',
        );
        draft = result.value;
        continue;
      }
      final validationError = validate?.call(canonical);
      if (validationError != null) {
        notice(TagInputNoticeKind.validationFailure, validationError);
        draft = result.value;
        continue;
      }
      if (tags.asMap().entries.any(
        (entry) => entry.key != editing && entry.value == canonical,
      )) {
        notice(TagInputNoticeKind.duplicate, 'Duplicate tag; edit the draft.');
        draft = result.value;
        continue;
      }
      if (editing == null) {
        tags.add(canonical);
      } else {
        tags[editing] = canonical;
        editing = null;
      }
      draft = '';
      notice(TagInputNoticeKind.added, 'Added: $canonical');
    }
  }
}
