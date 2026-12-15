"""Packs the roof pictures cut by telhados_foto.py into the game's roof library: one Texture2DArray sheet and its
index. Each roof is a 256 px square (the picture stretched to it; the game stretches it back onto the roof), four roofs
per 512 px layer (2 x 2, roof n -> layer n // 4, quadrant n % 4: x = q % 2, y = q // 2), 8 layers per row of the sheet.
Four to a layer keeps the array at <= 256 layers x 10 mips, under Direct3D 12's 4096 sub-resources per texture (912
layers of 256 px were 8208 and crashed D3D12). building.gdshader picks the quadrant from the layer index.

  python tools/godot/telhados_atlas.py <godot dir>/assets/buildings/telhados_foto <cut dir> [<cut dir>:rich ...]

A directory marked :rich holds the clean roofs of well-off places (telhados_foto.py --clean); the game gives them to
more of the buildings the richer the region is. At most 1024 roofs (the sheet is at most 16384 px tall).
Writes <dst>.png, <dst>.png.import (2D array, 8 x rows slices) and <dst>.json [{id, L, W, flat, rich, col}] in
roof order (the roof index, not the layer).
"""
import json, math, os, sys
import numpy as np
from PIL import Image

S, COLS = 256, 8     # roof square; 512 px layers per row of the sheet


def spot(n):
    """Top-left pixel of roof n on the sheet: layer n // 4 on a grid of COLS layers, quadrant n % 4 inside it."""
    layer, q = divmod(n, 4)
    return (layer % COLS) * 2 * S + (q % 2) * S, (layer // COLS) * 2 * S + (q // 2) * S


def import_file(dst, rows):
    open(dst + '.png.import', 'w').write('[remap]\n\nimporter="2d_array_texture"\ntype="CompressedTexture2DArray"\n\n[params]\n\n'
        'compress/mode=2\ncompress/high_quality=false\ncompress/lossy_quality=0.7\ncompress/hdr_compression=1\n'
        'compress/channel_pack=0\nmipmaps/generate=true\nmipmaps/limit=-1\n'
        f'slices/horizontal={COLS}\nslices/vertical={rows}\n')


def main():
    DST = sys.argv[1]
    idx, path, rich = {}, {}, {}
    for arg in sys.argv[2:]:
        d, _, mark = arg.rpartition(':') if arg.endswith(':rich') else (arg, '', '')
        for i, e in json.load(open(os.path.join(d, 'index.json'))).items():
            idx[i], path[i], rich[i] = e, os.path.join(d, i + '.jpg'), mark == 'rich'
    ids = list(idx)[:1024]
    rows = math.ceil(math.ceil(len(ids) / 4) / COLS)
    sheet = Image.new('RGB', (COLS * 2 * S, rows * 2 * S), (128, 128, 128))
    out = []
    for n, i in enumerate(ids):
        im = Image.open(path[i]).convert('RGB')
        col = (np.asarray(im, np.float32) / 255).reshape(-1, 3).mean(0)
        sheet.paste(im.resize((S, S), Image.LANCZOS), spot(n))
        e = idx[i]
        out.append({'id': i, 'L': e['L'], 'W': e['W'], 'flat': e['shape'] == 'flat', 'rich': rich[i], 'col': [round(float(c), 3) for c in col]})
    # the rest of the sheet filled with copies, so every quadrant holds a roof (only the listed ones are ever picked)
    for n in range(len(ids), rows * COLS * 4):
        sheet.paste(Image.open(path[ids[n % len(ids)]]).convert('RGB').resize((S, S)), spot(n))
    sheet.save(DST + '.png', optimize=True)
    json.dump(out, open(DST + '.json', 'w'), separators=(',', ':'))
    import_file(DST, rows)
    print('ATLAS', len(ids), 'roofs', sum(rich[i] for i in ids), 'rich', sheet.size)


if __name__ == '__main__':
    main()
