#!/usr/bin/env python3
"""WindowsOnMac uygulama ikonunu üretir (Resources/AppIcon.icns + docs/icon.png).

Gereksinim: Pillow (pip install pillow). Çıktılar depoya eklenmiştir; ikon
değiştirilmek istenmedikçe bu betiği çalıştırmak gerekmez.
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 1024

FONT_CANDIDATES = [
    "/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf",
    "/System/Library/Fonts/SFNSRounded.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def font(size):
    for path in FONT_CANDIDATES:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def gradient(size, top, bottom):
    img = Image.new("RGBA", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x * 0.35 + y * 0.65) / size
            px[x, y] = lerp(top, bottom, min(1, max(0, t)))
    return img


def rounded_mask(size, box, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def build():
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # macOS ikon ızgarası: 824x824 gövde, 100 px kenar boşluğu.
    body = (100, 100, 924, 924)
    radius = 186

    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((100, 118, 924, 942), radius=radius, fill=(0, 0, 0, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    canvas.alpha_composite(shadow)

    bg = gradient(S, (37, 99, 235, 255), (13, 148, 136, 255))
    canvas.paste(bg, (0, 0), rounded_mask(S, body, radius))

    # Hafif parlama
    gloss = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(gloss).ellipse((-200, -520, 1224, 460), fill=(255, 255, 255, 34))
    gloss = gloss.filter(ImageFilter.GaussianBlur(60))
    canvas.alpha_composite(Image.composite(gloss, Image.new("RGBA", (S, S)), rounded_mask(S, body, radius)))

    # Uygulama penceresi
    win = (215, 255, 809, 760)
    wshadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(wshadow).rounded_rectangle((win[0], win[1] + 16, win[2], win[3] + 16), radius=48, fill=(0, 0, 0, 90))
    canvas.alpha_composite(wshadow.filter(ImageFilter.GaussianBlur(16)))

    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle(win, radius=48, fill=(255, 255, 255, 250))
    # başlık çubuğu
    bar = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(bar).rounded_rectangle(win, radius=48, fill=(226, 232, 240, 255))
    bar_mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(bar_mask).rectangle((win[0], win[1], win[2], win[1] + 92), fill=255)
    canvas.paste(bar, (0, 0), Image.composite(rounded_mask(S, win, 48), Image.new("L", (S, S), 0), bar_mask))
    d = ImageDraw.Draw(canvas)
    for i, color in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
        cx = win[0] + 62 + i * 52
        cy = win[1] + 46
        d.ellipse((cx - 17, cy - 17, cx + 17, cy + 17), fill=color)

    # "x64" yazısı
    f = font(238)
    text = "x64"
    tb = d.textbbox((0, 0), text, font=f)
    tw, th = tb[2] - tb[0], tb[3] - tb[1]
    tx = (win[0] + win[2]) / 2 - tw / 2 - tb[0]
    ty = (win[1] + 92 + win[3]) / 2 - th / 2 - tb[1]
    text_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(text_layer).text((tx, ty), text, font=f, fill=(255, 255, 255, 255))
    grad_text = gradient(S, (37, 99, 235, 255), (13, 148, 136, 255))
    canvas.paste(grad_text, (0, 0), text_layer.split()[3])

    # Oynat rozeti (sağ alt)
    cx, cy, r = 790, 770, 112
    badge_shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(badge_shadow).ellipse((cx - r, cy - r + 12, cx + r, cy + r + 12), fill=(0, 0, 0, 100))
    canvas.alpha_composite(badge_shadow.filter(ImageFilter.GaussianBlur(12)))
    d = ImageDraw.Draw(canvas)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(249, 115, 22, 255), outline=(255, 255, 255, 255), width=14)
    tri = [(cx - 34, cy - 52), (cx - 34, cy + 52), (cx + 56, cy)]
    d.polygon(tri, fill=(255, 255, 255, 255))
    return canvas


def main():
    icon = build()
    os.makedirs(os.path.join(ROOT, "Resources"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)
    icon.save(os.path.join(ROOT, "docs", "icon.png"))
    icon.save(os.path.join(ROOT, "Resources", "AppIcon.icns"), format="ICNS",
              sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
    print("ok")


if __name__ == "__main__":
    sys.exit(main())
