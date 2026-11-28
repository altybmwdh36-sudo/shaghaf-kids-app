from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import math

SIZE = 512
out = Path("assets/shaghaf_app_icon.png")
out.parent.mkdir(parents=True, exist_ok=True)

# Deep royal-blue to violet gradient, matching the approved Shaghaf identity.
im = Image.new("RGB", (SIZE, SIZE))
px = im.load()
for y in range(SIZE):
    for x in range(SIZE):
        t = y / (SIZE - 1)
        glow = max(0.0, 1.0 - math.sqrt(((x-250)/390)**2 + ((y-180)/390)**2))
        px[x, y] = (
            int(5 + 24*t + 12*glow),
            int(35 - 15*t + 45*glow),
            int(112 + 45*t + 70*glow),
        )

d = ImageDraw.Draw(im, "RGBA")
# Soft decorative orbital sweep and sparkles.
d.arc((35, 80, 480, 430), 195, 345, fill=(255, 210, 54, 230), width=9)
for x, y, r in [(88,115,8),(420,105,10),(455,300,6),(65,360,5),(360,55,5)]:
    d.ellipse((x-r,y-r,x+r,y+r), fill=(255,224,76,245))
    d.line((x-r*1.8,y,x+r*1.8,y), fill=(255,245,170,170), width=2)
    d.line((x,y-r*1.8,x,y+r*1.8), fill=(255,245,170,170), width=2)

# Play button with gold rim.
d.ellipse((170,35,342,207), fill=(7,18,62,255), outline=(255,197,37,255), width=13)
d.ellipse((184,49,328,193), fill=(10,105,220,255), outline=(255,232,119,255), width=5)
d.polygon([(228,83),(228,159),(291,121)], fill=(255,255,255,255))

# Arabic wordmark.
font_paths = list(Path("/usr/share/fonts").rglob("NotoNaskhArabic-Bold.ttf"))
if not font_paths:
    font_paths = list(Path("/usr/share/fonts").rglob("NotoSansArabic-Bold.ttf"))
if not font_paths:
    raise SystemExit("Arabic Noto font was not installed.")
font = ImageFont.truetype(str(font_paths[0]), 112)
d.text((256, 285), "شغف", font=font, anchor="mm", direction="rtl",
       language="ar", fill=(255, 202, 35, 255),
       stroke_width=7, stroke_fill=(20, 25, 78, 255))

# Open book at the base.
d.polygon([(68,392),(238,416),(256,447),(256,474),(88,448)], fill=(255,248,220,255), outline=(255,190,34,255))
d.polygon([(444,392),(274,416),(256,447),(256,474),(424,448)], fill=(255,248,220,255), outline=(255,190,34,255))
d.line((256,420,256,472), fill=(17,39,103,255), width=7)
for y in (416,430,444):
    d.line((105,y+10,224,y+27), fill=(196,166,108,180), width=3)
    d.line((407,y+10,288,y+27), fill=(196,166,108,180), width=3)

im.save(out, format="PNG", optimize=True)
print(f"Generated {out} ({im.width}x{im.height})")
