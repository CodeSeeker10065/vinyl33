#!/usr/bin/env python3
"""Cuts the fonts of a friend's record down to what's used, for the app (Resources/Fonts) and the web
page (site/gift/fonts, and pens.css). Only needed again to change them:

    pip install fonttools brotli
    scripts/gift-fonts.py <folder with the originals>

The originals, all under the SIL Open Font License 1.1 (each one's licence goes beside it):
    Archivo.ttf             github.com/google/fonts  ofl/archivo/Archivo[wdth,wght].ttf
    NothingYouCouldDo.ttf   github.com/google/fonts  ofl/nothingyoucoulddo/NothingYouCouldDo.ttf
    NanumPenScript.ttf      github.com/google/fonts  ofl/nanumpenscript/NanumPenScript-Regular.ttf
    JasonHandwriting7.ttf   github.com/jasonhandwriting/JasonHandwriting
    common.txt      the characters of the Table of General Standard Chinese Characters (8105)
    order.css       fonts.googleapis.com/css2?family=Noto+Sans+SC:wght@900 (asked for as Chrome): its
                    slices say which characters are used most
They're given names of their own ("V33 ..."), so none is ever taken for one that's installed.
"""
import base64
import io
import json
import math
import os
import re
import sys

from fontTools import subset
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._g_l_y_f import Glyph, GlyphComponent
from fontTools.ttLib.tables.TupleVariation import TupleVariation
from fontTools.varLib import instancer

source = sys.argv[1]
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
app, web = os.path.join(root, 'Resources/Fonts'), os.path.join(root, 'site/gift/fonts')
for folder in (app, web):
    os.makedirs(folder, exist_ok=True)


def original(name):
    return os.path.join(source, name)


def characters(encoding, first, last):
    found = set()
    for a in range(first, last):
        for b in range(0x40, 0xFF):
            try:
                text = bytes([a, b]).decode(encoding)
            except UnicodeDecodeError:
                continue
            found |= {ord(letter) for letter in text}
    return found


def renamed(font, family):
    if 'fvar' in font:
        font['fvar'].instances = []  # (they carry the old name)
    for record in list(font['name'].names):
        if record.nameID in (1, 4, 16, 25):
            record.string = family
        elif record.nameID == 3:
            record.string = family + ' (cut down for Vinyl 33)'
        elif record.nameID == 6:
            record.string = family.replace(' ', '')
    return font


def cut(font, letters):
    options = subset.Options()
    options.hinting = False
    options.notdef_outline = True
    options.name_IDs = ['*']
    options.layout_features = ['kern', 'mark', 'mkmk', 'locl', 'ccmp', 'rvrn']
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=letters)
    cutter.subset(font)
    return font


def save(font, path, flavor=None):
    font.flavor = flavor
    font.save(path)
    print(f'{os.path.relpath(path, root):44s} {len(font.getGlyphOrder()):6d} glyphs {os.path.getsize(path):9,d} bytes')


