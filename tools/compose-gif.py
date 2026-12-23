"""Composite frames from record-gif.ps1 onto a solid background and encode a GIF.

usage: python tools/compose-gif.py <frames dir> <out.gif>
Needs Pillow. Each frame is held as long as the widget held it (meta.json "ms").
"""
import glob, json, os, sys
from PIL import Image

BG = (13, 17, 23, 255)   # GitHub dark
PAD, DOWN = 24, 1.5      # padding in source pixels; frames are rendered at 2x

src, out = sys.argv[1], sys.argv[2]
meta = json.load(open(os.path.join(src, 'meta.json'), encoding='utf-8-sig'))
frames = [Image.open(f).convert('RGBA') for f in sorted(glob.glob(os.path.join(src, 'f*.png')))]
ms = meta.get('ms') or [90] * len(frames)
if meta.get('cropH'):
    frames = [f.crop((0, 0, f.width, meta['cropH'])) for f in frames]
# The window can grow while it loads - pad every frame to the largest one.
W = max(f.width for f in frames)
H = max(f.height for f in frames)
rgb = []
for f in frames:
    canvas = Image.new('RGBA', (W + 2 * PAD, H + 2 * PAD), BG)
    canvas.alpha_composite(f, (PAD, PAD))
    rgb.append(canvas.resize((round(canvas.width / DOWN), round(canvas.height / DOWN)), Image.LANCZOS).convert('RGB'))
# One palette for all frames (no flicker between them), taken from a strip of every 4th.
strip = Image.new('RGB', (rgb[0].width, rgb[0].height * len(rgb[::4])))
for i, f in enumerate(rgb[::4]):
    strip.paste(f, (0, i * f.height))
pal = strip.quantize(colors=128, method=Image.Quantize.MEDIANCUT)
pframes = [f.quantize(palette=pal, dither=Image.Dither.NONE) for f in rgb]
pframes[0].save(out, save_all=True, append_images=pframes[1:], duration=[int(d) for d in ms[:len(pframes)]],
                loop=0, optimize=True, disposal=1)
print(out, len(frames), 'frames', round(sum(ms) / 1000, 1), 's', os.path.getsize(out) // 1024, 'KB')
