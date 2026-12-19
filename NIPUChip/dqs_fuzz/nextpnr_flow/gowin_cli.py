#!/usr/bin/env python3
"""Automate Gowin synthesis + P&R from the command line (headless, no GUI).

Usage:
    python3 gowin_cli.py --top demo --files demo.v --cst demo.cst
"""
import argparse, os, subprocess, sys

GOWIN_BIN = "/home/bismillah/IDE/bin/gw_sh"
IDE_LIB   = "/home/bismillah/IDE/lib"
IDE_PLUG  = "/home/bismillah/IDE/plugins"
DEFAULT_DEVICE = "GW2A-LV18PG256C8/I7"

def build_tcl(top, files, cst, device, outdir_abs):
    lines = []
    lines.append(f"cd {outdir_abs}")
    lines.append(f"create_project -name {top} -pn {device} -device_version C -force")
    for f in files:
        lines.append(f"add_file {os.path.abspath(f)}")
    if cst:
        lines.append(f"add_file {os.path.abspath(cst)}")
    lines.append(f"set_option -verilog_std sysv2017")
    lines.append(f"set_option -top_module {top}")
    lines.append("run syn")
    lines.append("run pnr")
    lines.append(f"file copy -force {outdir_abs}/{top}/impl/pnr/{top}.fs {outdir_abs}/{top}.fs")
    lines.append("close_project")
    return "\n".join(lines)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--top", required=True)
    ap.add_argument("--files", nargs="+", required=True)
    ap.add_argument("--cst", default=None)
    ap.add_argument("--device", default=DEFAULT_DEVICE)
    ap.add_argument("--outdir", default="build_out")
    a = ap.parse_args()

    outdir_abs = os.path.abspath(a.outdir)
    os.makedirs(outdir_abs, exist_ok=True)
    tcl_file = os.path.join(outdir_abs, f"{a.top}.tcl")
    log_file = os.path.join(outdir_abs, f"{a.top}.log")
    open(tcl_file, "w").write(build_tcl(a.top, a.files, a.cst, a.device, outdir_abs))

    env = dict(os.environ)
    env["LD_LIBRARY_PATH"] = f"{IDE_LIB}:" + env.get("LD_LIBRARY_PATH","")
    env["QT_PLUGIN_PATH"]  = IDE_PLUG
    env["QT_QPA_PLATFORM"] = "offscreen"
    print(f"[gowin] running headless build for {a.top} ...")
    with open(log_file, "w") as lf:
        rc = subprocess.run([GOWIN_BIN, tcl_file], env=env, stdout=lf, stderr=subprocess.STDOUT, text=True).returncode
    fs = os.path.join(outdir_abs, f"{a.top}.fs")
    ok = os.path.exists(fs)
    print(f"[gowin] exit={rc} bitstream={'FOUND '+fs if ok else 'MISSING'}")
    if not ok:
        print("[gowin] last lines of log:")
        with open(log_file) as lf:
            print("".join(lf.readlines()[-15:]))
    return 0 if (rc == 0 and ok) else 1

if __name__ == "__main__":
    sys.exit(main())
