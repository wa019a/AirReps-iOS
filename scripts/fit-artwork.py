#!/usr/bin/env python3
"""Fit each AirPods/Max SVG's viewBox to its artwork, stroke widths included.

Usage:
  python3 scripts/fit-artwork.py          # rewrite viewBoxes and the iOS asset copies
  python3 scripts/fit-artwork.py --check  # exit 1 if any artwork would be clipped

Needs headless Chromium (uses getBBox, which the browser computes).
"""
import re, subprocess, sys, tempfile, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHROME = os.environ.get("CHROME", "/usr/bin/chromium-browser")
NAMES = ["airpro-case", "airpro-buds", "air3-case", "air3-buds", "max"]
PAD = 24  # extra units of breathing room beyond the stroke

MEASURE_JS = """
const s = document.querySelector('svg');
const b = s.getBBox();
let maxStroke = 0;
s.querySelectorAll('*').forEach(el => {
  const sw = parseFloat(getComputedStyle(el).strokeWidth) || 0;
  const st = getComputedStyle(el).stroke;
  if (st && st !== 'none') maxStroke = Math.max(maxStroke, sw);
});
document.getElementById('out').textContent =
  'BBOX ' + [b.x, b.y, b.width, b.height, maxStroke].join(' ');
"""

def measure(svg_text):
    html = ('<html><body style="margin:0"><div>' + svg_text + '</div>'
            '<div id="out"></div><script>' + MEASURE_JS + '</script></body></html>')
    with tempfile.NamedTemporaryFile('w', suffix='.html', delete=False) as f:
        f.write(html)
        path = f.name
    try:
        out = subprocess.run([CHROME, '--headless', '--no-sandbox', '--disable-gpu',
                              '--dump-dom', f'file://{path}'],
                             capture_output=True, text=True, timeout=90).stdout
    finally:
        os.unlink(path)
    m = re.search(r'BBOX ([-\d. ]+)', out)
    if not m:
        raise RuntimeError('could not measure artwork')
    x, y, w, h, stroke = map(float, m.group(1).split())
    return x, y, w, h, stroke

def viewbox_contains(vb, x, y, w, h, pad):
    # 0.25 units of slack absorbs the 0.1-unit rounding written into the viewBox.
    vx, vy, vw, vh = vb
    eps = 0.25
    return (x - pad + eps >= vx and y - pad + eps >= vy
            and x + w + pad - eps <= vx + vw and y + h + pad - eps <= vy + vh)

def main():
    check = '--check' in sys.argv
    failed = []
    for name in NAMES:
        src = os.path.join(ROOT, 'public', 'buds', name + '.svg')
        svg = open(src).read()
        x, y, w, h, stroke = measure(svg)
        need = stroke / 2 + PAD
        cur = re.search(r'viewBox="([^"]*)"', svg)
        cur_vb = tuple(map(float, cur.group(1).split())) if cur else None
        if check:
            if cur_vb is None or not viewbox_contains(cur_vb, x, y, w, h, need):
                failed.append(name)
                print(f'CLIPPED {name}: viewBox {cur_vb} does not contain artwork '
                      f'{(x, y, w, h)} + {need:.1f}')
            else:
                print(f'ok {name}')
            continue
        vb = f'{x - need:.1f} {y - need:.1f} {w + 2 * need:.1f} {h + 2 * need:.1f}'
        new = re.sub(r'viewBox="[^"]*"', f'viewBox="{vb}"', svg, count=1)
        new = new.replace(' width="1000" height="1000"', '', 1)
        open(src, 'w').write(new)
        asset = os.path.join(ROOT, 'ios', 'AirRepsStudio', 'Assets.xcassets',
                             name + '.imageset', name + '.svg')
        if os.path.isdir(os.path.dirname(asset)):
            open(asset, 'w').write(new)
        print(f'fitted {name}: viewBox {vb}')
    if check and failed:
        print('artwork would be clipped:', ', '.join(failed))
        sys.exit(1)

if __name__ == '__main__':
    main()
