#!/usr/bin/env python3
"""SBD অ্যাপের আইকন তৈরি করে: সবুজ গোল-কোণা বর্গে সাদা মোটা "SBD" লেখা।

Android mipmap সব ঘনত্বে আর web আইকনে লেখে।
চালানো: python3 tool/make_icon.py  (app ফোল্ডার থেকে)
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

GREEN = (46, 125, 50, 255)  # #2E7D32, থিমের সবুজের সঙ্গে মিলিয়ে
WHITE = (255, 255, 255, 255)
FONT_PATH = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
APP_DIR = Path(__file__).resolve().parent.parent


def make_icon(size: int, rounded: bool = True) -> Image.Image:
    # বড় আকারে এঁকে ছোট করলে কিনারা মসৃণ হয়।
    scale = 4
    big = size * scale
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    radius = int(big * 0.22) if rounded else 0
    draw.rounded_rectangle([0, 0, big - 1, big - 1], radius=radius, fill=GREEN)

    # লেখা যেন প্রস্থের প্রায় 72% জুড়ে থাকে।
    target_width = big * 0.72
    font_size = int(big * 0.4)
    while font_size > 8:
        font = ImageFont.truetype(FONT_PATH, font_size)
        box = draw.textbbox((0, 0), "SBD", font=font)
        if box[2] - box[0] <= target_width:
            break
        font_size -= 4
    box = draw.textbbox((0, 0), "SBD", font=font)
    x = (big - (box[2] - box[0])) / 2 - box[0]
    y = (big - (box[3] - box[1])) / 2 - box[1]
    draw.text((x, y), "SBD", font=font, fill=WHITE)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    mipmaps = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in mipmaps.items():
        out = APP_DIR / "android/app/src/main/res" / folder / "ic_launcher.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        make_icon(size).save(out)
        print(out.relative_to(APP_DIR), size)

    web_icons = {
        "web/favicon.png": 32,
        "web/icons/Icon-192.png": 192,
        "web/icons/Icon-512.png": 512,
        "web/icons/Icon-maskable-192.png": 192,
        "web/icons/Icon-maskable-512.png": 512,
    }
    for rel, size in web_icons.items():
        out = APP_DIR / rel
        # maskable আইকনে কোণা গোল না করে পুরো বর্গ ভরা থাকে।
        make_icon(size, rounded="maskable" not in rel).save(out)
        print(rel, size)


if __name__ == "__main__":
    main()
