"""Generate fifty square Trelis brand-image candidates.

The script intentionally uses only the Python standard library. SVG is the
source format; when a Chromium/Edge executable is available it also rasterizes
640x640 PNG copies for direct use in README files, issue threads, and social
previews.
"""
from __future__ import annotations

import json
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from html import escape
from pathlib import Path

from generate_color_themes import parse_specs

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'assets' / 'brand'
WIDTH = HEIGHT = 640
FONT = "'Cascadia Mono','Consolas','DejaVu Sans Mono',monospace"
RECOMMENDED_TONES = {26: 'dark', 30: 'light'}


SPECS = parse_specs(ROOT / 'tool' / 'generate_theme_atlas.py')


def unpack_palette(palette):
    page, surface, fg, muted, accent, selected, success, error, rule = palette
    return {
        'page': page,
        'surface': surface,
        'text': fg,
        'muted': muted,
        'accent': accent,
        'selected': selected,
        'success': success,
        'error': error,
        'rule': rule,
    }


class Canvas:
    def __init__(self, background: str, title: str, description: str):
        self.parts = [
            '<svg xmlns="http://www.w3.org/2000/svg" width="640" height="640" viewBox="0 0 640 640" role="img" aria-labelledby="title desc">',
            f'<title id="title">{escape(title)}</title>',
            f'<desc id="desc">{escape(description)}</desc>',
            '<rect width="640" height="640" fill="%s"/>' % background,
            f'<style>text{{font-family:{FONT};font-variant-ligatures:none;white-space:pre}}</style>',
        ]

    def rect(self, x, y, w, h, fill, stroke=None, opacity=1, rx=0):
        stroke_attr = f' stroke="{stroke}"' if stroke else ''
        rx_attr = f' rx="{rx}"' if rx else ''
        self.parts.append(
            f'<rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" fill="{fill}" opacity="{opacity:g}"{stroke_attr}{rx_attr}/>'
        )

    def line(self, x1, y1, x2, y2, color, width=1, opacity=1, dash=None):
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ''
        self.parts.append(
            f'<path d="M{x1:g} {y1:g} H{x2:g}" stroke="{color}" stroke-width="{width:g}" opacity="{opacity:g}"{dash_attr}/>'
            if y1 == y2
            else f'<path d="M{x1:g} {y1:g} L{x2:g} {y2:g}" stroke="{color}" stroke-width="{width:g}" opacity="{opacity:g}"{dash_attr}/>'
        )

    def text(self, x, y, value, color, size=14, weight=400, opacity=1, anchor='start', spacing=None):
        spacing_attr = f' letter-spacing="{spacing}"' if spacing is not None else ''
        self.parts.append(
            f'<text x="{x:g}" y="{y:g}" fill="{color}" font-size="{size:g}" font-weight="{weight}" opacity="{opacity:g}" text-anchor="{anchor}" xml:space="preserve"{spacing_attr}>{escape(str(value))}</text>'
        )

    def finish(self):
        self.parts.append('</svg>')
        return '\n'.join(self.parts)


def vocabulary(mode):
    return {
        'rail': ('❯', '✓', '□', '●', '○', '│', '█', '░'),
        'minimal': ('›', '✓', '·', '●', '○', ' ', '━', '─'),
        'ascii': ('>', '[x]', '[ ]', '(*)', '( )', '|', '#', '-'),
        'box': ('▸', '■', '□', '◉', '○', '│', '■', '·'),
        'bracket': ('»', '[✓]', '[ ]', '(●)', '( )', ' ', '▰', '▱'),
        'round': ('❯', '✓', '·', '●', '○', '│', '●', '·'),
        'form': ('>', '[x]', '[ ]', '(x)', '( )', '|', '■', '□'),
        'chevron': ('❯', '✓', '·', '◉', '○', ' ', '━', '─'),
        'plain': ('>', '[x]', '[ ]', '(x)', '( )', '|', '#', '.'),
        'double': ('»', '◆', '◇', '◆', '◇', '║', '█', '░'),
        'branch': ('↳', '[✓]', '[ ]', '(●)', '( )', '│', '▰', '▱'),
        'line': ('›', '✓', '–', '●', '○', ' ', '━', '─'),
        'block': ('▶', '[X]', '[ ]', '(X)', '( )', '┃', '█', '░'),
        'ledger': ('>', '[+]', '[-]', '(+)', '(-)', ':', '=', '.'),
        'colon': ('::', '[+]', '[ ]', '(+)', '( )', ':', '━', '·'),
    }[mode]


