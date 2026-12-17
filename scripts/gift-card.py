#!/usr/bin/env python3
"""Makes what a friend's record is written on: plain brown card (the sleeve), white paper (the mailer), and
how a marker runs dry. All of it is worked out here from noise and drawn hairs: no photo. For the app
(Resources/Gift) and the web page (site/gift). Only needed again to change them:

    pip install numpy scipy skia-python pillow
    scripts/gift-card.py

The card is in its palest shade; each record's own shade is laid over it (`Handwriting.shades` in the app,
`SHADES` on the page).
"""
import os

import numpy as np
import skia
from PIL import Image
from scipy.ndimage import gaussian_filter, rotate, zoom

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
app, web = os.path.join(root, 'Resources/Gift'), os.path.join(root, 'site/gift')
os.makedirs(app, exist_ok=True)
PALEST = np.array([205, 168, 126.])


def noise(shape, cell, rng):
    h, w = shape
    coarse = rng.normal(size=(h // int(cell) + 4, w // int(cell) + 4))
    fine = zoom(coarse, cell, order=3)[int(cell):int(cell) + h, int(cell):int(cell) + w]
    return fine / fine.std()


def hairs(count, w, h, rng, shortest, longest, thick, strong):
    """Thin bent fibres, some light and some dark."""
    surface = skia.Surface(w, h)
    canvas = surface.getCanvas()
    canvas.clear(0xFF808080)
    for _ in range(count):
        x, y, long = rng.uniform(0, w), rng.uniform(0, h), rng.uniform(shortest, longest) / 2
        a = rng.normal(0, .9)
        b = a + rng.normal(0, .7)
        mx, my = x + long * np.cos(a), y + long * np.sin(a)
        path = skia.Path()
        path.moveTo(x, y)
        path.quadTo(mx, my, mx + long * np.cos(b), my + long * np.sin(b))
        shade = 255 if rng.random() < .5 else 0
        canvas.drawPath(path, skia.Paint(
            Color=skia.Color(shade, shade, shade, int(255 * rng.uniform(*strong))), Style=skia.Paint.kStroke_Style,
            StrokeWidth=float(rng.uniform(*thick)), AntiAlias=True, StrokeCap=skia.Paint.kRound_Cap))
    return surface.toarray()[..., 0] / 127.5 - 1


def pulp(side, rng):
    """Flat card, seen close: its colour around the palest shade, and how it stands up."""
    shape, share = (side, side), (side / 1440) ** 2
    long = hairs(int(5200 * share), side, side, rng, 14, 70, (.7, 1.5), (.10, .34))
    short = hairs(int(15000 * share), side, side, rng, 5, 22, (.6, 1.1), (.10, .30))
    fine, mid = noise(shape, 2, rng), noise(shape, 7, rng)
    value = long * 13 + short * 11 + fine * 2 + mid * 1.5 + noise(shape, 34, rng) * 1.5 + noise(shape, 190, rng) * 1.9
    warm = noise(shape, 90, rng) * .45
    colour = PALEST + np.dstack([value + warm, value * .95, value * .86 - warm])
    surface = skia.Surface(side, side)
    canvas = surface.getCanvas()
    canvas.clear(0)
    for _ in range(int(260 * share)):  # flecks
        x, y, radius, dark = rng.uniform(0, side), rng.uniform(0, side), rng.uniform(.5, 1.5), rng.random() < .65
        canvas.save()
        canvas.translate(x, y)
        canvas.rotate(rng.uniform(0, 180))
        canvas.scale(rng.uniform(1, 3.2), 1)
        canvas.drawCircle(0, 0, radius, skia.Paint(
            Color=skia.Color(*((84, 55, 30) if dark else (236, 212, 178)), int(rng.uniform(50, 150))), AntiAlias=True))
        canvas.restore()
    flecks = surface.toarray(colorType=skia.kRGBA_8888_ColorType).astype(float)
    cover = flecks[..., 3:] / 255
    colour = colour * (1 - cover) + flecks[..., :3] * cover
    height = gaussian_filter(long * .5 + short * .5 + fine * .35 + mid * .3, .7)
    down, across = np.gradient(height)
    return colour - (across * .35 + down)[..., None] * 9


def card(side=1440):
    """A sleeve's whole front: its record's shape pressed into it, its edges rubbed, its fold on the left."""
    rng = np.random.default_rng(3333)
    colour = pulp(side, rng)
    y, x = np.mgrid[0:side, 0:side].astype(float)
    left, right, top, bottom = x, side - 1 - x, y, side - 1 - y
    edge = np.minimum(np.minimum(left, right), np.minimum(top, bottom))
    far = np.clip(np.hypot(x - side * .4, y - side * .35) / side - .45, 0, 1)
    colour *= (1.045 - .10 * ((x * .45 + y * .75) / side / 1.2) - .035 * far)[..., None]
    ring, worn = np.hypot(x - side * .5, y - side * .5) - side * .468, 1 + .5 * noise((side, side), 120, rng)
    down, across = np.gradient(gaussian_filter(np.exp(-(ring / 7) ** 2) * .9 * worn, 1.5))
    colour -= (across + down)[..., None] * 26 + (np.exp(-(ring / 30) ** 2) * 1.6 * worn)[..., None]
    rub = np.exp(-edge / 5.5) * (.55 + .45 * np.clip(noise((side, side), 26, rng), -1, 2))
    for a, b in ((left, top), (right, top), (left, bottom), (right, bottom)):
        rub = np.maximum(rub, np.exp(-np.hypot(a, b) / 17) * (.9 + .35 * noise((side, side), 5, rng)))
    rub = np.clip(rub, 0, 1)[..., None] * .55
    colour = colour * (1 - rub) + np.array([228, 200, 163.]) * rub
    colour *= (1 - .20 * np.exp(-right / 1.6) - .16 * np.exp(-bottom / 1.8))[..., None]
    colour *= (1 + .06 * np.exp(-((left - 9) / 5) ** 2) - .07 * np.exp(-((left - 21) / 4) ** 2))[..., None]
    return colour + (14 * np.exp(-((right - 3.2) / 1.5) ** 2))[..., None]


def paper(side=992):
    """A plain white mailer, the record showing through it a little."""
    rng = np.random.default_rng(992)
    unit = side / 992
    colour = np.array([233, 229, 221.]) + ((pulp(side, rng) - PALEST).mean(-1) * .22)[..., None]
    y, x = np.mgrid[0:side, 0:side].astype(float)

    def puffed(at):
        return 1 - np.exp(-np.minimum(at, side - 1 - at) / (34 * unit))

    height = puffed(x) * puffed(y) * 3.6 + noise((side, side), int(150 * unit), rng) * .75
    height += noise((side, side), int(60 * unit), rng) * .22
    for _ in range(16):  # pulls, where it's tight round the record
        place, long, lean = rng.uniform(.06, .94) * side, rng.uniform(50, 150) * unit, rng.normal(0, .35)
        (px, py), (dx, dy) = [((place, 0), (0, 1)), ((place, side), (0, -1)), ((0, place), (1, 0)), ((side, place), (-1, 0))][rng.integers(4)]
        dx, dy = dx * np.cos(lean) - dy * np.sin(lean), dx * np.sin(lean) + dy * np.cos(lean)
        along, beside = (x - px) * dx + (y - py) * dy, (y - py) * dx - (x - px) * dy
        pull = np.exp(-(beside / (5 * unit + along.clip(0) * .05)) ** 2) * np.clip(1 - along / long, 0, 1) * (along > -5)
        height += rng.choice([-1, 1]) * .8 * pull
    record = np.hypot(x - side / 2, y - side * .54) - side * .462
    height += .8 / (1 + np.exp(np.clip(record / (7 * unit), -50, 50)))
    down, across = np.gradient(gaussian_filter(height, 1.6 * unit))
    colour += (across * .7 + down)[..., None] * 70
    return np.minimum(colour * (1.02 - .11 * (x * .35 + y) / side / 1.35)[..., None], 248)


def dry(side=720):
    """Where a marker's ink gives out: streaks along the hand's slant. How much is missing, as alpha."""
    rng = np.random.default_rng(58)
    big = int(side * 1.5)
    streaks = gaussian_filter(rng.normal(size=(big, big)), (.55, 15))
    streaks = rotate(streaks / streaks.std(), 58, reshape=False, order=1)
    cut = (big - side) // 2
    streaks = streaks[cut:cut + side, cut:cut + side]
    ink = np.clip((3.0 + noise((side, side), 85, rng) * .62 + streaks * .62) / 1.5, 0, 1)
    missing = 1 - (.90 + .10 * ink) * np.clip(ink + .12, 0, 1)
    steps = np.round(np.clip(missing, 0, 1) * 15) * 17
    return Image.merge('LA', (Image.new('L', (side, side), 0), Image.fromarray(steps.astype(np.uint8))))


def grain(side=360):
    """What the ink's edge catches on, as alpha: it meets itself on every side, to be laid in rows."""
    rng = np.random.default_rng(7)

    def soft(cell):
        blurred = gaussian_filter(rng.normal(size=(side, side)), cell, mode='wrap')
        return blurred / blurred.std()

    rough = np.clip(.5 + (soft(1.3) * .6 + soft(3.2) * .8) * .62, 0, 1)
    return Image.merge('LA', (Image.new('L', (side, side), 0), Image.fromarray((np.round(rough * 15) * 17).astype(np.uint8))))


def save(picture, quality, *paths):
    for path in paths:
        if isinstance(picture, Image.Image):
            picture.save(path, optimize=True)
        else:
            Image.fromarray(np.clip(picture, 0, 255).astype(np.uint8)).save(path, quality=quality, optimize=True, progressive=True)
        print(os.path.relpath(path, root), os.path.getsize(path), 'bytes')


save(card(), 80, os.path.join(app, 'card.jpg'), os.path.join(web, 'card.jpg'))
save(paper(), 82, os.path.join(app, 'paper.jpg'))
save(dry(), None, os.path.join(app, 'dry.png'), os.path.join(web, 'dry.png'))
save(grain(), None, os.path.join(app, 'grain.png'), os.path.join(web, 'grain.png'))
