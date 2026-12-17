#!/usr/bin/env python3
"""Render the NIPU explainer: flat 2D motion graphics drawn in code.

Every scene is drawn per frame with Pillow and piped straight into ffmpeg
(raw rgb24), then muxed with the Chatterbox narration. No AI images: all
visuals are deterministic vector-style drawings (boxes, wires, moving bits,
tables, scrolling annotated code).

Usage:
  python3 media/render.py                # every chapter that has audio
  python3 media/render.py 1_1 1_5        # selected chapters
"""
import math
import subprocess
import sys
import wave
from array import array as _array
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

MEDIA = Path(__file__).resolve().parent
ROOT = MEDIA.parent

W, H, FPS = 1920, 1080, 15
ATEMPO = 0.80            # slow the narration down (keeps pitch)
PAD = 2.0                # seconds of silence after the narration

BG    = (11, 18, 32)
PANEL = (17, 26, 43)
TEAL  = (79, 209, 197)
BLUE  = (99, 179, 237)
WHITE = (230, 237, 243)
DIM   = (110, 130, 155)
RED   = (245, 101, 101)
GREEN = (104, 211, 145)
YELLOW= (246, 224, 94)
PURPLE= (183, 148, 244)

FONT_DIR = "/usr/share/fonts/truetype/dejavu"
_fonts = {}


def font(size, bold=False, mono=False):
    key = (size, bold, mono)
    if key not in _fonts:
        name = "DejaVuSansMono.ttf" if mono else ("DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf")
        _fonts[key] = ImageFont.truetype(f"{FONT_DIR}/{name}", size)
    return _fonts[key]


def text(d, xy, s, size=32, color=WHITE, bold=False, mono=False, anchor="la"):
    d.text(xy, s, font=font(size, bold, mono), fill=color, anchor=anchor)


