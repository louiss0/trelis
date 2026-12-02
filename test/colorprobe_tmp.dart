import 'package:trelis/src/testing/compat_api.dart';

void show(String label, StringBuffer out) {
  print('=== $label');
  print(out.toString().replaceAll('\x1b', '<ESC>').replaceAll('\r', '<CR>'));
}

void main() async {
  var out = StringBuffer();
  var result = await ColorInput('Color').prompt(
    source: ScriptedInput(Stream.value('#abc\r'), out),
    mode: PromptMode.linear,
  );
  print('linear valid result: ${result.runtimeType}');
  show('linear valid', out);

  out = StringBuffer();
  result = await ColorInput('Color').prompt(
    source: ScriptedInput(Stream.value('#abc\r'), out,
      outputProfile: OutputProfile(cursor: CapabilitySupport.supported, geometry: OutputGeometry.fixed(columns: 80, rows: 24))),
    mode: PromptMode.rich,
  );
  print('rich valid result: ${result.runtimeType}');
  show('rich valid', out);

  out = StringBuffer();
  result = await ColorInput('Color').prompt(
    source: ScriptedInput(Stream.value('zz\x1b\x03'), out),
    mode: PromptMode.linear,
  );
  print('linear invalid cancel result: ${result.runtimeType}');
  show('linear invalid', out);
}
