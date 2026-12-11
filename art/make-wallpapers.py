#!/usr/bin/env python3
"""Generate the LoneStar *Nix wallpaper set (original artwork, SVG -> PNG -> JPG).
Usage: art/make-wallpapers.py [outdir]   (needs rsvg-convert and ImageMagick convert)"""
import math, os, random, subprocess, sys, tempfile

W, H = 1920, 1080
OUT = sys.argv[1] if len(sys.argv) > 1 else "overlay/usr/share/backgrounds/lonestar"


def star5(cx, cy, r, fill, rot=-90, inner=0.382, extra=""):
    pts = []
    for i in range(10):
        a = math.radians(rot + i * 36)
        rr = r if i % 2 == 0 else r * inner
        pts.append(f"{cx + rr * math.cos(a):.1f},{cy + rr * math.sin(a):.1f}")
    return f'<polygon points="{" ".join(pts)}" fill="{fill}" {extra}/>'


def stars(n, seed, y0=0, y1=H, color="#fff", rmax=1.6):
    r = random.Random(seed)
    s = []
    for _ in range(n):
        x, y = r.uniform(0, W), r.uniform(y0, y1)
        s.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r.uniform(.4, rmax):.2f}" fill="{color}" opacity="{r.uniform(.25, .95):.2f}"/>')
    return "".join(s)


def ridge(seed, base, amp, color, step=40, rough=0.5, extra=""):
    r = random.Random(seed)
    ph = [r.uniform(0, 6.28) for _ in range(4)]
    pts = [f"0,{H}"]
    for x in range(0, W + step, step):
        y = base + amp * (math.sin(x / 300 + ph[0]) * .5 + math.sin(x / 130 + ph[1]) * .3
                          + math.sin(x / 53 + ph[2]) * .15 * rough * 2 + r.uniform(-1, 1) * .05 * rough)
        pts.append(f"{x},{y:.0f}")
    pts.append(f"{W},{H}")
    return f'<polygon points="{" ".join(pts)}" fill="{color}" {extra}/>'


def lin(i, stops, x2=0, y2=1):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<linearGradient id="{i}" x1="0" y1="0" x2="{x2}" y2="{y2}">{s}</linearGradient>'


def rad(i, cx, cy, r, c, a0=.5, a1=0):
    return (f'<radialGradient id="{i}" cx="{cx}" cy="{cy}" r="{r}"><stop offset="0" stop-color="{c}" stop-opacity="{a0}"/>'
            f'<stop offset="1" stop-color="{c}" stop-opacity="{a1}"/></radialGradient>')


def tower(x, base, h, color, w=None):
    w = w or h * .07
    top = base - h
    parts = [f'<g fill="none" stroke="{color}" stroke-width="{max(2, h/160):.1f}">']
    parts.append(f'<line x1="{x-w}" y1="{base}" x2="{x}" y2="{top}"/><line x1="{x+w}" y1="{base}" x2="{x}" y2="{top}"/>')
    n = 12
    for i in range(n):
        t0, t1 = i / n, (i + 1) / n
        y0, y1 = base - h * t0, base - h * t1
        w0, w1 = w * (1 - t0), w * (1 - t1)
        parts.append(f'<line x1="{x-w0}" y1="{y0}" x2="{x+w1}" y2="{y1}"/><line x1="{x+w0}" y1="{y0}" x2="{x-w1}" y2="{y1}"/>'
                     f'<line x1="{x-w0}" y1="{y0}" x2="{x+w0}" y2="{y0}"/>')
    parts.append("</g>")
    parts.append(f'<circle cx="{x}" cy="{top}" r="{max(3, h/90):.1f}" fill="#ef4444"/>')
    return "".join(parts)


def yagi(x, y, s, color, ang=-12):
    g = [f'<g transform="translate({x},{y}) rotate({ang}) scale({s})" stroke="{color}" stroke-width="3" fill="none" stroke-linecap="round">',
         '<line x1="-170" y1="0" x2="170" y2="0" stroke-width="5"/>']
    for dx, hl in [(-130, 70), (-85, 62), (-30, 56), (35, 52), (100, 46), (160, 40)]:
        g.append(f'<line x1="{dx}" y1="{-hl}" x2="{dx}" y2="{hl}"/>')
    g.append("</g>")
    return "".join(g)


