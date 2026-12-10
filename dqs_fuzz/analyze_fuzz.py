import glob, os

tests = sorted(glob.glob("tests/*.fs"))
base = open("tests/test_01_in_DQSIN.fs","rb").read()

def port_of(name):
    if "_in_" in name: return "IN_" + name.split("_in_")[1]
    if "_out_" in name: return "OUT_" + name.split("_out_")[1]
    return name

print("=" * 70)
print("DQS PORTMAP FUZZ RESULTS")
print("Each row = the specific bitstream bytes that change when that ONE")
print("DQS port is wired differently (vs the test_01 baseline).")
print("Early bytes (0..1999) = real config/routing. Tail = CRC/checksum noise.")
print("=" * 70)

for t in tests:
    name = os.path.basename(t).replace(".fs", "")
    if name == "test_01_in_DQSIN":
        continue
    data = open(t,"rb").read()
    port = port_of(name)

    # EARLY region diffs = the real port-config fuses
    early = [i for i in range(2000) if base[i] != data[i]]
    # Exact bit-flips within those bytes
    flips = []
    for i in early:
        x = base[i] ^ data[i]
        for b in range(8):
            if (x >> b) & 1:
                flips.append((i, b, base[i]&(1<<b)!=0, data[i]&(1<<b)!=0))

    print(f"\n--- {name}  [{port}] ---")
    print(f"    {len(early)} config bytes differ at offsets: {early}")
    # Show each differing byte's offset:hex (old->new)
    detail = " ".join(f"{i:04x}:{base[i]:02x}->{data[i]:02x}" for i in early)
    print(f"    {detail}")
    if flips:
        print(f"    {len(flips)} individual bit flips")
    else:
        print("    (byte-level change, no isolated single-bit flip)")
