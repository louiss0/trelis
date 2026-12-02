/// Internal end-to-end tracer for theme-owned feedback components.
///
/// The tracer joins one [ThemeSession] active period, renders the four real
/// feedback components through the merged state/status primitives, and keeps
/// each live participant until it is explicitly stopped, completed or failed.
/// It is deliberately absent from the public export barrel.
library;

import 'dart:async';

import 'package:characters/characters.dart';

import 'color_resolution.dart' show ComponentColors;
import 'color_theme.dart' show terminalStyledText;
import 'feedback.dart'
    show
        FeedbackLine,
        FeedbackOutcome,
        FeedbackRenderer,
        FeedbackState,
        TextKind,
        feedbackFrameWaiting,
        structureFeedbackLine;
import 'feedback_clock.dart' show FeedbackClock;
import 'feedback_surface.dart'
    show
        FeedbackMessageProjection,
        FeedbackProgressKind,
        FeedbackProgressProjection,
        FeedbackProjection,
        FeedbackSpinnerKind,
        FeedbackSpinnerProjection,
        FeedbackSummaryProjection,
        FeedbackSurface,
        FeedbackTaskGroupProjection,
        FeedbackTaskOutcomeProjection,
        FeedbackTaskState,
        feedbackOutcomeState,
        feedbackTextState;
import 'output_profile.dart' show GlyphSet, OutputProfile;
import 'presentation.dart' show DisplayText;
import 'projection_feedback.dart'
    show
        ProjectionFeedbackText,
        ProjectionMultiSpinner,
        ProjectionProgress,
        ProjectionSpinner;
import 'prompt_structure.dart'
    show PromptStructure, structureSpinFrame, structureWaitGlyph;
import 'state_help_presentation.dart' show StateGlyphs, Status, renderStatus;
import 'text_input.dart' show PromptMode, TerminalSessionFeedbackRegion;
import 'theme_session.dart'
    show ThemeFeedbackHandle, ThemeSession, ThemeSessionHandle;

/// Renders one owned feedback line with textual status and safe glyphs.
final class ThemeFeedbackRenderer implements FeedbackRenderer {
  ThemeFeedbackRenderer(this.structure, this.colors);

  final PromptStructure structure;
  final ComponentColors colors;
  ThemeSessionHandle? _handle;

  /// Binds this renderer to the period that finished initialization.
  void attach(ThemeSessionHandle handle) => _handle = handle;

  @override
  bool get screenReader => _handle?.interaction.screenReader ?? false;

  @override
  String render(FeedbackLine line) {
    final handle = _handle;
    if (handle == null) {
      throw StateError('Feedback rendering requires an active theme period.');
    }
    final resolved = handle.componentColors(colors);
    final palette = resolved.palette;
    final profile = resolved.outputProfile;
    final glyphs = profile.glyphs == GlyphSet.unicode
        ? StateGlyphs.unicode
        : StateGlyphs.ascii;
    final body = _body(line, glyphs, handle.interaction.screenReader);
    final framed = _frameAndWrap(
      body,
      structure: structure,
      profile: profile,
      width: profile.geometry.columns,
    );
    final foreground = switch (line.state) {
      FeedbackState.hint => palette.muted,
      FeedbackState.success => palette.success,
      FeedbackState.warning => palette.warning,
      FeedbackState.failure => palette.error,
      _ => palette.foreground,
    };
    return terminalStyledText(
      framed,
      foreground: foreground,
      background: palette.background,
      depth: profile.colorDepth,
    );
  }

  /// Whether this projection is a repaintable live-region snapshot.
  ///
  /// The session region still owns the final decision: modal help, an active
  /// prompt frame, linear output, or a short screen turns the same submission
  /// into deferred or committed transcript output.
  bool usesLiveRepaint(FeedbackProjection projection) =>
      !screenReader &&
      switch (projection) {
        FeedbackSpinnerProjection(:final kind) =>
          kind == FeedbackSpinnerKind.running,
        FeedbackTaskGroupProjection() => true,
        _ => false,
      };

  /// Interprets one semantic feedback projection with this period's theme,
  /// palette, output profile, geometry, glyphs, and interaction facts.
  String renderProjection(FeedbackProjection projection) =>
      switch (projection) {
        FeedbackTaskGroupProjection(:final tasks) =>
          tasks.map((task) => render(_taskLine(task))).join('\n'),
        FeedbackTaskOutcomeProjection(:final task) => render(_taskLine(task)),
        FeedbackSummaryProjection(:final tasks) => [
          render(
            const FeedbackLine('Summary:', state: FeedbackState.information),
          ),
          for (final task in tasks) render(_summaryTaskLine(task)),
        ].join('\n'),
        _ => render(_projectionLine(projection)),
      };