def with_a_third(font):
    """Archivo has ½ but no ⅓, and the app's called 33⅓: made of its own small 1, its fraction bar and its
    small 3, each where (and at every width and weight, moving as) that part of ½ does."""
    glyf, variations = font['glyf'], font['gvar'].variations

    def spread(name):
        """How far each point goes, for every part of the design space."""
        points, control = glyf._getCoordinatesAndControls(name, font['hmtx'].metrics)
        out = {}
        for one in variations[name]:
            one.calcInferredDeltas(points, control.endPts)
            out[str(sorted(one.axes.items()))] = (one.axes, [move or (0, 0) for move in one.coordinates])
        return out

    half = glyf['onehalf']
    half_moves = spread('onehalf')
    starts = [0] + [end + 1 for end in half.endPtsOfContours]

    def corner(points):
        """The lowest, leftmost of them, and how wide and tall they are."""
        xs, ys = [x for x, _ in points], [y for _, y in points]
        first = min(range(len(points)), key=lambda i: (points[i][1], points[i][0]))
        return first, (max(xs) - min(xs), max(ys) - min(ys))

    parts = []
    for part, like in (('one.numr', 'one.numr'), ('fraction', 'fraction'), ('three.dnom', 'two.dnom')):
        shape = glyf[like].coordinates
        first, size = corner(shape)
        point = None
        for a, b in zip(starts, starts[1:]):
            inside, its_size = corner(half.coordinates[a:b])
            if its_size == size:
                point = a + inside
        assert point is not None, 'its ½ has changed: ' + like
        offset = tuple(half.coordinates[point][axis] - shape[first][axis] for axis in (0, 1))
        own = spread(like)
        moves = {}
        for key, (_, all_moves) in half_moves.items():
            mine = own[key][1][first] if key in own else (0, 0)
            moves[key] = (all_moves[point][0] - mine[0], all_moves[point][1] - mine[1])
        parts.append((part, offset, moves))

    third = Glyph()
    third.numberOfContours = -1
    third.components = []
    for part, (x, y), _ in parts:
        piece = GlyphComponent()
        piece.glyphName, piece.x, piece.y, piece.flags = part, x, y, 0x0002
        third.components.append(piece)
    font.setGlyphOrder(font.getGlyphOrder() + ['onethird'])
    glyf['onethird'] = third
    third.recalcBounds(glyf)
    font['hmtx']['onethird'] = (font['hmtx']['onehalf'][0], third.xMin)
    variations['onethird'] = [
        TupleVariation(axes, [moves[key] for _, _, moves in parts] + list(all_moves[-4:]))
        for key, (axes, all_moves) in half_moves.items()]
    for table in font['cmap'].tables:
        if table.isUnicode():
            table.cmap[0x2153] = 'onethird'
    if 'HVAR' in font:
        del font['HVAR']  # (it says nothing of the new one; gvar says the same)
    return font


# Archivo: everything in Latin, at the weights that are used, its width from 62 to 125%.
latin = set(range(0x20, 0x250)) | set(range(0x300, 0x370)) | set(range(0x1E00, 0x1F00)) | set(range(0x2010, 0x2040))
latin |= {0x2044, 0x20AC, 0x2116, 0x2122, 0x2153, 0x2192}
plain = set(range(0x20, 0x100)) | set(range(0x2010, 0x2040)) | {0x2044, 0x20AC, 0x2122, 0x2153, 0x2192}


def archivo(letters):
    font = with_a_third(TTFont(original('Archivo.ttf')))
    font = instancer.instantiateVariableFont(font, {'wght': (500, 600, 900)})
    return renamed(cut(font, letters), 'V33 Archivo')


save(archivo(latin), os.path.join(app, 'V33Archivo.ttf'))
save(archivo(plain), os.path.join(web, 'archivo.woff2'), 'woff2')
save(archivo(latin - plain), os.path.join(web, 'archivo-more.woff2'), 'woff2')  # accents beyond the usual ones

# What's written by hand on the sleeve: one pen for Latin, one for Chinese, one for Korean.
han = characters('gb2312', 0xA1, 0xF8) | characters('big5', 0xA4, 0xC7)
han |= {ord(letter) for letter in open(original('common.txt'), encoding='utf-8').read()}
han = {letter for letter in han if 0x3400 <= letter <= 0x9FFF}
marks = set(range(0x3000, 0x3030)) | set(range(0xFF00, 0xFFF0))
hangul = {letter for letter in characters('euc_kr', 0xB0, 0xC9) if 0xAC00 <= letter <= 0xD7A3}


# The pens' letters were traced from paper, with several times the points they need: a run of curves one
# curve can stand for, to a thousandth and a half of a letter's height, becomes that one.
SLACK = 1.5


def towards(a, b):
    far = math.hypot(b[0] - a[0], b[1] - a[1])
    return ((b[0] - a[0]) / far, (b[1] - a[1]) / far) if far > 1e-9 else None


def curves(points, flags):
    """A contour as (from, control, to) curves."""
    full = []
    for i, point in enumerate(points):
        after = (i + 1) % len(points)
        full.append((point, flags[i] & 1))
        if not flags[i] & 1 and not flags[after] & 1:
            full.append((((point[0] + points[after][0]) / 2, (point[1] + points[after][1]) / 2), 1))
    first = next(i for i, (_, on) in enumerate(full) if on)
    full = full[first:] + full[:first] + [full[first]]
    out, i = [], 0
    while i < len(full) - 1:
        a, b = full[i][0], full[i + 1][0]
        if full[i + 1][1]:
            out.append((a, ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), b))
            i += 1
        else:
            out.append((a, b, full[i + 2][0]))
            i += 2
    return [one for one in out if one[0] != one[2] or one[0] != one[1]]


