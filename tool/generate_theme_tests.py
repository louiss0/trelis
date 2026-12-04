"""Generate structural theme factory tests from the Plain template.

`factories` is the public instance API template. The generated target may not
be edited by hand.
"""

import subprocess
import sys

from lf_output import enforce_lf, write_lf

theme = sys.argv[1]
name = theme.capitalize() + 'Theme'

with open('test/plain_theme_factories_test.dart', 'r', encoding='utf-8') as f:
    source = f.read()

result = source.replace('PlainTheme', name)
result = result.replace('plain_theme', f'{theme}_theme')
result = result.replace('PromptStructure.plain', f'PromptStructure.{theme}')

out_path = f'test/{theme}_theme_factories_test.dart'
write_lf(out_path, result)

subprocess.run(['dart', 'format', out_path], check=True,
               stdout=subprocess.DEVNULL)
# The formatter preserves the file's existing line endings, so the LF
# policy is enforced again after formatting rather than assumed.
enforce_lf(out_path)
print(f'generated {out_path}')
