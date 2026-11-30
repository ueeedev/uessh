"""Generates 1x and 2x macOS DMG installer background images in macos/packaging/.

    python3 tool/make_dmg_assets.py

Produces a minimalist light surface (#F1F1F7) with a crisp centered chevron
arrow (">") between the app icon on the left and the Applications folder on
the right, matching modern macOS drag-to-install conventions.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "macos" / "packaging"

# Logical Finder window content size in points (aspect ~1.69, clean 660x390).
WIDTH = 660
HEIGHT = 390

# Soft cool off-white matching macOS light window aesthetic.
BG_COLOR = (241, 241, 247, 255)

# Dark neutral charcoal chevron, centered between uessh (x=180) and Applications (x=480).
ARROW_COLOR = (44, 44, 46, 255)
ARROW_CENTER_X = 330
ARROW_CENTER_Y = 175
ARROW_HALF_W = 9.5
ARROW_HALF_H = 19.0
ARROW_STROKE = 5.4


def render_background(scale: int) -> Image.Image:
    """Renders the DMG background at [scale]x using 4x supersampling for smooth curves."""
    ss = 4
    w = WIDTH * scale * ss
    h = HEIGHT * scale * ss
    img = Image.new("RGBA", (w, h), BG_COLOR)
    draw = ImageDraw.Draw(img)

    cx = ARROW_CENTER_X * scale * ss
    cy = ARROW_CENTER_Y * scale * ss
    hw = ARROW_HALF_W * scale * ss
    hh = ARROW_HALF_H * scale * ss
    sw = ARROW_STROKE * scale * ss
    r = sw / 2.0

    # Three vertices of the ">" chevron.
    top = (cx - hw, cy - hh)
    mid = (cx + hw, cy)
    bot = (cx - hw, cy + hh)

    # Draw segments plus circular caps at all three vertices for smooth rounded joins.
    draw.line([top, mid], fill=ARROW_COLOR, width=int(round(sw)))
    draw.line([mid, bot], fill=ARROW_COLOR, width=int(round(sw)))
    for px, py in (top, mid, bot):
        draw.ellipse((px - r, py - r, px + r, py + r), fill=ARROW_COLOR)

    return img.resize((WIDTH * scale, HEIGHT * scale), Image.LANCZOS)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    bg1 = render_background(1)
    bg2 = render_background(2)
    p1 = OUT_DIR / "dmg_background.png"
    p2 = OUT_DIR / "dmg_background@2x.png"
    bg1.save(p1, optimize=True)
    bg2.save(p2, optimize=True)
    print("generated ->", p1.relative_to(ROOT), bg1.size)
    print("generated ->", p2.relative_to(ROOT), bg2.size)


if __name__ == "__main__":
    main()