def ease(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def wrap(text, width):
    """Greedy word wrap into lines of at most `width` characters."""
    words, lines, line = text.split(), [], ""
    for w in words:
        if len(line) + len(w) + 1 > width:
            lines.append(line)
            line = w
        else:
            line = (line + " " + w).strip()
    if line:
        lines.append(line)
    return lines


def lerp(a, b, k):
    return tuple(int(x + (y - x) * k) for x, y in zip(a, b))


def panel(d, x, y, w, h, title=None, color=TEAL, glow=0.0):
    border = lerp(color, WHITE, min(0.6, glow * 0.6))
    d.rounded_rectangle([x, y, x + w, y + h], radius=14, fill=PANEL, outline=border, width=2)
    if glow > 0.05:
        d.rounded_rectangle([x - 4, y - 4, x + w + 4, y + h + 4], radius=17,
                            outline=lerp(PANEL, color, glow * 0.7), width=2)
    if title:
        text(d, (x + 16, y + 10), title, 24, color, bold=True)


def arrow(d, points, color=DIM, width=3, head=14):
    for p0, p1 in zip(points, points[1:]):
        d.line([p0, p1], fill=color, width=width)
    (x0, y0), (x1, y1) = points[-2], points[-1]
    ang = math.atan2(y1 - y0, x1 - x0)
    for s in (+1, -1):
        a = ang + s * 2.6
        d.line([(x1, y1), (x1 + head * math.cos(a), y1 + head * math.sin(a))],
               fill=color, width=width)


def path_point(points, k):
    """Position at fraction k (0..1) along a polyline."""
    segs = []
    total = 0.0
    for p0, p1 in zip(points, points[1:]):
        ln = math.dist(p0, p1)
        segs.append((p0, p1, ln))
        total += ln
    dist = max(0.0, min(1.0, k)) * total
    for p0, p1, ln in segs:
        if dist <= ln or ln == 0:
            f = dist / ln if ln else 0
            return (p0[0] + (p1[0] - p0[0]) * f, p0[1] + (p1[1] - p0[1]) * f)
        dist -= ln
    return points[-1]


def chip(d, x, y, w, h, label="NIPU", color=TEAL, glow=0.5):
    d.rounded_rectangle([x, y, x + w, y + h], radius=18, fill=PANEL,
                        outline=lerp(color, WHITE, glow * 0.4), width=3)
    # pins
    for i in range(6):
        py = y + 24 + i * (h - 48) / 5
        d.line([(x - 16, py), (x, py)], fill=DIM, width=3)
        d.line([(x + w, py), (x + w + 16, py)], fill=DIM, width=3)
    for i in range(4):
        px = x + 24 + i * (w - 48) / 3
        d.line([(px, y - 16), (px, y)], fill=DIM, width=3)
        d.line([(px, y + h), (px, y + h + 16)], fill=DIM, width=3)
    text(d, (x + w / 2, y + h / 2), label, 40, color, bold=True, anchor="mm")


def bg_grid(d, t, env=None):
    # parallax grid that drifts with time
    off = int((t * 14) % 80)
    for x in range(-80, W, 80):
        d.line([(x + off, 0), (x + off, H)], fill=(14, 23, 40), width=1)
    for y in range(-80, H, 80):
        d.line([(0, y + off // 2), (W, y + off // 2)], fill=(14, 23, 40), width=1)
    # two drifting accent glows
    for i, col in enumerate((TEAL, BLUE)):
        cx = W * (0.3 + 0.2 * i + 0.08 * math.sin(t * 0.21 + i * 2))
        cy = H * (0.35 + 0.15 * math.cos(t * 0.17 + i))
        r = 420 + 60 * math.sin(t * 0.5 + i)
        d.ellipse([cx - r, cy - r * 0.6, cx + r, cy + r * 0.6],
                  outline=lerp(BG, col, 0.10 + 0.05 * math.sin(t + i)), width=2)
    # scanning line every few seconds
    y = (t * 90) % (H + 200) - 100
    d.line([(0, y), (W, y)], fill=(22, 40, 58), width=2)
    particles(d, t)


def waveform(d, t, env):
    """Audio-reactive equalizer strip along the bottom."""
    if not env:
        return
    idx = int(t * FPS)
    bars = 48
    bw, gap = 18, 6
    x0 = W / 2 - (bars * (bw + gap)) / 2
    for i in range(bars):
        j = idx - bars // 2 + i
        e = env[j] if 0 <= j < len(env) else 0.0
        h = 6 + e * 70
        col = lerp(BG, TEAL if i % 2 else BLUE, 0.35 + 0.65 * e)
        x = x0 + i * (bw + gap)
        d.rounded_rectangle([x, H - 40 - h, x + bw, H - 40], radius=4, fill=col)



def chapter_header(d, ch, idx, total):
    part = "PART 1" if ch["id"].startswith("1_") else "PART 2"
    text(d, (90, 40), f"{part}  ·  {ch['num']}  ·  chapter {idx}/{total}", 22, DIM, bold=True)
    text(d, (90, 72), ch["title"], 44, WHITE, bold=True)


def audio_envelope(path, nframes):
    """Per-frame RMS of the narration, 0..1, for audio-reactive visuals."""
    try:
        with wave.open(str(path), "rb") as w:
            n, sw, ch = w.getnframes(), w.getsampwidth(), w.getnchannels()
            raw = w.readframes(n)
        if sw != 2:
            return [0.0] * nframes
        samples = _array("h", raw)
        if ch > 1:
            samples = samples[::ch]
        step = max(1, len(samples) // max(1, nframes))
        env, peak = [], 1
        for i in range(nframes):
            chunk = samples[i * step:(i + 1) * step]
            rms = (sum(s * s for s in chunk) / max(1, len(chunk))) ** 0.5
            env.append(rms)
            peak = max(peak, rms)
        return [min(1.0, e / peak) for e in env]
    except Exception:
        return [0.0] * nframes


def pulse(t, period=2.0, phase=0.0):
    return 0.5 + 0.5 * math.sin(2 * math.pi * (t / period) + phase)


def strip_alpha(d, x, y, s, size, color, k, bold=False, mono=False, anchor="la"):
    """Typewriter text: reveal the first k*len(s) characters plus a caret."""
    n = int(len(s) * max(0.0, min(1.0, k)))
    text(d, (x, y), s[:n], size, color, bold=bold, mono=mono, anchor=anchor)
    if 0 < k < 1 and anchor == "la" and (int(k * 20) % 2 == 0):
        w = d.textlength(s[:n], font=font(size, bold, mono))
        cx = x + w
        d.rectangle([cx + 4, y + size * 0.15, cx + 6 + size * 0.5, y + size * 0.95], fill=color)


def particles(d, t, n=28, seed=7):
    for i in range(n):
        h = (i * 2654435761 + seed * 97) % 1000
        x0, y0 = (h % 1000) / 1000, ((h // 7) % 1000) / 1000
        speed = 6 + (h % 11)
        x = (x0 * W + t * speed * 3) % W
        y = (y0 * H - t * speed) % H
        r = 1 + (h % 3)
        a = 0.25 + 0.35 * pulse(t, 3.0, i)
        col = lerp(BG, TEAL if i % 3 else BLUE, a)
        d.ellipse([x - r, y - r, x + r, y + r], fill=col)


def split_sentences(text):
    """Narration -> sentences (kept short enough for the subtitle band)."""
    import re
    parts = re.split(r"(?<=[.!?])\s+", text.strip())
    out = []
    for p in parts:
        p = p.strip()
        if not p:
            continue
        while len(p) > 140:                     # split very long sentences
            cut = p.rfind(" ", 0, 140)
            cut = cut if cut > 40 else 140
            out.append(p[:cut].strip())
            p = p[cut:].strip()
        out.append(p)
    return out


def shot_times(sentences, audio_seconds):
    weights = [max(8, len(s)) for s in sentences]
    total = sum(weights) or 1
    shots, acc = [], 0.0
    for s, w in zip(sentences, weights):
        dt = audio_seconds * w / total
        shots.append((acc, acc + dt, s))
        acc += dt
    return shots


def shot_index(t, shots):
    for i, (t0, t1, _) in enumerate(shots):
        if t < t1:
            return i
    return max(0, len(shots) - 1)


def draw_subtitles(d, t, shots):
    """Current sentence in a lower band, revealed with the shot."""
    if not shots:
        return
    i = shot_index(t, shots)
    t0, t1, sent = shots[i]
    k = ease((t - t0) / 0.35)
    lines = wrap(sent, 88)[:3]
    band_h = 34 * len(lines) + 28
    y0 = H - 60 - band_h
    d.rounded_rectangle([W / 2 - 740, y0, W / 2 + 740, y0 + band_h],
                        radius=10, fill=lerp(BG, (13, 22, 38), k))
    # sentence progress underline
    span = max(0.1, t1 - t0)
    frac = max(0.0, min(1.0, (t - t0) / span))
    d.rectangle([W / 2 - 740, y0 + band_h - 3,
                 W / 2 - 740 + int(1480 * frac), y0 + band_h], fill=TEAL)
    reveal = ease((t - t0) / 0.5)
    for j, ln in enumerate(lines):
        strip_alpha(d, W / 2 - 720, y0 + 14 + j * 34, ln, 28, lerp(BG, WHITE, k),
                    reveal, anchor="la")




def progress(d, t, dur):
    k = max(0.0, min(1.0, t / dur))
    d.rectangle([0, H - 6, int(W * k), H], fill=TEAL)


# ---------------------------------------------------------------- scene kinds

def scene_title(d, t, dur, ch, params):
    k = ease(t / 1.0)
    cx, cy = W / 2, 360
    # orbiting satellites around the chip
    for i in range(3):
        ang = t * (0.8 + i * 0.25) + i * 2.1
        rx, ry = 330 + i * 45, 190 + i * 25
        px, py = cx + rx * math.cos(ang), cy + ry * math.sin(ang)
        r = 4 + 2 * math.sin(t * 2 + i)
        d.ellipse([px - r, py - r, px + r, py + r],
                  fill=lerp(BG, TEAL if i % 2 else BLUE, 0.8))
    chip(d, cx - 220, cy - 150 - 40 * (1 - k), 440, 300, "NIPU", TEAL,
         0.6 + 0.4 * math.sin(t * 2))
    # title types on like a terminal
    strip_alpha(d, cx, 620, ch["title"], 64, WHITE, (t - 0.6) / 1.6,
                bold=True, anchor="mm")
    sub = "Neural Intelligence Processing Unit  ·  by OpenNoorIlm"
    if t > 1.6:
        a = min(1.0, (t - 1.6) / 0.8)
        text(d, (cx, 710), sub, 32, lerp(BG, TEAL, a), anchor="mm")
    wdt = 600 * ease((t - 1.0) / 1.5)
    d.line([(cx - wdt / 2, 770), (cx + wdt / 2, 770)], fill=DIM, width=3)


def scene_bullets(d, t, dur, ch, params):
    chapter_header(d, ch, params["_idx"], params["_total"])
    bullets = params["bullets"]
    slot = (dur - 2.0) / max(1, len(bullets))
    # vertical spine that grows with the revealed bullets
    span = min(len(bullets), max(1, int((t - 1.0) / slot) + 1))
    d.line([(120, 260), (120, 260 + (span - 1) * 140)], fill=lerp(BG, DIM, 0.7), width=2)
    for i, b in enumerate(bullets):
        t0 = 1.0 + i * slot
        k = ease((t - t0) / 0.8)
        if k <= 0:
            continue
        y = 230 + i * 140
        xoff = 40 * (1 - k)
        # node: ring + rotating arc + check stroke
        cx, cy, r = 120, y + 26, 14
        d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=lerp(BG, TEAL, k), width=3)
        ang = t * 3 + i
        d.arc([cx - r - 6, cy - r - 6, cx + r + 6, cy + r + 6],
              int(math.degrees(ang)) % 360, (int(math.degrees(ang)) + 120) % 360,
              fill=lerp(BG, BLUE, k), width=2)
        d.line([(cx - 6, cy), (cx - 1, cy + 6)], fill=lerp(BG, WHITE, k), width=3)
        d.line([(cx - 1, cy + 6), (cx + 7, cy - 6)], fill=lerp(BG, WHITE, k), width=3)
        breathe = 0.85 + 0.15 * pulse(t, 2.5, i)
        lines = wrap(b, 52)
        for j, ln in enumerate(lines):
            text(d, (170 + xoff, y + j * 46), ln, 38, lerp(BG, WHITE, k * breathe))
    progress(d, t, dur)


def scene_table(d, t, dur, ch, params):
    chapter_header(d, ch, params["_idx"], params["_total"])
    cols = params["headers"]
    rows = params["rows"]
    x0, y0, rh = 140, 240, 78
    cw = (W - 2 * x0) / len(cols)
    for j, c in enumerate(cols):
        text(d, (x0 + j * cw, y0), c, 30, TEAL, bold=True)
    d.line([(x0, y0 + 44), (x0 + (W - 2 * x0) * ease(t / 0.8), y0 + 44)], fill=DIM, width=2)
    slot = max(0.3, (dur - 2.0) / max(1, len(rows)))
    scan = int((t * 0.7) % max(1, len(rows)))
    for i, row in enumerate(rows):
        k = ease((t - 1.0 - i * slot) / 0.6)
        if k <= 0:
            continue
        y = y0 + 60 + i * rh
        xoff = 80 * (1 - k)
        active = (i == scan) and t > 1.0 + len(rows) * slot
        band = 0.5 + 0.5 * pulse(t, 1.5) if active else 0
        d.rounded_rectangle([x0 - 10 + xoff, y - 8, W - x0 + 10, y + rh - 30], radius=8,
                            fill=lerp(BG, PANEL, k), outline=lerp(PANEL, TEAL, band) if active else None)
        for j, cell in enumerate(row):
            color = WHITE if j == 0 else (GREEN if str(cell).startswith("OK") else BLUE)
            text(d, (x0 + j * cw + xoff, y), str(cell), 32, lerp(BG, color, k),
                 bold=(j > 0), mono=(j > 0))
    progress(d, t, dur)


def scene_flow(d, t, dur, ch, params):
    chapter_header(d, ch, params["_idx"], params["_total"])
    nodes = params["nodes"]      # (label, x, y, w, h, color)
    edges = params["edges"]      # (i, j, path markers)
    boxes = {i: (x, y, w, h) for i, (_, x, y, w, h, _) in enumerate(nodes)}

    def endpoints(i, j, pts):
        x, y, w, h = boxes[i]
        p0 = (x + w, y + h / 2) if pts[0] == "r" else (x + w / 2, y + h)
        x2, y2, w2, h2 = boxes[j]
        p1 = (x2, y2 + h2 / 2) if pts[-1] == "l" else (x2 + w2 / 2, y2)
        return p0, [tuple(p) for p in pts[1:-1]] + [p1]

    flash = {}
    for e, (i, j, pts) in enumerate(edges):
        p0, rest = endpoints(i, j, pts)
        full = [p0] + rest
        # wire draws itself in at the start, then carries a travelling pulse
        draw_k = ease((t - 0.4 - e * 0.2) / 0.8)
        if draw_k <= 0:
            continue
        cut = max(2, int(len(full) * draw_k))
        path = full[:cut] if cut < len(full) else full
        arrow(d, path, DIM, 3)
        k = ((t * 0.35 + e * 0.21) % 1.0)
        if draw_k >= 1.0:
            px, py = path_point(full, k)
            col = nodes[i][5]
            d.ellipse([px - 8, py - 8, px + 8, py + 8], fill=col)
            d.ellipse([px - 15, py - 15, px + 15, py + 15],
                      outline=lerp(BG, col, 0.6 * (1 - k)), width=2)
            if k > 0.85:
                flash[j] = max(flash.get(j, 0.0), (k - 0.85) / 0.15)

    for i, (label, x, y, w, h, color) in enumerate(nodes):
        k = ease((t - 0.3 - i * 0.15) / 0.5)
        if k <= 0:
            continue
        glow = max(0.3 + 0.3 * pulse(t, 2, i), flash.get(i, 0.0))
        panel(d, x, y, w, h, None, lerp(BG, color, k), glow)
        lines = wrap(label, max(8, int(w / 14)))
        for li, ln in enumerate(lines):
            text(d, (x + w / 2, y + h / 2 + (li - (len(lines) - 1) / 2) * 26),
                 ln, 24, lerp(BG, WHITE, k), bold=True, anchor="mm")
    progress(d, t, dur)


def scene_memory(d, t, dur, ch, params):
    chapter_header(d, ch, params["_idx"], params["_total"])
    x0, bar_w, y = 160, W - 320, 420
    split = x0 + int(bar_w * 0.45)
    d.rounded_rectangle([x0, y, split, y + 90], radius=10, fill=(20, 60, 50), outline=GREEN, width=2)
    d.rounded_rectangle([split, y, x0 + bar_w, y + 90], radius=10, fill=(20, 40, 70), outline=BLUE, width=2)
    text(d, ((x0 + split) / 2, y + 45), "BSRAM  0 .. 32K words", 30, GREEN, bold=True, anchor="mm")
    text(d, ((split + x0 + bar_w) / 2, y + 45), "DDR3 SDRAM  32K ..", 30, BLUE, bold=True, anchor="mm")
    # address pointer sweeps and the matching region pulses
    k = (math.sin(t * 0.9) + 1) / 2
    px = x0 + bar_w * k
    d.polygon([(px, y - 30), (px - 14, y - 56), (px + 14, y - 56)], fill=YELLOW)
    text(d, (px, y - 80), "addr", 24, YELLOW, mono=True, anchor="ms")
    for i, line in enumerate(params.get("lines", [])):
        kk = ease((t - 1.5 - i * 0.6) / 0.6)
        if kk > 0:
            text(d, (x0, 560 + i * 60), line, 34, lerp(BG, WHITE, kk), mono=True)
    progress(d, t, dur)


def scene_mac(d, t, dur, ch, params):
    chapter_header(d, ch, params["_idx"], params["_total"])
    # A operand box, B box, MAC, accumulator
    ax, ay, bx, by, mx, my, cx, cy = 160, 380, 160, 560, 700, 430, 1240, 430
    for i, (label, val, x, y, color) in enumerate([
        ("A", "a_val", ax, ay, TEAL), ("B", "b[idx]", bx, by, BLUE)]):
        panel(d, x, y, 340, 120, None, color, 0.4)
        text(d, (x + 20, y + 18), label, 30, color, bold=True)
        text(d, (x + 20, y + 60), val, 34, WHITE, mono=True)
    panel(d, mx, my, 320, 180, "MAC", PURPLE, 0.5 + 0.5 * math.sin(t * 3))
    text(d, (mx + 160, my + 70), "int / float", 26, WHITE, anchor="mm")
    text(d, (mx + 160, my + 110), "cfg selects", 22, DIM, anchor="mm")
    # rotating dashed ring around the MAC
    ccx, ccy = mx + 160, my + 90
    for i in range(18):
        ang = t * 1.5 + i * (2 * math.pi / 18)
        x1 = ccx + 210 * math.cos(ang)
        y1 = ccy + 130 * math.sin(ang)
        x2 = ccx + 220 * math.cos(ang)
        y2 = ccy + 137 * math.sin(ang)
        d.line([(x1, y1), (x2, y2)], fill=lerp(BG, PURPLE, 0.8), width=4)
    panel(d, cx, cy, 380, 180, "ACC  c_reg", GREEN, 0.4)
    text(d, (cx + 190, cy + 80), "acc <= acc + a*b", 26, WHITE, mono=True, anchor="mm")
    acc_val = int(t * 2) % 16
    text(d, (cx + 190, cy + 140), f"acc = {acc_val}", 30, GREEN, mono=True, anchor="mm")
    arrow(d, [(ax + 340, ay + 60), (mx, my + 70)], TEAL, 3)
    arrow(d, [(bx + 340, by + 60), (mx, my + 110)], BLUE, 3)
    arrow(d, [(mx + 320, my + 90), (cx, cy + 90)], GREEN, 3)
    # moving tokens
    for k0, col, pts in [(0.0, TEAL, [(ax + 340, ay + 60), (mx, my + 70)]),
                        (0.5, BLUE, [(bx + 340, by + 60), (mx, my + 110)]),
                        (0.25, GREEN, [(mx + 320, my + 90), (cx, cy + 90)])]:
        k = ((t - 1.0 + k0) % 2.0) / 2.0
        if 0 < k < 1:
            px, py = path_point(pts, k)
            d.ellipse([px - 8, py - 8, px + 8, py + 8], fill=col)
    text(d, (160, 760), params.get("caption", ""), 34, DIM)
    progress(d, t, dur)


def scene_code(d, t, dur, ch, params):
    chapter_header(d, ch, params["_idx"], params["_total"])
    path, first, last = params["file"], params["first"], params["last"]
    src = ROOT / path
    lines = src.read_text(errors="replace").splitlines()[first - 1:last]
    wrapped = []
    for n, line in enumerate(lines, start=first):
        line = line.replace("\t", "    ").rstrip()
        while len(line) > 96:
            wrapped.append((n, line[:96]))
            line = "      " + line[96:]
        wrapped.append((n, line))
    panel_h = H - 260
    lh = 26
    visible = panel_h // lh
    total = len(wrapped)
    scroll = max(0, total - visible) * ease(t / max(dur - 1.5, 1))
    off = int(scroll)
    frac = scroll - off
    x0, y0 = 110, 200
    panel(d, x0 - 20, y0 - 30, W - 180, panel_h + 60, f"{path}   lines {first}-{last}",
          TEAL, 0.3 + 0.2 * pulse(t, 4))
    # mini-map of the whole file on the right edge
    mm_x, mm_y, mm_h = W - 95, y0 - 10, panel_h - 20
    d.rounded_rectangle([mm_x, mm_y, mm_x + 10, mm_y + mm_h], radius=5,
                        fill=(16, 26, 42), outline=DIM)
    frac_pos = off / max(1, total)
    d.rectangle([mm_x, mm_y + int(mm_h * frac_pos), mm_x + 10,
                 mm_y + int(mm_h * min(1.0, frac_pos + visible / max(1, total)))], fill=TEAL)
    scan = int((t * 3) % max(1, visible))
    for i in range(visible + 1):
        idx = off + i
        if idx >= total:
            break
        n, line = wrapped[idx]
        y = y0 + i * lh - frac * lh
        highlight = abs(i - scan) <= 1
        if highlight:
            alpha = 0.5 + 0.5 * pulse(t, 1.2)
            d.rectangle([x0 - 10, y - 3, mm_x - 20, y + lh - 4],
                        fill=lerp(PANEL, (22, 44, 62), alpha))
            d.line([(x0 - 10, y - 3), (x0 - 10, y + lh - 4)], fill=TEAL, width=3)
            if i == scan and (int(t * 2) % 2 == 0):
                tw = d.textlength(line, font=font(20, False, True))
                d.rectangle([x0 + 70 + tw + 4, y + 2, x0 + 72 + tw + 10, y + lh - 6], fill=TEAL)
        comment = line.strip().startswith("//")
        color = (86, 110, 128) if comment else lerp(DIM, WHITE, 0.55 + 0.45 * (idx / max(1, total - 1)))
        text(d, (x0, y), f"{n:4d}", 20, DIM, mono=True)
        text(d, (x0 + 70, y), line, 20, color, mono=True)
    progress(d, t, dur)


SCENES = {}


def build_scene_table():
    """Map each chapter to a scene kind and its parameters."""
    def code(ch_id, path, first, last):
        SCENES[ch_id] = ("code", {"file": path, "first": first, "last": last})

    SCENES["1_1"] = ("title", {})
    SCENES["1_2"] = ("bullets", {"bullets": [
        "Fixed accelerators: one precision each",
        "Real models mix INT4, FP8, BF16 ...",
        "NIPU: ONE MAC, precision chosen at runtime",
        "Change cfg -> change format in one clock"]})
    SCENES["1_3"] = ("bullets", {"bullets": [
        "Open-source organisation: OpenNoorIlm",
        "Hardware: CERN-OHL-S 2.0",
        "Software & scripts: GPL-3.0",
        "Target: Tang Primer 20K (Gowin GW2A-18C)"]})
    SCENES["1_4"] = ("table", {"headers": ["format", "sign", "exp", "mant", "cfg"],
        "rows": [["IN1..IN16", "1", "-", "1..16", "w << 1"],
                 ["FP4 e2m1", "1", "2", "1", "0x0241"],
                 ["FP6 e3m2", "1", "3", "2", "0x0461"],
                 ["FP8 e4m3", "1", "4", "3", "0x0681"],
                 ["FP8 e5m2", "1", "5", "2", "0x24A1"],
                 ["BF16", "1", "8", "7", "0x2F01"]]})
    SCENES["1_5"] = ("flow", {
        "nodes": [("UART host", 80, 420, 230, 110, TEAL),
                  ("parser", 380, 420, 200, 110, BLUE),
                  ("memory BSRAM/DDR3", 650, 260, 300, 110, GREEN),
                  ("DMA", 650, 560, 220, 110, YELLOW),
                  ("network: compressor + 4x4 MAC", 1000, 420, 380, 110, PURPLE),
                  ("UART read-out", 1470, 420, 250, 110, TEAL)],
        "edges": [(0, 1, ["r", (300, 475)]), (1, 2, ["r", (600, 315)]),
                  (2, 3, ["l", (755, 615)]), (3, 4, ["r", (900, 615)]),
                  (4, 5, ["r", (1400, 475)])]})
    SCENES["1_6"] = ("memory", {"lines": [
        "clean_addr = {pkt[26:18], 2'b00, pkt[15:0]}",
        "sel_bram   = (ddr3_addr[26:15] == 0)",
        "low  addresses -> BSRAM (no calibration)",
        "high addresses -> DDR3 SDRAM"]})
    SCENES["1_7"] = ("flow", {
        "nodes": [("A row  0 7 0 3", 80, 420, 300, 110, TEAL),
                  ("compressor4", 480, 420, 260, 110, PURPLE),
                  ("idx 0 1 3", 840, 300, 240, 110, YELLOW),
                  ("MAC array", 840, 540, 260, 110, GREEN)],
        "edges": [(0, 1, ["r", (400, 475)]), (1, 2, ["r", (780, 355)]),
                  (2, 3, ["l", (970, 595)])]})
    SCENES["1_8"] = ("mac", {"caption": "same accumulator, int or float arithmetic"})
    SCENES["1_9"] = ("table", {"headers": ["test", "result"],
        "rows": [["IN1..IN16", "OK 16/16"],
                 ["FP4 e2m1", "OK"], ["FP6 e3m2", "OK"],
                 ["FP8 e4m3", "OK"], ["FP8 e5m2", "OK"], ["BF16", "OK"],
                 ["combined bitstream", "OK 21/21"]]})
    SCENES["1_10"] = ("title", {})
    SCENES["1_11"] = ("table", {"headers": ["packet", "bytes", "meaning"],
        "rows": [["0xAA", "1", "sync"],
                 ["address", "4", "MSB first; bits 17:16 = op"],
                 ["  op = 0", "-", "WRITE word"],
                 ["  op = 1", "-", "START at address"],
                 ["  op = 2", "-", "READ 32-word block"],
                 ["  op = 3", "-", "CONFIG precision"],
                 ["data", "2", "16-bit value"]]})
    SCENES["1_12"] = ("flow", {
        "nodes": [("A row  0 7 0 3", 80, 420, 300, 110, TEAL),
                  ("compressor4", 480, 420, 260, 110, PURPLE),
                  ("idx 0 1 3", 840, 300, 240, 110, YELLOW),
                  ("MAC array", 840, 540, 260, 110, GREEN)],
        "edges": [(0, 1, ["r", (400, 475)]), (1, 2, ["r", (780, 355)]),
                  (2, 3, ["l", (970, 595)])]})
    SCENES["1_13"] = ("mac", {"caption": "mask + sign-extend, 32-bit wrap-around accumulator"})
    SCENES["1_14"] = ("table", {"headers": ["stage", "what it does"],
        "rows": [["decode", "sign / exponent / significand"],
                 ["multiply", "8x8 significands, add exponents"],
                 ["align", "shift to the larger exponent"],
                 ["add", "two's complement signed sum"],
                 ["normalise", "leading-one find + shift"],
                 ["round", "round to nearest, handle overflow"],
                 ["encode", "re-bias, pack, special cases"]]})
    SCENES["1_15"] = ("memory", {"lines": [
        "DDR3 controller: activate / read / write / refresh",
        "write levelling  ->  DQS delay",
        "read calibration ->  clock phase sweep",
        "hybrid mux       ->  BSRAM low, DDR3 high"]})
    SCENES["1_16"] = ("flow", {
        "nodes": [("sources", 80, 420, 220, 110, TEAL),
                  ("Gowin syn", 380, 420, 220, 110, BLUE),
                  ("place & route", 680, 420, 250, 110, PURPLE),
                  ("bitstream", 1010, 420, 220, 110, YELLOW),
                  ("UART test", 1340, 420, 230, 110, GREEN)],
        "edges": [(0, 1, ["r", (300, 475)]), (1, 2, ["r", (600, 475)]),
                  (2, 3, ["r", (930, 475)]), (3, 4, ["r", (1230, 475)])]})
    SCENES["1_17"] = ("bullets", {"bullets": [
        "Every bug: sim -> reproduce on board -> fix -> rebuild",
        "DMA index not reset: only one operand loaded",
        "Initialiser instead of continuous assignment: mask = 0",
        "Deep float path: MAC datapath on a clock enable"]})
    SCENES["1_18"] = ("bullets", {"bullets": [
        "Working proof on a real FPGA",
        "Next: more rows, more formats, bigger networks",
        "Open hardware: pick it up, change it, prove it",
        "Part 2: every file, line by line"]})

    code("2_1", "independentController/nipu_pkg.sv", 1, 80)
    code("2_2", "nipu_top.sv", 1, 120)
    code("2_3", "nipu_top.sv", 120, 180)
    code("2_4", "nipu_top.sv", 180, 260)
    code("2_5", "dma.sv", 1, 110)
    code("2_6", "sparse/network.sv", 1, 140)
    code("2_7", "sparse/compressor4.sv", 1, 60)
    code("2_8", "sparse/mac.sv", 1, 80)
    code("2_9", "int/int_mac.sv", 1, 40)
    code("2_10", "float/float_mac.sv", 1, 60)
    code("2_11", "float/float_mac.sv", 60, 222)
    code("2_12", "levels/collector.sv", 1, 80)
    code("2_13", "memory/bram_buffer.sv", 1, 80)
    code("2_14", "independentController/ic.sv", 1, 100)
    code("2_15", "uart/uart_rx.sv", 1, 80)
    code("2_16", "uart/uart_string_tx.sv", 1, 80)
    code("2_17", "NIPU_FPGA/src/bram_ctrl.sv", 1, 40)
    code("2_18", "echo_top.sv", 1, 80)
    code("2_19", "tb/int_mac_tb.sv", 1, 60)
    SCENES["2_20"] = ("title", {})

    # Part 3 - benchmarks
    SCENES["3_1"]  = ("title", {})
    SCENES["3_2"]  = ("flow", {
        "nodes": [("host harness", 80, 420, 260, 110, TEAL),
                  ("UART 115200", 400, 420, 240, 110, BLUE),
                  ("NIPU board", 700, 420, 260, 110, GREEN),
                  ("latency · exactness · training", 1020, 420, 380, 110, PURPLE)],
        "edges": [(0, 1, ["r", (330, 475)]), (1, 2, ["r", (640, 475)]), (2, 3, ["r", (960, 475)])]})
    SCENES["3_3"]  = ("bullets", {"bullets": [
        "One full run: 60 ms mean (59.9 min, 61.5 max)",
        "Operand write: 0.6 ms",
        "Result read: 49 ms  <- UART-bound",
        "Compute itself: microseconds"]})
    SCENES["3_4"]  = ("table", {"headers": ["width", "cases", "mismatches"],
        "rows": [["IN1", "15", "0"], ["IN4", "15", "0"], ["IN8", "15", "0"],
                 ["IN12", "15", "0"], ["IN16", "15", "0"],
                 ["all 16 widths", "240", "0"]]})
    SCENES["3_5"]  = ("mac", {"caption": "one start = 4x4x4 = 64 MACs, 3/3 exact vs numpy"})
    SCENES["3_6"]  = ("table", {"headers": ["format", "exact", "mean rel. err"],
        "rows": [["FP4 e2m1", "5/8", "37.5%"], ["FP6 e3m2", "1/5", "61.0%"],
                 ["FP8 e4m3", "0/8", "75.8%"], ["FP8 e5m2", "2/12", "inf"],
                 ["BF16", "0/11", "inf"],
                 ["1.0 x 1.0", "21/21", "0%"]]})
    SCENES["3_7"]  = ("flow", {
        "nodes": [("X  W1  H", 80, 420, 240, 110, TEAL),
                  ("H  W2  Y", 380, 420, 240, 110, BLUE),
                  ("dY  H^T  dW2", 680, 300, 260, 110, YELLOW),
                  ("W2^T  dY  dH", 680, 540, 260, 110, PURPLE),
                  ("dH  X^T  dW1", 1000, 420, 260, 110, GREEN)],
        "edges": [(0, 1, ["r", (350, 475)]), (1, 2, ["r", (650, 355)]),
                  (1, 3, ["r", (650, 595)]), (3, 4, ["r", (960, 595)])]})
    SCENES["3_8"]  = ("table", {"headers": ["activation", "pre-trained", "after NIPU"],
        "rows": [["leaky", "0.0111", "0.0992"], ["tanh", "0.0007", "0.0437"],
                 ["elu", "0.0002", "0.0550"], ["sigmoid", "0.6313", "0.8180"],
                 ["softsign", "0.0087", "0.0477"],
                 ["420 products", "24.7 s", "59 ms each"]]})
    SCENES["3_9"]  = ("code", {"file": "media/activations.txt", "first": 1, "last": 20})
    SCENES["3_10"] = ("bullets", {"bullets": [
        "Integer datapath: bit-exact at every width",
        "Matrix products match numpy",
        "Speed is UART-bound, not array-bound",
        "Float and training need more numeric precision"]})
    SCENES["3_11"] = ("title", {})

    # Part 4 - the files behind the benchmarks
    SCENES["4_1"]  = ("title", {})
    SCENES["4_2"]  = ("code", {"file": "scripts/benchmark_nipu.py", "first": 1, "last": 80})
    SCENES["4_3"]  = ("code", {"file": "scripts/nipu_train.py", "first": 1, "last": 80})
    SCENES["4_4"]  = ("code", {"file": "media/activations.txt", "first": 1, "last": 20})
    SCENES["4_5"]  = ("code", {"file": "scripts/test_formats.py", "first": 1, "last": 60})
    SCENES["4_6"]  = ("code", {"file": "scripts/build_nipu.tcl", "first": 1, "last": 30})
    SCENES["4_7"]  = ("code", {"file": "scripts/check_comments_only.py", "first": 1, "last": 60})
    SCENES["4_8"]  = ("title", {})


def parse_script():
    chapters, cur, mode = [], None, None
    for line in (MEDIA / "script.md").read_text().splitlines():
        m = line
        import re
        mm = re.match(r"## Chapter (\S+) - (.+)", line)
        if mm:
            if cur:
                chapters.append(cur)
            cur = {"id": mm.group(1).replace(".", "_"), "num": mm.group(1),
                   "title": mm.group(2).strip(), "visual": "", "narr": []}
            mode = None
            continue
        if line.startswith("# "):
            if cur:
                chapters.append(cur)
                cur, mode = None, None
            continue
        if cur is None:
            continue
        if line.startswith("**Visual:**"):
            mode = "v"
            cur["visual"] += " " + line[11:].strip()
        elif line.startswith("**Narration:**"):
            mode = "n"
        elif mode == "n":
            cur["narr"].append(line.strip())
        elif mode == "v":
            cur["visual"] += " " + line.strip()
    if cur:
        chapters.append(cur)
    for c in chapters:
        c["narr"] = " ".join(x for x in c["narr"] if x)
    return chapters


def audio_dur(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                          "-of", "default=nw=1:nk=1", str(path)],
                         capture_output=True, text=True, check=True).stdout.strip()
    return float(out)


def render(ch, idx, total):
    aid = MEDIA / "audio" / f"{ch['id']}.wav"
    if not aid.exists():
        return False
    kind, params = SCENES.get(ch["id"], ("title", {}))
    speech = audio_dur(aid) / ATEMPO
    dur = speech + PAD
    nframes = int(dur * FPS)
    env = audio_envelope(aid, nframes)
    shots = shot_times(split_sentences(ch["narr"]), speech)
    params = dict(params, _idx=idx, _total=total, _env=env, _shots=shots, _shot=0)
    out = MEDIA / "clips" / f"{ch['id']}.mp4"
    out.parent.mkdir(exist_ok=True)
    cmd = ["ffmpeg", "-y", "-loglevel", "error",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
           "-i", str(aid),
           "-filter_complex", f"[0:v]scale=1280:720[v];[1:a]atempo={ATEMPO},apad=pad_dur={PAD}[a]",
           "-map", "[v]", "-map", "[a]",
           "-c:v", "libx264", "-preset", "ultrafast", "-crf", "24",
           "-c:a", "aac", "-b:a", "160k", "-shortest", str(out)]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    scene_fn = {"title": scene_title, "bullets": scene_bullets, "table": scene_table,
                "flow": scene_flow, "memory": scene_memory, "mac": scene_mac,
                "code": scene_code}[kind]
    try:
        for i in range(nframes):
            t = i / FPS
            img = Image.new("RGB", (W, H), BG)
            d = ImageDraw.Draw(img)
            bg_grid(d, t, env)
            scene_fn(d, t, dur, ch, params)
            waveform(d, t, env)
            # wipe-in transition at the start of every chapter
            if t < 0.6:
                k = ease(t / 0.6)
                xw = W * k
                d.polygon([(xw, 0), (W, 0), (W, H), (xw - 160, H)], fill=BG)
            proc.stdin.write(img.tobytes())
    finally:
        proc.stdin.close()
        proc.wait()
    return proc.returncode == 0


def main():
    build_scene_table()
    chapters = parse_script()
    total = len(chapters)
    only = set(sys.argv[1:])
    ok = 0
    for i, ch in enumerate(chapters, 1):
        if only and ch["id"] not in only:
            continue
        done = render(ch, i, total)
        print(f"{'OK  ' if done else 'SKIP'} {ch['id']:5s} {ch['title'][:60]}")
        ok += done
    print(f"rendered {ok} clip(s)")


if __name__ == "__main__":
    main()
