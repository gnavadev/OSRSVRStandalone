"""Zero-dependency binary glTF 2.0 (.glb) writer with flat-shaded OSRS vertex colors."""

from __future__ import annotations
import json
import math
import struct
from pathlib import Path

Vec3 = tuple[float, float, float]
Color4 = tuple[float, float, float, float]


def _sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def _normalize(v: Vec3) -> Vec3:
    length = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if length < 1e-8:
        return (0.0, 1.0, 0.0)
    return (v[0] / length, v[1] / length, v[2] / length)


def _rot_y(v: Vec3, angle_rad: float) -> Vec3:
    c = math.cos(angle_rad)
    s = math.sin(angle_rad)
    return (v[0] * c + v[2] * s, v[1], -v[0] * s + v[2] * c)


class FacetedMeshBuilder:
    """Builds unindexed/indexed faceted low-poly geometry with baked sRGB vertex colors."""

    def __init__(self, name: str, alpha_blend: bool = False) -> None:
        self.name = name
        self.alpha_blend = alpha_blend
        self.positions: list[Vec3] = []
        self.normals: list[Vec3] = []
        self.colors: list[Color4] = []

    def is_empty(self) -> bool:
        return len(self.positions) == 0

    def add_tri(self, p0: Vec3, p1: Vec3, p2: Vec3, color: Color4) -> None:
        n = _normalize(_cross(_sub(p1, p0), _sub(p2, p0)))
        self.positions.extend((p0, p1, p2))
        self.normals.extend((n, n, n))
        self.colors.extend((color, color, color))

    def add_quad(self, p0: Vec3, p1: Vec3, p2: Vec3, p3: Vec3, color: Color4) -> None:
        """Counter-clockwise quad p0 -> p1 -> p2 -> p3."""
        self.add_tri(p0, p1, p2, color)
        self.add_tri(p0, p2, p3, color)

    def add_box(
        self,
        center: Vec3,
        size: Vec3,
        color: Color4,
        yaw_rad: float = 0.0,
        top_color: Color4 | None = None,
    ) -> None:
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        cx, cy, cz = center

        def pt(lx: float, ly: float, lz: float) -> Vec3:
            rx, ry, rz = _rot_y((lx, ly, lz), yaw_rad) if yaw_rad != 0.0 else (lx, ly, lz)
            return (cx + rx, cy + ry, cz + rz)

        # 8 corners
        c000 = pt(-hx, -hy, -hz)
        c100 = pt(hx, -hy, -hz)
        c101 = pt(hx, -hy, hz)
        c001 = pt(-hx, -hy, hz)
        c010 = pt(-hx, hy, -hz)
        c110 = pt(hx, hy, -hz)
        c111 = pt(hx, hy, hz)
        c011 = pt(-hx, hy, hz)

        tc = top_color if top_color is not None else color
        # +Z front
        self.add_quad(c001, c101, c111, c011, color)
        # -Z back
        self.add_quad(c100, c000, c010, c110, color)
        # +X right
        self.add_quad(c101, c100, c110, c111, color)
        # -X left
        self.add_quad(c000, c001, c011, c010, color)
        # +Y top
        self.add_quad(c011, c111, c110, c010, tc)
        # -Y bottom
        self.add_quad(c000, c100, c101, c001, color)

    def add_tapered_cylinder(
        self,
        base_center: Vec3,
        height: float,
        radius_bottom: float,
        radius_top: float,
        sides: int,
        color: Color4,
        cap_color: Color4 | None = None,
        tilt_x: float = 0.0,
        tilt_z: float = 0.0,
    ) -> None:
        bx, by, bz = base_center
        tx, ty, tz = bx + tilt_x, by + height, bz + tilt_z
        cc = cap_color if cap_color is not None else color

        bot_ring: list[Vec3] = []
        top_ring: list[Vec3] = []
        for i in range(sides):
            a = (2.0 * math.pi * i) / sides
            ca, sa = math.cos(a), math.sin(a)
            bot_ring.append((bx + ca * radius_bottom, by, bz + sa * radius_bottom))
            top_ring.append((tx + ca * radius_top, ty, tz + sa * radius_top))

        for i in range(sides):
            nxt = (i + 1) % sides
            # Side quad (CCW from outside: angle increases CW when viewed from +Y, wait:
            # x = cos(a), z = sin(a): at a=0 -> (+R, 0), a=pi/2 -> (0, +R).
            # From outside (+X,+Z), bot[nxt] -> bot[i] -> top[i] -> top[nxt] points outward!)
            self.add_quad(bot_ring[nxt], bot_ring[i], top_ring[i], top_ring[nxt], color)
            if radius_top > 1e-4:
                self.add_tri((tx, ty, tz), top_ring[nxt], top_ring[i], cc)
            if radius_bottom > 1e-4:
                self.add_tri((bx, by, bz), bot_ring[i], bot_ring[nxt], color)

    def add_cone(
        self,
        base_center: Vec3,
        height: float,
        radius: float,
        sides: int,
        color: Color4,
    ) -> None:
        bx, by, bz = base_center
        apex = (bx, by + height, bz)
        ring: list[Vec3] = []
        for i in range(sides):
            a = (2.0 * math.pi * i) / sides
            ring.append((bx + math.cos(a) * radius, by, bz + math.sin(a) * radius))
        for i in range(sides):
            nxt = (i + 1) % sides
            self.add_tri(ring[nxt], ring[i], apex, color)
            self.add_tri((bx, by, bz), ring[i], ring[nxt], color)

    def add_foliage_cluster(
        self,
        center: Vec3,
        rx: float,
        ry: float,
        rz: float,
        colors: list[Color4],
        segs_lat: int = 4,
        segs_lon: int = 7,
        wobble_seed: int = 1,
    ) -> None:
        """Low-poly faceted OSRS-style foliage canopy dome/cluster."""
        cx, cy, cz = center

        def ring_pt(lat_idx: int, lon_idx: int) -> Vec3:
            phi = math.pi * (lat_idx / segs_lat)  # 0 (top) .. pi (bottom)
            theta = 2.0 * math.pi * (lon_idx / segs_lon)
            # Deterministic organic facet wobble
            wob = 1.0 + 0.11 * math.sin((lat_idx * 7 + lon_idx * 13 + wobble_seed * 5) * 1.37)
            if lat_idx == 0 or lat_idx == segs_lat:
                wob = 1.0
            sp = math.sin(phi)
            x = cx + rx * wob * sp * math.cos(theta)
            y = cy + ry * math.cos(phi)
            z = cz + rz * wob * sp * math.sin(theta)
            return (x, y, z)

        top_pole = (cx, cy + ry, cz)
        bot_pole = (cx, cy - ry * 0.65, cz)

        for lat in range(segs_lat):
            for lon in range(segs_lon):
                nxt_lon = (lon + 1) % segs_lon
                col = colors[(lat + lon + wobble_seed) % len(colors)]
                if lat == 0:
                    p1 = ring_pt(1, lon)
                    p2 = ring_pt(1, nxt_lon)
                    self.add_tri(top_pole, p2, p1, col)
                elif lat == segs_lat - 1:
                    p0 = ring_pt(lat, lon)
                    p1 = ring_pt(lat, nxt_lon)
                    self.add_tri(p0, p1, bot_pole, col)
                else:
                    p00 = ring_pt(lat, lon)
                    p01 = ring_pt(lat, nxt_lon)
                    p11 = ring_pt(lat + 1, nxt_lon)
                    p10 = ring_pt(lat + 1, lon)
                    self.add_quad(p00, p01, p11, p10, col)


