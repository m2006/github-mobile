#!/usr/bin/env python3
"""Opaque 1024 icon: dark field and teal ripples. No third-party artwork."""
import struct
import zlib

W = H = 1024


def blend(base, color, alpha):
    if alpha <= 0:
        return base
    if alpha >= 1:
        return color
    return tuple(int(base[i] * (1 - alpha) + color[i] * alpha) for i in range(3))


def smooth(distance):
    if distance <= 0:
        return 1.0
    if distance >= 1.4:
        return 0.0
    t = 1 - distance / 1.4
    return t * t * (3 - 2 * t)


def pixel(x, y):
    cx, cy = W * 0.5, H * 0.5
    dx, dy = x + 0.5 - cx, y + 0.5 - cy
    dist = (dx * dx + dy * dy) ** 0.5
    vx, vy = x / W - 0.5, y / H - 0.42
    vig = max(0.0, 1 - (vx * vx * 1.3 + vy * vy * 1.5))
    base = (9 + int(16 * vig), 12 + int(22 * vig), 20 + int(30 * vig))
    color = base
    rings = (0.13, 0.22, 0.31, 0.40)
    for index, fraction in enumerate(rings):
        radius = fraction * W
        stroke = 16 - index * 1.5
        coverage = smooth(abs(dist - radius) - stroke / 2)
        alpha = coverage * (0.92 - index * 0.16)
        color = blend(color, (70, 224, 196), alpha)
    color = blend(color, (244, 252, 250), smooth(dist - 0.045 * W))
    return color


def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def main():
    raw = bytearray()
    for y in range(H):
        raw.append(0)
        for x in range(W):
            raw.extend(pixel(x, y))
    ihdr = struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    path = "GitHubMobile/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
    with open(path, "wb") as handle:
        handle.write(png)
    print(path, len(png))


if __name__ == "__main__":
    main()
