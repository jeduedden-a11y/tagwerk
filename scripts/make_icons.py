#!/usr/bin/env python3
"""The Tagwerk app icons, drawn from the geometry of LogoGeometry in App/Views/LogoViews.swift.

  py -3 scripts/make_icons.py                      SVGs and the animated preview in docs/
  py -3 scripts/make_icons.py --png                also the 1024-pixel PNGs of both icon sets
  py -3 scripts/make_icons.py --preview out.png    all six icons side by side, masked as on the Home Screen

PNGs are rendered by a headless Chrome or Edge (path in TAGWERK_CHROME, otherwise found automatically)
and stored without alpha channel, as App Store Connect expects. Standard library only.
"""
import json
import math
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "App" / "Assets.xcassets"
DOCS = ROOT / "docs"

# Same numbers as LogoGeometry (Swift). Progress 0: empty horizon, SUNRISE: Tagesbogen, 1: Bilanz-Rose.
SUNRISE = 0.35
OPACITIES = [0.72, 0.95, 0.62, 0.8, 0.5]
SUN_RADII = [296, 340, 378, 340, 296]
ROSE_RADII = [306, 380, 322, 290, 346]

# Standard: amber tones on warm black (the look of the tinted variant the user picked).
# Dark: the same, a shade deeper. Tinted: grayscale that iOS colours with the chosen tint.
PALETTES = {
    "any": {"top": "#2A1F14", "bottom": "#0E0A06", "ground": "#0A0704", "petal": "#F0B45C", "hub": "#FBD38D"},
    "dark": {"top": "#17100A", "bottom": "#040302", "ground": "#020101", "petal": "#F0B45C", "hub": "#FBD38D"},
    "tinted": {"top": "#1A1A1A", "bottom": "#000000", "ground": "#000000", "petal": "#FFFFFF", "hub": "#FFFFFF"},
}

ICONS = {"AppIcon": 1.0, "AppIconTagesbogen": SUNRISE}


def clamp(x):
    return min(1.0, max(0.0, x))


def lerp(a, b, t):
    return a + (b - a) * t


def ease_out(t):
    return 1 - (1 - t) ** 3


def ease_in_out(t):
    return 4 * t ** 3 if t < 0.5 else 1 - (-2 * t + 2) ** 3 / 2


def rise(p):
    return ease_out(clamp(p / SUNRISE))


def unfold(p):
    return ease_in_out(clamp((p - SUNRISE) / (1 - SUNRISE)))


def center(p):
    y = lerp(1180, 704, rise(p)) if p < SUNRISE else lerp(704, 548, unfold(p))
    return 512.0, y


def petal(k, p):
    """Edges in radians (clockwise on screen from three o'clock), radius and corner radius of petal k."""
    u = unfold(p)
    mid = -162 + (36 + 36 * u) * k
    half = lerp(14.5, 31, u)
    return math.radians(mid - half), math.radians(mid + half), lerp(SUN_RADII[k], ROSE_RADII[k], u), lerp(18, 20, u)


def hub(p):
    return lerp(96, 94, unfold(p))


def horizon(p):
    return lerp(704, 1110, unfold(p))


def disc(p):
    return 300 * unfold(p)


def petal_path(k, p):
    """A sector from the centre with rounded outer corners: circles touching the rim and the side."""
    ox, oy = center(p)
    a0, a1, r, c = petal(k, p)
    reach = r - c
    d = math.asin(c / reach)

    def pt(a, rr):
        return f"{ox + rr * math.cos(a):.2f} {oy + rr * math.sin(a):.2f}"

    side = reach * math.cos(d)
    return (f"M {ox:.2f} {oy:.2f} L {pt(a0, side)} A {c:.2f} {c:.2f} 0 0 1 {pt(a0 + d, r)} "
            f"A {r:.2f} {r:.2f} 0 0 1 {pt(a1 - d, r)} A {c:.2f} {c:.2f} 0 0 1 {pt(a1, side)} Z")