def svg(body, defs=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}"><defs>{defs}</defs>{body}</svg>'


PAPERS = {}

# 1 Texas dusk: big sky, mesa ridges, one lone star
def texas_dusk():
    d = lin("s", [(0, "#1b1b3a"), (.45, "#6b2d5c"), (.75, "#e0663a"), (1, "#f6b756")]) + rad("g", .5, .72, .5, "#ffd27a", .8)
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/><rect width="{W}" height="{H}" fill="url(#g)"/>'
    b += stars(120, 1, 0, 480)
    b += star5(1380, 250, 34, "#fff7d6", extra='filter="url(#b)"')
    b += ridge(2, 760, 70, "#8a3a3a", rough=.4) + ridge(3, 840, 60, "#4d2540") + ridge(4, 930, 50, "#24142c") + ridge(5, 1010, 30, "#0f0a17")
    # lone tree & windmill
    b += '<g fill="#0f0a17"><rect x="520" y="800" width="8" height="220"/></g>'
    b += '<g stroke="#0f0a17" stroke-width="5" transform="translate(524,800)"><line x1="-60" y1="0" x2="60" y2="0"/><line x1="0" y1="-60" x2="0" y2="60"/><line x1="-42" y1="-42" x2="42" y2="42"/><line x1="-42" y1="42" x2="42" y2="-42"/></g>'
    return svg(b, d + '<filter id="b"><feGaussianBlur stdDeviation="3"/></filter>')
PAPERS["texas-dusk"] = ("Texas Dusk", texas_dusk)

# 2 Lone star night: deep sky, milky way band, huge faint star
def lone_star_night():
    d = lin("s", [(0, "#04060f"), (1, "#0d1b3a")]) + rad("m", .5, .5, .6, "#7aa7ff", .22)
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    b += f'<g transform="rotate(-24 960 540)"><ellipse cx="960" cy="540" rx="1300" ry="170" fill="url(#m)"/></g>'
    b += stars(900, 11, 0, H, rmax=1.4)
    b += star5(960, 520, 300, "none", extra='stroke="#e8c36a" stroke-width="3" opacity=".55"')
    b += star5(960, 520, 120, "#f5d76e", extra='opacity=".9"')
    b += ridge(7, 980, 40, "#05070d")
    return svg(b, d)
PAPERS["lone-star-night"] = ("Lone Star Night", lone_star_night)