def clip_text(value, width, size):
    limit = max(8, int(width / (size * 0.61)))
    return value if len(value) <= limit else value[: max(0, limit - 1)] + '…'


def draw_rows(c: Canvas, x, y, width, rows, colors, font_size, row_height):
    for number, (value, role, selected) in enumerate(rows):
        baseline = y + number * row_height
        if selected:
            c.rect(x, baseline - font_size - 3, width, row_height - 1, colors['accent'])
        color = colors['selected'] if selected else colors[role]
        c.text(x + 6, baseline, clip_text(value, width - 12, font_size), color, font_size, 650 if selected else 400)


def draw_prompt(c: Canvas, mode, x, y, width, height, title, rows, hint, palette, compact=False):
    colors = unpack_palette(palette)
    fs = 11.5 if compact else 14
    row_h = 16 if compact else 21
    pad = 14 if compact else 18

    if mode in ('box', 'round', 'double'):
        rx = 10 if mode == 'round' else 0
        c.rect(x, y, width, height, 'none', colors['rule'], rx=rx)
        if mode == 'double':
            c.rect(x + 4, y + 4, width - 8, height - 8, 'none', colors['rule'], opacity=0.75)
        tx = x + pad
        title_y = y + (22 if compact else 27)
    elif mode in ('rail', 'branch'):
        c.line(x + 8, y + 8, x + 8, y + height - 8, colors['accent'], 2)
        if mode == 'branch':
            c.line(x + 8, y + 18, x + 16, y + 26, colors['accent'], 2)
        tx = x + 20
        title_y = y + (21 if compact else 26)
    elif mode == 'block':
        c.rect(x, y, width, 25 if compact else 31, colors['accent'])
        c.text(x + 10, y + (17 if compact else 21), title.upper(), colors['selected'], fs, 750)
        tx = x + pad
        title = ''
        title_y = y
    elif mode == 'form':
        c.text(x, y + (17 if compact else 21), title.upper(), colors['accent'], fs, 750)
        c.line(x, y + (25 if compact else 31), x + width, y + (25 if compact else 31), colors['rule'])
        c.line(x + 5, y + (31 if compact else 38), x + 5, y + height - 5, colors['rule'])
        tx = x + 15
        title = ''
        title_y = y
    elif mode == 'ledger':
        c.text(x, y + (17 if compact else 21), '01 / ' + title, colors['accent'], fs, 700)
        c.line(x, y + (25 if compact else 31), x + width, y + (25 if compact else 31), colors['rule'], dash='2 5')
        tx = x + pad
        title = ''
        title_y = y
    elif mode == 'colon':
        c.text(x, y + (17 if compact else 21), 'ask:' + title.lower().replace(' ', '_'), colors['accent'], fs, 700)
        tx = x + pad
        title = ''
        title_y = y
    elif mode == 'line':
        c.text(x, y + (17 if compact else 21), title, colors['accent'], fs, 700)
        c.line(x, y + (25 if compact else 31), x + min(width, 190), y + (25 if compact else 31), colors['accent'])
        tx = x + pad
        title = ''
        title_y = y
    else:
        prefix = {'ascii': '? ', 'bracket': '[ ', 'chevron': '❯ ', 'minimal': '', 'plain': ''}.get(mode, '')
        suffix = ' ]' if mode == 'bracket' else ('?' if mode == 'plain' else '')
        tx = x
        title_y = y + (17 if compact else 21)
        c.text(tx, title_y, prefix + title + suffix, colors['accent'], fs, 700)
        title = ''

    if title:
        c.text(tx, title_y, clip_text(title, width - (tx - x), fs), colors['accent'], fs, 700)

    body_x = x + pad
    body_y = y + (45 if compact else 58)
    body_width = width - pad * 2
    if mode in ('rail', 'branch'):
        body_x += 9
        body_width -= 9
    if mode in ('box', 'round', 'double'):
        body_width -= 4
    draw_rows(c, body_x, body_y, body_width, rows, colors, fs, row_h)

    if hint and not compact:
        c.text(x + pad, y + height - 10, clip_text(hint, width - pad * 2, 11), colors['muted'], 11)
    elif hint:
        c.text(x + pad, y + height - 7, clip_text(hint, width - pad * 2, 9.5), colors['muted'], 9.5)


