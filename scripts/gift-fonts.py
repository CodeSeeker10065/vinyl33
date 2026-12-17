#!/usr/bin/env python3
"""Cuts the two fonts of a friend's record down to what's used, for the app (Resources/Fonts) and the
web page (site/gift/fonts, and chinese.css). Only needed again to change them:

    pip install fonttools brotli
    scripts/gift-fonts.py <folder with the originals>

The originals are Google Fonts' own, both under the SIL Open Font License 1.1 (OFL.txt beside each):
    Archivo.ttf     github.com/google/fonts  ofl/archivo/Archivo[wdth,wght].ttf
    NotoSansSC.ttf  github.com/google/fonts  ofl/notosanssc/NotoSansSC[wght].ttf
    common.txt      the characters of the Table of General Standard Chinese Characters (8105)
    order.css       fonts.googleapis.com/css2?family=Noto+Sans+SC:wght@900 (asked for as Chrome): its
                    slices say which characters are used most
They're given names of their own ("V33 …"), so neither is ever taken for one that's installed.
"""
import os
import re
import sys

from fontTools import subset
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

# Noto Sans SC, its Black only: what Chinese and Japanese are written with, for the big words.
han = characters('gb2312', 0xA1, 0xF8) | characters('big5', 0xA4, 0xC7) | characters('euc_jp', 0xA1, 0xFF)
han |= {ord(letter) for letter in open(original('common.txt'), encoding='utf-8').read()}
han = {letter for letter in han if 0x3400 <= letter <= 0x9FFF}
marks = set(range(0x3000, 0x3100)) | set(range(0xFF00, 0xFFF0))


def noto(letters):
    font = instancer.instantiateVariableFont(TTFont(original('NotoSansSC.ttf')), {'wght': 900})
    # As tall a line as Archivo's: one with some Chinese in it doesn't jump.
    font['hhea'].ascent, font['hhea'].descent, font['hhea'].lineGap = 878, -210, 0
    font['OS/2'].sTypoAscender, font['OS/2'].sTypoDescender, font['OS/2'].sTypoLineGap = 878, -210, 0
    font['OS/2'].usWinAscent, font['OS/2'].usWinDescent = 878, 210
    return renamed(cut(font, letters), 'V33 Noto Sans SC')


save(noto(han | marks), os.path.join(app, 'V33NotoSansSC-Black.ttf'))

# The page loads only the pieces it needs: the most used characters are together in the first.
slices = []
for one in re.findall(r'unicode-range: ([^;]+);', open(original('order.css'), encoding='utf-8').read()):
    letters = []
    for part in one.replace('U+', '').split(','):
        a, _, b = part.strip().partition('-')
        letters += range(int(a, 16), int(b or a, 16) + 1)
    slices.append(letters)
used_most = [letter for letters in reversed(slices) for letter in letters if letter in han]
used_most += sorted(han - set(used_most))
pieces, start = [], 0
for end in (1100, 3000, 4800, 7200, len(used_most)):
    pieces.append(set(used_most[start:end]))
    start = end
pieces[0] |= set(range(0x3000, 0x3030)) | {letter for letter in range(0xFF00, 0xFF10)} | {0xFF1A, 0xFF1B, 0xFF1F}
pieces.append(marks - pieces[0])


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


css = ['/* Made by scripts/gift-fonts.py. Only for a record with Chinese or Japanese in its big words. */']
for index, letters in enumerate(pieces, 1):
    font = noto(letters)
    save(font, os.path.join(web, f'noto-{index}.woff2'), 'woff2')
    css.append('@font-face { font-family: "V33 Noto"; font-weight: 800 900; src: url(noto-%d.woff2) format("woff2"); '
               'unicode-range: %s; }' % (index, ranges(set(font.getBestCmap()))))
open(os.path.join(web, 'chinese.css'), 'w', encoding='utf-8').write('\n'.join(css) + '\n')
print('chinese.css', os.path.getsize(os.path.join(web, 'chinese.css')), 'bytes')
