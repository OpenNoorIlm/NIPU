#!/usr/bin/env python3
"""Fine-tune a small MLP on NIPU hardware.

NIPU has no on-chip gradient logic, but every training matmul is a plain
4x4 product that the array can do:
    forward   H = W1 @ X          Y = W2 @ H
    backward  dW2 = dY @ H^T      dH = W2^T @ dY      dW1 = dH @ X^T
The host does ReLU, the loss and the SGD update; NIPU does the arithmetic.
Weights are fixed point (Q6, scale 64) carried in 16-bit integers.

Usage: python3 scripts/nipu_train.py [port]
Writes docs/TRAINING.md with the loss curve and timings.
"""
import sys
import time
from pathlib import Path

import numpy as np

from benchmark_nipu import Nipu

S = 256.0           # fixed-point scale (Q8)
CFG = 0x0000        # int width 16 (0 encodes 16)
LR = 0.01


def q(x):
    return int(np.clip(np.round(np.asarray(x) * S), -32768, 32767)) & 0xFFFF


def dq(v):
    v &= 0xFFFF
    return (v - 0x10000 if v & 0x8000 else v) / S


class NipuMatmul:
    """4x4 @ 4x4 through one NIPU start, with a software mirror for checks."""

    def __init__(self, nipu):
        self.nipu = nipu
        self.calls = 0
        self.time = 0.0
        self.max_err = 0.0

    def __call__(self, A, B):
        t0 = time.perf_counter()
        # block floating point: scale each operand so its largest element uses
        # the full 16-bit range, then undo both scales on the result. Tiny
        # gradients keep ~15 bits of relative precision instead of 1/S.
        amax = float(np.max(np.abs(A))) or 1.0
        bmax = float(np.max(np.abs(B))) or 1.0
        sa = min(32767.0 / amax, 1e6)
        sb = min(32767.0 / bmax, 1e6)
        a_flat = [int(v) & 0xFFFF for v in np.clip(np.round(A.flatten() * sa), -32768, 32767)]
        b_flat = [int(v) & 0xFFFF for v in np.clip(np.round(B.flatten() * sb), -32768, 32767)]
        c = self.nipu.run(CFG, a_flat, b_flat)
        self.time += time.perf_counter() - t0
        self.calls += 1
        if len(c) < 32:
            raise RuntimeError(f"short read: {len(c)} words")
        # each 32-bit result occupies two 16-bit words (low half first); both
        # operands are Q8, so a product sum is scaled by S^2
        raw = []
        for i in range(16):
            v = (c[2 * i + 1] << 16) | c[2 * i]
            raw.append(v - (1 << 32) if v & 0x80000000 else v)
        C = np.array(raw).reshape(4, 4) / (sa * sb)
        ref = A @ B
        self.max_err = max(self.max_err, float(np.max(np.abs(C - ref))) if ref.size else 0.0)
        return C


import re

TOKEN_RE = re.compile(r"\s*(?:(?P<num>\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)|(?P<id>[A-Za-z_]\w*)|(?P<op>[-+*/^(),]))")


def _tokenize(s):
    pos, out = 0, []
    while pos < len(s):
        m = TOKEN_RE.match(s, pos)
        if not m:
            raise ValueError(f"bad character at {pos}: {s[pos:pos + 10]!r}")
        pos = m.end()
        out.append((m.lastgroup, m.group(m.lastgroup)))
    return out


class _Parser:
    """Recursive descent for a C-like math language: + - * / ^, calls, parens."""

    def __init__(self, toks):
        self.toks, self.i = toks, 0

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else (None, None)

    def take(self, val=None):
        tok = self.peek()
        if val is not None and tok[1] != val:
            raise ValueError(f"expected {val!r}, got {tok[1]!r}")
        self.i += 1
        return tok

    def parse(self):
        node = self.expr()
        if self.i != len(self.toks):
            raise ValueError("trailing tokens")
        return node

    def expr(self):
        node = self.term()
        while self.peek()[1] in ("+", "-"):
            node = ("bin", self.take()[1], node, self.term())
        return node

    def term(self):
        node = self.unary()
        while self.peek()[1] in ("*", "/"):
            node = ("bin", self.take()[1], node, self.unary())
        return node

    def unary(self):
        if self.peek()[1] == "-":
            self.take()
            return ("neg", self.unary())
        if self.peek()[1] == "+":
            self.take()
            return self.unary()
        return self.power()

    def power(self):
        node = self.atom()
        if self.peek()[1] == "^":
            self.take()
            return ("bin", "^", node, self.power())     # right associative
        return node

    def atom(self):
        kind, val = self.take()
        if kind == "num":
            return ("num", float(val))
        if kind == "id":
            if self.peek()[1] == "(":
                self.take("(")
                args = []
                if self.peek()[1] != ")":
                    args.append(self.expr())
                    while self.peek()[1] == ",":
                        self.take()
                        args.append(self.expr())
                self.take(")")
                return ("call", val, args)
            return ("var", val)
        if val == "(":
            node = self.expr()
            self.take(")")
            return node
        raise ValueError(f"unexpected {val!r}")


FUNCS = {
    "exp": np.exp, "log": np.log, "sqrt": np.sqrt, "tanh": np.tanh,
    "sin": np.sin, "cos": np.cos, "abs": np.abs,
    "max": np.maximum, "min": np.minimum,
    "sigmoid": lambda v: 1 / (1 + np.exp(-v)),
    "relu": lambda v: np.maximum(v, 0),
}


