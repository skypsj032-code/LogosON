#!/usr/bin/env python3
"""Generate standalone LogosBox brand icons for Android and Web.
Zero dependency on any legacy APK asset.
"""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent


def render_mark(size: int, maskable: bool = False) -> Image.Image:
    scale = 4
    s = size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    if maskable:
        draw.rectangle([0, 0, s, s], fill=(166, 27, 52, 255))
        pad = int(s * 0.14)
    else:
        pad = int(s * 0.04)
        radius = int(s * 0.23)
        draw.rounded_rectangle(
            [pad, pad, s - pad, s - pad],
            radius=radius,
            fill=(166, 27, 52, 255),
        )
        # Subtle warm crimson top highlight gradient band
        inset = pad + int(s * 0.025)
        draw.rounded_rectangle(
            [inset, inset, s - inset, s - inset],
            radius=max(1, radius - int(s * 0.02)),
            outline=(212, 86, 108, 95),
            width=max(2, int(s * 0.014)),
        )

    cx = s / 2.0
    cy = s / 2.0
    box_w = (s - pad * 2) * 0.56
    box_h = box_w * 0.86
    left = cx - box_w / 2.0
    top = cy - box_h / 2.0
    right = cx + box_w / 2.0
    bottom = cy + box_h / 2.0

    # Minimalist sanctuary tablet/box frame in warm ivory
    ivory = (255, 252, 247, 255)
    frame_r = int(box_w * 0.20)
    stroke = max(3, int(box_w * 0.095))
    draw.rounded_rectangle(
        [left, top, right, bottom],
        radius=frame_r,
        fill=ivory,
    )

    # Cutout inner crimson play/word prism + crisp sanctuary cross line
    inner_margin = box_w * 0.14
    # Play triangle oriented slightly right, balanced visually
    tri_h = box_h * 0.48
    tri_w = tri_h * 0.88
    tx0 = cx - tri_w * 0.36
    ty0 = cy - tri_h * 0.50
    ty1 = cy + tri_h * 0.50
    tx1 = cx + tri_w * 0.64
    draw.polygon(
        [(tx0, ty0), (tx0, ty1), (tx1, cy)],
        fill=(166, 27, 52, 255),
    )

    # Top open-book notch accent bar (warm gold-ivory tint for sanctuary feel)
    bar_w = box_w * 0.44
    bar_h = max(2, stroke * 0.58)
    bar_y = top - stroke * 0.82
    if bar_y > pad + s * 0.06:
        draw.rounded_rectangle(
            [cx - bar_w / 2, bar_y, cx + bar_w / 2, bar_y + bar_h],
            radius=max(1, int(bar_h / 2)),
            fill=(248, 232, 236, 235),
        )

    return img.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    android_res = ROOT / "android" / "app" / "src" / "main" / "res"
    densities = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, px in densities.items():
        target = android_res / folder
        target.mkdir(parents=True, exist_ok=True)
        render_mark(px, maskable=False).save(target / "ic_launcher.png", optimize=True)

    web_icons = ROOT / "web" / "icons"
    web_icons.mkdir(parents=True, exist_ok=True)
    render_mark(32, maskable=False).save(ROOT / "web" / "favicon.png", optimize=True)
    render_mark(192, maskable=False).save(web_icons / "Icon-192.png", optimize=True)
    render_mark(512, maskable=False).save(web_icons / "Icon-512.png", optimize=True)
    render_mark(192, maskable=True).save(web_icons / "Icon-maskable-192.png", optimize=True)
    render_mark(512, maskable=True).save(web_icons / "Icon-maskable-512.png", optimize=True)
    print("GENERATED_LOGOSBOX_BRAND_ICONS")


if __name__ == "__main__":
    main()