def one_for(run):
    """The one curve that sets off and comes in as these do."""
    a, b = run[0][0], run[-1][2]
    u, v = towards(a, run[0][1]) or towards(a, b), towards(run[-1][1], b) or towards(a, b)
    if not u or not v:
        return None
    cross, dx, dy = u[0] * v[1] - u[1] * v[0], b[0] - a[0], b[1] - a[1]
    if abs(cross) < 0.03:
        return a, ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), b
    along, back = (dx * v[1] - dy * v[0]) / cross, (u[0] * dy - u[1] * dx) / cross
    return None if along < 0 or back < 0 else (a, (a[0] + u[0] * along, a[1] + u[1] * along), b)


def point_at(curve, t):
    return tuple((1 - t) ** 2 * curve[0][k] + 2 * t * (1 - t) * curve[1][k] + t * t * curve[2][k] for k in (0, 1))


def stands_for(curve, run):
    line = [point_at(curve, i / 24) for i in range(25)]
    for one in run:
        for t in (0.25, 0.5, 0.75, 1):
            x, y = point_at(one, t)
            best = math.inf
            for (ax, ay), (bx, by) in zip(line, line[1:]):
                dx, dy = bx - ax, by - ay
                long = dx * dx + dy * dy
                k = min(1, max(0, ((x - ax) * dx + (y - ay) * dy) / long)) if long else 0
                best = min(best, math.hypot(x - ax - k * dx, y - ay - k * dy))
            if best > SLACK:
                return False
    return True


def fewer(all_curves):
    out, i = [], 0
    while i < len(all_curves):
        best, took = all_curves[i], 1
        for j in range(i + 1, min(i + 14, len(all_curves))):
            a, b = towards(*all_curves[j - 1][1:]), towards(*all_curves[j][:2])
            if a and b and a[0] * b[0] + a[1] * b[1] < 0.8:
                break  # (a corner stays one)
            run = all_curves[i:j + 1]
            curve = one_for(run)
            if curve and stands_for(curve, run):
                best, took = curve, j + 1 - i
            elif j - i > 3:
                break
        out.append(best)
        i += took
    return out


def lightened(font):
    glyf, metrics = font['glyf'], font['hmtx']
    for name in font.getGlyphOrder():
        if glyf[name].numberOfContours <= 0:
            continue
        points, ends, flags = glyf[name].getCoordinates(glyf)
        drawing, start = TTGlyphPen(None), 0
        for end in ends:
            contour, marks_ = list(points[start:end + 1]), list(flags[start:end + 1])
            start = end + 1
            if len(contour) < 3:
                continue
            for index, curve in enumerate(fewer(curves(contour, marks_))):
                a, control, b = (tuple(map(round, point)) for point in curve)
                if index == 0:
                    drawing.moveTo(a)
                off = abs((b[0] - a[0]) * (control[1] - a[1]) - (b[1] - a[1]) * (control[0] - a[0]))
                if off < 0.8 * math.hypot(b[0] - a[0], b[1] - a[1]):
                    drawing.lineTo(b)
                else:
                    drawing.qCurveTo(control, b)
            drawing.closePath()
        glyf[name] = drawing.glyph()
        glyf[name].recalcBounds(glyf)
        metrics[name] = (metrics[name][0], glyf[name].xMin)
    return font


whole = {}


def pen(file, family, letters=None):
    if file not in whole:
        font = TTFont(original(file))
        # (Each letter's set down by itself, Gift/Handwriting.swift: nothing here is used.)
        for table in ('DSIG', 'GSUB', 'GPOS', 'GDEF', 'kern', 'vhea', 'vmtx', 'VORG', 'BASE', 'FFTM'):
            if table in font:
                del font[table]
        whole[file] = io.BytesIO()
        lightened(renamed(cut(font, letters or set(font.getBestCmap())), family)).save(whole[file])
    whole[file].seek(0)
    font = TTFont(whole[file])
    return cut(font, letters or set(font.getBestCmap()))


