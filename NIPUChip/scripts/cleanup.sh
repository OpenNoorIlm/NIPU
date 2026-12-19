#!/bin/bash
# cleanup.sh — archive old stuff, delete Questa junk, keep active NIPU pipeline
set -e
cd "$(dirname "$0")/.."

echo "=== BEFORE ==="
ls -1

# 1. Create archive structure under archive/Guides/
mkdir -p archive/Guides/archive_python
mkdir -p archive/Guides/archive_systolic
mkdir -p archive/Guides/archive_loose_sv
mkdir -p archive/Guides/archive_hardware

# 2. Archive the old systolic array project (no longer in active pipeline)
echo; echo "=== Archiving systolic array + old PE ==="
[ -d systolic_4x4 ] && mv systolic_4x4 archive/Guides/archive_systolic/
[ -d pe ]           && mv pe           archive/Guides/archive_systolic/

# 3. Archive obsolete Python test scripts
echo; echo "=== Archiving obsolete Python scripts ==="
for f in echo_test.py test_nipu.py test_serial.py test_uart.py; do
    [ -f "$f" ] && mv "$f" archive/Guides/archive_python/
done

# 4. Archive loose .sv debug files (one-off tests, not part of NIPU)
echo; echo "=== Archiving loose .sv debug files ==="
[ -f heartbeat.sv ]            && mv heartbeat.sv            archive/Guides/archive_loose_sv/
[ -f uart_bismillah_test.sv ]  && mv uart_bismillah_test.sv  archive/Guides/archive_loose_sv/

# 5. Delete root duplicate of uart_string_tx.sv
#    (the canonical copy lives in uart/uart_string_tx.sv)
echo; echo "=== Removing root duplicate of uart_string_tx.sv ==="
[ -f uart_string_tx.sv ] && rm uart_string_tx.sv

# 6. Archive the old Hardware folder (early experiments)
echo; echo "=== Archiving Hardware/ ==="
[ -d Hardware ] && mv Hardware archive/Guides/archive_hardware/

# 7. Delete Questa work libraries and stale artifacts
echo; echo "=== Deleting Questa work libs + artifacts ==="
rm -rf work_sparse work_tb work_stale
rm -f  transcript vsim.wlf

# 8. Ensure the tb/ folder exists
mkdir -p tb

echo; echo "=== AFTER ==="
ls -1
echo
echo "=== archive/Guides/ tree ==="
find Guides -maxdepth 2 -type d | sort
echo
echo "Cleanup done. Active pipeline:"
echo "  RTL:  independentController/ levels/ sparse/ int/ float/ uart/ fpga_top.sv"
echo "  TB:   tb/"
echo "  Build: NIPU_FPGA/ tang20k.cst sources.f run.do"
echo "  Tools: host.py min_start.py state_probe.py sync_nipu.py"
echo "  Archive: archive/Guides/"