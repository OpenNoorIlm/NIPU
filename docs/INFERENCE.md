# NIPU inference: grown 2K model on hardware

Board: Tang Primer 20K (GW2A-18C), UART 115200, 2026-12-18

- model: 1380 params
- numpy test acc: 0.48
- hardware test acc: 0.38
- prediction agreement: 73%
- 1230 block products in 73.8 s
- block error median 6.2236, p95 3223.5950, max 57468.3804

| block err | |ref|max | scale A | scale B |
|---|---|---|---|
| 57468.38 | 5306.86 | 3 | 12452 |
| 57413.48 | 5302.49 | 3 | 12452 |
| 56395.10 | 5208.43 | 3 | 12452 |
| 54500.04 | 5010.12 | 3 | 12452 |
| 52105.97 | 4812.30 | 3 | 12452 |
