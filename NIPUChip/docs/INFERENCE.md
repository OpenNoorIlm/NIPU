# NIPU inference: grown 2K model on hardware

Board: Tang Primer 20K (GW2A-18C), UART 115200, 2026-12-18

- model: 1380 params
- numpy test acc: 0.48
- hardware test acc: 0.47
- prediction agreement: 98%
- 1230 block products in 111.2 s
- block error median 0.0000, p95 0.0001, max 2.0225

| block err | |ref|max | scale A | scale B |
|---|---|---|---|
| 2.02 | 4.68 | 4993 | 12452 |
| 0.39 | 0.71 | 15723 | 13240 |
| 0.18 | 0.66 | 21138 | 21626 |
| 0.08 | 0.68 | 10246 | 22554 |
| 0.00 | 3.85 | 4741 | 12452 |