  FeedbackLine _projectionLine(FeedbackProjection projection) =>
      switch (projection) {
        FeedbackMessageProjection(:final message, :final kind) => FeedbackLine(
          message.value,
          state: feedbackTextState(kind),
        ),
        FeedbackProgressProjection() => _progressLine(projection),
        FeedbackSpinnerProjection() => _spinnerLine(projection),
        _ => throw ArgumentError.value(
          projection,
          'projection',
          'Unsupported feedback projection',
        ),
      };

  FeedbackLine _progressLine(FeedbackProgressProjection projection) {
    final label = projection.label.value;
    if (projection.kind == FeedbackProgressKind.outcome) {
      final outcome = projection.outcome!;
      final detail = projection.detail;
      return FeedbackLine(
        '$label: ${outcome.name}${detail == null ? '' : ': ${detail.value}'}',
        state: feedbackOutcomeState(outcome),
      );
    }
    if (projection.kind == FeedbackProgressKind.phase) {
      return FeedbackLine(
        '$label: running, ${projection.phase!.value}',
        state: FeedbackState.running,
      );
    }

    final total = projection.total;
    final completed = projection.completed;
    final rich = _handle?.interaction.mode == PromptMode.rich;
    final value = total == null
        ? 'indeterminate'
        : '${completed! * 100 ~/ total}%${rich ? ' ($completed/$total)' : ''}';
    final recalculated = projection.kind == FeedbackProgressKind.recalculated;
    return FeedbackLine(
      '$label: ${recalculated ? 'recalculated' : 'running'}, $value',
      state: recalculated || total != null
          ? FeedbackState.progress
          : FeedbackState.running,
    );
  }

  FeedbackLine _spinnerLine(FeedbackSpinnerProjection projection) {
    final label = projection.label.value;
    if (projection.kind == FeedbackSpinnerKind.outcome) {
      final outcome = projection.outcome!;
      final detail = projection.detail;
      return FeedbackLine(
        '$label: ${outcome.name}${detail == null ? '' : ': ${detail.value}'}',
        state: feedbackOutcomeState(outcome),
      );
    }
    return FeedbackLine(
      '$label: ${projection.activity!.value}',
      state: FeedbackState.running,
      frame: projection.frame,
    );
  }

  FeedbackLine _taskLine(FeedbackTaskState task) => FeedbackLine(
    '${task.name.value}: ${_taskDescription(task)}',
    state: task.outcome == null
        ? FeedbackState.running
        : feedbackOutcomeState(task.outcome!),
    frame: task.frame,
  );

  FeedbackLine _summaryTaskLine(FeedbackTaskState task) => FeedbackLine(
    '${task.name.value}: ${_taskDescription(task)}',
    state: task.outcome == null
        ? FeedbackState.information
        : feedbackOutcomeState(task.outcome!),
  );

  String _taskDescription(FeedbackTaskState task) {
    final outcome = task.outcome;
    if (outcome != null) {
      final detail = task.detail;
      return '${outcome.name}${detail == null ? '' : ': ${detail.value}'}';
    }
    final phase = task.phase;
    return '${task.activity!.name}${phase == null ? '' : ', ${phase.value}'}';
  }

  String _body(FeedbackLine line, StateGlyphs glyphs, bool screenReader) {
    final message = DisplayText.from(line.message).value;
    return switch (line.state) {
      FeedbackState.information => message,
      FeedbackState.hint => 'Hint: $message',
      FeedbackState.running =>
        screenReader
            ? 'Running: $message'
            : line.frame >= 0
            ? '${structureSpinFrame(structure, line.frame, ascii: glyphs == StateGlyphs.ascii)} $message'
            : line.frame == feedbackFrameWaiting
            ? '${structureWaitGlyph(structure, ascii: glyphs == StateGlyphs.ascii)} $message'
            : 'Running: $message',
      FeedbackState.progress => 'Progress: $message',
      FeedbackState.success =>
        screenReader
            ? 'Success: $message'
            : renderStatus(Status.success, message, glyphs: glyphs),
      FeedbackState.warning =>
        screenReader
            ? 'Warning: $message'
            : renderStatus(Status.warning, message, glyphs: glyphs),
      FeedbackState.failure =>
        screenReader
            ? 'Error: $message'
            : renderStatus(Status.error, message, glyphs: glyphs),
    };
  }

  String _frameAndWrap(
    String body, {
    required PromptStructure structure,
    required OutputProfile profile,
    int? width,
  }) {
    String frame(String value) =>
        structureFeedbackLine(value, structure: structure, profile: profile);
    if (width == null || width <= 0) return frame(body);
    final prefixWidth = DisplayText.from(frame('')).value.characters.length;
    final available = (width - prefixWidth).clamp(1, width);
    return body
        .split('\n')
        .expand((line) => _wrapWords(line, available))
        .map(frame)
        .join('\n');
  }

