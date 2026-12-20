"""OSRS 16-Bit Packed HSL Color Decoder & Encoder.

OSRS packs face colors into a 16-bit integer:
  - Bits 10..15 (6 bits): Hue (0..63)
  - Bits  7..9  (3 bits): Saturation (0..7)
  - Bits  0..6  (7 bits): Lightness (0..127)
"""

from __future__ import annotations
import colorsys


def decode_osrs_hsl16(hsl16: int, gamma: float = 0.85) -> tuple[float, float, float, float]:
    """Decode a 16-bit OSRS packed HSL value into sRGB float4 via bi-hexcone HSL->RGB."""
    hsl16 &= 0xFFFF
    hue_6 = (hsl16 >> 10) & 0x3F
    sat_3 = (hsl16 >> 7) & 0x07
    lit_7 = hsl16 & 0x7F

    h = (hue_6 / 64.0) + 0.0078125
    if h >= 1.0:
        h -= 1.0
    s = sat_3 / 8.0
    l = lit_7 / 128.0

    # Bi-hexcone HSL -> RGB
    c = (1.0 - abs(2.0 * l - 1.0)) * s
    h6 = h * 6.0
    x = c * (1.0 - abs((h6 % 2.0) - 1.0))
    m = l - c * 0.5

    if h6 < 1.0:
        r1, g1, b1 = c, x, 0.0
    elif h6 < 2.0:
        r1, g1, b1 = x, c, 0.0
    elif h6 < 3.0:
        r1, g1, b1 = 0.0, c, x
    elif h6 < 4.0:
        r1, g1, b1 = 0.0, x, c
    elif h6 < 5.0:
        r1, g1, b1 = x, 0.0, c
    else:
        r1, g1, b1 = c, 0.0, x

    r = max(0.0, min(1.0, (r1 + m) ** gamma))
    g = max(0.0, min(1.0, (g1 + m) ** gamma))
    b = max(0.0, min(1.0, (b1 + m) ** gamma))
    return (r, g, b, 1.0)


def encode_rgb_to_osrs_hsl16(r: float, g: float, b: float) -> int:
    """Quantize normalized RGB [0..1] into OSRS's 16-bit packed HSL integer."""
    r = max(0.0, min(1.0, r))
    g = max(0.0, min(1.0, g))
    b = max(0.0, min(1.0, b))
    # colorsys uses HLS order
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    hue_6 = max(0, min(63, int(round(h * 63.0)) % 64))
    sat_3 = max(0, min(7, int(round(s * 7.0))))
    lit_7 = max(0, min(127, int(round(l * 127.0))))
    return (hue_6 << 10) | (sat_3 << 7) | lit_7


def osrs_rgb(r: float, g: float, b: float, alpha: float = 1.0) -> tuple[float, float, float, float]:
    """Round-trip RGB through OSRS's 16-bit HSL quantization and decode to sRGB."""
    hsl16 = encode_rgb_to_osrs_hsl16(r, g, b)
    dr, dg, db, _ = decode_osrs_hsl16(hsl16, gamma=0.95)
    return (dr, dg, db, alpha)