save(pen('NothingYouCouldDo.ttf', 'V33 Pen'), os.path.join(app, 'V33Pen.ttf'))
save(pen('NothingYouCouldDo.ttf', 'V33 Pen'), os.path.join(web, 'pen.woff2'), 'woff2')
save(pen('JasonHandwriting7.ttf', 'V33 Pen Han', han | marks), os.path.join(app, 'V33PenHan.ttf'))
save(pen('NanumPenScript.ttf', 'V33 Pen Hangul', hangul), os.path.join(app, 'V33PenHangul.ttf'))

# The page loads only the pieces it needs: the most used characters are together in the first.
slices = []
for one in re.findall(r'unicode-range: ([^;]+);', open(original('order.css'), encoding='utf-8').read()):
    letters = []
    for part in one.replace('U+', '').split(','):
        a, _, b = part.strip().partition('-')
        letters += range(int(a, 16), int(b or a, 16) + 1)
    slices.append(letters)


def ranges(letters):
    out, letters = [], sorted(letters)
    first = last = letters[0]
    for letter in letters[1:] + [None]:
        if letter is not None and letter == last + 1:
            last = letter
            continue
        out.append(f'U+{first:X}' if first == last else f'U+{first:X}-{last:X}')
        first = last = letter
    return ','.join(out)


used_most = [letter for letters in reversed(slices) for letter in letters if letter in han]
used_most += sorted(han - set(used_most))
pieces, start = [], 0
for end in (400, 900, 1600, 2500, 3600, 5000, 7000, 10000, len(used_most)):
    pieces.append(set(used_most[start:end]))
    start = end
pieces[0] |= marks

css = ['/* Made by scripts/gift-fonts.py. What is written on a record: a part is only loaded for the letters in it. */',
       '@font-face { font-family: "V33 Pen"; src: url(pen.woff2) format("woff2"); }']
for family, file, name, parts in (('V33 Pen Han', 'JasonHandwriting7.ttf', 'han', pieces),
                                  ('V33 Pen Hangul', 'NanumPenScript.ttf', 'hangul', [hangul])):
    for index, letters in enumerate(parts, 1):
        font = pen(file, family, letters)
        path = f'{name}-{index}.woff2' if len(parts) > 1 else f'{name}.woff2'
        if not font.getBestCmap():
            continue
        save(font, os.path.join(web, path), 'woff2')
        css.append('@font-face { font-family: "%s"; src: url(%s) format("woff2"); unicode-range: %s; }'
                   % (family, path, ranges(set(font.getBestCmap()))))
open(os.path.join(web, 'pens.css'), 'w', encoding='utf-8').write('\n'.join(css) + '\n')
print('pens.css', os.path.getsize(os.path.join(web, 'pens.css')), 'bytes')

# Which letters the pens have: a browser can't be asked. (The app asks the fonts.)
def bits(letters, first, last):
    packed = bytearray((last - first) // 8 + 1)
    for letter in letters:
        if first <= letter <= last:
            packed[(letter - first) >> 3] |= 1 << ((letter - first) & 7)
    return base64.b64encode(bytes(packed)).decode()


def had(file):
    whole[file].seek(0)
    return set(TTFont(whole[file]).getBestCmap())


latin_pen, han_pen = had('NothingYouCouldDo.ttf') - {0, 0x0D, 0x20, 0xA0}, had('JasonHandwriting7.ttf')
with open(os.path.join(web, '..', 'pens.js'), 'w', encoding='utf-8') as out:
    out.write('''// Made by scripts/gift-fonts.py: which letters the pens have.
export const PEN = %s;
export const MARKS = %s;
/// One bit a letter, from U+3400 and from U+AC00.
export const HAN = '%s';
export const HANGUL = '%s';
''' % (json.dumps(''.join(map(chr, sorted(latin_pen))), ensure_ascii=False),
       json.dumps(''.join(chr(letter) for letter in sorted(han_pen) if letter > 0x20 and not 0x3400 <= letter <= 0x9FFF), ensure_ascii=False),
       bits(han_pen, 0x3400, 0x9FFF), bits(had('NanumPenScript.ttf'), 0xAC00, 0xD7A3)))