def prompt_spec(kind, mode):
    arrow, yes, no, on, off, rail, fill, empty = vocabulary(mode)
    ascii_like = mode in ('ascii', 'plain', 'form', 'ledger')
    cursor = '_' if ascii_like else '▏'
    if kind == 'input':
        return 'Project name', [(arrow + ' trelis' + cursor, 'accent', False)], 'editable default / enter accepts'
    if kind == 'choice':
        return 'Choose a template', [
            (arrow + ' Starter', 'accent', True),
            ('  Library', 'text', False),
            ('  Workspace', 'text', False),
        ], 'move / enter select'
    if kind == 'multi':
        return 'Add integrations', [
            (arrow + ' ' + yes + ' Lint', 'accent', True),
            ('  ' + yes + ' Tests', 'success', False),
            ('  ' + no + ' Docs', 'muted', False),
        ], 'space toggles / enter accepts'
    if kind == 'secret':
        mask = '*' * 11 if ascii_like else '•' * 11
        return 'Access token', [(arrow + ' ' + mask + cursor, 'accent', False)], 'hidden entry / paste supported'
    if kind == 'schedule':
        return 'Backup schedule', [
            (arrow + ' [0] [2] [*] [*] [1]', 'accent', False),
            ('  Every Monday at 02:00', 'success', False),
        ], 'structured cells / preview included'
    if kind == 'color':
        return 'Accent color', [
            (arrow + ' #8A6FBF', 'accent', False),
            ('  RGB 138 / 111 / 191', 'muted', False),
        ], 'hex / rgb / hsl notations'
    if kind == 'keybind':
        return 'Bind shortcut', [
            (arrow + ' [ Ctrl ] [ K ]', 'accent', True),
            ('  declaration selected · unverified', 'muted', False),
        ], 'cycle symbols / enter submits'
    if kind == 'progress':
        return 'Install packages', [
            ('  ' + fill * 10 + empty * 5 + '  64%', 'accent', False),
            ('  resolving registry metadata', 'muted', False),
        ], 'live feedback / coordinated repaint'
    if kind == 'boolean':
        return 'Create project?', [(arrow + ' Yes  /  No', 'accent', True)], 'Y/n / explicit cancellation'
    return 'Release notes', [
        ('1  Ship a smaller CLI.', 'text', False),
        ('2  Keep the good defaults.', 'text', False),
        ('3  ' + cursor, 'accent', False),
    ], 'multiline / ctrl+j finishes'


def terminal_frame(c: Canvas, x, y, width, height, palette, title):
    colors = unpack_palette(palette)
    c.rect(x, y, width, height, colors['surface'], colors['rule'])
    c.line(x, y + 31, x + width, y + 31, colors['rule'])
    c.rect(x + 13, y + 11, 9, 9, colors['error'], opacity=0.85)
    c.rect(x + 28, y + 11, 9, 9, colors['muted'], opacity=0.85)
    c.rect(x + 43, y + 11, 9, 9, colors['success'], opacity=0.85)
    c.text(x + 62, y + 20, title, colors['muted'], 10.5)
    return x + 16, y + 40, width - 32, height - 50


