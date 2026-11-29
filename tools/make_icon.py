"""Draws the Driftwall app icon and writes assets/AppIcon.icns (+ AppIcon.png preview).
Run: python3 tools/make_icon.py   (needs Pillow and numpy)"""
import io, struct, numpy as np
from PIL import Image

S = 2048  # draw big, scale down for smooth edges
y, x = np.mgrid[0:S, 0:S].astype(np.float32)
u, v = x / S, y / S

def mix(a, b, t):
    a = np.array(a, np.float32); b = np.array(b, np.float32)
    return a + (b - a) * t[..., None]

def hexc(h): return [int(h[i:i+2], 16) for i in (1, 3, 5)]

# sky: deep teal to bright teal, diagonal
img = mix(hexc('#0A3440'), hexc('#1E9AA0'), np.clip(0.55 * u + 0.75 * v, 0, 1))

# soft sun
cx, cy, r = 0.70, 0.30, 0.13
d = np.sqrt((u - cx) ** 2 + (v - cy) ** 2)
glow = np.clip(1 - d / 0.38, 0, 1) ** 2 * 0.35
img = mix(img, hexc('#FFD9A8'), glow)
sun = np.clip((r - d) / 0.004, 0, 1)
img = img * (1 - sun[..., None]) + np.array(hexc('#FFE9C7'), np.float32) * sun[..., None]

def wave(base, amp, freq, phase, colour_top, colour_bot):
    global img
    edge = base + amp * np.sin(freq * 2 * np.pi * u + phase) + 0.4 * amp * np.sin(2.3 * freq * 2 * np.pi * u + 1.7 * phase)
    mask = np.clip((v - edge) / 0.004, 0, 1)
    t = np.clip((v - edge) / (1.0 - edge.min()), 0, 1)
    col = mix(colour_top, colour_bot, t)
    img = img * (1 - mask[..., None]) + col * mask[..., None]

wave(0.55, 0.050, 1.0, 0.6, hexc('#FFD3A0'), hexc('#FFB067'))
wave(0.68, 0.045, 1.3, 2.4, hexc('#FF9A4D'), hexc('#F2682F'))
wave(0.80, 0.040, 0.9, 4.1, hexc('#E4572E'), hexc('#B83A22'))
wave(0.90, 0.030, 1.4, 1.1, hexc('#136B78'), hexc('#0A3A47'))

rgb = np.clip(img, 0, 255).astype(np.uint8)

# macOS-style squircle: 824/1024 of canvas, centred
half = 824 / 1024 / 2
nx, ny = (u - 0.5) / half, (v - 0.5) / half
n = 5.0
sdf = 1 - (np.abs(nx) ** n + np.abs(ny) ** n) ** (1 / n)
alpha = np.clip(sdf / 0.004, 0, 1)
rgba = np.dstack([rgb, (alpha * 255).astype(np.uint8)])
master = Image.fromarray(rgba, 'RGBA').resize((1024, 1024), Image.LANCZOS)
master.save('assets/AppIcon.png')

def png(size):
    b = io.BytesIO()
    master.resize((size, size), Image.LANCZOS).save(b, 'PNG')
    return b.getvalue()

entries = [(b'icp4', 16), (b'icp5', 32), (b'icp6', 64), (b'ic07', 128), (b'ic13', 256),
           (b'ic08', 256), (b'ic14', 512), (b'ic09', 512), (b'ic10', 1024)]
body = b''
for typ, size in entries:
    data = png(size)
    body += typ + struct.pack('>I', len(data) + 8) + data
open('assets/AppIcon.icns', 'wb').write(b'icns' + struct.pack('>I', len(body) + 8) + body)
print('wrote assets/AppIcon.icns')
