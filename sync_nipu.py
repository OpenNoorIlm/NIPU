#!/usr/bin/env python3
"""
sync_nipu.py — two-way sync between root RTL and Gowin's src/

Usage:
    python3 sync_nipu.py to-gowin   # root -> NIPU_FPGA/src/   (normal workflow)
    python3 sync_nipu.py to-root    # NIPU_FPGA/src/ -> root   (recovery / GUI edits)
    python3 sync_nipu.py status     # show which files differ

What it does:
  - Copies .sv files between root subdirs and Gowin's flat src/
  - Skips files whose contents already match (SHA-256)
  - Handles read-only destination files (chmod +w first)
  - Warns about missing files on either side
  - Never touches testbenches or *.cst
"""

import sys
import hashlib
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent
GOWIN_SRC = ROOT / "NIPU_FPGA" / "src"

# =====================================================================
# (root_relative_path, gowin_filename)
# Add new files here as the project grows.
# =====================================================================
SYNC_FILES = [
    ("fpga_top.sv",                        "fpga_top.sv"),
    ("independentController/nipu_pkg.sv",  "nipu_pkg.sv"),
    ("independentController/ic.sv",        "ic.sv"),
    ("levels/collector.sv",                "collector.sv"),
    ("levels/grid.sv",                     "grid.sv"),
    ("levels/chain.sv",                    "chain.sv"),
    ("sparse/network.sv",                  "network.sv"),
    ("sparse/mac.sv",                      "mac.sv"),
    ("sparse/compressor4.sv",              "compressor4.sv"),
    ("int/int_mac.sv",                     "int_mac.sv"),
    ("float/float_mac.sv",                 "float_mac.sv"),
    ("uart/uart_rx.sv",                    "uart_rx.sv"),
    ("uart/uart_tx.sv",                    "uart_tx.sv"),
    ("uart/por_gen.sv",                    "por_gen.sv"),
]


def sha(path):
    if not path.exists():
        return None
    return hashlib.sha256(path.read_bytes()).hexdigest()


def sync(direction, dry_run=False):
    if not GOWIN_SRC.is_dir():
        print(f"ERROR: Gowin src dir not found: {GOWIN_SRC}")
        sys.exit(1)

    if direction == "to-gowin":
        src_root, dst_root = ROOT, GOWIN_SRC
        src_prefix = "root"
        dst_prefix = "gowin"
    else:
        src_root, dst_root = GOWIN_SRC, ROOT
        src_prefix = "gowin"
        dst_prefix = "root"

    copied, same, missing_src, missing_dst = [], [], [], []

    for root_rel, gowin_name in SYNC_FILES:
        if direction == "to-gowin":
            src = ROOT / root_rel
            dst = GOWIN_SRC / gowin_name
        else:
            src = GOWIN_SRC / gowin_name
            dst = ROOT / root_rel

        if not src.exists():
            missing_src.append(f"{src_prefix}:{root_rel}")
            continue

        src_hash = sha(src)
        dst_hash = sha(dst)

        if src_hash == dst_hash:
            same.append(root_rel)
            continue

        if dst_hash is None:
            status = "NEW"
        else:
            status = "UPDATE"

        copied.append((root_rel, gowin_name, status))

        if not dry_run:
            dst.parent.mkdir(parents=True, exist_ok=True)
            if dst.exists():
                try:
                    dst.chmod(dst.stat().st_mode | 0o200)  # ensure writable
                except OSError:
                    pass
            shutil.copy2(src, dst)

    # ---- report ----
    total = len(SYNC_FILES)
    print(f"\n=== sync_nipu.py: {direction} ({'dry-run' if dry_run else 'live'}) ===")
    print(f"Target: {dst_root}\n")

    for root_rel, gowin_name, status in copied:
        verb = "would copy" if dry_run else "copied"
        print(f"  [{status:6s}] {root_rel:38s} -> {gowin_name:20s} ({verb})")

    if same:
        print(f"\n  [{len(same)} unchanged]")
    if missing_src:
        print(f"\n  [WARN] {len(missing_src)} missing on {src_prefix} side:")
        for m in missing_src:
            print(f"      {m}")
    if missing_dst:
        print(f"\n  [WARN] {len(missing_dst)} missing on {dst_prefix} side:")

    if not copied:
        print(f"\nAll {total - len(missing_src)} present files already in sync.")
    else:
        action = "Would copy" if dry_run else "Copied"
        print(f"\n{action} {len(copied)} of {total} files.")

    return len(copied)


def show_status():
    print("=== Status: differences between root and Gowin src ===\n")
    header = f"{'File':40s} {'Root':16s} {'Gowin':16s} {'State':12s}"
    print(header)
    print("-" * len(header))

    for root_rel, gowin_name in SYNC_FILES:
        root_p  = ROOT / root_rel
        gowin_p = GOWIN_SRC / gowin_name
        rh = sha(root_p)
        gh = sha(gowin_p)

        if rh is None and gh is None:
            state = "MISSING BOTH"
        elif rh is None:
            state = "MISSING ROOT"
        elif gh is None:
            state = "MISSING GOWIN"
        elif rh == gh:
            state = "in sync"
        else:
            state = "*** DIFFERS ***"

        rh_s = rh[:12] if rh else "—"
        gh_s = gh[:12] if gh else "—"
        print(f"{root_rel:40s} {rh_s:16s} {gh_s:16s} {state}")

    print("\nTo fix, run one of:")
    print("  python3 sync_nipu.py to-gowin   # trust root")
    print("  python3 sync_nipu.py to-root    # trust gowin (recover GUI edits)")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    mode = sys.argv[1]
    if mode == "to-gowin":
        n = sync("to-gowin")
        if n:
            print("\nNext: open Gowin GUI, click Synthesize -> Place & Route.")
    elif mode == "to-root":
        n = sync("to-root")
        if n:
            print("\nRoot files updated. Now edit in root, then sync_nipu.py to-gowin before building.")
    elif mode == "status":
        show_status()
    else:
        print(f"Unknown mode: {mode}")
        print(__doc__)
        sys.exit(1)