/// Environment-agnostic CronInput behavior for the projection migration.
///
/// This library receives decoded input through a prompt surface and submits
/// immutable projections. It does not know how input was acquired, how output
/// is written, which terminal capabilities were detected, or how the frame is
/// measured, placed or coloured. It owns the cron workflow: field-cell entry,
/// command-aware line entry, validation, preview/review transitions, help
/// content, cancellation, interruption, EOF and acceptance semantics.
library;

import 'dart:async';

import 'package:characters/characters.dart';

import 'cron_domain.dart';
import 'cron_field_cells.dart';
import 'help_menu.dart';
import 'presentation.dart';
import 'prompt_result.dart';
import 'prompt_surface.dart';

/// Immutable CronInput configuration; each invocation creates its own state.
final class ProjectionCronInput {
  ProjectionCronInput(
    this.label, {
    required this.profile,
    this.initialValue = '',
    this.preview,
    List<String> supplementaryHelp = const [],
  }) : supplementaryHelp = List.unmodifiable(supplementaryHelp) {
    initialFieldCells = cronInitialFieldCells(profile, initialValue);
    initialDraft = initialFieldCells.every((cell) => cell.isEmpty)
        ? ''
        : cronAssembleExpression(profile, initialFieldCells);
  }

  final String label;
  final CronProfile profile;
  final String initialValue;
  final CronPreviewConfig? preview;
  final List<String> supplementaryHelp;

  /// Initial field-cell drafts split from [initialValue]; every prompt run
  /// resets the cells to these values.
  late final List<String> initialFieldCells;

  /// The single-space-joined initial draft seeded into each line entry.
  late final String initialDraft;

  static const maxExpressionLength = cronMaxExpressionLength;

  String get _fieldShape => profile == CronProfile.unix
      ? 'five fields: minute hour day-of-month month day-of-week'
      : 'six fields: second minute hour day-of-month month day-of-week, plus an optional seventh year field (1970-2199)';

  String get _fieldMap => cronFieldCells(profile)
      .map(
        (cell) =>
            '${cell.position}. ${cell.name} (${cell.rangeCue}'
            '${cell.optional ? ', optional' : ''})',
      )
      .join('; ');

  String get _dayRules => profile == CronProfile.unix
      ? 'Day rule (unix): when neither day-of-month nor day-of-week begins '
            'with *, a day matches when either field matches (OR); when '
            'either begins with * — even a stepped wildcard such as */2 — '
            'both day conditions must hold.'
      : 'Day rule (quartz): quartz requires ? in exactly one of '
            'day-of-month and day-of-week (not both and not neither); the '
            'other carries the day constraint.';

  String get _stagePreviewNote =>
      preview == null ? _unconfiguredPreviewNote : _previewNote;

  String get _syntaxNote => profile == CronProfile.unix
      ? 'Fields accept *, a number, an a-b range, an a,b list, a /n step, and JAN-DEC or SUN-SAT names; 0 and 7 both select Sunday, and a stepped wildcard day still pairs with the weekday field.'
      : 'Fields accept *, a number, an a-b range, an a,b list, a /n step and names; exactly one of day-of-month and day-of-week must be ?, and L, LW, L-n, nW, nth-weekday # and weekday L keep their documented meaning.';

  String get _limitNote =>
      'A valid expression is at most $maxExpressionLength UTF-16 code units, carries no leading or trailing space, and is validated for the selected profile before review; a rejected draft stays available for correction and later submission.';

  String get _acceptanceNote =>
      'A valid expression is at most $maxExpressionLength UTF-16 code units, carries no leading or trailing space, and is validated for the selected profile before acceptance; a rejected draft stays available for correction and later submission.';

  String get _unconfiguredPreviewNote =>
      'No matching preview is configured, so a valid expression is accepted when it is submitted.';

  String get _previewNote {
    final config = preview;
    if (config == null) {
      return 'No matching preview is configured, so review covers only the expression and its declared profile.';
    }
    return 'The matching preview is a bounded set of matching civil instants for zone ${config.zone} between ${config.start.toIso8601String()} and ${config.end.toIso8601String()}, limited to ${config.count} instants, a work budget of ${config.budget} candidates and a provider timeout of ${config.providerTimeout}, interpreted from the qualified provider snapshot. It is a matching preview, not scheduler execution: it does not promise that a job runs then, gaps are skipped and folds are included.';
  }

  String entryHelp({required bool linear}) => HelpMenu(
    title: 'CronInput — Entering expression',
    warnings: [_previewNote],
    restrictions: [_limitNote, _dayRules],
    shortcuts: linear
        ? const []
        : const [
            HelpEntry('Left/Right', 'Move caret'),
            HelpEntry('Home/End', 'Jump to line start / end'),
            HelpEntry('Backspace/Delete', 'Erase character'),
            HelpEntry('Enter', 'Review draft'),
            HelpEntry('F1', 'Open help'),
            HelpEntry('Escape', 'Dismiss help or cancel'),
            HelpEntry('Ctrl+C', 'Interrupt'),
          ],
    commands: linear ? standardLinearCommands : const [],
    commandNote: linear ? standardCommandQuotingNote : null,
    format: [
      'Profile: ${profile.name} ($_fieldShape).',
      'Field order: $_fieldMap.',
      _syntaxNote,
      if (linear) 'Type the expression and press Enter to review it.',
    ],
    notes: supplementaryHelp,
  ).render();

  String submitHelp({required bool linear}) => HelpMenu(
    title: 'CronInput — Entering expression',
    warnings: [_unconfiguredPreviewNote],
    restrictions: [_acceptanceNote, _dayRules],
    shortcuts: linear
        ? const []
        : const [
            HelpEntry('Left/Right', 'Move caret'),
            HelpEntry('Home/End', 'Jump to line start / end'),
            HelpEntry('Backspace/Delete', 'Erase character'),
            HelpEntry('Enter', 'Submit expression'),
            HelpEntry('F1', 'Open help'),
            HelpEntry('Escape', 'Dismiss help or cancel'),
            HelpEntry('Ctrl+C', 'Interrupt'),
          ],
    commands: linear ? standardLinearCommands : const [],
    commandNote: linear ? standardCommandQuotingNote : null,
    format: [
      'Profile: ${profile.name} ($_fieldShape).',
      'Field order: $_fieldMap.',
      _syntaxNote,
      if (linear) 'Type the complete space-separated expression and press Enter to submit.',
    ],
    notes: supplementaryHelp,
  ).render();

