#!/usr/bin/env python3
"""Renders the app icon from Android's adaptive icon (ic_launcher_background.xml, a teal
gradient, and ic_launcher_foreground.xml, the rial sign, which Android also uses as the
monochrome layer) into Riyal/Resources/Assets.xcassets/AppIcon.appiconset. Generated; run
again if Android's icon changes.

    tools/icons/app_icon.py [--riyal ../Riyal] [--chrome google-chrome]

Needs headless Chrome (or Chromium) to draw the SVG; nothing else outside Python.

Android draws a 108dp layer but a launcher shows only the middle 72dp of it (the rest is
room for its mask to move and crop). iOS shows the whole square, rounding the corners
itself, so the middle 72dp is what fills the 1024 px square: the sign then takes the share
of the icon it takes on an Android home screen.

Three images, one 1024 px each (iOS 17 reads the first; iOS 18+ picks by appearance):
- AppIcon.png: the gradient and the white sign, no transparency (the App Store refuses an
  icon with an alpha channel).
- AppIcon-Dark.png: the sign alone, in a lighter teal of the same family, on transparency;
  iOS lays its own dark ground behind it, as Apple's guidelines ask.
- AppIcon-Tinted.png: the sign alone in white on transparency (Android's monochrome layer);
  iOS colours it by the user's tint.
"""
import argparse
import os
import re
import struct
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zlib

A = "{http://schemas.android.com/apk/res/android}"
AAPT = "{http://schemas.android.com/aapt}"
here = os.path.dirname(os.path.abspath(__file__))
repo = os.path.dirname(os.path.dirname(here))
p = argparse.ArgumentParser()
p.add_argument("--riyal", default=os.path.join(repo, "..", "Riyal"))
p.add_argument("--chrome", default="google-chrome")
args = p.parse_args()

SIZE = 1024
VISIBLE = (18, 18, 72, 72)  # the part of Android's 108dp layer a launcher shows
DARK_INK = "#26A69A"  # Material teal 400; the light icon's ground is teal 600 (#00897B)
drawable = os.path.join(args.riyal, "app/src/main/res/drawable")


def argb(value):
    """Android's #AARRGGBB (or #RRGGBB) as an SVG colour and opacity."""
    v = value.lstrip("#")
    alpha = int(v[:2], 16) / 255 if len(v) == 8 else 1.0
    return "#" + v[-6:], alpha


def background():
    root = ET.parse(os.path.join(drawable, "ic_launcher_background.xml")).getroot()
    paths = root.findall("path")
    assert len(paths) == 1 and root.find("group") is None, "background: one plain path"
    path = paths[0]
    grad = path.find(AAPT + "attr/gradient")
    assert grad is not None and grad.get(A + "type") == "linear", "background: a linear gradient"
    start, start_a = argb(grad.get(A + "startColor"))
    end, end_a = argb(grad.get(A + "endColor"))
    defs = (
        '<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="%s" y1="%s" x2="%s" y2="%s">'
        '<stop offset="0" stop-color="%s" stop-opacity="%s"/>'
        '<stop offset="1" stop-color="%s" stop-opacity="%s"/></linearGradient>'
        % (grad.get(A + "startX"), grad.get(A + "startY"), grad.get(A + "endX"), grad.get(A + "endY"),
           start, start_a, end, end_a)
    )
    return defs, '<path d="%s" fill="url(#g)"/>' % path.get(A + "pathData")


