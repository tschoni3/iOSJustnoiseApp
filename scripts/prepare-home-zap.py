"""Pack the original Autodesk Zap OBJ for the iOS Home renderer."""
from pathlib import Path
from struct import pack
import sys

if len(sys.argv) != 2:
    sys.exit("Usage: python3 scripts/prepare-home-zap.py JUSTNOISE_ZAP_16x45.obj")

output = Path(__file__).resolve().parents[1] / "justnoiseradio/Core/HomeZap.bin"
parts = {"ZAP_16x45": 0, "ZAP_16_x45_LID": 1}
radius = 2.320805
positions, normals, indices = [], [], []
vertices = {}
part = None

for line in Path(sys.argv[1]).read_text().splitlines():
    fields = line.split()
    if not fields:
        continue
    if fields[0] == "g":
        part = parts[fields[1]]
    elif fields[0] == "v":
        # Center the CAD envelope and turn the engraved face toward +Z.
        x, y, z = map(float, fields[1:])
        positions.append(((x + 0.228125) / radius, -z / radius, (y - 0.925) / radius))
    elif fields[0] == "vn":
        x, y, z = map(float, fields[1:])
        normals.append((x, -z, y))
    elif fields[0] == "f":
        if part is None or len(fields) != 4:
            sys.exit("Expected grouped triangles from the original Zap export.")
        for corner in fields[1:]:
            v, _, n = corner.split("/")
            # Retain sharp edges where a position has different surface normals.
            key = (int(v) - 1, int(n) - 1, part)
            indices.append(vertices.setdefault(key, len(vertices)))

if len(vertices) != 3656 or len(indices) != 4262 * 3:
    sys.exit("Unexpected geometry. Use the original JUSTNOISE_ZAP_16x45.obj export.")

# Little-endian vertex count, two signed normalized short4s, then UInt16 indices.
# Fixed spacing keeps the engraving's thinnest triangles intact.
data = bytearray(pack("<I", len(vertices)))
for v, n, part in vertices:
    values = (*positions[v], part, *normals[n], 0)
    data.extend(pack("<8h", *(round(value * 32767) for value in values)))
data.extend(pack(f"<{len(indices)}H", *indices))
output.write_bytes(data)
print(f"{output}: {len(vertices)} vertices, {len(indices) // 3} triangles, {len(data)} bytes")
