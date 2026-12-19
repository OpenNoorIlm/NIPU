#!/usr/bin/env python3
"""Inference-only run of the grown 2K model on NIPU, with per-block error
tracking.

Rebuilds the same 1K -> grow -> 2K model as nipu_scale.py (same seeds), then
runs the whole test set through the FPGA and reports:
  - numpy test accuracy vs hardware test accuracy
  - prediction agreement
  - which 4x4 block products carry the large errors (accumulator outliers)

Usage: python3 scripts/nipu_infer.py [port]
"""
import sys
import time
from pathlib import Path

import numpy as np

from benchmark_nipu import Nipu
from nipu_scale import MLP, make_data, NipuMM, train, accuracy


class TrackedMM(NipuMM):
    """NipuMM that also records the worst block products."""

    def __init__(self, nipu):
        super().__init__(nipu)
        self.worst = []          # (abs_err, abs_max_ref, sa, sb)

    def block(self, A, B):
        amax = float(np.max(np.abs(A))) or 1.0
        bmax = float(np.max(np.abs(B))) or 1.0
        sa = min(16000.0 / amax, 1e6)
        sb = min(16000.0 / bmax, 1e6)
        C = super().block(A, B)
        ref = A @ B
        err = float(np.max(np.abs(C - ref))) if ref.size else 0.0
        self.worst.append((err, float(np.max(np.abs(ref))) if ref.size else 0.0,
                           sa, sb))
        return C


def main():
    port = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"

    X, Y, _ = make_data()
    Xtr, Ytr, Xte, Yte = X[:180], Y[:180], X[180:], Y[180:]

    m1k = MLP([16, 16, 16, 16, 4])
    train(m1k, Xtr, Ytr, 300, 0.05)
    m2k = MLP([16, 16, 16, 16, 4])
    m2k.W = [w.copy() for w in m1k.W]
    m2k.b = [b.copy() for b in m1k.b]
    m2k.grow(1, 8)
    m2k.grow(2, 8)
    train(m2k, Xtr, Ytr, 300, 0.03)

    print(f"model: {m2k.nparams()} params, numpy test acc {accuracy(m2k, Xte, Yte):.2f}")

    nipu = Nipu(port)
    mm = TrackedMM(nipu)
    out_np = m2k.forward(Xte)[-1]
    out_hw = m2k.forward(Xte, mm)[-1]
    nipu.ser.close()

    pred_np, pred_hw = np.argmax(out_np, 1), np.argmax(out_hw, 1)
    acc_hw = float(np.mean(pred_hw == Yte))
    agree = float(np.mean(pred_np == pred_hw))
    print(f"hardware test acc {acc_hw:.2f}, agreement {agree * 100:.0f}%, "
          f"{mm.calls} block products in {mm.time:.1f} s")

    errs = np.array([w[0] for w in mm.worst])
    print(f"block error: median {np.median(errs):.4f}  p95 {np.percentile(errs, 95):.4f}  "
          f"max {errs.max():.4f}")
    worst = sorted(mm.worst, reverse=True)[:5]
    for e, r, sa, sb in worst:
        print(f"  worst block: err {e:10.2f}  |ref|max {r:10.2f}  scale {sa:.0f} x {sb:.0f}")

    out = Path(__file__).resolve().parent.parent / "docs" / "INFERENCE.md"
    out.write_text("\n".join([
        "# NIPU inference: grown 2K model on hardware", "",
        f"Board: Tang Primer 20K (GW2A-18C), UART 115200, {time.strftime('%Y-%m-%d')}", "",
        f"- model: {m2k.nparams()} params",
        f"- numpy test acc: {accuracy(m2k, Xte, Yte):.2f}",
        f"- hardware test acc: {acc_hw:.2f}",
        f"- prediction agreement: {agree * 100:.0f}%",
        f"- {mm.calls} block products in {mm.time:.1f} s",
        f"- block error median {np.median(errs):.4f}, p95 {np.percentile(errs, 95):.4f}, max {errs.max():.4f}",
        "", "| block err | |ref|max | scale A | scale B |", "|---|---|---|---|",
    ] + [f"| {e:.2f} | {r:.2f} | {sa:.0f} | {sb:.0f} |" for e, r, sa, sb in worst] + [""]))
    print("wrote", out)


if __name__ == "__main__":
    main()