def svg(p, look):
    pal = PALETTES[look]
    ox, oy = center(p)
    out = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">',
        '  <defs>',
        '    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">',
        f'      <stop offset="0" stop-color="{pal["top"]}"/>',
        f'      <stop offset="1" stop-color="{pal["bottom"]}"/>',
        '    </linearGradient>',
        '  </defs>',
        '  <rect width="1024" height="1024" fill="url(#bg)"/>',
    ]
    if disc(p) > 0.5:
        out.append(f'  <circle cx="{ox:.2f}" cy="{oy:.2f}" r="{disc(p):.2f}" fill="{pal["petal"]}" fill-opacity="0.08"/>')
    for k in range(5):
        out.append(f'  <path d="{petal_path(k, p)}" fill="{pal["petal"]}" fill-opacity="{OPACITIES[k]}"/>')
    out.append(f'  <circle cx="{ox:.2f}" cy="{oy:.2f}" r="{hub(p):.2f}" fill="{pal["hub"]}"/>')
    h = horizon(p)
    if h - 13 < 1024:
        out.append(f'  <rect x="0" y="{h:.2f}" width="1024" height="{max(0.0, 1024 - h):.2f}" fill="{pal["ground"]}"/>')
        out.append(f'  <rect x="232" y="{h - 13:.2f}" width="560" height="26" rx="13" fill="{pal["hub"]}" fill-opacity="0.9"/>')
    out.append('</svg>')
    return "\n".join(out) + "\n"


# --- PNG without alpha ---------------------------------------------------------------------------

