# nextpnr on the Tang Nano 20K — Status

## What works (verified)
1. **nextpnr-himbaechel (gowin) built from source** with the GW2A-18C database.
   Binary: `~/nextpnr/build/nextpnr-himbaechel`
2. **Device string that works:** `--device GW2A-LV18PG256C8/I7 -o family=GW2A-18C`
3. **Full open flow works end-to-end:**
   `yosys (synth_gowin) -> design.json -> nextpnr (pack+place+route) -> routed.json`
4. **Placement dump works** — shows physical BEL coords per cell (via `--post-route` hook).
5. **Routed SVG visualization** works (`--routed-svg out.svg`).

## How to run a design
```bash
cd ~/Projects/NIPU/dqs_fuzz/nextpnr_flow
./dqs_nextpnr.sh demo.v demo demo.cst
```
Pins file (`*.cst`):
```
IO_LOC "a" A2;
IO_LOC "b" A3;
IO_LOC "c" A4;
IO_LOC "d" A5;
IO_LOC "y" A6;
```
Pin names = the PBGA256 `INDEX` names from
`/home/bismillah/IDE/data/device/GW2A-18C/PBGA256.json` (A2, A3, ... B1, ...).

## Key finding: the high-level DQS primitive is NOT placeable
- `yosys` keeps `DQS` as a blackbox cell.
- `nextpnr-gowin` **packs it fine** but **cannot place** a raw `DQS` cell —
  the chipdb has `IOLOGIC`/`IOB` BELs but no `DQS` wrapper BEL.
- Error: `Unable to place cell 'dqs0', no BELs remaining to implement cell type 'DQS'`.
- Gowin's own tool decomposes `DQS` into IOLOGIC + DLLDLY + IOB leaf cells.

## The PBGA256 DQS pin map (for the real goal)
Every IO pin on the PBGA256 belongs to a DQS group. Extract it with:
```python
import json
d=json.load(open('/home/bismillah/IDE/data/device/GW2A-18C/PBGA256.json'))
for p in d['PIN_DATA']:
    if p['TYPE']=='I/O':
        print(p['INDEX'], p['NAME'], p.get('BANK'), p.get('DQS'))
```
This shows pin -> IOB name -> bank -> DQS group. That is the physical routing
map for DQS-capable pins.

## To get nextpnr to route a DQS path
Instantiate the **leaf primitives** nextpnr supports (IOB + IOLOGICI/IOLOGICO +
DLLDLY) instead of the high-level DQS wrapper EpicPalmerF5.