  List<String> _wrapWords(String text, int width) {
    final lines = <String>[];
    var current = '';
    void flush() {
      if (current.isNotEmpty) lines.add(current);
      current = '';
    }

    for (final word in text.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      if (word.characters.length > width) {
        flush();
        var cluster = '';
        for (final character in word.characters) {
          if (cluster.characters.length == width) {
            lines.add(cluster);
            cluster = '';
          }
          cluster += character;
        }
        current = cluster;
        continue;
      }
      if (current.isEmpty) {
        current = word;
      } else if (current.characters.length + 1 + word.characters.length <=
          width) {
        current = '$current $word';
      } else {
        flush();
        current = word;
      }
    }
    flush();
    return lines.isEmpty ? <String>[''] : lines;
  }
}

/// Session-backed output-only feedback surface.
///
/// This adapter belongs to theme-owned rendering: it converts each semantic
/// projection through [ThemeFeedbackRenderer] and delegates live-region,
/// modal-help deferral, compaction, and serialized writer ordering to the
/// session feedback region. It has no prompt-input or environment access.
final class ThemeFeedbackProjectionSurface implements FeedbackSurface {
  factory ThemeFeedbackProjectionSurface({
    required ThemeFeedbackRenderer renderer,
    required TerminalSessionFeedbackRegion region,
  }) => ThemeFeedbackProjectionSurface._(renderer, region);

  ThemeFeedbackProjectionSurface._(this._renderer, this._region);

  final ThemeFeedbackRenderer _renderer;
  final TerminalSessionFeedbackRegion _region;
  final Map<String, String> _taskSnapshots = {};
  String? _spinnerSnapshot;
  bool _completed = false;

  /// Whether a snapshot can repaint a visible live region.
  ///
  /// Screen-reader interaction stays transcript output even when the terminal
  /// is technically capable of cursor erasure; repainting would repeat speech
  /// and expose control sequences rather than understandable occurrences.
  bool get _canRepaintLive => _region.live && !_renderer.screenReader;

  @override
  void present(FeedbackProjection projection) {
    if (_completed) {
      throw StateError('Feedback surface is already complete.');
    }
    if (projection case FeedbackSpinnerProjection(
      kind: FeedbackSpinnerKind.running,
      :final label,
      :final activity,
    )) {
      // Frame advancement is repaint state, not a new transcript occurrence.
      // When no live row can repaint, only a semantic activity change is
      // committed; modal help still receives that changed snapshot because
      // writeLiveSnapshot itself owns deferral.
      final snapshot = '${label.value}\x00${activity!.value}';
      if (!_canRepaintLive && snapshot == _spinnerSnapshot) return;
      _spinnerSnapshot = snapshot;
      final rendered = _renderer.renderProjection(projection);
      _region.writeLiveSnapshot(rendered, transcriptFallback: rendered);
      return;
    }
    if (projection is FeedbackTaskGroupProjection) {
      final current = {
        for (final task in projection.tasks)
          task.name.value: _taskSnapshot(task),
      };
      final rendered = _renderer.renderProjection(projection);
      if (_canRepaintLive) {
        _taskSnapshots
          ..clear()
          ..addAll(current);
        _region.writeLiveSnapshot(rendered, transcriptFallback: rendered);
        return;
      }
      if (projection.repaintOnly) {
        // Animation and post-outcome repaints are visible only where the live
        // block can actually repaint. They are not batch occurrences and must
        // not become early linear transcript output merely because their
        // semantic content differs from the last committed snapshot.
        return;
      }
      final changed = [
        for (final task in projection.tasks)
          if (_taskSnapshots[task.name.value] != current[task.name.value]) task,
      ];
      _taskSnapshots
        ..clear()
        ..addAll(current);
      if (changed.isEmpty) return;
      _region.writeLiveSnapshot(
        rendered,
        transcriptFallback: _renderer.renderProjection(
          FeedbackTaskGroupProjection(changed),
        ),
      );
      return;
    }
    final rendered = _renderer.renderProjection(projection);
    if (_renderer.usesLiveRepaint(projection)) {
      _region.writeLive(rendered);
    } else {
      _region.write(rendered);
    }
  }

  String _taskSnapshot(FeedbackTaskState task) => [
    task.activity?.name ?? '',
    task.phase?.value ?? '',
    task.outcome?.name ?? '',
    task.detail?.value ?? '',
  ].join('\x00');

  @override
  void complete() {
    if (_completed) {
      throw StateError('Feedback surface is already complete.');
    }
    _completed = true;
    _region.retire();
  }
}

/// One live feedback participant bound to its component and period.
final class ThemeFeedbackControl<T> {
  const ThemeFeedbackControl._(this._handle, this.component, this._end);

  final ThemeFeedbackHandle _handle;

