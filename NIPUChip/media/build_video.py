#!/usr/bin/env python3
"""Build the NIPU explainer video from script.md + generated assets.

Assets expected (produced by the agent with the media tools):
  media/audio/<chapter_id>.wav    narration (Chatterbox TTS)
  media/images/<chapter_id>.png   scene background (1920x1080)

Optional per chapter:
  media/images/code_<chapter_id>.png  tall annotated-code panel (scrolled)

Outputs:
  media/clips/<chapter_id>.mp4
  media/NIPU_explainer.mp4   (all chapters concatenated, with chapter cards)
"""
import json
import re
import subprocess
import sys
from pathlib import Path

MEDIA = Path(__file__).resolve().parent
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
FPS = 30
W, H = 1920, 1080

# chapter id -> (source file, first line, last line) for Part 2 code panels
CODE_MAP = {
    "2_1":  ("independentController/nipu_pkg.sv", 1, 80),
    "2_2":  ("nipu_top.sv", 1, 120),
    "2_3":  ("nipu_top.sv", 120, 180),
    "2_4":  ("nipu_top.sv", 180, 260),
    "2_5":  ("dma.sv", 1, 110),
    "2_6":  ("sparse/network.sv", 1, 140),
    "2_7":  ("sparse/compressor4.sv", 1, 60),
    "2_8":  ("sparse/mac.sv", 1, 80),
    "2_9":  ("int/int_mac.sv", 1, 40),
    "2_10": ("float/float_mac.sv", 1, 60),
    "2_11": ("float/float_mac.sv", 60, 222),
    "2_12": ("levels/collector.sv", 1, 80),
    "2_13": ("memory/bram_buffer.sv", 1, 80),
    "2_14": ("independentController/ic.sv", 1, 100),
    "2_15": ("uart/uart_rx.sv", 1, 80),
    "2_16": ("uart/uart_string_tx.sv", 1, 80),
    "2_17": ("NIPU_FPGA/src/bram_ctrl.sv", 1, 40),
    "2_18": ("echo_top.sv", 1, 80),
    "2_19": ("tb/int_mac_tb.sv", 1, 60),
}


def sh(cmd, **kw):
    return subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True,
                          text=True, check=True, **kw)


def parse_script():
    chapters, cur, mode = [], None, None
    for line in (MEDIA / "script.md").read_text().splitlines():
        m = re.match(r"## Chapter (\S+) - (.+)", line)
        if m:
            if cur:
                chapters.append(cur)
            cur = {"id": m.group(1).replace(".", "_"), "num": m.group(1),
                   "title": m.group(2).strip(), "visual": "", "narration": []}
            mode = None
            continue
        if line.startswith("# "):          # next part heading
            if cur:
                chapters.append(cur)
                cur, mode = None, None
            continue
        if cur is None:
            continue
        if line.startswith("**Visual:**"):
            mode = "visual"
            cur["visual"] += " " + line[len("**Visual:**"):].strip()
        elif line.startswith("**Narration:**"):
            mode = "narr"
        elif mode == "narr":
            cur["narration"].append(line)
        elif mode == "visual":
            cur["visual"] += " " + line.strip()
    if cur:
        chapters.append(cur)
    for c in chapters:
        c["narration"] = " ".join(l.strip() for l in c["narration"] if l.strip())
    return chapters


def audio_dur(path):
    out = sh(["ffprobe", "-v", "error", "-show_entries", "format=duration",
              "-of", "default=nw=1:nk=1", str(path)]).stdout.strip()
    return float(out)


def wrap(text, width):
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


def title_card(ch, idx, total):
    """Render the chapter title overlay PNG (transparent)."""
    out = MEDIA / "images" / f"title_{ch['id']}.png"
    part = "PART 1  ·  WHAT NIPU IS AND HOW IT WORKS" if ch["id"].startswith("1_") \
        else "PART 2  ·  FILE BY FILE, LINE BY LINE"
    lines = wrap(ch["title"], 34)
    body = "\n".join(lines)
    label = f"{ch['num']}   {body}"
    sh(["magick", "-size", f"{W}x220", "xc:none",
        "-background", "none", "-fill", "#FFFFFF", "-font", FONT, "-pointsize", "54",
        "-gravity", "northwest", "-annotate", "+90+70", label,
        "-fill", "#4FD1C5", "-font", FONT, "-pointsize", "26",
        "-annotate", "+92+20", part,
        "-fill", "#8899AA", "-pointsize", "24",
        "-annotate", "+90+185", f"chapter {idx} of {total}",
        str(out)])
    return out


