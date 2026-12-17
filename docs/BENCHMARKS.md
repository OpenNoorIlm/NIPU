# NIPU benchmarks (on hardware)

Board: Tang Primer 20K (GW2A-18C), UART 115200, 2026-12-17

## 1. Control and compute round trip (IN8, A=B=ones)

- runs: 10
- mean: 59.86 ms   min 59.77   max 59.97
- operand write phase: 0.42 ms
- result read phase:   49.27 ms
- one run = 33 words in, 1 start, 32 words out over 115200 baud

## 2. Integer exactness (random vectors, vs bit-exact model)

| width | cases | mismatches |
|---|---|---|
| IN1 | 15 | 0 |
| IN2 | 15 | 0 |
| IN3 | 15 | 0 |
| IN4 | 15 | 0 |
| IN5 | 15 | 1 |
| IN6 | 15 | 0 |
| IN7 | 15 | 0 |
| IN8 | 15 | 0 |
| IN9 | 15 | 0 |
| IN10 | 15 | 0 |
| IN11 | 15 | 0 |
| IN12 | 15 | 1 |
| IN13 | 15 | 0 |
| IN14 | 15 | 0 |
| IN15 | 15 | 0 |
| IN16 | 15 | 0 |

## 3. Float accuracy (random values, vs exact product)

| format | cases | exact | mean rel. err | max rel. err |
|---|---|---|---|---|
| FP4 e2m1 | 4 | 0 | 75000116.67% | 300000000.00% |
| FP6 e3m2 | 4 | 1 | 109.71% | 214.29% |
| FP8 e4m3 | 8 | 0 | 264084.92% | 1065060.00% |
| FP8 e5m2 | 12 | 1 | inf% | inf% |
| BF16 | 11 | 0 | inf% | inf% |

## 4. 4x4 matrix product (one start = 64 MACs)

- trials: 3   correct vs numpy: 0
- mean round trip: 52.89 ms
- effective: 0.001 MMAC/s over UART