  /// The real component, available for application updates while live.
  final T component;
  final void Function(FeedbackOutcome? outcome, String? detail) _end;

  /// Ends the component with an explicit outcome and releases participation.
  Future<void> finish(FeedbackOutcome outcome, {String? detail}) =>
      _handle.finish(() => _end(outcome, detail));

  /// Stops presentation without inventing an outcome.
  Future<void> stop() => _handle.finish();
}

/// Creates real feedback components inside one theme-owned active period.
final class ThemeFeedbackTracer {
  ThemeFeedbackTracer(
    this._owner, {
    this.structure = PromptStructure.plain,
    this.colors = const ComponentColors(),
  });

  final ThemeSession _owner;
  final PromptStructure structure;
  final ComponentColors colors;

  ThemeFeedbackRenderer _renderer() => ThemeFeedbackRenderer(structure, colors);

  /// Presents one literal line after the period resolves and before output.
  Future<void> text(String content, {TextKind kind = TextKind.ordinary}) =>
      _owner.feedback((handle) {
        final renderer = _renderer()..attach(handle);
        final surface = ThemeFeedbackProjectionSurface(
          renderer: renderer,
          region: handle.session.startFeedbackRegion(),
        );
        ProjectionFeedbackText(content, kind: kind).present(surface);
      });

  /// Starts caller-owned progress with explicit running and final states.
  Future<ThemeFeedbackControl<ProjectionProgress>> progress(
    String label, {
    int? total,
    Duration interval = const Duration(seconds: 5),
    int milestone = 10,
    FeedbackClock? clock,
  }) async {
    final renderer = _renderer();
    ProjectionProgress? component;
    ThemeFeedbackHandle? handle;
    handle = await _owner.startFeedback((period) {
      renderer.attach(period);
      final region = period.session.startFeedbackRegion();
      final surface = ThemeFeedbackProjectionSurface(
        renderer: renderer,
        region: region,
      );
      final started = ProjectionProgress(
        label,
        total: total,
        interval: interval,
        milestone: milestone,
        immediateReports: region.rich,
        clock: clock,
        onClosed: () => unawaited(handle!.finish()),
      );
      component = started;
      started.start(surface);
    }, stop: () => component?.dispose());
    final progress = component!;
    return ThemeFeedbackControl._(handle, progress, (outcome, detail) {
      if (outcome == null) {
        progress.dispose();
      } else {
        progress.finish(outcome, detail: detail);
      }
    });
  }

  /// Starts activity whose total work is unknown.
  Future<ThemeFeedbackControl<ProjectionSpinner>> spinner(
    String label, {
    FeedbackClock? clock,
  }) async {
    final renderer = _renderer();
    ProjectionSpinner? component;
    ThemeFeedbackHandle? handle;
    handle = await _owner.startFeedback((period) {
      renderer.attach(period);
      final region = period.session.startFeedbackRegion();
      final surface = ThemeFeedbackProjectionSurface(
        renderer: renderer,
        region: region,
      );
      final started = ProjectionSpinner(
        label,
        animateFrames: region.rich && !period.interaction.screenReader,
        clock: clock,
        onClosed: () => unawaited(handle!.finish()),
      );
      component = started;
      started.start(surface);
    }, stop: () => component?.dispose());
    final spinner = component!;
    return ThemeFeedbackControl._(handle, spinner, (outcome, detail) {
      if (outcome == null) {
        spinner.dispose();
      } else {
        spinner.finish(outcome, detail: detail);
      }
    });
  }

  /// Starts a stable group of uniquely named tasks.
  Future<ThemeFeedbackControl<ProjectionMultiSpinner>> multiSpinner(
    Iterable<String> tasks, {
    Duration interval = const Duration(seconds: 5),
    FeedbackClock? clock,
  }) async {
    final renderer = _renderer();
    final names = tasks.toList();
    ProjectionMultiSpinner? component;
    ThemeFeedbackHandle? handle;
    handle = await _owner.startFeedback((period) {
      renderer.attach(period);
      final region = period.session.startFeedbackRegion();
      final surface = ThemeFeedbackProjectionSurface(
        renderer: renderer,
        region: region,
      );
      final started = ProjectionMultiSpinner(
        tasks,
        interval: interval,
        animateFrames: region.rich && !period.interaction.screenReader,
        clock: clock,
        onClosed: () => unawaited(handle!.finish()),
      );
      component = started;
      started.start(surface);
    }, stop: () => component?.dispose());
    final multiSpinner = component!;
    return ThemeFeedbackControl._(handle, multiSpinner, (outcome, detail) {
      if (outcome == null) {
        multiSpinner.dispose();
      } else {
        for (final task in names) {
          multiSpinner.finishTask(task, outcome, detail: detail);
        }
      }
    });
  }
}
