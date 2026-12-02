import 'dart:async';

import 'package:test/test.dart';
import 'package:trelis/src/theme_formatted_components.dart'
    show projectionTimezoneSelectSliceEnabled;
import 'package:trelis/trelis.dart';

void main() {
  group('projection TimezoneSelect slice scripted parity', () {
    final richProfile = OutputProfile(
      cursor: CapabilitySupport.supported,
      glyphs: GlyphSet.unicode,
      geometry: OutputGeometry.fixed(columns: 100, rows: 30),
    );

    Future<(PromptResult<String>, String)> runFor({
      required bool projection,
      required String input,
      InteractionPreferences interaction = const InteractionPreferences(
        mode: PromptMode.linear,
      ),
      OutputProfile profile = const OutputProfile(),
      String? defaultValue,
      Map<String, String> unavailable = const {},
      InstructionDisplay instructions = InstructionDisplay.hidden,
      String themeKind = 'plain',
    }) async {
      projectionTimezoneSelectSliceEnabled = projection;
      try {
        final output = StringBuffer();
        IoRecipe recipe() => IoRecipe.scripted(
          input: Stream.value(input),
          output: output,
          profile: profile,
        );
        final theme = switch (themeKind) {
          'box' => BoxTheme(io: recipe(), interaction: interaction),
          'ascii' => AsciiTheme(io: recipe(), interaction: interaction),
          _ => PlainTheme(io: recipe(), interaction: interaction),
        };
        final result = await theme
            .timezoneSelect(
              'Zone',
              defaultValue: defaultValue,
              unavailable: unavailable,
              instructions: instructions,
            )
            .prompt();
        return (result, output.toString());
      } finally {
        projectionTimezoneSelectSliceEnabled = true;
      }
    }

    Future<void> expectParity({
      required String input,
      InteractionPreferences interaction = const InteractionPreferences(
        mode: PromptMode.linear,
      ),
      OutputProfile profile = const OutputProfile(),
      String? defaultValue,
      Map<String, String> unavailable = const {},
      InstructionDisplay instructions = InstructionDisplay.hidden,
      String themeKind = 'plain',
    }) async {
      final projection = await runFor(
        projection: true,
        input: input,
        interaction: interaction,
        profile: profile,
        defaultValue: defaultValue,
        unavailable: unavailable,
        instructions: instructions,
        themeKind: themeKind,
      );
      final legacy = await runFor(
        projection: false,
        input: input,
        interaction: interaction,
        profile: profile,
        defaultValue: defaultValue,
        unavailable: unavailable,
        instructions: instructions,
        themeKind: themeKind,
      );
      expect(
        projection.$1.runtimeType,
        legacy.$1.runtimeType,
        reason: 'outcome type for ${input.codeUnits}',
      );
      if (projection.$1 is Accepted<String> && legacy.$1 is Accepted<String>) {
        expect(
          (projection.$1 as Accepted<String>).value,
          (legacy.$1 as Accepted<String>).value,
          reason: 'accepted canonical zone for ${input.codeUnits}',
        );
      }
      if (projection.$1 is Unavailable<String> &&
          legacy.$1 is Unavailable<String>) {
        expect(
          (projection.$1 as Unavailable<String>).reason,
          (legacy.$1 as Unavailable<String>).reason,
          reason: 'unavailable reason for ${input.codeUnits}',
        );
      }
      expect(
        projection.$2,
        legacy.$2,
        reason: 'output bytes for input ${input.codeUnits}',
      );
    }

    const linear = InteractionPreferences(mode: PromptMode.linear);
    const rich = InteractionPreferences(mode: PromptMode.rich);
    const automatic = InteractionPreferences(mode: PromptMode.automatic);
    const screenReader = InteractionPreferences(
      screenReader: ScreenReaderPreference.on,
    );

    test(
      'linear identifier, alias and city filtering match legacy bytes',
      () async {
        await expectParity(input: 'US/Eastern\r105\r', interaction: linear);
        await expectParity(input: 'new york\r105\r', interaction: linear);
        await expectParity(
          input: 'America/New_York\r105\r',
          interaction: linear,
        );
      },
    );

    test(
      'linear source-stable stale reference rejection matches legacy',
      () async {
        await expectParity(input: 'US/Eastern\r1\r105\r', interaction: linear);
        await expectParity(
          input: 'zzzz\r105\rUS/Eastern\r105\r',
          interaction: linear,
        );
      },
    );

    test('linear default and unavailable recovery match legacy', () async {
      await expectParity(
        input: '\r105\r',
        interaction: linear,
        defaultValue: 'US/Eastern',
      );
      await expectParity(
        input: '\r105\r\r105\r',
        interaction: linear,
        defaultValue: 'US/Eastern',
        unavailable: const {'America/New_York': 'not supported'},
      );
    });

    test(
      'linear help cancellation interruption and input end match legacy',
      () async {
        await expectParity(
          input: '/help\rUS/Eastern\r105\r',
          interaction: linear,
        );
        await expectParity(input: '/cancel\r', interaction: linear);
        await expectParity(input: '\x03', interaction: linear);
        await expectParity(input: '', interaction: linear);
      },
    );

    test('rich alias search and default acceptance match legacy', () async {
      await expectParity(
        input: 'US/Eastern\r\r',
        interaction: rich,
        profile: richProfile,
      );
      await expectParity(
        input: '\r\r',
        interaction: rich,
        profile: richProfile,
        defaultValue: 'Asia/Tokyo',
      );
    });

    test('rich unavailable focus recovery matches legacy', () async {
      await expectParity(
        input: '\rtokyo\r\r\x1b[B\r',
        interaction: rich,
        profile: richProfile,
        defaultValue: 'America/New_York',
      );
      await expectParity(
        input: '\r\r\x1b',
        interaction: rich,
        profile: richProfile,
        defaultValue: 'US/Eastern',
        unavailable: const {'America/New_York': 'not supported'},
      );
    });

    test('rich modal help preserves outcome and timezone content through centralized rendering', () async {
      const input = '\x1bOP\x1bUS/Eastern\r\r';
      final projection = await runFor(
        projection: true,
        input: input,
        interaction: rich,
        profile: richProfile,
      );
      final legacy = await runFor(
        projection: false,
        input: input,
        interaction: rich,
        profile: richProfile,
      );
      expect(projection.$1.runtimeType, legacy.$1.runtimeType);
      expect((projection.$1 as Accepted<String>).value, 'America/New_York');
      expect((legacy.$1 as Accepted<String>).value, 'America/New_York');
      expect(
        projection.$2,
        isNot(legacy.$2),
        reason:
            'the modal path intentionally uses centralized projection rendering; '
            'this also proves the public theme is not still running the legacy component',
      );
      for (final output in [projection.$2, legacy.$2]) {
        final text = output
            .replaceAll(RegExp(r'\x1b\[[0-?]*[ -/]*[@-~]'), '')
            .replaceAll(RegExp(r'\s+'), ' ');
        expect(text, contains('Help: TimezoneSelect query'));
        expect(text, contains('city names and aliases'));
        expect(text, contains('canonical identity'));
        expect(text, contains('no offset or current time'));
      }
    });

    test('rich cancellation interruption and input end match legacy', () async {
      await expectParity(
        input: '\x1b',
        interaction: rich,
        profile: richProfile,
      );
      await expectParity(
        input: '\x03',
        interaction: rich,
        profile: richProfile,
      );
      await expectParity(input: '', interaction: rich, profile: richProfile);
    });

    test(
      'automatic fallback and explicit rich unavailability match legacy',
      () async {
        await expectParity(input: 'US/Eastern\r105\r', interaction: automatic);
        await expectParity(input: '', interaction: rich);
      },
    );

    test('screen-reader and narrow renderer output match legacy', () async {
      await expectParity(input: 'US/Eastern\r105\r', interaction: screenReader);
      final narrow = OutputProfile(
        cursor: CapabilitySupport.supported,
        glyphs: GlyphSet.ascii,
        geometry: OutputGeometry.fixed(columns: 32, rows: 10),
      );
      await expectParity(
        input: 'US/Eastern\r\r',
        interaction: rich,
        profile: narrow,
      );
    });

    test('colour depth and structural glyph placement match legacy', () async {
      final coloured = OutputProfile(
        cursor: CapabilitySupport.supported,
        colorDepth: ColorDepth.ansi16,
        glyphs: GlyphSet.unicode,
        geometry: OutputGeometry.fixed(columns: 72, rows: 18),
      );
      await expectParity(
        input: 'US/Eastern\r\r',
        interaction: rich,
        profile: coloured,
      );
      await expectParity(
        input: '\x1b',
        interaction: rich,
        profile: coloured,
        themeKind: 'box',
      );
      await expectParity(
        input: '/cancel\r',
        interaction: linear,
        themeKind: 'ascii',
      );
    });

    test('projection path returns the canonical identity', () async {
      final (result, output) = await runFor(
        projection: true,
        input: 'US/Eastern\r105\r',
        interaction: linear,
      );
      expect((result as Accepted<String>).value, 'America/New_York');
      expect(output, contains('IANA tzdata 2025c'));
    });
  });
}