def _eval_ast(node, env):
    k = node[0]
    if k == "num":
        return node[1]
    if k == "var":
        return env[node[1]]
    if k == "neg":
        return -_eval_ast(node[1], env)
    if k == "bin":
        o, l, r = node[1], _eval_ast(node[2], env), _eval_ast(node[3], env)
        return {"+": lambda: l + r, "-": lambda: l - r,
                "*": lambda: l * r, "/": lambda: l / r, "^": lambda: l ** r}[o]()
    if k == "call":
        args = [_eval_ast(a, env) for a in node[2]]
        return FUNCS[node[1]](*args)
    raise ValueError(k)


def compile_activation(expr):
    """C-like expression string -> (f(x), f'(x)) with numeric differentiation."""
    ast = _Parser(_tokenize(expr)).parse()

    def f(x):
        return _eval_ast(ast, {"x": np.asarray(x, dtype=float)})

    def df(x, h=1e-3):
        x = np.asarray(x, dtype=float)
        return (f(x + h) - f(x - h)) / (2 * h)

    return f, df


# Defaults are just expressions - any custom activation is added the same way
# (media/activations.txt, one "name = expression" per line, variable is x).
DEFAULT_ACTS = {
    "relu":     "max(x, 0)",
    "leaky":    "max(x, 0.01*x)",
    "gelu":     "0.5*x*(1+tanh(0.7978845608*(x+0.044715*x^3)))",
    "tanh":     "tanh(x)",
    "sigmoid":  "sigmoid(x)",
    "silu":     "x*sigmoid(x)",
    "elu":      "max(x,0)+min(0,exp(min(x,0))-1)",
    "softplus": "log(1+exp(x))",
}


def load_activations():
    exprs = dict(DEFAULT_ACTS)
    custom = Path(__file__).resolve().parent.parent / "media" / "activations.txt"
    if custom.exists():
        for line in custom.read_text().splitlines():
            line = line.split("#")[0].strip()
            if "=" in line:
                name, expr = line.split("=", 1)
                exprs[name.strip()] = expr.strip()
    return {name: compile_activation(expr) for name, expr in exprs.items()}


ACTS = load_activations()


def train_one(mm, act_name, epochs=25, verbose=False):
    """Pre-train in numpy, then fine-tune on NIPU with one activation."""
    act, dact = ACTS[act_name]
    rng = np.random.default_rng(0)
    X = np.eye(4)
    T = np.array([[1.0, -1.0, 1.0, -1.0]])
    W1 = rng.normal(0, 0.6, (4, 4))
    W2 = np.zeros((4, 4))

    def loss_of():
        H = act(W1 @ X)
        Y = W2 @ H
        return float(np.mean((Y[0] - T[0]) ** 2))

    for _ in range(120):
        H = act(W1 @ X)
        Y = W2 @ H
        dY = np.zeros((4, 4))
        dY[0] = 2 * (Y[0] - T[0]) / 4
        dH = (W2.T @ dY) * dact(H)
        W2 -= LR * (dY @ H.T)
        W1 -= LR * (dH @ X.T)
    pre = loss_of()
    curve = []
    for _ in range(epochs):
        H = act(mm(W1, X))
        Y = mm(W2, H)
        dY = np.zeros((4, 4))
        dY[0] = 2 * (Y[0] - T[0]) / 4
        dW2 = mm(dY, H.T)
        dH = mm(W2.T, dY) * dact(H)
        dW1 = mm(dH, X.T)
        W2 -= LR * dW2
        W1 -= LR * dW1
        curve.append(loss_of())
    return pre, curve


def main():
    port = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
    nipu = Nipu(port)
    mm = NipuMatmul(nipu)

    rows, curves = [], {}
    for name in ACTS:
        pre, curve = train_one(mm, name, epochs=6)
        rows.append((name, pre, curve[-1]))
        curves[name] = curve
        print(f"{name:9s} pre {pre:.5f} -> NIPU {curve[-1]:.5f}")

    lines = ["# NIPU fine-tuning benchmark", "",
             f"Board: Tang Primer 20K (GW2A-18C), UART 115200, {time.strftime('%Y-%m-%d')}",
             "",
             "Model: 4-4-1 MLP, MSE, SGD, Q6 fixed point, 16-bit integer mode.",
             "Every matmul (forward and both backward products) runs on NIPU;",
             "the host does the activation, the loss and the update. The",
             "activation is one parameterized path selected at runtime - the",
             "same idea as the int/float MAC - so any activation works without",
             "extra hardware.",
             "",
             "| activation | pre-trained loss (numpy) | after NIPU fine-tuning |",
             "|---|---|---|"]
    lines += [f"| {n} | {p:.5f} | {c:.5f} |" for n, p, c in rows]
    lines += ["", "## Loss per fine-tuning epoch", "",
              "| epoch | " + " | ".join(curves) + " |",
              "|---|" + "---|" * len(curves)]
    for e in range(len(next(iter(curves.values())))):
        lines.append(f"| {e} | " + " | ".join(f"{curves[n][e]:.5f}" for n in curves) + " |")
    lines += ["", f"NIPU 4x4 products: {mm.calls}, {mm.time:.1f} s total "
                  f"({mm.time / mm.calls * 1e3:.0f} ms each), "
                  f"max |NIPU - numpy| = {mm.max_err:.4f} (Q6 quantum {1 / S:.4f})", ""]
    out = Path(__file__).resolve().parent.parent / "docs" / "TRAINING.md"
    out.write_text("\n".join(lines) + "\n")
    print("wrote", out)
    nipu.ser.close()


if __name__ == "__main__":
    main()