  String reviewHelp({required bool linear}) => HelpMenu(
    title: 'CronInput — Reviewing expression',
    warnings: [_previewNote],
    restrictions: [
      _dayRules,
      if (linear) 'A /cancel during a preview stops only that preview; a second /cancel ends the prompt.',
    ],
    shortcuts: linear
        ? const [
            HelpEntry('Escape', 'Return to expression'),
            HelpEntry('Ctrl+C', 'Interrupt'),
          ]
        : const [
            HelpEntry(
              'Tab / Shift+Tab',
              'Change focused action (Edit, Preview, Submit)',
            ),
            HelpEntry('Enter', 'Activate focused action'),
            HelpEntry('F1', 'Open help'),
            HelpEntry('Escape', 'Dismiss help or return to expression'),
            HelpEntry('Ctrl+C', 'Interrupt preview or prompt'),
          ],
    commands: linear
        ? const [
            HelpEntry('/preview', 'Compute bounded matching preview'),
            HelpEntry('/submit', 'Accept retained expression'),
            HelpEntry('/help', 'Show this help'),
            HelpEntry('/cancel', 'Cancel preview or prompt'),
          ]
        : const [],
    commandNote: linear ? shortCommandQuotingNote : null,
    format: [
      'Profile: ${profile.name} ($_fieldShape).',
      'Field order: $_fieldMap.',
      _syntaxNote,
    ],
    notes: supplementaryHelp,
  ).render();

  bool _valid(String value) => cronExpressionError(profile, value) == null;

  bool _cellActive(int index, List<String> cells) =>
      profile != CronProfile.quartz || index < 6 || cells[index].isNotEmpty;

  int _cellLimit(List<String> cells, int index) {
    var others = 0;
    var activeOthers = 0;
    for (var j = 0; j < cells.length; j++) {
      if (j == index || !_cellActive(j, cells)) continue;
      others += cells[j].length;
      activeOthers++;
    }
    final active = activeOthers + 1;
    return cronMaxExpressionLength - others - (active - 1);
  }

  String _cellAccepted(CronFieldCell cell) {
    const core = '*, a number, an a-b range, an a,b list or a /n step';
    return switch ((profile, cell.index)) {
      (CronProfile.unix, 3) => '$core, or JAN-DEC names (any letter case)',
      (CronProfile.unix, 4) =>
        '$core, or SUN-SAT names (any letter case); 0 and 7 are Sunday',
      (CronProfile.quartz, 3) =>
        '?, L, LW, L-n, L-nW or nW day specials, or a standard field: '
            '$core within 1-31',
      (CronProfile.quartz, 4) => '$core, or JAN-DEC names (any letter case)',
      (CronProfile.quartz, 5) =>
        '?, L, dL or d#n weekday specials, or a standard field: '
            '$core or SUN-SAT names within 1-7',
      (CronProfile.quartz, 6) =>
        '$core within 1970-2199; leave the cell blank to omit the '
            'seventh field',
      _ => '$core within ${cell.rangeCue}',
    };
  }

  String cellHelp(CronFieldCell cell) => HelpMenu(
    title:
        'CronInput — Editing ${cell.name} field cell ${cell.position}/${cell.total}',
    warnings: [_stagePreviewNote],
    restrictions: [
      _limitNote,
      _dayRules,
      if (cell.optional)
        'This cell is optional: leave it blank to omit the seventh field.',
    ],
    shortcuts: [
      const HelpEntry('Tab / Shift+Tab', 'Move between field cells'),
      HelpEntry(
        'Enter',
        preview == null
            ? 'Validate and submit whole draft'
            : 'Validate whole draft and open review',
      ),
      const HelpEntry('F1', 'Open help'),
      const HelpEntry('Escape', 'Dismiss help first, then cancel'),
      const HelpEntry('Ctrl+C', 'Interrupt'),
    ],
    format: [
      'Profile: ${profile.name} ($_fieldShape).',
      'Bounds: ${cell.rangeCue}. Accepted input: ${_cellAccepted(cell)}.',
      'Field order: $_fieldMap.',
      _syntaxNote,
    ],
    notes: supplementaryHelp,
  ).render();

  /// Classifies an identified paste payload for the rich field-cell stage,
  /// exactly as the legacy field-cell contract requires.
  ({String? notice, List<String>? cells, int focus}) fieldCellPaste(
    String payload,
    List<String> cells,
    int index,
    String cellText,
  ) {
    final hasWhitespace =
        payload.contains(' ') ||
        payload.contains('\t') ||
        payload.contains('\n') ||
        payload.contains('\r');
    if (!hasWhitespace) {
      final probe = List<String>.of(cells)..[index] = cellText;
      if (cronActiveCells(profile, probe).join(' ').length + payload.length >
          cronMaxExpressionLength) {
        return (
          notice:
              'Paste rejected: the assembled expression would exceed '
              '$cronMaxExpressionLength UTF-16 code units.',
          cells: null,
          focus: index,
        );
      }
      return (notice: null, cells: null, focus: index);
    }
    if (payload.runes.any((r) => r < 32 || r == 127) ||
        payload.trim() != payload) {
      return (
        notice:
            'Paste rejected: a multi-field paste must be single-line text '
            'with no control characters and no leading or trailing '
            'whitespace.',
        cells: null,
        focus: index,
      );
    }
    final tokens = payload.split(RegExp(r' +'));
    final schema = cronFieldCells(profile);
    final validCount = profile == CronProfile.unix
        ? tokens.length == schema.length
        : tokens.length == 6 || tokens.length == schema.length;
    if (!validCount) {
      return (
        notice:
            'Paste rejected: the ${profile.name} profile takes '
            '${profile == CronProfile.unix ? 'exactly 5' : '6 or 7'} '
            'space-separated fields; got ${tokens.length}.',
        cells: null,
        focus: index,
      );
    }
    final distributed = List<String>.of(tokens);
    if (profile == CronProfile.quartz && tokens.length == 6) {
      distributed.add('');
    }
    if (distributed.join(' ').length > cronMaxExpressionLength) {
      return (
        notice:
            'Paste rejected: the assembled expression would exceed '
            '$cronMaxExpressionLength UTF-16 code units.',
        cells: null,
        focus: index,
      );
    }
    return (notice: null, cells: distributed, focus: tokens.length - 1);
  }

  /// The schema presentation facts the renderer needs; measurement, glyphs
  /// and placement stay across the seam.
  List<CronCellPresentation> get cellPresentation => [
    for (final cell in cronFieldCells(profile))
      CronCellPresentation(
        name: cell.name,
        position: cell.position,
        total: cell.total,
        rangeCue: cell.rangeCue,
        optional: cell.optional,
      ),
  ];

