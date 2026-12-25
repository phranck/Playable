#!/usr/bin/env python3
"""Builds the bundled fonts of the books from the open originals of Google Fonts.

Every font becomes one fixed weight, keeps only the characters books need and gets a neutral name,
because the license of some of them reserves the original one for the unchanged file.

Run from this folder: uv run --with fonttools python3 build.py <folder with the originals>
The originals are the files of https://github.com/google/fonts named in FONTS.
The script also lists the copyright lines of all fonts in Licenses/OFL.txt.
"""
import glob
import os
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

RESOURCES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources", "LWBooks", "Resources")
LICENSE = os.path.join(RESOURCES, "Licenses", "OFL.txt")


def span(*pairs):
    """All code points of several inclusive ranges."""
    return {c for a, b in pairs for c in range(a, b + 1)}


def encoded(codec, first, last):
    """Characters of an East Asian character set whose first byte lies in a range."""
    found = set()
    for a in range(first, last + 1):
        for b in range(0x40, 0xFF):
            try:
                text = bytes([a, b]).decode(codec)
            except UnicodeDecodeError:
                continue
            if len(text) == 1:
                found.add(ord(text))
    return found


LATIN = span((0x20, 0x7E), (0xA0, 0x17F), (0x192, 0x192), (0x1A0, 0x1A1), (0x1AF, 0x1B0), (0x1CD, 0x1DC), (0x1E6, 0x1E7),
             (0x1FA, 0x1FF), (0x218, 0x21B), (0x1E00, 0x1EFF), (0x2010, 0x2015), (0x2018, 0x201E), (0x2020, 0x2022),
             (0x2026, 0x2026), (0x2030, 0x2030), (0x2032, 0x2033), (0x2039, 0x203A), (0x2044, 0x2044), (0x20AC, 0x20AC),
             (0x2116, 0x2116), (0x2122, 0x2122), (0x2212, 0x2212), (0x2190, 0x2193), (0x221E, 0x221E), (0x2248, 0x2248),
             (0x2260, 0x2260), (0x2264, 0x2265))
GREEK_CYRILLIC = span((0x370, 0x52F), (0x1F00, 0x1FFF))
CAPITALS = span((0x20, 0x20), (0x23, 0x26), (0x30, 0x39), (0x40, 0x5A), (0xC0, 0xDF), (0x391, 0x3A9), (0x400, 0x42F)) | {
    c for c in LATIN if chr(c).isupper()}
HAN = (span((0x3000, 0x30FF), (0xFF01, 0xFFEF)) | encoded("gb2312", 0xB0, 0xD7) | encoded("euc_jp", 0xB0, 0xCF)
       | encoded("big5", 0xA4, 0xC6))
HANGUL = encoded("euc_kr", 0xB0, 0xC8)

