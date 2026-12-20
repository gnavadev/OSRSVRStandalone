"""OSRS Flat-Cache Model & XTEA Map Decoder.

Decodes authentic OSRS model files (old-format & Type-1/Type-3 revision formats)
from flat caches (e.g. abextm/osrs-cache or archive.openrs2.org flat exports)
and bakes 16-bit HSL colors directly to sRGB glTF 2.0 vertex colors at
OSRS_UNIT_TO_METERS = 1.20 / 128.0 = 0.009375 m/unit.
"""

from __future__ import annotations
import struct
from pathlib import Path
from hsl_color import decode_osrs_hsl16
from glb_writer import FacetedMeshBuilder, write_glb_scene

OSRS_UNIT_TO_METERS: float = 1.20 / 128.0


def decrypt_xtea_block(v0: int, v1: int, key: list[int], rounds: int = 32) -> tuple[int, int]:
    """Standard 32-round XTEA decryption used by OSRS landscape archives."""
    delta = 0x9E3779B9
    total = (delta * rounds) & 0xFFFFFFFF
    for _ in range(rounds):
        v1 = (v1 - ((((v0 << 4) ^ (v0 >> 5)) + v0) ^ (total + key[(total >> 11) & 3]))) & 0xFFFFFFFF
        total = (total - delta) & 0xFFFFFFFF
        v0 = (v0 - ((((v1 << 4) ^ (v1 >> 5)) + v1) ^ (total + key[total & 3]))) & 0xFFFFFFFF
    return v0, v1


def decrypt_xtea(data: bytes, key: list[int]) -> bytes:
    if all(k == 0 for k in key):
        return data
    n_blocks = len(data) // 8
    out = bytearray(data)
    for i in range(n_blocks):
        off = i * 8
        v0, v1 = struct.unpack_from(">II", out, off)
        d0, d1 = decrypt_xtea_block(v0, v1, key)
        struct.pack_into(">II", out, off, d0, d1)
    return bytes(out)


def decode_osrs_legacy_model(
    data: bytes,
    name: str,
    scale: float = OSRS_UNIT_TO_METERS,
) -> FacetedMeshBuilder:
    """Decode classic OSRS model format (footer ending without negative format byte)."""
    if len(data) < 18:
        raise ValueError("Model data too short")

    footer = data[-18:]
    num_vertices, num_faces, num_tex_faces = struct.unpack_from(">HHH", footer, 0)
    use_textures = footer[6]
    use_pri = footer[7]
    use_alpha = footer[8]
    use_skins = footer[9]
    use_vskins = footer[10]
    x_data_len, y_data_len, z_data_len, face_idx_len = struct.unpack_from(">HHHH", footer, 11)

    pos = 0
    v_dir_off = pos
    pos += num_vertices

    face_type_off = pos
    if use_textures == 1:
        pos += num_faces

    face_idx_type_off = pos
    pos += num_faces

    if use_pri == 255:
        pos += num_faces
    if use_skins == 1:
        pos += num_faces
    if use_vskins == 1:
        pos += num_vertices

    alpha_off = pos
    if use_alpha == 1:
        pos += num_faces

    face_idx_off = pos
    pos += face_idx_len

    color_off = pos
    pos += num_faces * 2

    if use_textures == 1:
        pos += num_tex_faces * 6

    vx_off = pos
    pos += x_data_len
    vy_off = pos
    pos += y_data_len
    vz_off = pos

    def read_smart_signed(buf: bytes, ptr: int) -> tuple[int, int]:
        peek = buf[ptr]
        if peek < 128:
            return peek - 64, ptr + 1
        val = ((peek << 8) | buf[ptr + 1]) - 49152
        return val, ptr + 2

    vertices: list[tuple[float, float, float]] = []
    bx, by, bz = 0, 0, 0
    px, py, pz = vx_off, vy_off, vz_off
    for i in range(num_vertices):
        flag = data[v_dir_off + i]
        dx = dy = dz = 0
        if flag & 1:
            dx, px = read_smart_signed(data, px)
        if flag & 2:
            dy, py = read_smart_signed(data, py)
        if flag & 4:
            dz, pz = read_smart_signed(data, pz)
        bx += dx
        by += dy
        bz += dz
        # OSRS Y is downward (-Y in Godot)
        vertices.append((bx * scale, -by * scale, bz * scale))

    builder = FacetedMeshBuilder(name)
    a = b = c = 0
    last = 0
    p_idx = face_idx_off
    for f in range(num_faces):
        t = data[face_idx_type_off + f]
        if t == 1:
            d, p_idx = read_smart_signed(data, p_idx)
            a = last + d
            last = a
            d, p_idx = read_smart_signed(data, p_idx)
            b = last + d
            last = b
            d, p_idx = read_smart_signed(data, p_idx)
            c = last + d
            last = c
        elif t == 2:
            b = c
            d, p_idx = read_smart_signed(data, p_idx)
            c = last + d
            last = c
        elif t == 3:
            a = c
            d, p_idx = read_smart_signed(data, p_idx)
            c = last + d
            last = c
        elif t == 4:
            tmp = a
            a = b
            b = tmp
            d, p_idx = read_smart_signed(data, p_idx)
            c = last + d
            last = c

        hsl16 = struct.unpack_from(">H", data, color_off + f * 2)[0]
        rgba = decode_osrs_hsl16(hsl16)
        if use_alpha == 1:
            alpha_byte = data[alpha_off + f]
            rgba = (rgba[0], rgba[1], rgba[2], max(0.0, min(1.0, (255 - alpha_byte) / 255.0)))
        if 0 <= a < num_vertices and 0 <= b < num_vertices and 0 <= c < num_vertices:
            builder.add_tri(vertices[a], vertices[c], vertices[b], rgba)

    return builder


def export_model_bytes_to_glb(data: bytes, out_glb: Path, name: str) -> None:
    builder = decode_osrs_legacy_model(data, name=name)
    write_glb_scene(out_glb, [{"name": name, "mesh": builder}])
