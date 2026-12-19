#!/usr/bin/env python3
"""Train a ~1K-parameter MLP, grow it to ~2K, fine-tune, then run it on NIPU.

  stage 1  train the 1K model (numpy SGD)
  stage 2  net2wider growth to ~2K parameters, then fine-tune
  stage 3  run inference on the FPGA (every layer tiled into 4x4 products)
           and compare the hardware predictions with numpy

Usage: python3 scripts/nipu_scale.py [port]
Writes docs/SCALE_TRAINING.md.
"""
import sys
import time
from pathlib import Path

import numpy as np

from benchmark_nipu import Nipu

RNG = np.random.default_rng(7)


# ------------------------------------------------------------------ model
class MLP:
    def __init__(self, sizes):
        self.sizes = sizes
        self.W = [RNG.normal(0, np.sqrt(2 / sizes[i]), (sizes[i], sizes[i + 1]))
                  for i in range(len(sizes) - 1)]
        self.b = [np.zeros(sizes[i + 1]) for i in range(len(sizes) - 1)]

    def nparams(self):
        return sum(w.size for w in self.W) + sum(b.size for b in self.b)

    def forward(self, X, mm=None):
        mm = mm or (lambda A, B: A @ B)
        acts = [X]
        h = X
        for i, (W, b) in enumerate(zip(self.W, self.b)):
            h = mm(h, W) + b
            if i < len(self.W) - 1:
                h = np.maximum(h, 0)
            acts.append(h)
        return acts

    def loss_grad(self, X, Y):
        acts = self.forward(X)
        out = acts[-1]
        p = np.exp(out - out.max(axis=1, keepdims=True))
        p /= p.sum(axis=1, keepdims=True)
        loss = -np.mean(np.log(p[np.arange(len(Y)), Y] + 1e-9))
        d = p.copy()
        d[np.arange(len(Y)), Y] -= 1
        d /= len(Y)
        gW, gb = [None] * len(self.W), [None] * len(self.b)
        for i in reversed(range(len(self.W))):
            gW[i] = acts[i].T @ d
            gb[i] = d.sum(axis=0)
            if i:
                d = (d @ self.W[i].T) * (acts[i] > 0)
        return loss, gW, gb

    def step(self, gW, gb, lr):
        for i in range(len(self.W)):
            self.W[i] -= lr * gW[i]
            self.b[i] -= lr * gb[i]

    def grow(self, layer, add):
        """net2wider: duplicate `add` units of hidden `layer` with noise."""
        i = layer
        W, b = self.W[i], self.b[i]
        n = W.shape[1]
        idx = RNG.integers(0, n, add)
        Wn = np.concatenate([W, W[:, idx] + RNG.normal(0, 0.05, (W.shape[0], add))], axis=1)
        bn = np.concatenate([b, b[idx]])
        W2 = self.W[i + 1]
        W2n = np.concatenate([W2, W2[idx] * 0.5], axis=0)     # keep activations sane
        self.W[i], self.b[i], self.W[i + 1] = Wn, bn, W2n


# ------------------------------------------------------------------ data
def make_data(n=240):
    """4 categorical features (16-dim one-hot) -> one of 4 classes."""
    X4 = RNG.integers(0, 4, (n, 4))
    Y = (X4[:, 0] + 2 * X4[:, 1] + X4[:, 2] * X4[:, 3]) % 4
    X = np.zeros((n, 16))
    for j in range(4):
        X[np.arange(n), j * 4 + X4[:, j]] = 1
    return X, Y, X4


