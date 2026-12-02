from PIL import Image, ImageDraw, ImageFilter
import os
S = 1024
img = Image.new('RGBA', (S, S))
px = img.load()
c1, c2 = (108, 70, 200), (10, 20, 70)
for y in range(S):
    for x in range(S):
        t = (x + y) / (2.0 * S)
        px[x, y] = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3)) + (255,)
glow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
ImageDraw.Draw(glow).ellipse([212, 200, 812, 800], fill=(90, 190, 255, 150))
img = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(90)))
d = ImageDraw.Draw(img)
gold = (212, 175, 55, 255)
dark = (8, 8, 20, 255)
d.ellipse([330, 288, 694, 652], fill=gold)
d.rectangle([330, 470, 694, 800], fill=gold)
d.ellipse([358, 316, 666, 624], fill=dark)
d.rectangle([358, 470, 666, 780], fill=dark)
fl = Image.new('RGBA', (S, S), (0, 0, 0, 0))
ImageDraw.Draw(fl).ellipse([412, 460, 612, 660], fill=(255, 255, 255, 190))
img = Image.alpha_composite(img, fl.filter(ImageFilter.GaussianBlur(40)))
d = ImageDraw.Draw(img)
d.ellipse([470, 540, 554, 640], fill=(255, 255, 255, 255))
d.polygon([(512, 450), (474, 580), (550, 580)], fill=(255, 255, 255, 255))
d.rectangle([290, 800, 734, 836], fill=gold)
mask = Image.new('L', (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=230, fill=255)
img.putalpha(mask)
for name, sz in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    p = 'android/app/src/main/res/mipmap-' + name
    os.makedirs(p, exist_ok=True)
    img.resize((sz, sz), Image.LANCZOS).save(p + '/ic_launcher.png')