def chips(c: Canvas, x, y, labels, colors):
    xx = x
    for label in labels:
        width = len(label) * 7.2 + 22
        c.rect(xx, y, width, 26, colors['surface'], colors['rule'])
        c.text(xx + width / 2, y + 17, label, colors['accent'], 10.5, 650, anchor='middle')
        xx += width + 10


def header(c: Canvas, eyebrow, title, subtitle, colors, title_size=42):
    c.text(48, 48, eyebrow.upper(), colors['muted'], 11, 650, spacing=1.8)
    c.text(48, 48 + title_size, title, colors['text'], title_size, 750)
    c.text(48, 48 + title_size + 28, subtitle, colors['muted'], 14)


def footer(c: Canvas, index, theme_name, mode, colors):
    c.line(48, 588, 592, 588, colors['rule'])
    c.text(48, 613, f'{index:02} / 50  ·  {theme_name}', colors['muted'], 10.5)
    c.text(592, 613, mode.upper(), colors['accent'], 10.5, 700, anchor='end')


def background_pattern(c: Canvas, mode, colors):
    arrow, yes, no, on, off, rail, fill, empty = vocabulary(mode)
    glyphs = [rail, fill, empty, arrow, '+', '·']
    for row in range(9):
        for col in range(8):
            glyph = glyphs[(row * 3 + col) % len(glyphs)]
            c.text(32 + col * 82, 36 + row * 72, glyph * (2 if glyph in ('+', '·') else 1), colors['rule'], 12, opacity=0.22)


def hero(index, spec):
    name, slug, mode, description, palette = spec
    colors = unpack_palette(palette)
    title = f'Trelis terminal theme candidate {index:02}: {name}'
    desc = (
        f'A 640 by 640 terminal brand image for Trelis. This hero uses the {name} colour theme '
        f'and the {mode} structural theme to represent a Dart prompting library '
        f'with many colour themes and structural themes.'
    )
    c = Canvas(colors['page'], title, desc)
    background_pattern(c, mode, colors)
    header(c, 'Trelis / terminal prompting', 'Trelis', 'structured prompts for Dart terminals', colors)
    tx, ty, tw, th = terminal_frame(c, 44, 154, 552, 364, palette, f'trelis — {name.lower()} / {mode}')
    kind = ('input', 'choice', 'multi', 'secret', 'schedule', 'color', 'keybind', 'progress', 'boolean', 'multiline')[index % 10]
    label, rows, hint = prompt_spec(kind, mode)
    draw_prompt(c, mode, tx + 8, ty + 12, tw - 16, th - 44, label, rows, hint, palette)
    c.line(tx + 2, ty + th - 34, tx + tw - 2, ty + th - 34, colors['rule'])
    c.text(tx + 8, ty + th - 11, '✓ accepted  ·  esc cancelled  ·  eof restored', colors['success'], 11)
    chips(c, 48, 540, ['15 structural themes', '45 colour themes', 'rich + linear'], colors)
    footer(c, index, name, mode, colors)
    return c.finish()


def atlas(index, spec):
    name, slug, mode, description, palette = spec
    colors = unpack_palette(palette)
    title = f'Trelis terminal theme atlas candidate {index:02}: {name}'
    desc = (
        f'A 640 by 640 terminal brand image for Trelis. This atlas arranges several combinations of colour theme '
        f'and structural theme, showing that the Dart prompting library supports '
        f'many presentation combinations.'
    )
    c = Canvas(colors['page'], title, desc)
    header(c, 'Trelis / theme atlas', 'Many themes.', 'one terminal component vocabulary', colors, 34)
    kinds = ('input', 'choice', 'progress')
    for row in range(3):
        other = SPECS[(index - 1 + row * 13) % len(SPECS)]
        other_name, other_slug, other_mode, _, other_palette = other
        y = 132 + row * 130
        tx, ty, tw, th = terminal_frame(c, 48, y, 544, 124, other_palette, other_name.lower())
        label, rows, hint = prompt_spec(kinds[row], other_mode)
        draw_prompt(c, other_mode, tx, ty + 2, tw, th - 2, label, rows[:3], None, other_palette, compact=True)
        c.text(544, y + 20, other_mode.upper(), unpack_palette(other_palette)['accent'], 9.5, 700, anchor='end')
    chips(c, 48, 540, ['input', 'choice', 'feedback'], colors)
    footer(c, index, name, mode, colors)
    return c.finish()


