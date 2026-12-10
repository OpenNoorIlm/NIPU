# nextpnr --run script: print physical routing wires for every net
for net in ctx.nets:
    ni = ctx.nets[net]
    name = ctx.nameOf(ni)
    if not ni.wires:
        continue
    print(f"NET {name}:")
    for wire in ni.wires:
        print(f"    wire {ctx.nameOfWire(wire)}")