def foreground(ink=None):
    """The sign's group as SVG; `ink` replaces its fill colour."""
    root = ET.parse(os.path.join(drawable, "ic_launcher_foreground.xml")).getroot()
    groups = root.findall("group")
    assert len(groups) == 1 and not root.findall("path"), "foreground: one group"
    g = groups[0]
    sx, sy = float(g.get(A + "scaleX", "1")), float(g.get(A + "scaleY", "1"))
    tx, ty = float(g.get(A + "translateX", "0")), float(g.get(A + "translateY", "0"))
    assert g.get(A + "rotation") is None and g.get(A + "pivotX") is None, "foreground: no rotation"
    out = []
    for path in g.findall("path"):
        colour, alpha = argb(path.get(A + "fillColor"))
        if ink is not None:
            colour, alpha = ink, 1.0
        rule = "evenodd" if path.get(A + "fillType") == "evenOdd" else "nonzero"
        data = re.sub(r"\s+", " ", path.get(A + "pathData")).strip()
        out.append('<path d="%s" fill="%s" fill-opacity="%s" fill-rule="%s"/>' % (data, colour, alpha, rule))
    # Android applies scale, then translate: translate(t) scale(s) in SVG's order.
    return '<g transform="translate(%r %r) scale(%r %r)">%s</g>' % (tx, ty, sx, sy, "".join(out))


def svg(defs, body):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%d %d %d %d">'
        "<defs>%s</defs>%s</svg>" % ((SIZE, SIZE) + VISIBLE + (defs, body))
    )


def render(svg_text, out_png, workdir):
    page = os.path.join(workdir, "icon.html")
    with open(page, "w", encoding="utf-8") as f:
        f.write(
            "<!doctype html><html><head><style>html,body{margin:0;padding:0;overflow:hidden;"
            "background:transparent}svg{display:block}</style></head><body>%s</body></html>" % svg_text
        )
    subprocess.run(
        [args.chrome, "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
         "--force-device-scale-factor=1", "--default-background-color=00000000",
         "--window-size=%d,%d" % (SIZE, SIZE), "--user-data-dir=" + os.path.join(workdir, "profile"),
         "--screenshot=" + out_png, "file://" + page],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )


def read_png(path):
    """An 8-bit RGB or RGBA PNG (what Chrome writes) as (width, height, channels, rows)."""
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", path
    pos, idat, width, bpp = 8, b"", None, None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, colour, _, _, interlace = struct.unpack(">IIBBBBB", body)
            assert depth == 8 and colour in (2, 6) and interlace == 0, "expected 8-bit RGB(A)"
            bpp = 3 if colour == 2 else 4
        elif kind == b"IDAT":
            idat += body
        pos += 12 + length
    raw, stride = zlib.decompress(idat), width * bpp
    rows, prev = [], bytearray(stride)
    for y in range(height):
        kind, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if kind == 1:
                line[x] = (line[x] + a) & 255
            elif kind == 2:
                line[x] = (line[x] + b) & 255
            elif kind == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif kind == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
            else:
                assert kind == 0, "unknown PNG filter %d" % kind
        rows.append(bytes(line))
        prev = line
    return width, height, bpp, rows


def write_png(path, width, height, rows, colour_type):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    raw = b"".join(b"\x00" + row for row in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, colour_type, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        f.write(chunk(b"IEND", b""))


def opaque(path):
    """Drops the alpha channel, if any; every pixel must already be fully opaque."""
    width, height, bpp, rows = read_png(path)
    if bpp == 3:
        return
    out = []
    for row in rows:
        assert all(a == 255 for a in row[3::4]), "the light icon must have no transparent pixel"
        out.append(bytes(b for i, b in enumerate(row) if i % 4 != 3))
    write_png(path, width, height, out, 2)


def check_size(path):
    width, height, _, _ = read_png(path)
    assert (width, height) == (SIZE, SIZE), "%s is %dx%d" % (path, width, height)


iconset = os.path.join(repo, "Riyal/Resources/Assets.xcassets/AppIcon.appiconset")
os.makedirs(iconset, exist_ok=True)
bg_defs, bg = background()
images = {
    "AppIcon.png": svg(bg_defs, bg + foreground()),
    "AppIcon-Dark.png": svg("", foreground(DARK_INK)),
    "AppIcon-Tinted.png": svg("", foreground("#FFFFFF")),
}
with tempfile.TemporaryDirectory() as work:
    for name, text in images.items():
        out = os.path.join(iconset, name)
        render(text, out, work)
        check_size(out)
        if name == "AppIcon.png":
            opaque(out)
        print("%s -> %s" % (name, out))