def mosaic(index, spec):
    name, slug, mode, description, palette = spec
    colors = unpack_palette(palette)
    title = f'Trelis terminal component mosaic candidate {index:02}: {name}'
    desc = (
        f'A 640 by 640 terminal brand image for Trelis. This mosaic places input, choice, '
        f'structured values and feedback in a Dart prompting library, using the {name} '
        f'colour theme and {mode} structural theme.'
    )
    c = Canvas(colors['page'], title, desc)
    header(c, 'Trelis / components', 'Trelis', 'terminal prompts · input · choice · values · feedback', colors, 34)
    kinds = ('input', 'choice', 'schedule', 'progress')
    positions = ((44, 118), (326, 118), (44, 304), (326, 304))
    for slot, ((x, y), kind) in enumerate(zip(positions, kinds)):
        other = SPECS[(index - 1 + slot * 11) % len(SPECS)]
        other_name, _, other_mode, _, other_palette = other
        tx, ty, tw, th = terminal_frame(c, x, y, 270, 168, other_palette, other_name.lower())
        label, rows, hint = prompt_spec(kind, other_mode)
        draw_prompt(c, other_mode, tx, ty + 2, tw, th - 2, label, rows[:3], None, other_palette, compact=True)
    chips(c, 48, 502, ['typed values', 'explicit outcomes', 'unicode aware'], colors)
    footer(c, index, name, mode, colors)
    return c.finish()


def flow(index, spec):
    name, slug, mode, description, palette = spec
    colors = unpack_palette(palette)
    arrow = vocabulary(mode)[0]
    title = f'Trelis terminal prompt-flow candidate {index:02}: {name}'
    desc = (
        f'A 640 by 640 terminal brand image for Trelis. This prompt flow uses the {name} colour theme '
        f'and {mode} structural theme to show multi-step terminal input in a Dart prompting library.'
    )
    c = Canvas(colors['page'], title, desc)
    background_pattern(c, mode, colors)
    header(c, 'Trelis / guided flow', 'Guided input.', 'a wizard without leaving the terminal', colors, 34)
    tx, ty, tw, th = terminal_frame(c, 44, 142, 552, 384, palette, 'trelis — new workspace')
    rows = [
        ('1  Project       trelis', 'success', False),
        (arrow + ' 2  Runtime       Dart', 'accent', True),
        ('3  Features     [x] tests  [x] docs', 'text', False),
        ('4  Review       ready', 'muted', False),
    ]
    draw_prompt(c, mode, tx + 8, ty + 10, tw - 16, th - 74, 'New workspace', rows, 'enter next / alt+left back / escape cancels', palette)
    c.text(tx + 20, ty + th - 58, 'progress', colors['muted'], 10)
    c.rect(tx + 92, ty + th - 69, 300, 10, colors['rule'])
    c.rect(tx + 92, ty + th - 69, 168, 10, colors['accent'])
    c.text(tx + 404, ty + th - 58, '56%', colors['accent'], 10, 700)
    chips(c, 48, 540, ['editable defaults', 'validation', 'review stage'], colors)
    footer(c, index, name, mode, colors)
    return c.finish()


