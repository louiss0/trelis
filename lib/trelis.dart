// Release channel: prerelease 1.0.0-dev.1

/// Terminal prompts for Dart with rich and linear interaction.
///
/// This public API is **unstable**: the coordinated theme-instance cutover is
/// complete, but the independent interaction and colour release gates have not
/// passed (they are explicitly waived, not qualified, for the initial stable
/// `1.0.0` release).
/// Themes own one I/O environment and recover terminal resources after their
/// last active component; components are created through theme instances and
/// their `.prompt()`, `.present()` or `.start()` methods take no runtime
/// configuration. See `docs/adaptive-theme-public-api-migration.md` for the
/// migration from static factories and direct component construction.
library;

export 'src/public_theme_api.dart';
export 'src/themes/plain_theme.dart';
export 'src/themes/rail_theme.dart';
export 'src/themes/branch_theme.dart';
export 'src/themes/box_theme.dart';
export 'src/themes/round_theme.dart';
export 'src/themes/double_theme.dart';
export 'src/themes/minimal_theme.dart';
export 'src/themes/ascii_theme.dart';
export 'src/themes/chevron_theme.dart';
export 'src/themes/bracket_theme.dart';
export 'src/themes/form_theme.dart';
export 'src/themes/ledger_theme.dart';
export 'src/themes/colon_theme.dart';
export 'src/themes/line_theme.dart';
export 'src/themes/block_theme.dart';

export 'src/color_theme.dart';
export 'src/output_profile.dart';
export 'src/prompt_structure.dart';
export 'src/terminal_io.dart'
    show
        IoAdapter,
        IoAdapterOutputProfile,
        IoAdapterOwnershipIdentity,
        IoAdapterResizeObserver,
        IoRecipe,
        TerminalEnvironment,
        TerminalIo,
        TerminalIoOutputProfile,
        TerminalIoResizeObserver,
        TerminalLease,
        TerminalOwnershipIdentity,
        TerminalResizeObserver,
        TerminalRestorationException,
        TerminalSessionCleanupException;

// Immutable colour and interaction inputs, observations and results.
// Resolver functions, resolver fact inputs and the theme session state
// machine stay internal; hint observations arrive through theme
// constructor parameters instead.
export 'src/color_resolution.dart'
    show
        BackgroundObservation,
        BackgroundPreference,
        BackgroundVariant,
        ColorPreferences,
        ColorRoleOverrides,
        ComponentColors,
        ResolvedColors;
export 'src/interaction_resolution.dart'
    show
        InteractionPreferences,
        ResolvedInteraction,
        ScreenReaderObservation,
        ScreenReaderPreference,
        TerminalLocality;
export 'src/state_help_presentation.dart' show SingleSelectionStyle;
export 'src/theme_session.dart'
    show ThemeInteractionState, ThemeResolvedCallback;
// Immutable observations accepted by theme constructors.
export 'src/hint_observations.dart'
    show
        ContainerObservation,
        HintPlatform,
        NativeHintObservations,
        RemoteSessionObservation;

// Public result, choice and component-value types stay available. Concrete
// component classes, their direct constructors, PromptSource variants and the
// TextInput presentation-transcript recording types are intentionally absent
// from the public barrel: transcript recording is internal migration evidence
// observed through the contributor-only scripted-input seam documented in
// docs/internal-component-compatibility.md, not a public observation API.
export 'src/text_input.dart'
    show
        Accepted,
        Cancelled,
        Choice,
        CivilDate,
        ColorValue,
        CronCellFrame,
        CronExpression,
        CronPreview,
        CronPreviewConfig,
        CronPreviewStatus,
        CronProfile,
        DateCalendar,
        DateDigits,
        DateFieldOrder,
        DurationInputMode,
        DurationValue,
        IPAddressValue,
        InputEnded,
        InstructionDisplay,
        Interrupted,
        KeyGesture,
        KeyGestureProvenance,
        KeyModifier,
        MaskElement,
        MaskInterpretation,
        MaskLiteral,
        MaskSlot,
        MaskTemplate,
        MaskedValue,
        NumericAnswer,
        NumericConvention,
        NumericNegativePattern,
        PathTarget,
        PromptMode,
        PromptResult,
        TagStyle,
        TreeNode,
        Unavailable;
export 'src/feedback.dart'
    show
        FeedbackClock,
        FeedbackLine,
        FeedbackOutcome,
        FeedbackRenderer,
        FeedbackState,
        FeedbackTimer,
        TaskActivity,
        TextKind;
