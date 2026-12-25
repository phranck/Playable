#!/usr/bin/env python3
"""Draws the bundled textures of the books: marbled paper, worn edges and rubbed color.

All of them are our own work and come from nothing but this file. Noise and random values have fixed seeds,
so the pixels are always the same.

Run from this folder: python3 build.py [folder for the result]
Needs rsvg-convert (librsvg) and magick (ImageMagick).
"""
import os
import random
import subprocess
import sys

RESOURCES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources", "LWBooks", "Resources")

# Width of one repetition of the edges, height of the broken strip and reach of the rubbed color, in points
WIDTH, EDGE, REACH = 360, 8, 20
# Pixels per point of the edges
SCALE = 3
# Seed of both outlines
SEED = 606

# Two noises over the same field: one turns into dark veins, the other into light ones
MARBLE = """<svg xmlns="http://www.w3.org/2000/svg" width="560" height="800"><defs>
<filter id="a" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".006 .011" numOctaves="4" seed="8" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0"/><feComponentTransfer><feFuncA type="table" tableValues="0 0 0 0 .1 .3 0 .05 .34 0 .1 .3 0 .2 0 0 0 0"/></feComponentTransfer></filter>
<filter id="b" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".006 .011" numOctaves="4" seed="8" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 1 0 0 0 0"/><feComponentTransfer><feFuncA type="table" tableValues="0 0 0 0 .3 0 .15 .4 0 .1 .4 0 .35 0 .2 0 0 0"/></feComponentTransfer></filter></defs>
<rect width="560" height="800" filter="url(#a)"/><rect width="560" height="800" filter="url(#b)"/></svg>"""


def outline(z):
    """Outline of a worn upper edge: slight unrest with broken places of different width and depth."""
    points = [(0, .5)]
    x = z.uniform(4, 10)
    while x < WIDTH - 16:
        if z.random() < .3:
            wide = z.uniform(3, 13)
            deep = z.uniform(1.6, 3.2) if z.random() < .75 else z.uniform(3.4, 5.6)
            n = max(2, int(wide / 1.8))
            points.append((x, .4))
            for i in range(1, n):
                at = x + wide * i / n + z.uniform(-.4, .4)
                points.append((at, max(.6, deep * min(1, 2.6 * min(i / n, 1 - i / n)) * z.uniform(.6, 1.1))))
            x += wide
            points.append((x, z.uniform(.2, .6)))
        else:
            points.append((x, z.uniform(.1, 1.3)))
        x += z.uniform(1.5, 7)
    return " ".join(f"{round(a, 1)},{round(b, 2)}" for a, b in points) + f" {WIDTH},0.5"


def mask(line):
    """What an outline leaves of the edge."""
    return f"<path d='M0,{EDGE} L{line} L{WIDTH},{EDGE}Z'/>"


def rubbed(line, seed):
    """Color that fades towards the edge, in spots of uneven strength, cut along the outline."""
    def blur(n, by):
        return (f"<filter id='u{n}' filterUnits='userSpaceOnUse' x='-40' y='-20' width='{WIDTH + 80}' height='{REACH + 40}'>"
                f"<feGaussianBlur stdDeviation='{by}'/></filter>")

    def stroke(width, n, opacity):
        lines = "".join(f"<path transform='translate({x},0)' d='M{line}' fill='none' stroke='#efe9dc' stroke-width='{width}'/>"
                        for x in (-WIDTH, 0, WIDTH))
        return f"<g filter='url(#u{n})' opacity='{opacity}'>{lines}</g>"

    spots = (f"<filter id='f' filterUnits='userSpaceOnUse' x='0' y='0' width='{WIDTH}' height='{REACH}'>"
             f"<feTurbulence type='fractalNoise' baseFrequency='.055 .11' numOctaves='4' seed='{seed}' stitchTiles='stitch'/>"
             "<feColorMatrix values='0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 3.4 0 0 0 -1.15'/></filter>"
             f"<mask id='n'><rect width='{WIDTH}' height='{REACH}' filter='url(#f)'/></mask>")
    return (f"<mask id='m'><g fill='#fff'>{mask(line)}<rect y='{EDGE - .05}' width='{WIDTH}' height='{REACH}'/></g></mask>"
            f"<g mask='url(#m)'><defs>{blur(1, 3.4)}{blur(2, 1.1)}{spots}</defs>"
            f"<g mask='url(#n)'>{stroke(9, 1, .75)}{stroke(3, 2, .6)}</g></g>")


def strip(content, height, bottom):
    """A whole drawing for the upper edge, turned over for the lower one."""
    if bottom:
        content = f"<g transform='translate(0,{height}) scale(1,-1)'>{content}</g>"
    return f"<svg xmlns='http://www.w3.org/2000/svg' width='{WIDTH}' height='{height}'>{content}</svg>"


def run(command, data):
    """Sends data through a program."""
    return subprocess.run(command, input=data, capture_output=True, check=True).stdout


def build(folder):
    """Writes all textures."""
    z = random.Random(SEED)
    pictures = {}
    for i, side in enumerate(("top", "bottom")):
        line = outline(z)
        for name, content, height in (("edge", mask(line), EDGE), ("wear", rubbed(line, i + 3), REACH)):
            pictures[f"{name}-{side}"] = run(["rsvg-convert", "-z", str(SCALE)], strip(content, height, i == 1).encode())
    # Fewer shades give the veins their printed look
    pictures["marble"] = run(["magick", "png:-", "-colors", "128", "-define", "png:exclude-chunks=date,time", "png:-"],
                             run(["rsvg-convert"], MARBLE.encode()))
    for name, data in pictures.items():
        with open(os.path.join(folder, name + ".png"), "wb") as file:
            file.write(data)


if __name__ == "__main__":
    build(sys.argv[1] if len(sys.argv) > 1 else RESOURCES)