# 3 HF waterfall
def waterfall():
    r = random.Random(3)
    d = lin("s", [(0, "#020617"), (1, "#0a1a3a")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    sigs = [(260, 4), (430, 9), (610, 3), (780, 14), (1010, 5), (1220, 22), (1420, 6), (1650, 3)]
    for y in range(0, H, 3):
        for _ in range(60):
            x = r.uniform(0, W)
            b += f'<rect x="{x:.0f}" y="{y}" width="{r.uniform(2,7):.0f}" height="3" fill="#2a6df4" opacity="{r.uniform(.05,.25):.2f}"/>'
    for x, wd in sigs:
        on = r.uniform(.4, 1)
        y = 0
        while y < H:
            seg = r.randint(20, 120)
            if r.random() < .7:
                col = r.choice(["#facc15", "#fb923c", "#f8fafc", "#22d3ee"])
                b += f'<rect x="{x - wd/2}" y="{y}" width="{wd}" height="{seg}" fill="{col}" opacity="{on*r.uniform(.5,.95):.2f}"/>'
            y += seg + r.randint(0, 50)
    b += f'<rect width="{W}" height="{H}" fill="#020617" opacity=".25"/>'
    return svg(b, d)
PAPERS["hf-waterfall"] = ("HF Waterfall", waterfall)

# 4 Morse
def morse():
    r = random.Random(4)
    d = lin("s", [(0, "#0b1220"), (1, "#101c34")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    for row in range(14):
        y = 70 + row * 74
        x = -r.randint(0, 200)
        col = r.choice(["#f59e0b", "#60a5fa", "#e2e8f0"])
        op = .08 + row % 3 * .06
        while x < W:
            if r.random() < .55:
                b += f'<circle cx="{x+10}" cy="{y}" r="10" fill="{col}" opacity="{op}"/>'; x += 44
            else:
                b += f'<rect x="{x}" y="{y-10}" width="62" height="20" rx="10" fill="{col}" opacity="{op}"/>'; x += 96
            if r.random() < .18: x += 70
    b += f'<rect width="{W}" height="{H}" fill="url(#v)"/>'
    return svg(b, d + rad("v", .5, .5, .8, "#0b1220", 0, .65))
PAPERS["morse-lines"] = ("Morse Lines", morse)

# 5 Tower at sunset
def tower_sunset():
    d = lin("s", [(0, "#241a4a"), (.5, "#c2410c"), (.8, "#fbbf24"), (1, "#fde68a")]) + rad("sun", .5, .78, .35, "#fff1b8", 1)
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/><circle cx="1340" cy="760" r="140" fill="url(#sun)"/>'
    b += '<g fill="#fff" opacity=".18"><ellipse cx="500" cy="300" rx="320" ry="26"/><ellipse cx="760" cy="350" rx="260" ry="20"/><ellipse cx="1500" cy="220" rx="280" ry="22"/></g>'
    b += ridge(8, 900, 45, "#2b1228") + ridge(9, 980, 35, "#150a14")
    b += tower(560, 1000, 640, "#150a14", 56)
    for k in (-1, 1):
        b += f'<line x1="560" y1="480" x2="{560+k*260}" y2="1000" stroke="#150a14" stroke-width="2"/>'
    return svg(b, d)
PAPERS["tower-sunset"] = ("Tower at Sunset", tower_sunset)

# 6 Yagi on the hill
def yagi_hill():
    d = lin("s", [(0, "#07243d"), (.7, "#14577a"), (1, "#7dd3fc")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>' + stars(160, 6, 0, 500)
    b += ridge(12, 860, 80, "#0f3b4a") + ridge(13, 960, 60, "#0a2a36")
    b += '<line x1="1300" y1="560" x2="1300" y2="900" stroke="#04141c" stroke-width="10"/>'
    b += yagi(1300, 560, 2.6, "#04141c", -8)
    for i, rr in enumerate((120, 200, 290)):
        b += f'<path d="M{1300+rr*.9:.0f} {560-rr*.55:.0f} A {rr} {rr} 0 0 1 {1300+rr*.9:.0f} {560+rr*.55:.0f}" fill="none" stroke="#bae6fd" stroke-width="4" opacity="{.6-i*.17:.2f}" transform="translate({150+i*40},0)"/>'
    return svg(b, d)
PAPERS["yagi-hill"] = ("Yagi on the Hill", yagi_hill)

# 7 Great-circle arcs
def greatcircle():
    r = random.Random(7)
    d = lin("s", [(0, "#06101f"), (1, "#0b1f3d")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    b += '<g stroke="#38bdf8" stroke-width="1" opacity=".12" fill="none">'
    for i in range(1, 12): b += f'<ellipse cx="960" cy="540" rx="{i*85}" ry="470"/>'
    for i in range(1, 8): b += f'<line x1="0" y1="{i*135}" x2="{W}" y2="{i*135}"/>'
    b += "</g>"
    pts = [(r.uniform(150, 1770), r.uniform(150, 930)) for _ in range(14)]
    for i in range(0, len(pts) - 1, 2):
        (x1, y1), (x2, y2) = pts[i], pts[i + 1]
        mx, my = (x1 + x2) / 2, min(y1, y2) - abs(x2 - x1) * .35
        b += f'<path d="M{x1:.0f} {y1:.0f} Q{mx:.0f} {my:.0f} {x2:.0f} {y2:.0f}" fill="none" stroke="#f59e0b" stroke-width="2.5" opacity=".75"/>'
    for x, y in pts:
        b += f'<circle cx="{x:.0f}" cy="{y:.0f}" r="14" fill="#f59e0b" opacity=".2"/><circle cx="{x:.0f}" cy="{y:.0f}" r="4.5" fill="#fde68a"/>'
    return svg(b, d)
PAPERS["great-circle"] = ("Great Circle Paths", greatcircle)

# 8 Bluebonnet field
def bluebonnets():
    r = random.Random(8)
    d = lin("s", [(0, "#8ecbf0"), (.55, "#dff1fb")]) + lin("f", [(0, "#2f6d3a"), (1, "#16391f")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    b += '<g fill="#fff" opacity=".8"><ellipse cx="400" cy="200" rx="260" ry="40"/><ellipse cx="620" cy="240" rx="200" ry="30"/><ellipse cx="1400" cy="140" rx="300" ry="38"/></g>'
    b += ridge(21, 560, 30, "#9cc9a0", rough=.2) + ridge(22, 620, 25, "#5f9a63", rough=.2)
    b += f'<rect y="640" width="{W}" height="{H-640}" fill="url(#f)"/>'
    for _ in range(1500):
        y = r.uniform(650, H); s = (y - 600) / 480; x = r.uniform(0, W)
        col = r.choice(["#3b4fd1", "#4a5ee0", "#2f3fb8", "#6d7cf0", "#e9eaff"])
        b += f'<ellipse cx="{x:.0f}" cy="{y:.0f}" rx="{3*s+1:.1f}" ry="{9*s+2:.1f}" fill="{col}" opacity=".9"/>'
    return svg(b, d)
PAPERS["bluebonnets"] = ("Bluebonnet Field", bluebonnets)

# 9 Oscilloscope
def scope():
    d = lin("s", [(0, "#031a10"), (1, "#052e1a")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/><g stroke="#22c55e" opacity=".14">'
    for x in range(0, W + 1, 120): b += f'<line x1="{x}" y1="0" x2="{x}" y2="{H}"/>'
    for y in range(0, H + 1, 120): b += f'<line x1="0" y1="{y}" x2="{W}" y2="{y}"/>'
    b += "</g>"
    for k, (a, f, ph, c, o) in enumerate([(220, 1, 0, "#4ade80", .95), (140, 3, 1, "#86efac", .5), (90, 7, 2, "#bbf7d0", .35)]):
        pts = " ".join(f"{x},{540 + a * math.sin(x / W * 6.283 * 2 * f + ph) * (1 if k else math.cos(x / 500)):.1f}" for x in range(0, W + 8, 8))
        b += f'<polyline points="{pts}" fill="none" stroke="{c}" stroke-width="{4-k}" opacity="{o}" filter="url(#glow)"/>'
    return svg(b, d + '<filter id="glow"><feGaussianBlur stdDeviation="3" result="x"/><feMerge><feMergeNode in="x"/><feMergeNode in="SourceGraphic"/></feMerge></filter>')
PAPERS["oscilloscope"] = ("Oscilloscope", scope)

# 10 Topographic contours
def topo():
    d = lin("s", [(0, "#0f2a2e"), (1, "#16393d")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    cx, cy = 1250, 480
    for i in range(1, 26):
        pts = []
        for a in range(0, 361, 4):
            t = math.radians(a)
            rr = i * 34 * (1 + .18 * math.sin(3 * t + i * .15) + .09 * math.sin(5 * t - i * .1))
            pts.append(f"{cx + rr * 1.35 * math.cos(t):.0f},{cy + rr * math.sin(t):.0f}")
        b += f'<polygon points="{" ".join(pts)}" fill="none" stroke="#5eead4" stroke-width="{2.4 if i % 5 == 0 else 1.2}" opacity="{.5 if i % 5 == 0 else .22}"/>'
    return svg(b, d)
PAPERS["topo"] = ("Topo Map", topo)

# 11 Aurora
def aurora():
    r = random.Random(11)
    d = lin("s", [(0, "#020b14"), (1, "#06202e")]) + lin("a", [(0, "#34d399"), (1, "#6366f1")], 0, 1)
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>' + stars(400, 12, 0, 700)
    for k in range(5):
        x0 = r.uniform(-100, 400)
        pts = [f"{x0 + x},{260 + k * 70 + 90 * math.sin(x / 260 + k)}" for x in range(0, W + 120, 60)]
        b += f'<polyline points="{" ".join(pts)}" fill="none" stroke="url(#a)" stroke-width="{90 + k * 25}" stroke-linecap="round" opacity=".32" filter="url(#bl)"/>'
    b += ridge(14, 930, 40, "#030a10") + ridge(15, 1010, 25, "#01050a")
    b += tower(1500, 1000, 360, "#01050a", 30)
    return svg(b, d + '<filter id="bl" x="-20%" y="-60%" width="140%" height="220%"><feGaussianBlur stdDeviation="28"/></filter>')
PAPERS["aurora"] = ("Aurora Night", aurora)

# 12 Moon + dipole
def moon_dipole():
    d = lin("s", [(0, "#0a0f24"), (1, "#1c2b52")]) + rad("m", .5, .5, .5, "#e0e7ff", .45)
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>' + stars(300, 13, 0, 700)
    b += '<circle cx="1400" cy="290" r="240" fill="url(#m)"/><circle cx="1400" cy="290" r="95" fill="#f1f5f9"/>'
    b += '<g fill="#cbd5e1" opacity=".6"><circle cx="1370" cy="270" r="18"/><circle cx="1432" cy="320" r="12"/><circle cx="1410" cy="245" r="8"/></g>'
    b += ridge(16, 940, 35, "#0a1020") + ridge(17, 1010, 20, "#050810")
    b += '<line x1="280" y1="500" x2="280" y2="1000" stroke="#050810" stroke-width="8"/><line x1="1060" y1="560" x2="1060" y2="1000" stroke="#050810" stroke-width="8"/>'
    b += '<path d="M280 505 Q670 640 1060 565" stroke="#050810" stroke-width="3" fill="none"/>'
    return svg(b, d)
PAPERS["moon-dipole"] = ("Moon and Dipole", moon_dipole)

# 13 Smith chart abstract
def smith():
    d = lin("s", [(0, "#14100c"), (1, "#221a12")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/><g fill="none" stroke="#d6a45a" opacity=".5" stroke-width="2">'
    cx, cy, R = 1000, 540, 500
    b += f'<circle cx="{cx}" cy="{cy}" r="{R}"/><line x1="{cx-R}" y1="{cy}" x2="{cx+R}" y2="{cy}"/>'
    for r_ in (.2, .5, 1, 2, 5):
        rr = R / (1 + r_); b += f'<circle cx="{cx+R-rr:.0f}" cy="{cy}" r="{rr:.0f}"/>'
    for x_ in (.2, .5, 1, 2, 5):
        rr = R / x_
        b += f'<path d="M{cx+R} {cy} A {rr:.0f} {rr:.0f} 0 0 {0} {cx+R-0:.0f} {cy-0}" stroke="none"/>'
        b += f'<circle cx="{cx+R}" cy="{cy-rr:.0f}" r="{rr:.0f}" clip-path="url(#c)"/><circle cx="{cx+R}" cy="{cy+rr:.0f}" r="{rr:.0f}" clip-path="url(#c)"/>'
    b += "</g>"
    b += f'<path d="M{cx-300} {cy+120} C {cx-100} {cy-300} {cx+200} {cy+350} {cx+150} {cy-60}" stroke="#f59e0b" stroke-width="5" fill="none" opacity=".9"/><circle cx="{cx+150}" cy="{cy-60}" r="11" fill="#fde68a"/>'
    return svg(b, d + f'<clipPath id="c"><circle cx="{cx}" cy="{cy}" r="{R}"/></clipPath>')
PAPERS["smith-chart"] = ("Smith Chart", smith)

# 14 EmComm beacon
def beacon():
    d = lin("s", [(0, "#1a0b05"), (1, "#3a1608")]) + rad("g", .5, .5, .5, "#fb923c", .5)
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/><rect width="{W}" height="{H}" fill="url(#g)"/>'
    for i in range(1, 9):
        b += f'<circle cx="960" cy="540" r="{i*110}" fill="none" stroke="#fb923c" stroke-width="{3 if i%2 else 1.5}" opacity="{.6-i*.065:.2f}"/>'
    b += '<polygon points="960,430 1070,620 850,620" fill="none" stroke="#fde68a" stroke-width="10" stroke-linejoin="round"/><rect x="950" y="490" width="20" height="70" rx="6" fill="#fde68a"/><circle cx="960" cy="590" r="11" fill="#fde68a"/>'
    return svg(b, d)
PAPERS["emcomm-beacon"] = ("EmComm Beacon", beacon)

# 15 Light: paper topo + star (daytime theme)
def paper():
    d = lin("s", [(0, "#f6f0e2"), (1, "#e9dfc8")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>'
    for i in range(1, 22):
        pts = []
        for a in range(0, 361, 5):
            t = math.radians(a)
            rr = i * 42 * (1 + .15 * math.sin(2 * t + i * .2) + .08 * math.sin(4 * t))
            pts.append(f"{500 + rr * 1.4 * math.cos(t):.0f},{720 + rr * math.sin(t):.0f}")
        b += f'<polygon points="{" ".join(pts)}" fill="none" stroke="#a8864f" stroke-width="{2 if i % 5 == 0 else 1}" opacity="{.45 if i % 5 == 0 else .22}"/>'
    b += star5(1450, 400, 170, "#b4532a", extra='opacity=".9"') + star5(1450, 400, 205, "none", extra='stroke="#b4532a" stroke-width="3" opacity=".5"')
    return svg(b, d)
PAPERS["paper-star"] = ("Paper Star (light)", paper)

# 16 Prairie night windmill (calm, dark, low-contrast: good behind many windows)
def prairie_night():
    d = lin("s", [(0, "#050a14"), (1, "#122036")])
    b = f'<rect width="{W}" height="{H}" fill="url(#s)"/>' + stars(500, 16, 0, 760, rmax=1.3)
    b += ridge(18, 900, 30, "#0a1220", rough=.2) + ridge(19, 980, 22, "#060b14", rough=.2)
    b += '<g stroke="#060b14" stroke-width="7"><line x1="1560" y1="1000" x2="1530" y2="620"/><line x1="1600" y1="1000" x2="1570" y2="620"/><line x1="1530" y1="620" x2="1570" y2="620"/></g>'
    b += '<g stroke="#060b14" stroke-width="6" transform="translate(1550,610)"><line x1="-90" y1="0" x2="90" y2="0"/><line x1="0" y1="-90" x2="0" y2="90"/><line x1="-64" y1="-64" x2="64" y2="64"/><line x1="-64" y1="64" x2="64" y2="-64"/></g>'
    b += '<rect x="1530" y="270" width="0" height="0"/>' + star5(420, 230, 18, "#f5d76e", extra='opacity=".9"')
    return svg(b, d)
PAPERS["prairie-night"] = ("Prairie Night", prairie_night)


def main():
    os.makedirs(OUT, exist_ok=True)
    xml = []
    with tempfile.TemporaryDirectory() as td:
        for key, (title, fn) in PAPERS.items():
            sv = os.path.join(td, key + ".svg")
            open(sv, "w").write(fn())
            png = os.path.join(td, key + ".png")
            subprocess.run(["rsvg-convert", "-w", "2560", "-h", "1440", "-o", png, sv], check=True)
            dst = os.path.join(OUT, f"lonestar-{key}.jpg")
            subprocess.run(["convert", png, "-attenuate", "0.35", "+noise", "Gaussian", "-quality", "84", "-sampling-factor", "4:2:0", dst], check=True)
            xml.append((title, f"/usr/share/backgrounds/lonestar/lonestar-{key}.jpg"))
            print(f"{key}: {os.path.getsize(dst)//1024} KB")
    with open(os.path.join(td if False else ".", "art", "wallpapers.xml.part"), "w") as f:
        for t, p in xml:
            f.write(f'  <wallpaper deleted="false">\n    <name>LoneStar - {t}</name>\n    <filename>{p}</filename>\n    <options>zoom</options>\n  </wallpaper>\n')


main()