  Future<PromptResult<CronExpression>> prompt(PromptSurface surface) async {
    final linear = surface.interaction != PromptSurfaceInteraction.rich;
    final events = _CronEventQueue(surface)..start();
    try {
      if (preview == null) {
        if (linear) {
          return await _textEntry(surface, events, linear: linear);
        }
        // Rich interaction uses the field-cell editor even when no matching
        // preview is configured; a valid draft is accepted directly rather
        // than passing through a review stage.
        return await _fieldCells(
              surface,
              events,
              cronFieldCells(profile),
              List<String>.of(initialFieldCells),
            ) ??
            InputEnded();
      }
      if (linear) {
        return await _linearWorkflow(surface, events);
      }
      return await _richWorkflow(surface, events);
    } finally {
      events.close();
    }
  }

  // -------------------------------------------------------------------
  // Linear command-aware line editor: the shared editor's sequential
  // contract over decoded events. One projection per echo or notice
  // occurrence the legacy editor produced.
  // -------------------------------------------------------------------

  Future<({String action, String value})> _lineEditor(
    PromptSurface surface,
    _CronEventQueue events,
    String initial, {
    required CronProjectionStage stage,
    String? reviewDraft,
    int? maxLength,
    bool exemptCommandsFromLimit = false,
    bool clearHelpCommand = false,
    Set<String> extraCommands = const {},
    String? helpText,
    String? linearHelpText,
  }) async {
    var chars = initial.characters.toList();
    var pos = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    var synthetic = -1;
    if (initial == '/cancel' ||
        initial == '/help' ||
        extraCommands.contains(initial) ||
        initial.startsWith('\\')) {
      chars.insert(0, '\\');
      provenance.insert(0, false);
      pos++;
      synthetic = 0;
    }
    var help = false;

    void emit({String? notice, CronNoticeKind? kind, String? helpTranscript}) {
      surface.present(
        CronProjection(
          label: DisplayText.from(label),
          stage: stage,
          reviewDraft: reviewDraft,
          lineText: chars.join(),
          lineCaret: pos,
          lineLength: chars.length,
          lineContainsPaste: provenance.contains(true),
          notice: notice,
          noticeKind: kind,
          helpTranscript: helpTranscript,
          helpActive: help,
          help: help
              ? [
                  for (final line in (helpText ?? '').split('\n'))
                    DisplayText.from(line),
                ]
              : null,
        ),
      );
    }

    /// Mutates the draft for one insertion, returning the rejection notice
    /// when the insertion was refused so the caller emits exactly once.
    String? insert(String data, bool isPaste) {
      final candidate = chars.take(pos).join() + data + chars.skip(pos).join();
      final count = candidate.characters.length - (synthetic >= 0 ? 1 : 0);
      final commandPrefix =
          !isPaste &&
          (exemptCommandsFromLimit || extraCommands.isNotEmpty) &&
          ({'/help', '/cancel', ...extraCommands}).any(
            (command) =>
                command.startsWith(candidate) ||
                ('\\$command').startsWith(candidate),
          );
      if (maxLength != null && count > maxLength && !commandPrefix) {
        return 'Insertion rejected: character limit is $maxLength graphemes.';
      }
      final added = data.characters.toList();
      chars.insertAll(pos, added);
      if (synthetic >= pos) synthetic += added.length;
      provenance.insertAll(pos, List<bool>.filled(added.length, isPaste));
      pos += added.length;
      // Re-segment the whole draft so fragmented input joins the cluster it
      // completes; preserve the logical caret and paste provenance.
      final caretOffset = chars.take(pos).join().length;
      final syntheticOffset = synthetic < 0
          ? -1
          : chars.take(synthetic).join().length;
      final flags = <bool>[];
      for (var i = 0; i < chars.length; i++) {
        flags.addAll(List<bool>.filled(chars[i].length, provenance[i]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      synthetic = -1;
      for (var i = 0; i < chars.length; i++) {
        final end = offset + chars[i].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = i + 1;
        if (syntheticOffset >= offset && syntheticOffset < end) synthetic = i;
        offset = end;
      }
      return null;
    }

    // The opening echo of one editing session.
    emit();
    while (true) {
      final event = await events.next();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) {
        return (action: 'eof', value: '');
      }
      if (event is PromptRejectedInputEvent) {
        emit(notice: event.reason, kind: CronNoticeKind.warning);
        continue;
      }
      if (event is PromptIgnoredInputEvent || event is PromptGestureEvent) {
        emit();
        continue;
      }
      if (event is PromptKeyEvent) {
        final key = event.key;
        if (key == PromptSurfaceKey.interrupt) {
          return (action: 'interrupt', value: '');
        }
        if (key == PromptSurfaceKey.escape) {
          if (!help) {
            // Escape is the way back: in the review stage it returns to
            // entry without accepting; in the entry stage it cancels.
            if (stage == CronProjectionStage.review) {
              return (action: 'review-edit', value: '');
            }
            return (action: 'cancel', value: '');
          }
          help = false;
          emit();
          continue;
        }
        if (key == PromptSurfaceKey.help) {
          if (help) continue;
          help = true;
          emit();
          continue;
        }
        if (help) continue;
        if (key == PromptSurfaceKey.enter) {
          var text = chars.join();
          var literal =
              synthetic >= 0 ||
              provenance.contains(true) ||
              (text.startsWith(r'\\') ||
                  (text.startsWith(r'\') &&
                      {
                        '/cancel',
                        '/help',
                        ...extraCommands,
                      }.contains(text.substring(1))));
          if (synthetic >= 0) {
            final answer = chars.toList();
            answer[synthetic] = answer[synthetic].substring(1);
            text = answer.join();
          } else if (!provenance.contains(true)) {
            if (text == '/help') {
              final componentHelp = linearHelpText ?? helpText;
              final body =
                  componentHelp ??
                  HelpMenu(
                    title: 'CronInput',
                    commands: [
                      for (final cmd in extraCommands)
                        HelpEntry(cmd, 'Run $cmd'),
                      ...standardLinearCommands,
                    ],
                    commandNote: standardCommandQuotingNote,
                  ).render();
              if (clearHelpCommand || extraCommands.isNotEmpty) {
                chars = ''.characters.toList();
                provenance = <bool>[];
                pos = 0;
                synthetic = -1;
              }
              emit(helpTranscript: body);
              continue;
            }
            if (text == '/cancel') return (action: 'cancel', value: '');
            if (extraCommands.contains(text)) {
              return (action: 'command', value: text);
            }
            if (text.startsWith(r'\\') ||
                (text.startsWith(r'\') &&
                    ({
                      '/cancel',
                      '/help',
                      ...extraCommands,
                    }.contains(text.substring(1))))) {
              text = text.substring(1);
              literal = true;
            }
          }
          if (maxLength != null && text.characters.length > maxLength) {
            emit(
              notice:
                  'Value rejected: character limit is $maxLength graphemes.',
              kind: CronNoticeKind.warning,
            );
            continue;
          }
          surface.present(
            CronProjection(
              label: DisplayText.from(label),
              stage: stage,
              reviewDraft: reviewDraft,
              lineText: chars.join(),
              lineCaret: pos,
              lineLength: chars.length,
              lineContainsPaste: provenance.contains(true),
              submission: CronSubmission(
                value: text,
                isLiteral: literal,
                containsPaste: provenance.contains(true),
              ),
            ),
          );
          return (action: 'submit', value: text);
        }
        if (key == PromptSurfaceKey.arrowLeft) {
          if (pos > 0) pos--;
        } else if (key == PromptSurfaceKey.arrowRight) {
          if (pos < chars.length) pos++;
        } else if (key == PromptSurfaceKey.home) {
          pos = 0;
        } else if (key == PromptSurfaceKey.end) {
          pos = chars.length;
        } else if (key == PromptSurfaceKey.backspace) {
          if (pos > 0) {
            pos--;
            chars.removeAt(pos);
            provenance.removeAt(pos);
            if (pos == synthetic) {
              synthetic = -1;
            } else if (pos < synthetic) {
              synthetic--;
            }
          }
        } else if (key == PromptSurfaceKey.delete) {
          if (pos < chars.length) {
            chars.removeAt(pos);
            provenance.removeAt(pos);
            if (pos == synthetic) {
              synthetic = -1;
            } else if (pos < synthetic) {
              synthetic--;
            }
          }
        }
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (help) continue;
        String? rejection;
        if (event.paste) {
          if (event.text.runes.any((r) => r < 32 || r == 127)) {
            rejection = 'Paste rejected: single-line printable text only.';
          } else {
            rejection = insert(event.text, true);
          }
        } else {
          rejection = insert(event.text, false);
        }
        emit(
          notice: rejection,
          kind: rejection == null ? null : CronNoticeKind.warning,
        );
        continue;
      }
    }
  }

  // -------------------------------------------------------------------
  // Non-preview path: the shared single-line text contract with the cron
  // dialect label, validation message and component help.
  // -------------------------------------------------------------------

  Future<PromptResult<CronExpression>> _textEntry(
    PromptSurface surface,
    _CronEventQueue events, {
    required bool linear,
  }) async {
    final textLabel =
        '$label (${profile.name} profile; expression limit $maxExpressionLength UTF-16 code units; matching preview is not configured)';
    var chars = initialDraft.characters.toList();
    var pos = chars.length;
    var provenance = List<bool>.filled(chars.length, false, growable: true);
    var helpVisible = false;
    var helpTranscriptPending = false;
    String? validation;

    void emit([CronSubmission? submission]) {
      surface.present(
        CronProjection(
          label: DisplayText.from(textLabel),
          stage: CronProjectionStage.entry,
          textContract: true,
          lineText: chars.join(),
          lineCaret: pos,
          lineLength: chars.length,
          lineContainsPaste: provenance.contains(true),
          validation: validation == null ? null : DisplayText.from(validation!),
          help: helpVisible || helpTranscriptPending
              ? [
                  for (final line in submitHelp(
                    linear: helpTranscriptPending && !helpVisible,
                  ).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
          helpActive: helpVisible,
          submission: submission,
        ),
      );
      if (!helpVisible) helpTranscriptPending = false;
    }

    void insert(String text, bool paste) {
      if (paste && text.runes.any((rune) => rune < 32 || rune == 127)) {
        validation = 'Paste rejected: single-line printable text only.';
        return;
      }
      final candidate = chars.take(pos).join() + text + chars.skip(pos).join();
      final commandPrefix =
          !paste &&
          linear &&
          {
            '/help',
            '/cancel',
            r'\/help',
            r'\/cancel',
          }.any((command) => command.startsWith(candidate));
      if (candidate.characters.length > maxExpressionLength && !commandPrefix) {
        validation =
            'Insertion rejected: character limit is $maxExpressionLength graphemes.';
        return;
      }
      final added = text.characters.toList();
      chars.insertAll(pos, added);
      provenance.insertAll(pos, List<bool>.filled(added.length, paste));
      pos += added.length;
      final caretOffset = chars.take(pos).join().length;
      final flags = <bool>[];
      for (var index = 0; index < chars.length; index++) {
        flags.addAll(List<bool>.filled(chars[index].length, provenance[index]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      for (var index = 0; index < chars.length; index++) {
        final end = offset + chars[index].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = index + 1;
        offset = end;
      }
      validation = null;
    }

    emit();
    while (true) {
      final event = await events.next();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded();
      if (event is PromptRejectedInputEvent) {
        validation = event.reason;
        emit();
        continue;
      }
      if (event is PromptIgnoredInputEvent || event is PromptGestureEvent) {
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (!helpVisible) {
          insert(event.text, event.paste);
          emit();
        }
        continue;
      }
      if (event is! PromptKeyEvent) continue;
      final key = event.key;
      if (key == PromptSurfaceKey.interrupt) return Interrupted();
      if (key == PromptSurfaceKey.escape) {
        if (helpVisible) {
          helpVisible = false;
          emit();
          continue;
        }
        return Cancelled();
      }
      if (key == PromptSurfaceKey.help) {
        if (!helpVisible) {
          helpVisible = true;
          validation = null;
          emit();
        }
        continue;
      }
      if (helpVisible) continue;
      if (key == PromptSurfaceKey.enter) {
        validation = null;
        var text = chars.join();
        var literal = provenance.contains(true);
        if (linear && !provenance.contains(true)) {
          if (text == '/help') {
            validation = null;
            helpTranscriptPending = true;
            // The cron shared-text contract clears an executed /help
            // command so it cannot leak into the retained draft.
            chars = ''.characters.toList();
            pos = 0;
            provenance = <bool>[];
            emit();
            emit();
            continue;
          }
          if (text == '/cancel') return Cancelled();
          if (text.startsWith(r'\')) {
            final unquoted = text.substring(1);
            if (unquoted == '/help' ||
                unquoted == '/cancel' ||
                unquoted.startsWith(r'\')) {
              text = unquoted;
              literal = true;
            }
          }
        }
        if (text.characters.length > maxExpressionLength) {
          validation =
              'Value rejected: character limit is $maxExpressionLength graphemes.';
          helpVisible = false;
          emit();
          continue;
        }
        final submission = CronSubmission(
          value: text,
          isLiteral: literal,
          containsPaste: provenance.contains(true),
        );
        final message = text.isEmpty
            ? 'Required: enter a non-empty value and submit again.'
            : (_valid(text)
                  ? null
                  : 'Invalid or unsupported cron expression for the selected profile.');
        if (message != null) {
          validation = message;
          helpVisible = false;
          if (text != chars.join()) {
            // A quoted command is corrected as the literal answer it submitted,
            // not as its temporary backslash-quoted spelling.
            chars = text.characters.toList();
            pos = chars.length;
            provenance = List<bool>.filled(
              chars.length,
              literal,
              growable: true,
            );
          }
          emit(submission);
          continue;
        }
        emit(submission);
        return Accepted(cronExpressionFor(text, profile));
      }
      if (key == PromptSurfaceKey.arrowLeft) {
        if (pos > 0) pos--;
      } else if (key == PromptSurfaceKey.arrowRight) {
        if (pos < chars.length) pos++;
      } else if (key == PromptSurfaceKey.home) {
        pos = 0;
      } else if (key == PromptSurfaceKey.end) {
        pos = chars.length;
      } else if (key == PromptSurfaceKey.backspace) {
        if (pos > 0) {
          pos--;
          chars.removeAt(pos);
          provenance.removeAt(pos);
        }
      } else if (key == PromptSurfaceKey.delete) {
        if (pos < chars.length) {
          chars.removeAt(pos);
          provenance.removeAt(pos);
        }
      } else {
        emit();
        continue;
      }
      validation = null;
      emit();
    }
  }

  // -------------------------------------------------------------------
  // Linear workflow with a configured preview.
  // -------------------------------------------------------------------

  Future<PromptResult<CronExpression>> _linearWorkflow(
    PromptSurface surface,
    _CronEventQueue events,
  ) async {
    surface.present(
      CronProjection(
        label: DisplayText.from(label),
        stage: CronProjectionStage.entry,
        openingNotices: [
          '$label. ${profile.name} profile. Expression limit $maxExpressionLength UTF-16 code units.',
          'Enter an expression, then /preview or /submit in review; Escape returns to entry. /cancel cancels. /help opens help.',
        ],
      ),
    );
    var draft = initialDraft;
    while (true) {
      final entry = await _lineEditor(
        surface,
        events,
        draft,
        stage: CronProjectionStage.entry,
        maxLength: maxExpressionLength,
        exemptCommandsFromLimit: true,
        clearHelpCommand: true,
        helpText: entryHelp(linear: true),
        linearHelpText: entryHelp(linear: true),
      );
      if (entry.action == 'cancel') return Cancelled();
      if (entry.action == 'interrupt') return Interrupted();
      if (entry.action != 'submit') return InputEnded();
      draft = entry.value;
      if (!_valid(draft)) {
        surface.present(
          CronProjection(
            label: DisplayText.from(label),
            stage: CronProjectionStage.entry,
            notice: 'Invalid cron expression. Correct the retained draft.',
            noticeKind: CronNoticeKind.hint,
          ),
        );
        continue;
      }
      final review = await _reviewStage(surface, events, draft, linear: true);
      if (review != null) return review;
    }
  }

  // -------------------------------------------------------------------
  // Rich workflow with a configured preview: field-cell entry.
  // -------------------------------------------------------------------

  Future<PromptResult<CronExpression>> _richWorkflow(
    PromptSurface surface,
    _CronEventQueue events,
  ) async {
    final schema = cronFieldCells(profile);
    final cells = List<String>.of(initialFieldCells);
    while (true) {
      final result = await _fieldCells(surface, events, schema, cells);
      if (result != null) return result;
      final review = await _reviewStage(
        surface,
        events,
        cronAssembleExpression(profile, cells),
        linear: false,
      );
      if (review != null) return review;
    }
  }

  /// Rich-interaction field-cell entry stage over decoded events. Mutates
  /// [cells] in place so a review `Edit` round-trip preserves the drafts.
  /// Returns null when the draft validates and the review stage opens.
  Future<PromptResult<CronExpression>?> _fieldCells(
    PromptSurface surface,
    _CronEventQueue events,
    List<CronFieldCell> schema,
    List<String> cells,
  ) async {
    var focus = 0;
    var helpOpen = false;
    final carets = [for (final cell in cells) cell.characters.length];

    void caretToEnd(int index) =>
        carets[index] = cells[index].characters.length;

    void emit({String? notice}) {
      surface.present(
        CronProjection(
          label: DisplayText.from(label),
          stage: CronProjectionStage.entry,
          cells: List.unmodifiable(cells),
          carets: List.unmodifiable(carets),
          focus: focus,
          cellSchema: cellPresentation,
          notice: notice,
          noticeKind: notice == null ? null : CronNoticeKind.warning,
          helpActive: helpOpen,
          help: helpOpen
              ? [
                  for (final line in cellHelp(schema[focus]).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
        ),
      );
    }

    /// Mutates one cell draft for an insertion, returning the rejection
    /// notice when the insertion was refused so the caller emits exactly
    /// once.
    String? insertIntoCell(int index, String data) {
      final limit = _cellLimit(cells, index);
      final graphemes = cells[index].characters.toList();
      final before = graphemes.take(carets[index]).join();
      final after = graphemes.skip(carets[index]).join();
      final candidate = before + data + after;
      if (candidate.characters.length > limit) {
        return 'Insertion rejected: character limit is $limit graphemes.';
      }
      if (candidate.length > limit) {
        return 'Insertion rejected: character limit is $limit UTF-16 code units.';
      }
      cells[index] = candidate;
      carets[index] = (before + data).characters.length;
      return null;
    }

    ({int index, String message})? failure() =>
        cronFieldCellsError(profile, cells);

    emit();
    while (true) {
      final event = await events.next();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return InputEnded();
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        return Interrupted();
      }
      if (helpOpen) {
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
          helpOpen = false;
          emit();
        }
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.help) {
        helpOpen = true;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.escape) {
        return Cancelled();
      }
      if (event is PromptRejectedInputEvent) {
        emit(notice: event.reason);
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
        final error = failure();
        if (error != null) {
          focus = error.index;
          caretToEnd(focus);
          emit(notice: error.message);
          continue;
        }
        // A valid draft leaves the entry stage: without a configured
        // preview the expression is accepted; otherwise review opens.
        if (preview == null) {
          return Accepted(
            cronExpressionFor(cronAssembleExpression(profile, cells), profile),
          );
        }
        return null;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.tab) {
        focus = (focus + 1) % schema.length;
        caretToEnd(focus);
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.backtab) {
        focus = (focus + schema.length - 1) % schema.length;
        caretToEnd(focus);
        emit();
        continue;
      }
      if (event is PromptGestureEvent &&
          event.key == 'B' &&
          event.modifiers.contains(PromptKeyModifier.control) &&
          event.modifiers.length == 1) {
        focus = (focus + schema.length - 1) % schema.length;
        caretToEnd(focus);
        emit();
        continue;
      }
      final index = focus;
      if (event is PromptTextEvent && !event.paste && event.text == ' ') {
        emit(
          notice:
              'Space does not insert into a field cell; press Tab to move '
              'to the next field.',
        );
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.arrowLeft) {
        if (carets[index] > 0) carets[index]--;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.arrowRight) {
        final length = cells[index].characters.length;
        if (carets[index] < length) carets[index]++;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.home) {
        carets[index] = 0;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.end) {
        carets[index] = cells[index].characters.length;
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.backspace) {
        if (carets[index] > 0) {
          final graphemes = cells[index].characters.toList()
            ..removeAt(carets[index] - 1);
          cells[index] = graphemes.join();
          carets[index]--;
        }
        emit();
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.delete) {
        final length = cells[index].characters.length;
        if (carets[index] < length) {
          final graphemes = cells[index].characters.toList()
            ..removeAt(carets[index]);
          cells[index] = graphemes.join();
        }
        emit();
        continue;
      }
      if (event is PromptKeyEvent &&
          (event.key == PromptSurfaceKey.arrowUp ||
              event.key == PromptSurfaceKey.arrowDown)) {
        final draft = cells[index];
        final bounds = schema[index];
        if (draft.isEmpty) {
          cells[index] = '${0.clamp(bounds.min, bounds.max)}';
          caretToEnd(index);
        } else if (RegExp(r'^[0-9]+$').hasMatch(draft)) {
          final stepped =
              (int.parse(draft) +
                      (event.key == PromptSurfaceKey.arrowUp ? 1 : -1))
                  .clamp(bounds.min, bounds.max);
          cells[index] = '$stepped';
          caretToEnd(index);
        }
        emit();
        continue;
      }
      if (event is PromptTextEvent && event.paste) {
        final paste = fieldCellPaste(event.text, cells, index, cells[index]);
        if (paste.notice != null) {
          emit(notice: paste.notice);
          continue;
        }
        if (paste.cells != null) {
          final pasted = paste.cells!;
          for (var i = 0; i < cells.length; i++) {
            cells[i] = i < pasted.length ? pasted[i] : '';
          }
          for (var i = 0; i < carets.length; i++) {
            caretToEnd(i);
          }
          focus = paste.focus;
          emit();
          continue;
        }
        if (event.text.runes.any((r) => r < 32 || r == 127)) {
          emit(notice: 'Paste rejected: single-line printable text only.');
          continue;
        }
        emit(notice: insertIntoCell(index, event.text));
        continue;
      }
      if (event is PromptTextEvent && !event.paste) {
        emit(notice: insertIntoCell(index, event.text));
        continue;
      }
      // Every other key is a no-op inside a cell, but still repaints.
      emit();
    }
  }

  // -------------------------------------------------------------------
  // Review stage shared by the linear and rich entry stages. Returns null
  // when the user chooses Edit; every other outcome ends the prompt.
  // -------------------------------------------------------------------

  Future<PromptResult<CronExpression>?> _reviewStage(
    PromptSurface surface,
    _CronEventQueue events,
    String draft, {
    required bool linear,
  }) async {
    final config = preview;
    if (config == null) {
      throw StateError('The review stage requires a configured preview.');
    }

    void stageNotice(String text) {
      surface.present(
        CronProjection(
          label: DisplayText.from(label),
          stage: CronProjectionStage.review,
          reviewDraft: draft,
          notice: text,
          noticeKind: CronNoticeKind.hint,
        ),
      );
    }

    stageNotice(
      'Review: $draft. /preview or /submit; Escape returns to entry${linear ? '; /help opens help or /cancel cancels' : ''}.',
    );
    var focus = 0;
    const actions = ['Edit', 'Preview', 'Submit'];
    if (!linear) {
      stageNotice(
        'Review action: Edit. Tab or Shift-Tab changes action; Enter activates; F1 opens help.',
      );
    }
    while (true) {
      final action = await _reviewEditor(
        surface,
        events,
        draft,
        linear: linear,
        moveFocus: (delta) {
          focus = (focus + delta) % actions.length;
          stageNotice('Review action: ${actions[focus]}.');
        },
        focusedAction: () => actions[focus],
      );
      if (action.action == 'cancel') return Cancelled();
      if (action.action == 'interrupt') return Interrupted();
      if (action.action == 'eof') return InputEnded();
      if (action.action == 'review-edit') {
        return null;
      }
      if (action.action == 'review-submit' ||
          (action.action == 'command' && action.value == '/submit')) {
        return Accepted(cronExpressionFor(draft, profile));
      }
      if (action.action == 'review-preview' ||
          (action.action == 'command' && action.value == '/preview')) {
        final outcome = await _runPreview(
          surface,
          events,
          draft,
          config,
          linear: linear,
        );
        if (outcome == _PreviewOutcome.interrupted) return Interrupted();
        if (!linear) stageNotice('Review action: ${actions[focus]}.');
        continue;
      }
      stageNotice('Use /preview or /submit, or press Escape to return.');
    }
  }

  /// One review editing session: a command-aware line editor plus, in rich
  /// interaction, the action-ring interception the legacy review performed
  /// on Tab, Shift-Tab, Ctrl+B and Enter.
  Future<({String action, String value})> _reviewEditor(
    PromptSurface surface,
    _CronEventQueue events,
    String draft, {
    required bool linear,
    required void Function(int delta) moveFocus,
    required String Function() focusedAction,
  }) async {
    if (linear) {
      return _lineEditor(
        surface,
        events,
        '',
        stage: CronProjectionStage.review,
        reviewDraft: draft,
        extraCommands: const {'/preview', '/submit'},
        helpText: reviewHelp(linear: false),
        linearHelpText: reviewHelp(linear: true),
      );
    }
    return _interceptedReviewEditor(
      surface,
      events,
      draft,
      moveFocus: moveFocus,
      focusedAction: focusedAction,
    );
  }

  Future<({String action, String value})> _interceptedReviewEditor(
    PromptSurface surface,
    _CronEventQueue events,
    String draft, {
    required void Function(int delta) moveFocus,
    required String Function() focusedAction,
  }) async {
    var chars = ''.characters.toList();
    var pos = 0;
    var provenance = <bool>[];
    var help = false;

    void emit({String? notice, CronNoticeKind? kind, String? helpTranscript}) {
      surface.present(
        CronProjection(
          label: DisplayText.from(label),
          stage: CronProjectionStage.review,
          reviewDraft: draft,
          lineText: chars.join(),
          lineCaret: pos,
          lineLength: chars.length,
          lineContainsPaste: provenance.contains(true),
          notice: notice,
          noticeKind: kind,
          helpTranscript: helpTranscript,
          helpActive: help,
          help: help
              ? [
                  for (final line in reviewHelp(linear: false).split('\n'))
                    DisplayText.from(line),
                ]
              : null,
        ),
      );
    }

    /// Mutates the draft for one insertion. The review editor has no length
    /// limit; paste control characters are rejected by the caller.
    void insert(String data, bool isPaste) {
      final added = data.characters.toList();
      chars.insertAll(pos, added);
      provenance.insertAll(pos, List<bool>.filled(added.length, isPaste));
      pos += added.length;
      final caretOffset = chars.take(pos).join().length;
      final flags = <bool>[];
      for (var i = 0; i < chars.length; i++) {
        flags.addAll(List<bool>.filled(chars[i].length, provenance[i]));
      }
      chars = chars.join().characters.toList();
      provenance = <bool>[];
      var offset = 0;
      pos = 0;
      for (var i = 0; i < chars.length; i++) {
        final end = offset + chars[i].length;
        provenance.add(flags.sublist(offset, end).contains(true));
        if (offset < caretOffset) pos = i + 1;
        offset = end;
      }
    }

    emit();
    while (true) {
      final event = await events.next();
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (event is PromptInputEndedEvent) return (action: 'eof', value: '');
      if (event is PromptKeyEvent) {
        final key = event.key;
        if (key == PromptSurfaceKey.interrupt) {
          return (action: 'interrupt', value: '');
        }
        if (!help) {
          if (key == PromptSurfaceKey.tab) {
            moveFocus(1);
            emit();
            continue;
          }
          if (key == PromptSurfaceKey.backtab) {
            moveFocus(2);
            emit();
            continue;
          }
          if (key == PromptSurfaceKey.enter && chars.isEmpty) {
            return (
              action: 'review-${focusedAction().toLowerCase()}',
              value: '',
            );
          }
        }
        if (key == PromptSurfaceKey.escape) {
          if (!help) return (action: 'review-edit', value: '');
          help = false;
          emit();
          continue;
        }
        if (key == PromptSurfaceKey.help) {
          if (help) continue;
          help = true;
          emit();
          continue;
        }
        if (help) continue;
        if (key == PromptSurfaceKey.enter) {
          var text = chars.join();
          var literal = provenance.contains(true);
          if (!provenance.contains(true)) {
            if (text == '/help') {
              final body = reviewHelp(linear: true);
              chars = ''.characters.toList();
              provenance = <bool>[];
              pos = 0;
              emit(helpTranscript: body);
              continue;
            }
            if (text == '/cancel') return (action: 'cancel', value: '');
            if (const {'/preview', '/submit'}.contains(text)) {
              return (action: 'command', value: text);
            }
            if (text.startsWith(r'\\') ||
                (text.startsWith(r'\') &&
                    ({
                      '/cancel',
                      '/help',
                      '/preview',
                      '/submit',
                    }.contains(text.substring(1))))) {
              text = text.substring(1);
              literal = true;
            }
          }
          surface.present(
            CronProjection(
              label: DisplayText.from(label),
              stage: CronProjectionStage.review,
              reviewDraft: draft,
              lineText: chars.join(),
              lineCaret: pos,
              lineLength: chars.length,
              lineContainsPaste: provenance.contains(true),
              submission: CronSubmission(
                value: text,
                isLiteral: literal,
                containsPaste: provenance.contains(true),
              ),
            ),
          );
          return (action: 'submit', value: text);
        }
        if (key == PromptSurfaceKey.arrowLeft) {
          if (pos > 0) pos--;
        } else if (key == PromptSurfaceKey.arrowRight) {
          if (pos < chars.length) pos++;
        } else if (key == PromptSurfaceKey.home) {
          pos = 0;
        } else if (key == PromptSurfaceKey.end) {
          pos = chars.length;
        } else if (key == PromptSurfaceKey.backspace) {
          if (pos > 0) {
            pos--;
            chars.removeAt(pos);
            provenance.removeAt(pos);
          }
        } else if (key == PromptSurfaceKey.delete) {
          if (pos < chars.length) {
            chars.removeAt(pos);
            provenance.removeAt(pos);
          }
        }
        emit();
        continue;
      }
      if (event is PromptGestureEvent) {
        if (!help &&
            event.key == 'B' &&
            event.modifiers.contains(PromptKeyModifier.control) &&
            event.modifiers.length == 1) {
          moveFocus(2);
          emit();
          continue;
        }
        emit();
        continue;
      }
      if (event is PromptRejectedInputEvent) {
        emit(notice: event.reason, kind: CronNoticeKind.warning);
        continue;
      }
      if (event is PromptIgnoredInputEvent) {
        emit();
        continue;
      }
      if (event is PromptTextEvent) {
        if (help) continue;
        String? rejection;
        if (event.paste && event.text.runes.any((r) => r < 32 || r == 127)) {
          rejection = 'Paste rejected: single-line printable text only.';
        } else {
          insert(event.text, event.paste);
        }
        emit(
          notice: rejection,
          kind: rejection == null ? null : CronNoticeKind.warning,
        );
        continue;
      }
    }
  }

  /// Runs one bounded matching preview, consuming cancellation input
  /// according to the interaction's preview contract while the computation
  /// proceeds. Input that is not meaningful during the preview is swallowed
  /// in linear interaction and buffered for the resuming editor in rich
  /// interaction.
  Future<_PreviewOutcome> _runPreview(
    PromptSurface surface,
    _CronEventQueue events,
    String draft,
    CronPreviewConfig config, {
    required bool linear,
  }) async {
    var interrupted = false;
    var cancelled = false;
    var line = '';
    // Input already decoded before this preview begins is typeahead for the
    // editor that resumes afterwards. The legacy reader's interception could
    // only affect input emitted after the preview callback was installed;
    // already-buffered scripted input therefore remains review input. Drain
    // it before inspection so only input that genuinely arrives during the
    // computation participates in preview cancellation.
    final typeahead = events.drainBuffered();
    surface.present(
      CronProjection(
        label: DisplayText.from(label),
        stage: CronProjectionStage.review,
        reviewDraft: draft,
        notice:
            'Calculating preview; Ctrl+C interrupts${linear ? ', /cancel cancels' : ', Escape cancels'}.',
        noticeKind: CronNoticeKind.hint,
        previewRunning: true,
      ),
    );
    final cancellable = CronPreviewConfig(
      zone: config.zone,
      reference: config.reference,
      start: config.start,
      end: config.end,
      count: config.count,
      budget: config.budget,
      providerTimeout: config.providerTimeout,
      providerInitializer: config.providerInitializer,
      isCancelled: () => interrupted || cancelled || config.isCancelled(),
    );
    final computation = cronExpressionFor(draft, profile).preview(cancellable);
    final buffered = <PromptInputEvent>[];
    // Computation completion rides the same queue as a sentinel so input
    // keeps ordering against it without a second concurrent reader.
    final done = Object();
    computation.whenComplete(() => events.inject(done));
    while (true) {
      final raw = await events.nextRaw();
      if (identical(raw, done)) break;
      final ownership = raw is PromptInputOwnershipEvent ? raw : null;
      final event = ownership?.event ?? raw;
      if (event is PromptInputFailureEvent) {
        Error.throwWithStackTrace(event.error, event.stackTrace);
      }
      if (ownership != null && !ownership.emittedDuringInputOwnership) {
        // This key left the transport before preview input ownership began.
        // It is review-editor typeahead no matter when the asynchronous
        // queues delivered it, so it must neither cancel nor be swallowed.
        if (event is PromptInputEvent) buffered.add(event);
        continue;
      }
      if (event is PromptKeyEvent && event.key == PromptSurfaceKey.interrupt) {
        interrupted = true;
        continue;
      }
      if (!linear &&
          event is PromptKeyEvent &&
          event.key == PromptSurfaceKey.escape) {
        cancelled = true;
        continue;
      }
      if (event is PromptInputEndedEvent) {
        // End-of-input is not preview cancellation input. It remains in
        // order for the editor that resumes after the computation.
        buffered.add(event);
        continue;
      }
      if (linear) {
        if (event is PromptKeyEvent && event.key == PromptSurfaceKey.enter) {
          if (line == '/cancel') cancelled = true;
          line = '';
        } else if (event is PromptTextEvent &&
            !event.paste &&
            event.text.length == 1 &&
            event.text.codeUnitAt(0) >= 32 &&
            line.length < '/cancel'.length) {
          // Only printable characters extend a /cancel command; control
          // keys, escape sequences and paste reset the tracked line.
          line += event.text;
        } else {
          line = '';
        }
        continue;
      }
      buffered.add(event as PromptInputEvent);
    }
    // Pre-existing typeahead is older than every event observed during the
    // preview. Rich input that was not meaningful during the preview and any
    // end-of-input marker belong to the review editor that resumes afterwards.
    final restore = [...typeahead, ...buffered];
    for (final event in restore.reversed) {
      events.requeueFront(event);
    }
    final result = await computation;
    if (interrupted) return _PreviewOutcome.interrupted;
    surface.present(
      CronProjection(
        label: DisplayText.from(label),
        stage: CronProjectionStage.review,
        reviewDraft: draft,
        notice:
            'Matching preview: ${result.status.name}; zone ${config.zone}; qualified provider snapshot timezone 0.11.2 / tzdata 2026e; strictly after ${config.reference.toIso8601String()}; bounds ${config.start.toIso8601String()} to ${config.end.toIso8601String()}; count ${config.count}; budget ${config.budget}; provider timeout ${config.providerTimeout}; gaps skipped, folds included; not scheduler execution.',
        noticeKind: CronNoticeKind.hint,
        reportInstants: [
          for (final instant in result.instants) instant.toString(),
        ],
        previewRunning: false,
      ),
    );
    return cancelled ? _PreviewOutcome.cancelled : _PreviewOutcome.completed;
  }
}

enum _PreviewOutcome { completed, cancelled, interrupted }

/// The single-consumer event pump backing one behavior invocation.
///
/// Exactly one loop reads [PromptSurface.nextEvent] for the prompt's
/// lifetime, so cancellation inspection during a preview never races the
/// editing loops. Behavior-internal sentinels ride the same queue so input
/// ordering against asynchronous completions is preserved.
final class _CronEventQueue {
  _CronEventQueue(this._surface);

  final PromptSurface _surface;
  final List<Object> _queue = [];
  Completer<void>? _available;
  bool _closed = false;
  bool _ended = false;

  void start() {
    unawaited(() async {
      while (!_closed && !_ended) {
        final event = await _surface.nextEvent();
        _push(event);
        if (event is PromptInputEndedEvent ||
            event is PromptInputFailureEvent) {
          _ended = true;
        }
      }
    }());
  }

  void _push(Object event) {
    _queue.add(event);
    final available = _available;
    _available = null;
    available?.complete();
  }

  /// Injects a behavior-internal sentinel after every already-queued event.
  void inject(Object sentinel) => _push(sentinel);

  /// Removes every event that was already buffered, preserving order.
  ///
  /// Preview input ownership starts when the preview starts. Typeahead that
  /// the transport had already decoded belongs to the editor that resumes
  /// afterwards, exactly as the legacy reader's already-buffered input did.
  List<Object> drainBuffered() {
    final events = List<Object>.of(_queue);
    _queue.clear();
    return events;
  }

  /// Returns a buffered event to the front of the queue.
  void requeueFront(Object event) => _queue.insert(0, event);

  /// Returns the next queued object with transport-ownership evidence
  /// retained. Preview arbitration needs that evidence; ordinary editing
  /// loops use [next], which unwraps it.
  Future<Object?> nextRaw() async {
    while (_queue.isEmpty) {
      // End-of-input is itself a queued event. Once it has been consumed the
      // editing loop normally returns; a preview loop, however, may still be
      // waiting for its asynchronous completion sentinel. Never synthesize
      // repeated EOF here: doing so starves the event loop and prevents that
      // sentinel (or a requeued EOF) from ever being delivered.
      _available = Completer<void>();
      await _available!.future;
    }
    return _queue.removeAt(0);
  }

  Future<Object?> next() async {
    final event = await nextRaw();
    return event is PromptInputOwnershipEvent ? event.event : event;
  }

  void close() => _closed = true;
}
