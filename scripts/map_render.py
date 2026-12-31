#!/usr/bin/env python3
"""Render a BAR/Recoil map offline: height, pathing estimate, metal + features, no game needed.

usage: scripts/map_render.py <map.sd7 | map.smf> [outdir]

Writes height.png, pathing.png, metal.png (starts white, geo vents orange, trees green) and
prints the map's numbers: size, height range, water share, metal spots, geo vents, and the
mapinfo.lua weather (wind, tidal, gravity) and start positions.

Tools: 7z (to unpack .sd7), python3 with numpy and Pillow.

The SMF layout comes from the engine's rts/Map/SMF/SMFFormat.h; the height conversion is the
engine's own (rts/Map/SMF/SMFReadMap.cpp ReadHeightmap):
    height (elmos) = minHeight + raw_uint16 * (maxHeight - minHeight) / 65536
Sea level is 0, so negative height is water. Pathing is an estimate from slope and water; the
real pathing grid is computed by the engine at load time.
"""
import argparse
import re
import struct
import subprocess
import sys
import tempfile
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


def load(map_path: Path, tmp: Path) -> tuple[bytes, str | None]:
    """Return (smf bytes, mapinfo.lua text or None)."""
    if map_path.suffix == ".smf":
        smf = map_path.read_bytes()
        info = map_path.parent.parent / "mapinfo.lua"  # extracted layout: <tmp>/maps/x.smf
        return smf, info.read_text() if info.exists() else None
    subprocess.run(["7z", "e", "-y", f"-o{tmp}", str(map_path),
                    "maps/*.smf", "mapinfo.lua"], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    smf_file = next(tmp.rglob("*.smf"))  # `7z e` flattens: the .smf lands at the top level
    info_file = tmp / "mapinfo.lua"
    return smf_file.read_bytes(), info_file.read_text() if info_file.exists() else None


def parse_mapinfo(text: str | None) -> dict:
    out = {"starts": [], "wind": None, "tidal": None, "gravity": None,
           "maxMetal": None, "extractorRadius": None, "waterDamage": None}
    if not text:
        return out
    out["starts"] = [(int(i), float(x), float(z)) for i, x, z in re.findall(
        r"\[(\d+)\]\s*=\s*\{\s*startPos\s*=\s*\{\s*x\s*=\s*(-?[\d.]+)\s*,\s*z\s*=\s*(-?[\d.]+)", text)]
    for key, pat in [("wind", r"minWind\s*=\s*([\d.]+).*?maxWind\s*=\s*([\d.]+)"),
                     ("tidal", r"tidalStrength\s*=\s*(-?[\d.]+)"),
                     ("gravity", r"gravity\s*=\s*(-?[\d.]+)"),
                     ("maxMetal", r"maxMetal\s*=\s*([\d.]+)"),
                     ("extractorRadius", r"extractorRadius\s*=\s*([\d.]+)"),
                     ("waterDamage", r"water\s*=\s*\{[^}]*?damage\s*=\s*(-?[\d.]+)")]:
        m = re.search(pat, text, re.S)
        if m:
            out[key] = tuple(float(g) for g in m.groups()) if len(m.groups()) > 1 else float(m.group(1))
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("map", type=Path, help="map .sd7 archive or extracted .smf")
    ap.add_argument("outdir", type=Path, nargs="?", default=Path("."), help="where the PNGs go")
    a = ap.parse_args()
    a.outdir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as td:
        smf, info_text = load(a.map, Path(td))
    info = parse_mapinfo(info_text)

    (magic, ver, mapid, mapx, mapy, sq, tex, tile, minH, maxH,
     hPtr, typePtr, tilesPtr, miniPtr, metalPtr, featPtr, nExtra) = struct.unpack_from("<16siiiiiiiffiiiiiii", smf, 0)
    if not magic.startswith(b"spring map file"):
        sys.exit(f"not an SMF file: magic={magic!r}")
    print(f"map {mapx}x{mapy} squares x {sq} elmos = {mapx*sq}x{mapy*sq} elmos, "
          f"height {minH}..{maxH} (data below)")

    hm = np.frombuffer(smf, dtype="<u2", count=(mapx + 1) * (mapy + 1), offset=hPtr)
    H = (minH + hm.astype(np.float32) * ((maxH - minH) / 65536.0)).reshape(mapy + 1, mapx + 1)
    print(f"height: {H.min():.1f}..{H.max():.1f} elmos, water(<0) {100 * (H < 0).mean():.1f}% of cells")

    M = np.frombuffer(smf, dtype=np.uint8, count=(mapx // 2) * (mapy // 2),
                      offset=metalPtr).reshape(mapy // 2, mapx // 2).astype(np.float32)

    off = featPtr
    n_types, n_feat = struct.unpack_from("<ii", smf, off); off += 8
    types = []
    for _ in range(n_types):
        end = smf.index(b"\0", off)
        types.append(smf[off:end].decode(errors="replace")); off = end + 1
    geos, trees = [], []
    for _ in range(n_feat):
        ti, x, _y, z, _rot, _sz = struct.unpack_from("<ifffff", smf, off); off += 24
        name = types[ti] if ti < len(types) else ""
        if "geo" in name.lower():
            geos.append((x, z))
        elif "tree" in name.lower():
            trees.append((x, z))
    print(f"features: {n_feat} ({len(geos)} geo vents, {len(trees)} trees)")
    if info["wind"] or info["tidal"] is not None:
        print(f"weather: wind {info['wind']}, tidal {info['tidal']}, gravity {info['gravity']}, "
              f"maxMetal {info['maxMetal']}, extractorRadius {info['extractorRadius']}, "
              f"water damage {info['waterDamage']}")
    starts_txt = ", ".join(f"team {i} -> ({x:.0f},{z:.0f})" for i, x, z in info["starts"])
    print(f"starts: {starts_txt}" if starts_txt else "starts: none found in mapinfo.lua")

    # slope (elmo/elmo) at the vertex spacing; classes for the pathing estimate
    gy, gx = np.gradient(H.astype(np.float32), float(sq))
    grad = np.hypot(gx, gy)
    slope = np.arctan(grad)
    shade = np.clip(np.sin(np.radians(45)) * np.cos(slope) +
                    np.cos(np.radians(45)) * np.sin(slope) * np.cos(np.radians(315) - np.arctan2(-gx, gy)),
                    0, 1)

    def ramp() -> np.ndarray:
        t = np.clip((H - minH) / (maxH - minH), 0, 1)
        r, g, b = np.zeros_like(t), np.zeros_like(t), np.zeros_like(t)
        water = H < 0
        dw = np.clip(-H / 60.0, 0, 1)
        r, g, b = (np.where(water, 0.10 + 0.15 * (1 - dw), r),
                   np.where(water, 0.30 + 0.35 * (1 - dw), g),
                   np.where(water, 0.55 + 0.40 * (1 - dw), b))
        land = ~water
        tl = np.clip(t / 0.5, 0, 1)
        r, g, b = (np.where(land, 0.25 + 0.45 * tl, r),
                   np.where(land, 0.55 - 0.15 * tl, g),
                   np.where(land, 0.20 - 0.10 * tl, b))
        hi = t > 0.5
        th = np.clip((t - 0.5) / 0.5, 0, 1)
        r, g, b = (np.where(hi, 0.70 + 0.30 * th, r),
                   np.where(hi, 0.40 + 0.55 * th, g),
                   np.where(hi, 0.10 + 0.85 * th, b))
        return (np.stack([r, g, b], -1) * shade[..., None] * 255).astype(np.uint8)

    def marker(dr, x, z, color, r=7):
        sx, sy = x / sq, z / sq
        dr.ellipse([sx - r, sy - r, sx + r, sy + r], outline=color, width=3)
        dr.line([sx - r * 2, sy, sx + r * 2, sy], fill=color, width=2)
        dr.line([sx, sy - r * 2, sx, sy + r * 2], fill=color, width=2)

    def draw_common(img):
        dr = ImageDraw.Draw(img)
        for x, z in trees[:20000]:
            dr.point((x / sq, z / sq), fill=(30, 120, 40))
        for x, z in geos:
            marker(dr, x, z, (255, 140, 0), r=5)
            dr.text((x / sq + 8, z / sq), "geo", fill=(255, 170, 0))
        for i, x, z in info["starts"]:
            marker(dr, x, z, (255, 255, 255))
            dr.text((x / sq + 10, z / sq - 14), f"start{i} (team {i})", fill=(255, 255, 255))
        return dr

    img = Image.fromarray(ramp())
    draw_common(img).text((8, 8), "height + hillshade; white=starts orange=geo green=trees", fill=(255, 255, 255))
    img.save(a.outdir / "height.png")

    cls = np.zeros(H.shape, dtype=np.uint8)
    cls[grad >= 0.35] = 1
    cls[grad >= 0.70] = 2
    cls[H < 0] = 3
    pal = np.array([[70, 160, 70], [210, 190, 60], [190, 60, 50], [50, 90, 190]], dtype=np.uint8)
    pimg = Image.fromarray(pal[cls]).resize((mapx, mapy), Image.NEAREST)
    pimg = Image.blend(pimg, Image.fromarray((shade * 255).astype(np.uint8)).convert("RGB")
                       .crop((0, 0, mapx, mapy)), 0.25)
    draw_common(pimg).text((8, 8),
                           "pathing estimate: green=flat yellow=kbot-only red=steep blue=water", fill=(255, 255, 255))
    pimg.save(a.outdir / "pathing.png")

    mt = np.array(Image.fromarray((M / max(M.max(), 1) * 255).astype(np.uint8))
                  .resize((mapx, mapy), Image.BILINEAR).convert("RGB"), dtype=np.float32)
    base = np.asarray(Image.fromarray(ramp()).crop((0, 0, mapx, mapy)), dtype=np.float32)
    metal = np.clip(base * 0.55 + mt * np.array([0, 255, 120], dtype=np.float32) * 0.7,
                    0, 255).astype(np.uint8)
    mimg = Image.fromarray(metal)
    mask = M > 20
    seen = np.zeros(mask.shape, dtype=bool)
    spots = 0
    for i in range(mask.shape[0]):
        for j in range(mask.shape[1]):
            if mask[i, j] and not seen[i, j]:
                q = deque([(i, j)]); seen[i, j] = True; cells = []
                while q:
                    y, x = q.popleft(); cells.append((y, x))
                    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        ny, nx = y + dy, x + dx
                        if 0 <= ny < mask.shape[0] and 0 <= nx < mask.shape[1] \
                                and mask[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True; q.append((ny, nx))
                if len(cells) >= 4:
                    spots += 1
                    cx = sum(c[1] for c in cells) / len(cells) * 2 / sq
                    cy = sum(c[0] for c in cells) / len(cells) * 2 / sq
                    ImageDraw.Draw(mimg).ellipse([cx - 6, cy - 6, cx + 6, cy + 6],
                                                 outline=(0, 255, 140), width=2)
    draw_common(mimg).text((8, 8), f"metal: {spots} spots (green rings), heat = ore density", fill=(255, 255, 255))
    mimg.save(a.outdir / "metal.png")
    print(f"metal: {spots} spots (>=4 cells), nonzero {100 * (M > 0).mean():.1f}% of cells")
    print(f"wrote {a.outdir}/height.png pathing.png metal.png")


if __name__ == "__main__":
    main()
