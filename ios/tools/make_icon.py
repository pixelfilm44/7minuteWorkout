# Renders the Total Fit app icon. Needs Pillow. Usage: python3 make_icon.py ../SevenMinute/Assets.xcassets/AppIcon.appiconset/icon-1024.png
import math, sys
from PIL import Image, ImageDraw, ImageFilter
S = 4096  # supersample, downscale to 1024
img = Image.new("RGB", (S, S))
# Diagonal gradient: warm orange top-left to deep red-orange bottom-right.
top, bot = (255, 138, 40), (214, 52, 18)
px = img.load()
g = Image.linear_gradient("L").rotate(45, expand=True, resample=Image.BICUBIC)
m = g.size[0] / 2
k = 256 / 2 / 2 ** 0.5
grad = g.crop((int(m - k), int(m - k), int(m + k), int(m + k))).resize((S, S), Image.BICUBIC)
img = Image.composite(Image.new("RGB", (S, S), bot), Image.new("RGB", (S, S), top), grad)
d = ImageDraw.Draw(img)
c = S / 2
R = S * 0.30
w = int(S * 0.058)
white = (255, 255, 255)
faint = (255, 205, 170)
def arc(r, a0, a1, col, width):
    box = [c - r, c - r, c + r, c + r]
    d.arc(box, a0, a1, fill=col, width=width)
    for a in (a0, a1):  # round caps
        t = math.radians(a)
        x, y = c + (r - width / 2) * math.cos(t), c + (r - width / 2) * math.sin(t)
        d.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2], fill=col)
# Ring: faint track for the last quarter, white progress for the rest (PIL angles: 0 = 3 o'clock, clockwise).
arc(R, 180, 270, faint, w)
arc(R, 270, 180 + 360, white, w)
# Pulse line across the ring.
lw = int(S * 0.05)
pts = [(-0.18, 0.01), (-0.085, 0.01), (-0.04, -0.12), (0.03, 0.13), (0.08, -0.04), (0.105, 0.01), (0.18, 0.01)]
pts = [(c + x * S, c + y * S) for x, y in pts]
# clip pulse ends inside the ring
d.line(pts, fill=white, width=lw, joint="curve")
for p in (pts[0], pts[-1]):
    d.ellipse([p[0] - lw / 2, p[1] - lw / 2, p[0] + lw / 2, p[1] + lw / 2], fill=white)
img.resize((1024, 1024), Image.LANCZOS).save(sys.argv[1])