def mark(index, spec):
    name, slug, mode, description, palette = spec
    colors = unpack_palette(palette)
    arrow = vocabulary(mode)[0]
    title = f'Trelis terminal mark candidate {index:02}: {name}'
    desc = (
        f'A 640 by 640 terminal brand image for Trelis. This mark combines a large terminal '
        f'glyph with a live-looking prompt specimen from a Dart prompting library in the {name} colour theme '
        f'and {mode} structural theme.'
    )
    c = Canvas(colors['page'], title, desc)
    c.text(520, 500, arrow, colors['accent'], 310, 750, opacity=0.12, anchor='middle')
    background_pattern(c, mode, colors)
    c.text(48, 52, 'DART TERMINAL PROMPTS', colors['muted'], 11, 650, spacing=2.0)
    c.text(48, 116, 'Trelis', colors['text'], 62, 800)
    c.text(48, 145, 'rich prompts · linear transcripts · typed values', colors['muted'], 13.5)
    tx, ty, tw, th = terminal_frame(c, 92, 204, 456, 282, palette, 'trelis')
    kind = ('choice', 'input', 'multi', 'keybind', 'color')[index % 5]
    label, rows, hint = prompt_spec(kind, mode)
    draw_prompt(c, mode, tx + 4, ty + 8, tw - 8, th - 30, label, rows, hint, palette)
    chips(c, 92, 516, ['15 structural themes', '45 colour themes'], colors)
    c.text(548, 537, '640×640', colors['muted'], 10.5, anchor='end')
    footer(c, index, name, mode, colors)
    return c.finish()


LAYOUTS = [
    ('hero', hero),
    ('atlas', atlas),
    ('mosaic', mosaic),
    ('flow', flow),
    ('mark', mark),
]