# ------------------------------------------------------------------ NIPU matmul
class NipuMM:
    """General MxK @ KxN on the 4x4 array, block-scaled to 16-bit operands."""

    def __init__(self, nipu):
        self.nipu = nipu
        self.calls = 0
        self.time = 0.0

    def block(self, A, B):
        amax = float(np.max(np.abs(A))) or 1.0
        bmax = float(np.max(np.abs(B))) or 1.0
        # cap at 16000: 4 product terms of 16000^2 stay below 2^31 (no acc wrap)
        sa = min(16000.0 / amax, 1e6)
        sb = min(16000.0 / bmax, 1e6)
        a_flat = [int(v) & 0xFFFF for v in np.clip(np.round(A.flatten() * sa), -32768, 32767)]
        b_flat = [int(v) & 0xFFFF for v in np.clip(np.round(B.flatten() * sb), -32768, 32767)]
        c = self.nipu.run(0x0000, a_flat, b_flat)              # int width 16
        self.calls += 1
        if len(c) < 32:
            raise RuntimeError("short read")
        raw = []
        for i in range(16):
            v = (c[2 * i + 1] << 16) | c[2 * i]
            raw.append(v - (1 << 32) if v & 0x80000000 else v)
        return np.array(raw).reshape(4, 4) / (sa * sb)

    def __call__(self, A, B):
        t0 = time.perf_counter()
        M, K = A.shape
        K2, N = B.shape
        Mp, Kp, Np = (M + 3) // 4 * 4, (K + 3) // 4 * 4, (N + 3) // 4 * 4
        Ap = np.zeros((Mp, Kp)); Ap[:M, :K] = A
        Bp = np.zeros((Kp, Np)); Bp[:K2, :N] = B
        C = np.zeros((Mp, Np))
        for i in range(Mp // 4):
            for j in range(Np // 4):
                acc = np.zeros((4, 4))
                for kb in range(Kp // 4):
                    acc += self.block(Ap[i * 4:i * 4 + 4, kb * 4:kb * 4 + 4],
                                      Bp[kb * 4:kb * 4 + 4, j * 4:j * 4 + 4])
                C[i * 4:i * 4 + 4, j * 4:j * 4 + 4] = acc
        self.time += time.perf_counter() - t0
        return C[:M, :N]


# ------------------------------------------------------------------ main
def accuracy(model, X, Y, mm=None):
    out = model.forward(X, mm)[-1]
    return float(np.mean(np.argmax(out, axis=1) == Y))


def train(model, X, Y, epochs, lr):
    losses = []
    for _ in range(epochs):
        loss, gW, gb = model.loss_grad(X, Y)
        model.step(gW, gb, lr)
        losses.append(loss)
    return losses


def main():
    port = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"

    X, Y, _ = make_data()
    Xtr, Ytr, Xte, Yte = X[:180], Y[:180], X[180:], Y[180:]

    # --- stage 1: train the 1K model ---
    m1k = MLP([16, 16, 16, 16, 4])
    n1 = m1k.nparams()
    l1 = train(m1k, Xtr, Ytr, 300, 0.05)
    a1_train, a1_test = accuracy(m1k, Xtr, Ytr), accuracy(m1k, Xte, Yte)
    print(f"1K model: {n1} params, train acc {a1_train:.2f}, test acc {a1_test:.2f}")

    # --- stage 2: grow to ~2K and fine-tune ---
    m2k = MLP([16, 16, 16, 16, 4])
    m2k.W = [w.copy() for w in m1k.W]
    m2k.b = [b.copy() for b in m1k.b]
    m2k.grow(1, 8)
    m2k.grow(2, 8)
    n2 = m2k.nparams()
    l2 = train(m2k, Xtr, Ytr, 300, 0.03)
    a2_train, a2_test = accuracy(m2k, Xtr, Ytr), accuracy(m2k, Xte, Yte)
    print(f"2K model: {n2} params, train acc {a2_train:.2f}, test acc {a2_test:.2f}")

    # --- stage 3: run it on NIPU ---
    nipu = Nipu(port)
    mm = NipuMM(nipu)
    Xs, Ys = Xte[:8], Yte[:8]                 # small batch keeps UART time sane
    out_np = m2k.forward(Xs)[-1]
    out_hw = m2k.forward(Xs, mm)[-1]
    pred_np, pred_hw = np.argmax(out_np, 1), np.argmax(out_hw, 1)
    max_err = float(np.max(np.abs(out_np - out_hw)))
    nipu.ser.close()
    print(f"NIPU inference: {mm.calls} 4x4 products in {mm.time:.1f}s, "
          f"max|hw-np|={max_err:.4f}, agree {np.mean(pred_np == pred_hw)*100:.0f}%")

    lines = ["# NIPU scale training: 1K -> 2K -> run", "",
             f"Board: Tang Primer 20K (GW2A-18C), UART 115200, {time.strftime('%Y-%m-%d')}", "",
             "Task: 4 categorical features (16-dim one-hot) -> 4 classes, 240 samples.",
             "The model is a 4-hidden-layer MLP trained with SGD in numpy; growth is",
             "net2wider (duplicate units + noise); inference runs on NIPU with every",
             "layer tiled into 4x4 block products (dynamic 16-bit operand scaling).", "",
             f"| stage | parameters | train acc | test acc |", "|---|---|---|---|",
             f"| 1K trained | {n1} | {a1_train:.2f} | {a1_test:.2f} |",
             f"| grown + fine-tuned | {n2} | {a2_train:.2f} | {a2_test:.2f} |", "",
             f"- first-stage loss: {l1[0]:.4f} -> {l1[-1]:.4f}",
             f"- fine-tune loss:   {l2[0]:.4f} -> {l2[-1]:.4f}",
             f"- NIPU inference: {mm.calls} block products, {mm.time:.1f} s, "
             f"max |hardware - numpy| = {max_err:.4f}, "
             f"prediction agreement {np.mean(pred_np == pred_hw) * 100:.0f}%", ""]
    out = Path(__file__).resolve().parent.parent / "docs" / "SCALE_TRAINING.md"
    out.write_text("\n".join(lines))
    print("wrote", out)


if __name__ == "__main__":
    main()