def read_png(path):
    data = pathlib.Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, idat, ihdr = 8, bytearray(), None
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", chunk)
        elif kind == b"IDAT":
            idat += chunk
        elif kind == b"IEND":
            break
    width, height, depth, ctype, _, _, interlace = ihdr
    if depth != 8 or interlace != 0 or ctype not in (2, 6):
        raise ValueError(f"unsupported PNG (depth {depth}, colour type {ctype}, interlace {interlace})")
    bpp = 3 if ctype == 2 else 4
    raw = zlib.decompress(bytes(idat))
    stride = width * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(height):
        f = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        if f == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                left = line[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + ((left + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        rows.append(line)
        prev = line
    return width, height, bpp, rows


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def write_rgb_png(path, width, height, bpp, rows):
    raw = bytearray()
    for line in rows:
        raw.append(0)
        if bpp == 4:
            rgb = bytearray(width * 3)
            rgb[0::3] = line[0::4]
            rgb[1::3] = line[1::4]
            rgb[2::3] = line[2::4]
            raw += rgb
        else:
            raw += line
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    pathlib.Path(path).write_bytes(png)


def find_browser():
    candidates = [os.environ.get("TAGWERK_CHROME", ""),
                  r"C:\Program Files\Google\Chrome\Application\chrome.exe",
                  r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
                  r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
                  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                  shutil.which("google-chrome") or "", shutil.which("chromium") or ""]
    for c in candidates:
        if c and os.path.exists(c):
            return c
    sys.exit("Kein Chrome oder Edge gefunden; Pfad in TAGWERK_CHROME angeben.")


def render(html, out, width, height, browser):
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        page = pathlib.Path(tmp) / "page.html"
        page.write_text(html, encoding="utf-8")
        shot = pathlib.Path(tmp) / "shot.png"
        subprocess.run([browser, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
                        "--no-default-browser-check", f"--user-data-dir={pathlib.Path(tmp) / 'profile'}",
                        "--force-device-scale-factor=1", f"--window-size={width},{height}",
                        f"--screenshot={shot}", page.as_uri()],
                       check=True, capture_output=True, timeout=180)
        w, h, bpp, rows = read_png(shot)
        if (w, h) != (width, height):
            raise SystemExit(f"Bild hat {w}x{h} statt {width}x{height}")
        write_rgb_png(out, w, h, bpp, rows)


def page(body, background="#000"):
    return (f'<!doctype html><html><head><meta charset="utf-8"><style>html,body{{margin:0;padding:0;'
            f'background:{background};overflow:hidden}}svg{{display:block}}</style></head><body>{body}</body></html>')


def contents(name):
    images = [{"filename": f"{name}-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]
    for look in ("dark", "tinted"):
        images.append({"appearances": [{"appearance": "luminosity", "value": look}],
                       "filename": f"{name}-1024-{look}.png", "idiom": "universal", "platform": "ios",
                       "size": "1024x1024"})
    return json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n"


def write_pngs(browser):
    for name, p in ICONS.items():
        folder = ASSETS / f"{name}.appiconset"
        folder.mkdir(parents=True, exist_ok=True)
        for look in PALETTES:
            suffix = "" if look == "any" else f"-{look}"
            out = folder / f"{name}-1024{suffix}.png"
            render(page(svg(p, look)), out, 1024, 1024, browser)
            print("wrote", out.relative_to(ROOT))
        (folder / "Contents.json").write_text(contents(name), encoding="utf-8", newline="\n")


def write_preview(out, browser):
    import base64

    def img(p, look):
        data = base64.b64encode(svg(p, look).encode()).decode()
        return f'<img src="data:image/svg+xml;base64,{data}" width="180" height="180">'

    # Background and caption colour per look: dark text on the light card, white on the dark ones.
    looks = [("any", "Standard", "#d9d4cc", "#1c1c1e"), ("dark", "Dunkel", "#111", "#fff"),
             ("tinted", "Getönt (iOS färbt ein)", "#2b2b2b", "#fff")]
    cells = []
    for name, title in (("AppIcon", "Bilanz-Rose"), ("AppIconTagesbogen", "Tagesbogen")):
        for look, label, bg, fg in looks:
            cells.append(f'<figure style="background:{bg};color:{fg}">{img(ICONS[name], look)}'
                         f'<figcaption>{title} · {label}</figcaption></figure>')
    html = ('<!doctype html><html><head><meta charset="utf-8"><style>'
            'html,body{margin:0;background:#f2f2f7;font:600 17px -apple-system,"Segoe UI",sans-serif;color:#1c1c1e}'
            '.grid{display:grid;grid-template-columns:repeat(3,260px);gap:20px;padding:28px}'
            'figure{margin:0;border-radius:24px;padding:26px 0 18px;display:grid;justify-items:center;gap:14px}'
            'img{border-radius:22.37%;box-shadow:0 8px 24px rgba(0,0,0,.28)}'
            'figcaption{font-size:14px}'
            '</style></head><body><div class="grid">' + "".join(cells) + '</div></body></html>')
    render(html, out, 3 * 260 + 2 * 20 + 56, 2 * 266 + 20 + 56, browser)
    print("wrote", out)


def write_animation():
    """docs/logo-animation.html: the in-app animation of TagwerkMark, for looking at it outside the app."""
    consts = json.dumps({"sunrise": SUNRISE, "opacities": OPACITIES, "sun": SUN_RADII, "rose": ROSE_RADII})
    pal = PALETTES["any"]
    html = """<!doctype html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tagwerk-Logo: Animation</title>
<style>
  :root { color-scheme: light dark; font-family: -apple-system, system-ui, "Segoe UI", sans-serif; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: Canvas; color: CanvasText; }
  main { display: grid; gap: 22px; justify-items: center; padding: 32px 20px; }
  .tile { width: 240px; height: 240px; border-radius: 22.37%; overflow: hidden; box-shadow: 0 12px 32px rgba(0,0,0,.28); }
  .tile svg { display: block; width: 100%; height: 100%; }
  .row { display: flex; gap: 10px; flex-wrap: wrap; justify-content: center; }
  button { font: inherit; font-size: 15px; padding: 8px 16px; border-radius: 999px; cursor: pointer;
           border: 1px solid color-mix(in srgb, CanvasText 22%, transparent); background: transparent; color: inherit; }
  button[aria-pressed="true"] { background: PETAL; border-color: PETAL; color: #20160c; }
  p { margin: 0; max-width: 30em; text-align: center; font-size: 14px; line-height: 1.45; opacity: .72; }
</style>
</head>
<body>
<main>
  <div class="tile">
    <svg viewBox="0 0 1024 1024" role="img" aria-label="Tagwerk-Logo">
      <defs>
        <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="TOP"/><stop offset="1" stop-color="BOTTOM"/>
        </linearGradient>
      </defs>
      <rect width="1024" height="1024" fill="url(#bg)"/>
      <circle id="disc" cx="512" cy="548" r="0" fill="PETAL" fill-opacity="0.08"/>
      <g id="petals"></g>
      <circle id="hub" cx="512" cy="704" r="96" fill="HUB"/>
      <rect id="ground" x="0" y="704" width="1024" height="320" fill="GROUND"/>
      <rect id="line" x="232" y="691" width="560" height="26" rx="13" fill="HUB" fill-opacity="0.9"/>
    </svg>
  </div>
  <div class="row">
    <button id="rose" aria-pressed="true">Bilanz-Rose</button>
    <button id="bogen" aria-pressed="false">Tagesbogen</button>
    <button id="again">Noch einmal</button>
  </div>
  <p>So bewegt sich das Logo in der App, in den Einstellungen und beim Einrichten: Die Sonne geht über dem Horizont auf
     und öffnet sich zur Bilanz-Rose, oder sie bleibt als Tagesbogen stehen. Mit „Bewegung reduzieren“ steht es still.</p>
</main>
<script>
const G = CONSTS;
const clamp = x => Math.min(1, Math.max(0, x));
const lerp = (a, b, t) => a + (b - a) * t;
const easeOut = t => 1 - Math.pow(1 - t, 3);
const easeInOut = t => t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
const rise = p => easeOut(clamp(p / G.sunrise));
const unfold = p => easeInOut(clamp((p - G.sunrise) / (1 - G.sunrise)));
const centerY = p => p < G.sunrise ? lerp(1180, 704, rise(p)) : lerp(704, 548, unfold(p));
const ns = "http://www.w3.org/2000/svg";
const petals = [];
for (let k = 0; k < 5; k++) {
  const el = document.createElementNS(ns, "path");
  el.setAttribute("fill", "PETAL");
  el.setAttribute("fill-opacity", G.opacities[k]);
  document.getElementById("petals").appendChild(el);
  petals.push(el);
}
function petalPath(k, p) {
  const u = unfold(p), oy = centerY(p), ox = 512;
  const mid = -162 + (36 + 36 * u) * k, half = lerp(14.5, 31, u);
  const a0 = (mid - half) * Math.PI / 180, a1 = (mid + half) * Math.PI / 180;
  const r = lerp(G.sun[k], G.rose[k], u), c = lerp(18, 20, u), reach = r - c, d = Math.asin(c / reach);
  const pt = (a, rr) => `${(ox + rr * Math.cos(a)).toFixed(2)} ${(oy + rr * Math.sin(a)).toFixed(2)}`;
  const side = reach * Math.cos(d);
  return `M ${ox} ${oy.toFixed(2)} L ${pt(a0, side)} A ${c} ${c} 0 0 1 ${pt(a0 + d, r)} ` +
         `A ${r} ${r} 0 0 1 ${pt(a1 - d, r)} A ${c} ${c} 0 0 1 ${pt(a1, side)} Z`;
}
function draw(p) {
  const oy = centerY(p), u = unfold(p), h = lerp(704, 1110, u);
  petals.forEach((el, k) => el.setAttribute("d", petalPath(k, p)));
  for (const id of ["hub", "disc"]) document.getElementById(id).setAttribute("cy", oy);
  document.getElementById("hub").setAttribute("r", lerp(96, 94, u));
  document.getElementById("disc").setAttribute("r", 300 * u);
  document.getElementById("ground").setAttribute("y", h);
  document.getElementById("ground").setAttribute("height", Math.max(0, 1024 - h));
  document.getElementById("line").setAttribute("y", h - 13);
}
const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
let current = 0, target = 1, frame = 0;
function animate(from, to, ms, ease) {
  cancelAnimationFrame(frame);
  const start = performance.now();
  const step = now => {
    const t = Math.min(1, (now - start) / ms);
    current = from + (to - from) * ease(t);
    draw(current);
    if (t < 1) frame = requestAnimationFrame(step);
  };
  frame = requestAnimationFrame(step);
}
function play() {
  if (reduce) { current = target; draw(current); return; }
  animate(0, target, 800 + 1800 * target, t => t);
}
function choose(to) {
  target = to;
  document.getElementById("rose").setAttribute("aria-pressed", String(to === 1));
  document.getElementById("bogen").setAttribute("aria-pressed", String(to !== 1));
  if (reduce) { current = to; draw(current); return; }
  animate(current, to, 1200, easeInOut);
}
document.getElementById("rose").onclick = () => choose(1);
document.getElementById("bogen").onclick = () => choose(G.sunrise);
document.getElementById("again").onclick = play;
draw(0);
setTimeout(play, 300);
</script>
</body>
</html>
"""
    for key, value in (("CONSTS", consts), ("PETAL", pal["petal"]), ("HUB", pal["hub"]), ("TOP", pal["top"]),
                       ("BOTTOM", pal["bottom"]), ("GROUND", pal["ground"])):
        html = html.replace(key, value)
    (DOCS / "logo-animation.html").write_text(html, encoding="utf-8", newline="\n")
    print("wrote docs/logo-animation.html")


def main(args):
    DOCS.mkdir(exist_ok=True)
    (DOCS / "icon.svg").write_text(svg(1.0, "any"), encoding="utf-8", newline="\n")
    (DOCS / "icon-tagesbogen.svg").write_text(svg(SUNRISE, "any"), encoding="utf-8", newline="\n")
    print("wrote docs/icon.svg, docs/icon-tagesbogen.svg")
    write_animation()
    if "--png" in args:
        write_pngs(find_browser())
    if "--preview" in args:
        i = args.index("--preview")
        out = pathlib.Path(args[i + 1]) if i + 1 < len(args) else ROOT / "icon-preview.png"
        write_preview(out, find_browser())


if __name__ == "__main__":
    main(sys.argv[1:])
