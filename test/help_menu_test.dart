import 'package:test/test.dart';
import 'package:trelis/src/help_menu.dart';

void main() {
  test('renders tight sections with warnings and restrictions at the top and aligned columns', () {
    final menu = HelpMenu(
      title: 'FilePicker — Browsing /repo',
      warnings: const ['Nothing is created, opened, or changed.'],
      restrictions: const ['Base is not a sandbox.'],
      shortcuts: const [
        HelpEntry('Up/Down', 'Move focus'),
        HelpEntry('Ctrl+C', 'Interrupt'),
      ],
      commands: const [
        HelpEntry('/parent', 'Move to parent directory'),
        HelpEntry('/links', 'Approve one linked open'),
      ],
      commandNote: shortCommandQuotingNote,
      format: const ['Select one existing file.'],
      notes: const ['Custom note'],
    );

    final rendered = menu.render();
    expect(rendered, isNot(contains('\n\n')));
    expect(
      rendered.split('\n'),
      equals([
        'Help: FilePicker — Browsing /repo',
        'Warnings:',
        '  - Nothing is created, opened, or changed.',
        'Restrictions:',
        '  - Base is not a sandbox.',
        'Shortcuts:',
        '  Up/Down  Move focus',
        '  Ctrl+C   Interrupt',
        'Commands:',
        '  /parent  Move to parent directory',
        '  /links   Approve one linked open',
        '  Note: $shortCommandQuotingNote',
        'Format:',
        '  - Select one existing file.',
        'Notes:',
        '  - Custom note',
      ]),
    );
  });

  test('omits empty sections and splits multi-line entries cleanly', () {
    final menu = HelpMenu(
      title: 'TextInput',
      restrictions: const ['A value is required.'],
      shortcuts: const [HelpEntry('Enter', 'Submit')],
      notes: const ['First line\nSecond line', ''],
    );

    expect(
      menu.render().split('\n'),
      equals([
        'Help: TextInput',
        'Restrictions:',
        '  - A value is required.',
        'Shortcuts:',
        '  Enter  Submit',
        'Notes:',
        '  - First line',
        '  - Second line',
      ]),
    );
  });

  test(
    'supports custom commands heading such as Actions or Commands (via /)',
    () {
      final menu = HelpMenu(
        title: 'Password — Actions',
        commandsHeading: 'Actions',
        commands: const [
          HelpEntry('submit', 'Validate and accept'),
          HelpEntry('clear', 'Clear and re-enter'),
        ],
      );

      expect(
        menu.render().split('\n'),
        equals([
          'Help: Password — Actions',
          'Actions:',
          '  submit  Validate and accept',
          '  clear   Clear and re-enter',
        ]),
      );
    },
  );
}