def write_glb_scene(
    output_path: Path,
    nodes_spec: list[dict],
) -> None:
    """Write a hierarchy of FacetedMeshBuilder nodes into a binary glTF 2.0 .glb file.

    Each item in nodes_spec:
      {
        "name": str,
        "mesh": Optional[FacetedMeshBuilder],
        "children": Optional[list[int]],
        "translation": Optional[tuple[float, float, float]],
      }
    """
    output_path.parent.mkdir(parents=True, exist_ok=True)

    bin_chunks: list[bytes] = []
    buffer_views: list[dict] = []
    accessors: list[dict] = []
    meshes: list[dict] = []
    materials: list[dict] = [
        {
            "name": "OSRSVertexOpaque",
            "pbrMetallicRoughness": {
                "baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 1.0,
            },
            "doubleSided": False,
        },
        {
            "name": "OSRSVertexAlpha",
            "pbrMetallicRoughness": {
                "baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.85,
            },
            "alphaMode": "BLEND",
            "doubleSided": True,
        },
    ]

    byte_offset = 0

    def append_buffer_view(raw: bytes, target: int) -> int:
        nonlocal byte_offset
        pad = (4 - (len(raw) % 4)) % 4
        padded = raw + (b"\x00" * pad)
        bv_idx = len(buffer_views)
        buffer_views.append(
            {
                "buffer": 0,
                "byteOffset": byte_offset,
                "byteLength": len(raw),
                "target": target,
            }
        )
        bin_chunks.append(padded)
        byte_offset += len(padded)
        return bv_idx

    gltf_nodes: list[dict] = []
    has_parent: set[int] = set()
    for spec in nodes_spec:
        for ch in spec.get("children", []):
            has_parent.add(ch)

    for spec in nodes_spec:
        node_obj: dict = {"name": spec["name"]}
        if "translation" in spec and spec["translation"] is not None:
            node_obj["translation"] = list(spec["translation"])
        if "children" in spec and spec["children"]:
            node_obj["children"] = list(spec["children"])

        builder: FacetedMeshBuilder | None = spec.get("mesh")
        if builder is not None and not builder.is_empty():
            v_count = len(builder.positions)
            min_p = [
                min(p[0] for p in builder.positions),
                min(p[1] for p in builder.positions),
                min(p[2] for p in builder.positions),
            ]
            max_p = [
                max(p[0] for p in builder.positions),
                max(p[1] for p in builder.positions),
                max(p[2] for p in builder.positions),
            ]

            pos_bytes = b"".join(struct.pack("<3f", *p) for p in builder.positions)
            nrm_bytes = b"".join(struct.pack("<3f", *n) for n in builder.normals)
            col_bytes = b"".join(struct.pack("<4f", *c) for c in builder.colors)

            pos_bv = append_buffer_view(pos_bytes, 34962)
            nrm_bv = append_buffer_view(nrm_bytes, 34962)
            col_bv = append_buffer_view(col_bytes, 34962)

            pos_acc = len(accessors)
            accessors.append(
                {
                    "bufferView": pos_bv,
                    "componentType": 5126,
                    "count": v_count,
                    "type": "VEC3",
                    "min": min_p,
                    "max": max_p,
                }
            )
            nrm_acc = len(accessors)
            accessors.append(
                {
                    "bufferView": nrm_bv,
                    "componentType": 5126,
                    "count": v_count,
                    "type": "VEC3",
                }
            )
            col_acc = len(accessors)
            accessors.append(
                {
                    "bufferView": col_bv,
                    "componentType": 5126,
                    "count": v_count,
                    "type": "VEC4",
                }
            )

            mesh_idx = len(meshes)
            meshes.append(
                {
                    "name": builder.name,
                    "primitives": [
                        {
                            "attributes": {
                                "POSITION": pos_acc,
                                "NORMAL": nrm_acc,
                                "COLOR_0": col_acc,
                            },
                            "material": 1 if builder.alpha_blend else 0,
                            "mode": 4,
                        }
                    ],
                }
            )
            node_obj["mesh"] = mesh_idx

        gltf_nodes.append(node_obj)

    root_indices = [i for i in range(len(gltf_nodes)) if i not in has_parent]

    gltf_dict = {
        "asset": {"version": "2.0", "generator": "Project Gielinor VR osrs_extract"},
        "scene": 0,
        "scenes": [{"name": "Scene", "nodes": root_indices}],
        "nodes": gltf_nodes,
        "meshes": meshes,
        "materials": materials,
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": byte_offset}],
    }

    json_bytes = json.dumps(gltf_dict, separators=(",", ":")).encode("utf-8")
    json_pad = (4 - (len(json_bytes) % 4)) % 4
    json_chunk_data = json_bytes + (b" " * json_pad)

    bin_chunk_data = b"".join(bin_chunks)
    total_length = 12 + 8 + len(json_chunk_data) + 8 + len(bin_chunk_data)

    header = struct.pack("<III", 0x46546C67, 2, total_length)
    json_header = struct.pack("<II", len(json_chunk_data), 0x4E4F534A)
    bin_header = struct.pack("<II", len(bin_chunk_data), 0x004E4942)

    with output_path.open("wb") as f:
        f.write(header)
        f.write(json_header)
        f.write(json_chunk_data)
        f.write(bin_header)
        f.write(bin_chunk_data)
