/// Pure masked-value decoding logic shared by legacy and projection behavior.
library;

import 'package:characters/characters.dart';

import 'formatted_values.dart';

/// The bounded mask decoder stopped before producing a result.
final class MaskDecodingWorkLimit implements Exception {}

/// Decodes [text] against [templates] under the declared interpretation.
///
/// This function is deliberately free of terminal, session and interaction
/// facts: it is the finite grammar interpretation owned by the component.
List<MaskedValue> decodeMaskedValues(
  String text,
  List<MaskTemplate> templates, {
  MaskInterpretation interpretation = MaskInterpretation.automatic,
}) {
  final matches = <MaskedValue>[];
  if (text.length > 4096 || templates.length > 256) {
    throw MaskDecodingWorkLimit();
  }
  final chars = text.characters.toList();
  var work = 0;
  for (final template in templates) {
    if (template.elements.length > 256) throw MaskDecodingWorkLimit();
    for (final formatted in [false, true]) {
      if ((interpretation == MaskInterpretation.raw && formatted) ||
          (interpretation == MaskInterpretation.formatted && !formatted)) {
        continue;
      }
      final slots = <String>[];
      void decode(int elementIndex, int offset) {
        if (++work > 10000 || matches.length >= 256) {
          throw MaskDecodingWorkLimit();
        }
        if (elementIndex == template.elements.length) {
          if (offset != chars.length) return;
          var i = 0;
          final result = template.elements
              .map((e) => e is MaskLiteral ? e.text : slots[i++])
              .join();
          final value = MaskedValue(
            template.name,
            slots,
            result,
            interpretation: formatted
                ? MaskInterpretation.formatted
                : MaskInterpretation.raw,
          );
          if (!matches.any(
            (m) =>
                m.template == value.template &&
                m.slots.length == value.slots.length &&
                m.slots.indexed.every((e) => e.$2 == value.slots[e.$1]),
          )) {
            matches.add(value);
          }
          return;
        }
        final element = template.elements[elementIndex];
        if (element is MaskLiteral) {
          if (!formatted) {
            decode(elementIndex + 1, offset);
          } else {
            final literal = element.text.characters.toList();
            if (offset + literal.length <= chars.length &&
                literal.indexed.every((e) => e.$2 == chars[offset + e.$1])) {
              decode(elementIndex + 1, offset + literal.length);
            }
          }
        } else if (element is MaskSlot) {
          if (!element.required) {
            slots.add('');
            decode(elementIndex + 1, offset);
            slots.removeLast();
          }
          if (offset < chars.length && element.accepts(chars[offset])) {
            slots.add(chars[offset]);
            decode(elementIndex + 1, offset + 1);
            slots.removeLast();
          }
        }
      }

      decode(0, 0);
    }
  }
  return matches;
}