def build_candidates():
    records = []
    for index in range(1, 51):
        spec = SPECS[(index - 1) % len(SPECS)]
        layout_name, layout = LAYOUTS[(index - 1) // 10]
        svg = layout(index, spec)
        stem = f'trelis-{index:02}'
        svg_path = OUT / f'{stem}.svg'
        if not svg_path.exists() or svg_path.read_text(encoding='utf-8') != svg:
            svg_path.write_text(svg, encoding='utf-8')
            png_path = OUT / f'{stem}.png'
            if png_path.exists():
                png_path.unlink()
        name, slug, mode, description, palette = spec
        records.append({
            'id': stem,
            'svg': f'{stem}.svg',
            'png': f'{stem}.png',
            'colourTheme': name,
            'colourThemeSlug': slug,
            'structuralTheme': mode,
            'layout': layout_name,
            'recommended': index in RECOMMENDED_TONES,
        })
    return records


def browser_candidates():
    edge = Path(r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe')
    chrome = Path(r'C:\Program Files\Google\Chrome\Application\chrome.exe')
    candidates = []
    if edge.exists():
        candidates.append(str(edge))
    if chrome.exists():
        candidates.append(str(chrome))
    for name in ('msedge', 'chrome', 'chromium', 'chromium-browser', 'google-chrome'):
        found = shutil.which(name)
        if found:
            candidates.append(found)
    return candidates


def write_sprite(records, sprite_html):
    images = ''.join(
        f'<img src="{record["svg"]}" alt="">'
        for record in records
    )
    html = (
        '<!doctype html><meta charset="utf-8">'
        '<style>body{margin:0;display:grid;grid-template-columns:repeat(10,640px);width:6400px}'
        'img{display:block;width:640px;height:640px}</style>'
        + images
    )
    sprite_html.write_text(html, encoding='utf-8')


def ps_quote(path):
    return str(path).replace("'", "''")


def crop_with_powershell(sprite_png, records, powershell):
    entries = []
    for record in records:
        number = int(record['id'].rsplit('-', 1)[1])
        col = (number - 1) % 10
        row = (number - 1) // 10
        out = (OUT / record['png']).resolve()
        entries.append(f"  @{{X={col * 640};Y={row * 640};Out='{ps_quote(out)}'}}")
    script = '\n'.join([
        'Add-Type -AssemblyName System.Drawing',
        f"$source = [System.Drawing.Bitmap]::FromFile('{ps_quote(sprite_png.resolve())}')",
        'try {',
        '  $items = @(',
        ',\n'.join(entries),
        '  )',
        '  foreach ($item in $items) {',
        '    $dest = [System.Drawing.Bitmap]::new(640, 640)',
        '    $graphics = [System.Drawing.Graphics]::FromImage($dest)',
        '    $sourceRect = [System.Drawing.Rectangle]::new($item.X, $item.Y, 640, 640)',
        '    $destRect = [System.Drawing.Rectangle]::new(0, 0, 640, 640)',
        '    $graphics.DrawImage($source, $destRect, $sourceRect, [System.Drawing.GraphicsUnit]::Pixel)',
        '    $dest.Save($item.Out, [System.Drawing.Imaging.ImageFormat]::Png)',
        '    $graphics.Dispose()',
        '    $dest.Dispose()',
        '  }',
        '} finally {',
        '  $source.Dispose()',
        '}',
        '',
    ])
    with tempfile.NamedTemporaryFile('w', suffix='.ps1', delete=False, encoding='utf-8') as script_file:
        script_file.write(script)
        script_path = script_file.name
    try:
        result = subprocess.run(
            [powershell, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script_path],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=30,
        )
    finally:
        Path(script_path).unlink(missing_ok=True)
    if result.returncode != 0:
        raise RuntimeError('PowerShell sprite crop failed: ' + result.stderr.decode(errors='replace')[-500:])


def rasterize_individual(browser, records):
    def rasterize_one(record):
        stem = record['id']
        svg = OUT / record['svg']
        png = OUT / record['png']
        if png.exists() and png.stat().st_mtime >= svg.stat().st_mtime:
            return stem
        with tempfile.TemporaryDirectory(prefix='trelis-brand-') as profile:
            command = [
                browser,
                '--headless',
                '--disable-gpu',
                '--force-device-scale-factor=1',
                '--hide-scrollbars',
                '--window-size=640,640',
                f'--user-data-dir={profile}',
                f'--screenshot={png}',
                svg.resolve().as_uri(),
            ]
            result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
        if result.returncode != 0 or not png.exists():
            raise RuntimeError(f'PNG rasterization failed for {stem}: {result.stderr.decode(errors="replace")[-500:]}')
        return stem

    failures = []
    with ThreadPoolExecutor(max_workers=5) as pool:
        futures = {pool.submit(rasterize_one, record): record for record in records}
        for future in as_completed(futures):
            try:
                future.result()
            except Exception as error:
                failures.append(str(error))
    if failures:
        raise RuntimeError('\n'.join(failures[:5]))


def rasterize(records):
    stale = []
    for record in records:
        svg = OUT / record['svg']
        png = OUT / record['png']
        if not png.exists() or png.stat().st_mtime < svg.stat().st_mtime:
            stale.append(record)
    if not stale:
        return True

    browsers = browser_candidates()
    if not browsers:
        print('No Chromium-compatible browser found; SVG files were generated, PNG files were not.')
        return False
    browser = browsers[0]
    sprite_html = OUT / 'brand-sprite.html'
    sprite_png = OUT / 'brand-sprite.png'
    write_sprite(records, sprite_html)
    command = [
        browser,
        '--headless',
        '--disable-gpu',
        '--force-device-scale-factor=1',
        '--hide-scrollbars',
        '--window-size=6400,3200',
        f'--screenshot={sprite_png}',
        sprite_html.resolve().as_uri(),
    ]
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=90)
    if result.returncode != 0 or not sprite_png.exists():
        sprite_html.unlink(missing_ok=True)
        sprite_png.unlink(missing_ok=True)
        print('Sprite rasterization failed; falling back to per-candidate captures.')
        rasterize_individual(browser, stale)
        return True

    powershell = shutil.which('powershell') or shutil.which('powershell.exe')
    if not powershell:
        windows_powershell = Path(r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe')
        if windows_powershell.exists():
            powershell = str(windows_powershell)
    if powershell:
        crop_with_powershell(sprite_png, records, powershell)
        sprite_html.unlink(missing_ok=True)
        sprite_png.unlink(missing_ok=True)
        return True

    sprite_html.unlink(missing_ok=True)
    sprite_png.unlink(missing_ok=True)
    print('PowerShell is unavailable; falling back to per-candidate captures.')
    rasterize_individual(browser, stale)
    return True


def write_recommended_exports(records, pngs):
    extension = 'png' if pngs else 'svg'
    exports = []
    for record in records:
        if not record['recommended']:
            continue
        index = int(record['id'][-2:])
        tone = RECOMMENDED_TONES[index]
        source = OUT / record[extension]
        destination = OUT / f'trelis-recommended-{tone}.{extension}'
        shutil.copyfile(source, destination)
        exports.append({
            'tone': tone,
            'sourceId': record['id'],
            'file': destination.name,
        })
    return exports


def write_manifest(records, pngs, exports):
    manifest = {
        'width': WIDTH,
        'height': HEIGHT,
        'format': 'square brand-image candidates',
        'pngRasterized': pngs,
        'recommendedIds': [record['id'] for record in records if record['recommended']],
        'recommendedExports': exports,
        'candidates': records,
    }
    (OUT / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')


def write_index(records, exports):
    export_links = ' · '.join(
        f'<a href="{export["file"]}">{export["file"]}</a>'
        for export in exports
    )
    cards = []
    for record in records:
        cls = ' class="recommended"' if record['recommended'] else ''
        badge = '<b>recommended</b>' if record['recommended'] else ''
        image = record['png'] if (OUT / record['png']).exists() else record['svg']
        cards.append(
            f'<figure{cls}><img src="{image}" alt="Trelis {record["id"]}: {record["colourTheme"]} colour theme, '
            f'{record["structuralTheme"]} structural theme, {record["layout"]} layout">'
            f'<figcaption>{badge}<span>{record["id"]}</span><small>{record["colourTheme"]} · {record["structuralTheme"]} · {record["layout"]}</small></figcaption></figure>'
        )
    html = f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Trelis brand candidates</title>
<style>
body{{margin:0;background:#101014;color:#eee;font:15px/1.5 system-ui,sans-serif}}
main{{max-width:1320px;margin:auto;padding:32px}}
h1{{font-size:32px;margin:0 0 4px}}p{{color:#aaa;margin-top:0}}a{{color:#b6a2ff}}
section{{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:18px}}
figure{{margin:0;background:#1b1c22;border:1px solid #343642;padding:10px}}
figure.recommended{{border-color:#b6a2ff;box-shadow:0 0 0 2px #b6a2ff55}}
img{{width:100%;display:block;background:#000}}
figcaption{{display:grid;gap:2px;padding-top:8px}}small{{color:#999}}b{{color:#b6a2ff;text-transform:uppercase;font-size:11px;letter-spacing:.12em}}
</style>
</head>
<body>
<main>
<h1>Trelis brand candidates</h1>
<p>Fifty generated 640×640 terminal-theme images. Final image exports: {export_links}. The two marked candidates are the recommended dark/light pair. <a href="slideshow.html">Open the slideshow</a>.</p>
<section>{''.join(cards)}</section>
</main>
</body>
</html>
'''
    (OUT / 'index.html').write_text(html, encoding='utf-8')


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    records = build_candidates()
    pngs = rasterize(records)
    exports = write_recommended_exports(records, pngs)
    write_manifest(records, pngs, exports)
    write_index(records, exports)
    from generate_brand_slideshow import write_slideshow
    write_slideshow(OUT, records)
    print(f'Generated {len(records)} SVG candidates in {OUT}')
    if pngs:
        print(f'PNG candidates are current at 640x640')


if __name__ == '__main__':
    main()