# File in the package, original, fixed axes, characters
FONTS = [
    ("source-serif", "SourceSerif4[opsz,wght].ttf", {"wght": 600, "opsz": 24}, LATIN | GREEK_CYRILLIC),
    ("gelasio", "Gelasio[wght].ttf", {"wght": 700}, LATIN),
    ("baskervville", "Baskervville[wght].ttf", {"wght": 700}, LATIN),
    ("vollkorn", "Vollkorn[wght].ttf", {"wght": 650}, LATIN),
    ("garamond", "EBGaramond[wght].ttf", {"wght": 700}, LATIN),
    ("lora", "Lora[wght].ttf", {"wght": 700}, LATIN),
    ("playfair", "PlayfairDisplay[wght].ttf", {"wght": 600}, LATIN),
    ("inter", "Inter[opsz,wght].ttf", {"wght": 700, "opsz": 28}, LATIN | GREEK_CYRILLIC),
    ("figtree", "Figtree[wght].ttf", {"wght": 740}, LATIN),
    ("jost", "Jost[wght].ttf", {"wght": 700}, LATIN),
    ("cabin", "Cabin[wdth,wght].ttf", {"wght": 700, "wdth": 100}, LATIN),
    ("ysabeau", "Ysabeau[wght].ttf", {"wght": 750}, LATIN),
    ("arimo", "Arimo[wght].ttf", {"wght": 700}, LATIN),
    ("nunito", "Nunito[wght].ttf", {"wght": 800}, LATIN),
    ("rounded", "MPLUSRounded1c-ExtraBold.ttf", {}, LATIN),
    ("jetbrains-mono", "JetBrainsMono[wght].ttf", {"wght": 650}, LATIN),
    ("bitter", "Bitter[wght].ttf", {"wght": 650}, LATIN),
    ("courier-prime", "CourierPrime-Bold.ttf", {}, LATIN),
    ("italic", "SourceSerif4-Italic[opsz,wght].ttf", {"wght": 600, "opsz": 24}, LATIN),
    ("initial-serif", "SourceSerif4[opsz,wght].ttf", {"wght": 900, "opsz": 60}, CAPITALS),
    ("initial-sans", "Figtree[wght].ttf", {"wght": 900}, CAPITALS),
    ("text", "Figtree[wght].ttf", {"wght": 400}, LATIN),
    ("text-more", "Inter[opsz,wght].ttf", {"wght": 400, "opsz": 14}, LATIN | GREEK_CYRILLIC),
    ("han", "NotoSansSC[wght].ttf", {"wght": 600}, HAN),
    ("hangul", "NotoSansKR[wght].ttf", {"wght": 600}, HANGUL),
]


def flatten_kerning(font):
    """Unpacks extension lookups, which stb_truetype does not read."""
    lookups = font["GPOS"].table.LookupList.Lookup if "GPOS" in font and font["GPOS"].table.LookupList else []
    for lookup in lookups:
        if lookup.LookupType == 9:
            lookup.SubTable = [t.ExtSubTable for t in lookup.SubTable]
            lookup.LookupType = lookup.SubTable[0].LookupType


def build(name, source, axes, characters):
    """Writes one font of the package."""
    font = TTFont(source)
    if axes:
        font = instancer.instantiateVariableFont(font, axes)
    options = subset.Options(layout_features=["kern"], hinting=False, name_IDs=[0, 13, 14], notdef_outline=False,
                             glyph_names=False, drop_tables=["STAT", "DSIG", "MVAR", "HVAR", "GDEF", "GSUB", "vhea", "vmtx", "BASE", "VORG"])
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=characters)
    cutter.subset(font)
    flatten_kerning(font)
    for name_id, text in ((1, "Book " + name), (2, "Regular"), (4, "Book " + name), (6, "Book-" + name)):
        font["name"].setName(text, name_id, 3, 1, 0x409)
    font["head"].modified = font["head"].created  # The same input always gives the same file
    font.recalcTimestamp = False
    path = os.path.join(RESOURCES, name + ".ttf")
    font.save(path)
    print(f"{name:16} {os.path.getsize(path):9} bytes {len(font.getBestCmap()):6} characters")


def credit():
    """Writes the copyright line of every font above the licence text they share."""
    with open(LICENSE, encoding="utf-8") as file:
        text = file.read()
    lines = {}
    for path in sorted(glob.glob(os.path.join(RESOURCES, "*.ttf"))):
        lines.setdefault(TTFont(path)["name"].getDebugName(0), []).append(os.path.basename(path))
    with open(LICENSE, "w", encoding="utf-8") as file:
        file.write("".join(f"{', '.join(names)}\n{line}\n\n" for line, names in lines.items()))
        file.write("This Font Software is licensed under the SIL Open Font License, Version 1.1.\n"
                   "This license is copied below, and is also available with a FAQ at:\nhttps://openfontlicense.org\n\n\n")
        file.write(text[text.index("-" * 59 + "\nSIL OPEN FONT LICENSE"):])


if __name__ == "__main__":
    for entry in FONTS:
        build(entry[0], os.path.join(sys.argv[1], entry[1]), entry[2], entry[3])
    credit()
