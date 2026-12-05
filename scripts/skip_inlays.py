#!/usr/bin/env python3
"""Writes the skip keys' inlays, one VectorDrawable per offered length, in the hand of the
delivered pw_inlay_back_15 and pw_inlay_forward_30: the same arrows, and numerals drawn with the
same pen. The 1, 3, 5 and 0 are taken from those two inlays; the 4 and 6 are drawn to match.

    python3 scripts/skip_inlays.py app/src/main/res/drawable
"""
import sys

# Each digit's strokes in the inlays' 28-unit viewport, with x relative to the digit's centre.
DIGITS = {
    "0": "M{0} 14.7 C{-4.7} 14.7 {-4.7} 23.8 {0} 23.8 C{4.7} 23.8 {4.7} 14.7 {0} 14.7 Z",
    "1": "M{-1.95} 16.7 L{0.05} 15.1 V23.5 M{-2.25} 23.5 H{2.25}",
    "3": "M{-3.4} 16 C{1.7} 12.7 {4.5} 17.6 {-0.5} 19 C{5.3} 18.9 {2.9} 25.6 {-3.7} 22.9",
    "4": "M{1.7} 23.6 V15.1 C{0.2} 16.9 {-2.0} 19.3 {-3.6} 20.7 H{3.7}",
    "5": "M{2.8} 15.3 H{-2.6} L{-3.0} 19 C{4.2} 16.2 {4.5} 25.2 {-3.2} 23.2",
    "6": "M{2.9} 15.2 C{-1.6} 14.3 {-4.3} 18.6 {-3.6} 21.6 C{-3.0} 24.6 {3.6} 24.6 {3.6} 21.0 C{3.6} 17.6 {-2.2} 17.4 {-3.5} 20.6",
}

# The arrows, and where each side's two numerals stand, as the delivered inlays place 15 and 30.
# The last value is where a narrow leading 1 stands, so it keeps the gap a wide digit would.
SIDES = {
    "back": ("M23.5 12.7 C22.4 6.6 14.8 4.2 6 6.1 M10.7 2.3 L5.6 6.1 L10.5 9.4", 11.45, 20.0, 11.45),
    "forward": ("M4.5 12.7 C5.6 6.6 13.2 4.2 22 6.1 M17.3 2.3 L22.4 6.1 L17.5 9.4", 8.8, 19.2, 10.4),
}

# The lengths Settings offers, in seconds. Keep in step with SkipLength in core/skip/SkipLength.kt;
# a missing inlay fails the build, because skipInlay names each one.
LENGTHS = (5, 10, 15, 30, 45, 60)

TEMPLATE = """<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="28dp" android:height="28dp"
    android:viewportWidth="28" android:viewportHeight="28">
    <path android:strokeColor="#30251E" android:strokeWidth="1.6" android:strokeLineJoin="round" android:strokeLineCap="round"
        android:pathData="{path}"/>
</vector>
"""


def digit(d: str, centre: float) -> str:
    out, i, s = [], 0, DIGITS[d]
    while i < len(s):
        if s[i] == "{":
            j = s.index("}", i)
            out.append(f"{float(s[i + 1:j]) + centre:.4g}")
            i = j + 1
        else:
            out.append(s[i])
            i += 1
    return "".join(out)


def path(side: str, seconds: int) -> str:
    arrow, left, right, one = SIDES[side]
    numeral = str(seconds)
    if len(numeral) == 1:
        return f"{arrow} {digit(numeral, (left + right) / 2)}"
    first = one if numeral[0] == "1" else left
    return f"{arrow} {digit(numeral[0], first)} {digit(numeral[1], right)}"


def main(out_dir: str) -> None:
    for side in SIDES:
        for seconds in LENGTHS:
            with open(f"{out_dir}/pw_inlay_{side}_{seconds}.xml", "w") as f:
                f.write(TEMPLATE.format(path=path(side, seconds)))


if __name__ == "__main__":
    main(sys.argv[1])
