"""Generate an offline HTML slideshow for the Trelis brand candidates."""
from __future__ import annotations

import json
from pathlib import Path
from string import Template

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'assets' / 'brand'

TEMPLATE = Template('''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Trelis brand slideshow</title>
<style>
:root{color-scheme:dark;background:#090a0f;color:#eef0f6;font:15px/1.4 system-ui,sans-serif}
*{box-sizing:border-box}
body{margin:0;min-height:100vh;background:radial-gradient(circle at 50% 20%,#181a26,#090a0f 65%)}
main{min-height:100vh;display:grid;grid-template-rows:auto 1fr auto;padding:22px;gap:14px}
header,.controls{display:flex;align-items:center;justify-content:space-between;gap:16px}
h1{font:650 18px/1 system-ui,sans-serif;margin:0;letter-spacing:.02em}
header p{margin:0;color:#8f94a8;font-size:13px}
.stage{display:grid;grid-template-columns:auto minmax(0,1fr) auto;align-items:center;gap:16px;min-height:0}
figure{margin:auto;width:min(78vmin,640px);display:grid;gap:10px}
img{display:block;width:100%;aspect-ratio:1;border:1px solid #303344;background:#000;box-shadow:0 20px 80px #000a}
figcaption{display:flex;justify-content:space-between;gap:16px;color:#aeb3c4;font-family:Consolas,monospace;font-size:13px;min-height:1.4em}
button{border:1px solid #424659;background:#171925;color:#eef0f6;padding:9px 13px;font:650 13px system-ui,sans-serif;cursor:pointer}
button:hover{border-color:#aab0ff;background:#20233a}
.nav{font-size:26px;padding:10px 15px}
.controls{justify-content:center}
.controls .spacer{flex:1}
.status{color:#8f94a8;font-family:Consolas,monospace;font-size:12px}
.recommended{color:#c9b7ff;text-transform:uppercase;font-size:10px;letter-spacing:.14em}
@media(max-width:700px){.stage{grid-template-columns:1fr}.nav{display:none}main{padding:12px}figure{width:min(92vmin,640px)}}
</style>
</head>
<body>
<main data-slide-container>
<header><h1>Trelis brand slideshow</h1><p>50 generated terminal-theme candidates · 640×640</p></header>
<section class="stage" aria-live="polite">
<button class="nav" id="previous" aria-label="Previous slide">‹</button>
<figure><img id="slide" alt=""><figcaption><span id="caption"></span><span id="badge"></span></figcaption></figure>
<button class="nav" id="next" aria-label="Next slide">›</button>
</section>
<div class="controls">
<span class="status">←/→ navigate · space play/pause · Home/End jump</span>
<span class="spacer"></span>
<button id="autoplay" aria-pressed="false">Play</button>
<button id="previous-bottom">Previous</button>
<button id="next-bottom">Next</button>
<span class="status" id="counter"></span>
</div>
</main>
<script>
const slides = $slides_json;
const image = document.getElementById('slide');
const caption = document.getElementById('caption');
const badge = document.getElementById('badge');
const counter = document.getElementById('counter');
const playButton = document.getElementById('autoplay');
const autoplayMs = 2600;
let index = 0;
let timer = null;

function show(nextIndex, updateHash = true) {
  index = (nextIndex + slides.length) % slides.length;
  const slide = slides[index];
  image.src = slide.image;
  image.alt = 'Trelis candidate ' + slide.id + ': ' + slide.colourTheme + ' colour theme, ' + slide.structuralTheme + ' structural theme, ' + slide.layout + ' layout';
  caption.textContent = slide.id + ' · ' + slide.colourTheme + ' · ' + slide.structuralTheme + ' · ' + slide.layout;
  badge.textContent = slide.recommended ? 'recommended' : '';
  badge.className = slide.recommended ? 'recommended' : '';
  counter.textContent = (index + 1) + ' / ' + slides.length;
  if (updateHash) history.replaceState(null, '', '#' + (index + 1));
  const preload = new Image();
  preload.src = slides[(index + 1) % slides.length].image;
}
function next() { show(index + 1); }
function previous() { show(index - 1); }
function stop() {
  clearInterval(timer);
  timer = null;
  playButton.textContent = 'Play';
  playButton.setAttribute('aria-pressed', 'false');
}
function play() {
  timer = setInterval(next, autoplayMs);
  playButton.textContent = 'Pause';
  playButton.setAttribute('aria-pressed', 'true');
}
function toggleAutoplay() { timer ? stop() : play(); }
for (const id of ['next', 'next-bottom']) document.getElementById(id).addEventListener('click', next);
for (const id of ['previous', 'previous-bottom']) document.getElementById(id).addEventListener('click', previous);
playButton.addEventListener('click', toggleAutoplay);
image.addEventListener('click', next);
document.addEventListener('keydown', event => {
  if (event.key === 'ArrowRight') next();
  if (event.key === 'ArrowLeft') previous();
  if (event.key === ' ') {
    if (event.target instanceof HTMLElement && event.target.closest('button')) return;
    event.preventDefault();
    toggleAutoplay();
  }
  if (event.key === 'Home') show(0);
  if (event.key === 'End') show(slides.length - 1);
});
const initial = Number.parseInt(location.hash.slice(1), 10);
show(Number.isFinite(initial) && initial >= 1 ? initial - 1 : 0, false);
</script>
</body>
</html>
''')


def write_slideshow(out=OUT, records=None):
    if records is None:
        records = json.loads((out / 'manifest.json').read_text(encoding='utf-8'))['candidates']
    slides = [
        {
            'image': record['png'] if (out / record['png']).exists() else record['svg'],
            'id': record['id'],
            'colourTheme': record['colourTheme'],
            'structuralTheme': record['structuralTheme'],
            'layout': record['layout'],
            'recommended': bool(record['recommended']),
        }
        for record in records
    ]
    html = TEMPLATE.substitute(slides_json=json.dumps(slides, ensure_ascii=False))
    (out / 'slideshow.html').write_text(html, encoding='utf-8')


def main():
    write_slideshow()
    print(f'Generated {OUT / "slideshow.html"}')


if __name__ == '__main__':
    main()