def code_panel(ch):
    """Render the annotated code as a tall monospace image with line numbers."""
    spec = CODE_MAP.get(ch["id"])
    if not spec:
        return None
    path, first, last = spec
    src = MEDIA.parent / path
    if not src.exists():
        return None
    lines = src.read_text(errors="replace").splitlines()[first - 1:last]
    # wrap long lines so nothing is cut off
    shown = []
    for n, line in enumerate(lines, start=first):
        line = line.rstrip("\n").replace("\t", "    ")
        while len(line) > 92:
            shown.append((n, line[:92]))
            line = "        " + line[92:]
            n += 0  # continuation keeps the same number, aligned below
        shown.append((n, line))
    text = "\n".join(f"{n:4d} │ {line}" for n, line in shown)
    out = MEDIA / "images" / f"code_{ch['id']}.png"
    width = 1100
    sh(["magick", "-size", f"{width}x{len(shown) * 30 + 60}", "xc:#0B1220",
        "-fill", "#C8D6E5", "-font", MONO, "-pointsize", "20",
        "-gravity", "northwest", "-annotate", "+24+30", text,
        "-fill", "#4FD1C5", "-font", FONT, "-pointsize", "22",
        "-annotate", "+24+8", path, str(out)])
    return out


def build_clip(ch):
    aid = MEDIA / "audio" / f"{ch['id']}.wav"
    img = MEDIA / "images" / f"{ch['id']}.png"
    if not aid.exists() or not img.exists():
        return False
    dur = audio_dur(aid) + 0.8
    frames = int(dur * FPS)
    title = title_card(ch, ch["_idx"], ch["_total"])
    code = code_panel(ch)
    out = MEDIA / "clips" / f"{ch['id']}.mp4"

    # background: slow Ken Burns zoom
    vf = (f"[0:v]scale={W*2}:{H*2}:force_original_aspect_ratio=increase,"
          f"crop={W*2}:{H*2},zoompan=z='min(zoom+0.00035,1.35)':"
          f"x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d={frames}:s={W}x{H}:fps={FPS},"
          f"format=yuv420p[bg]")

    # title overlay fades in/out at the start
    vf += (f";[1:v]format=rgba,fade=t=in:st=0.4:d=0.8:alpha=1,"
           f"fade=t=out:st=5.5:d=0.8:alpha=1[ttl];[bg][ttl]overlay=0:0[v1]")

    inputs = ["-i", str(img), "-i", str(title)]
    if code is not None:
        ch_img = code
        top = 70
        max_scroll = max(0, ch_img_height(ch_img) - (H - 2 * top))
        speed = max_scroll / max(dur - 1.0, 1.0)
        vf += (f";[{2}:v]format=rgba[code];[v1][code]overlay=760:{top}:"
               f"y='{top}-min({max_scroll},{speed:.4f}*t)'[v2]")
        inputs += ["-i", str(ch_img)]
        last = "v2"
    else:
        last = "v1"

    vf += f";[{last}]fade=t=out:st={dur-0.7:.2f}:d=0.7[vout]"
    cmd = (["ffmpeg", "-y", "-loglevel", "error", *inputs, "-i", str(aid),
            "-filter_complex", vf, "-map", "[vout]", "-map", f"{len(inputs)//2}:a",
            "-t", f"{dur:.2f}", "-c:v", "libx264", "-preset", "veryfast", "-crf", "22",
            "-c:a", "aac", "-b:a", "160k", "-shortest", str(out)])
    sh(cmd)
    return True


def ch_img_height(path):
    out = sh(["magick", "identify", "-format", "%h", str(path)]).stdout.strip()
    return int(out)


def concat(chapters):
    lst = MEDIA / "clips" / "list.txt"
    with open(lst, "w") as f:
        for ch in chapters:
            clip = MEDIA / "clips" / f"{ch['id']}.mp4"
            if clip.exists():
                f.write(f"file '{clip}'\n")
    out = MEDIA / "NIPU_explainer.mp4"
    sh(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0",
        "-i", str(lst), "-c", "copy", str(out)])
    return out


def main():
    chapters = parse_script()
    only = set(sys.argv[1:])
    todo = [c for c in chapters if not only or c["id"] in only]
    for i, ch in enumerate(todo, 1):
        ch["_idx"], ch["_total"] = i, len(todo)
        ok = build_clip(ch)
        print(f"{'OK  ' if ok else 'SKIP'} {ch['id']:5s} {ch['title'][:50]}"
              + ("" if ok else "  (missing audio or image)"))
    if not only:
        print("final:", concat(chapters))


if __name__ == "__main__":
    main()
