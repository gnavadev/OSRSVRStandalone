#!/usr/bin/env python3
"""Project Gielinor VR - Authentic OSRS Cache Extractor (Lumbridge 50_50 + Neighbors).

Extracts authentic Jagex OSRS map squares (50_50 + 49_50, 51_50, 50_49, 50_51),
standalone choppable trees & matched tree stumps, worn & ground axes/logs/coins,
animated Lumbridge NPCs, and OSRS UI skill icons/fonts from tools/osrs_extract/cache/
into private_assets/osrs/ (.gitignored), calibrated to 1.20 m/tile.
"""

from __future__ import annotations
import argparse
import json
import math
import os
import re
import shutil
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from osrsx.cache import Cache
from osrsx.pack import Pack
from osrsx.export import write_static, UNIT
from osrsx.model import ModelData
from osrsx.mapexport import (
    MAPS,
    SQUARE,
    LEVELS,
    BORDER,
    Scene,
    Sink,
    decode_terrain,
    decode_locs,
    blend_underlays,
    add_tile,
    place_loc,
    loc_model,
    write_scene_nodes,
)
from osrsx.ui import export_fonts, export_hitsplats, export_ui_sprites

TILE_SIZE_METERS: float = 1.20
OSRS_UNIT_TO_METERS: float = TILE_SIZE_METERS / 128.0

# Tile collision bitmasks consumed by res://src/sim/tile_grid.gd
FLAG_WALKABLE: int = 0
FLAG_BLOCKED_WATER: int = 1 << 0
FLAG_BLOCKED_WALL: int = 1 << 1
FLAG_BLOCKED_OBJECT: int = 1 << 2
FLAG_BRIDGE: int = 1 << 3
FLAG_INDOOR: int = 1 << 4

# Choppable OSRS tree loc IDs in Lumbridge -> (tier, stump_loc_id)
CHOPPABLE_TREE_LOCS: dict[int, tuple[str, int]] = {
    1276: ("normal", 1342),   # Tree (2x2)
    1278: ("normal", 1342),   # Tree (2x2)
    1282: ("normal", 1348),   # Dead tree (2x2)
    1286: ("normal", 1351),   # Dead tree (1x1)
    1383: ("normal", 1358),   # Dead tree (1x1)
    10820: ("oak", 1356),     # Oak tree (3x3)
    10819: ("willow", 1342),  # Willow tree (2x2)
    10829: ("willow", 1342),
    10831: ("willow", 1342),
    10833: ("willow", 1342),
    10822: ("yew", 1357),     # Yew tree (3x3)
}

ITEM_EXPORT_MAP: dict[str, int] = {
    "bronze_axe": 1351,
    "iron_axe": 1349,
    "steel_axe": 1353,
    "black_axe": 1361,
    "mithril_axe": 1355,
    "adamant_axe": 1357,
    "rune_axe": 1359,
    "dragon_axe": 6739,
    "crystal_axe": 23673,
    "bronze_pickaxe": 1265,
    "fishing_rod": 307,
    "small_fishing_net": 303,
    "fishing_bait": 313,
    "bronze_sword": 1277,
    "bronze_dagger": 1205,
    "bronze_warhammer": 1337,
    "wooden_shield": 1171,
    "shortbow": 841,
    "bronze_arrow": 882,
    "copper_ore": 436,
    "tin_ore": 438,
    "raw_shrimps": 317,
    "raw_sardine": 327,
    "raw_trout": 335,
    "logs": 1511,
    "oak_logs": 1521,
    "willow_logs": 1519,
    "teak_logs": 6333,
    "maple_logs": 1517,
    "yew_logs": 1515,
    "magic_logs": 1513,
    "redwood_logs": 19669,
    "coins": 1004,
}

RIGHT_HAND_HELD_SLUGS = {
    "bronze_axe", "iron_axe", "steel_axe", "black_axe", "mithril_axe",
    "adamant_axe", "rune_axe", "dragon_axe", "crystal_axe",
    "bronze_pickaxe", "fishing_rod", "small_fishing_net",
    "bronze_sword", "bronze_dagger", "bronze_warhammer",
}
LEFT_HAND_HELD_SLUGS = {"wooden_shield", "shortbow"}

LUMBRIDGE_NPCS: dict[str, int] = {
    "hans": 3105,
    "bob": 10619,
    "goblin": 655,
    "cow": 2790,
    "chicken": 1173,
    "man": 385,
    "woman": 1119,
    "duke_horacio": 815,
    "banker": 766,
}


def scale_model_for_vr(m: ModelData, factor: float = TILE_SIZE_METERS) -> ModelData:
    """Uniformly scale an OSRS ModelData from 1.00 m/tile to 1.20 m/tile."""
    s128 = int(round(128 * factor))
    m.scale(s128, s128, s128)
    return m


def export_items_and_held_axes(pack: Pack, out_dir: Path) -> None:
    items_dir = out_dir / "items"
    items_dir.mkdir(parents=True, exist_ok=True)

    for slug, oid in ITEM_EXPORT_MAP.items():
        o = pack.defs.obj(oid)
        if o is None:
            continue
        # 1. Ground & Satchel miniature 3D mesh (centered around origin, 1.20x calibrated)
        m_inv = pack._merged([o.model], (o.recolor_from, o.recolor_to), (o.retexture_from, o.retexture_to))
        if m_inv is not None:
            if o.resize != [128, 128, 128]:
                m_inv.scale(*o.resize)
            lo, hi = m_inv.bounds()
            cx = (lo[0] + hi[0]) // 2
            cy = hi[1]  # bottom rests on y=0 in Godot (-y is up)
            cz = (lo[2] + hi[2]) // 2
            m_inv.translate(-cx, -cy, -cz)
            scale_model_for_vr(m_inv, TILE_SIZE_METERS)
            write_static(str(items_dir / f"{slug}.glb"), [(slug, m_inv)], pack.textures)

        # 2. First-person / VR Right-Hand Worn Weapon/Tool Mesh (grip centered at origin, shaft +Y, outward -Z)
        if slug in RIGHT_HAND_HELD_SLUGS and o.male_models[0] >= 0:
            mw = pack._merged(o.male_models, (o.recolor_from, o.recolor_to), (o.retexture_from, o.retexture_to))
            if mw is not None:
                mw.translate(29, 96, 2)
                for i in range(len(mw.vx)):
                    ox, oy, oz = mw.vx[i], mw.vy[i], mw.vz[i]
                    mw.vx[i] = ox
                    mw.vy[i] = oz
                    mw.vz[i] = -oy
                scale_model_for_vr(mw, TILE_SIZE_METERS)
                write_static(str(items_dir / f"held_{slug}.glb"), [(f"held_{slug}", mw)], pack.textures)

        # 3. Left-Hand Offhand Shield & Shortbow Mesh (centered around left hand grip)
        if slug in LEFT_HAND_HELD_SLUGS and o.male_models[0] >= 0:
            mw = pack._merged(o.male_models, (o.recolor_from, o.recolor_to), (o.retexture_from, o.retexture_to))
            if mw is not None:
                lo, hi = mw.bounds()
                cx = (lo[0] + hi[0]) // 2
                cy = (lo[1] + hi[1]) // 2
                cz = (lo[2] + hi[2]) // 2
                mw.translate(-cx, -cy, -cz)
                scale_model_for_vr(mw, TILE_SIZE_METERS)
                write_static(str(items_dir / f"held_{slug}.glb"), [(f"held_{slug}", mw)], pack.textures)


def export_standalone_trees_and_stumps(pack: Pack, out_dir: Path) -> None:
    obj_dir = out_dir / "objects"
    obj_dir.mkdir(parents=True, exist_ok=True)

    needed_lids = (
        set(CHOPPABLE_TREE_LOCS.keys())
        | {st for _, st in CHOPPABLE_TREE_LOCS.values()}
        | {18491, 10943, 11360, 11390}
    )
    for lid in sorted(needed_lids):
        loc = pack.defs.loc(lid)
        if loc is None:
            continue
        m = loc_model(pack, loc, 10, 0)
        if m is None:
            continue
        scale_model_for_vr(m, TILE_SIZE_METERS)
        write_static(str(obj_dir / f"loc_{lid}.glb"), [(f"loc_{lid}", m)], pack.textures)

    # Standard aliases for JSON/tests
    aliases = {
        "tree_normal.glb": "loc_1276.glb",
        "stump_normal.glb": "loc_1342.glb",
        "tree_oak.glb": "loc_10820.glb",
        "stump_oak.glb": "loc_1356.glb",
        "tree_willow.glb": "loc_10819.glb",
        "stump_willow.glb": "loc_1342.glb",
        "bank_booth.glb": "loc_18491.glb",
        "rock_copper.glb": "loc_10943.glb",
        "rock_tin.glb": "loc_11360.glb",
        "rock_empty.glb": "loc_11390.glb",
    }
    for alias_name, src_name in aliases.items():
        src_p = obj_dir / src_name
        if src_p.exists():
            shutil.copyfile(src_p, obj_dir / alias_name)


def export_lumbridge_region(
    pack: Pack,
    region_id: int,
    strip_choppable_trees: bool,
) -> dict:
    """Export an OSRS map square .glb (at 1.0 unit = 1 tile; scaled 1.20x in Godot)
    and return full calibrated collision/height/tree metadata."""
    rx, ry = region_id >> 8, region_id & 255
    cache, defs = pack.cache, pack.defs
    size = SQUARE + 2 * BORDER
    base_x, base_y = rx * SQUARE - BORDER, ry * SQUARE - BORDER
    scene = Scene(base_x, base_y, size + 1)

    for mx in (rx - 1, rx, rx + 1):
        for my in (ry - 1, ry, ry + 1):
            gid = (mx << 8) | my
            files = cache.files(MAPS, gid) if cache.has(MAPS, gid) else {}
            terrain = files.get(0)
            if terrain is None:
                name_id = cache.archive_by_name(MAPS, f"m{mx}_{my}")
                if name_id is not None:
                    terrain = cache.file(MAPS, name_id, 0)
            if terrain:
                decode_terrain(scene, terrain, mx * SQUARE - base_x, my * SQUARE - base_y)

    for level in range(LEVELS):
        for i in range(size + 1):
            scene.heights[level][size][i] = scene.heights[level][size - 1][i]
            scene.heights[level][i][size] = scene.heights[level][i][size - 1]

    files = cache.files(MAPS, region_id)
    loc_data = files.get(1)
    if loc_data is None:
        name_id = cache.archive_by_name(MAPS, f"l{rx}_{ry}")
        if name_id is not None:
            loc_data = cache.file(MAPS, name_id, 0)
    locs = decode_locs(loc_data) if loc_data else []

    def draw_level(level: int, x: int, y: int) -> int:
        f = scene.flags
        if f[level][x][y] & 8:
            return 0
        if level > 0 and f[1][x][y] & 2:
            return level - 1
        return level

    sink = Sink()
    for level in range(LEVELS):
        blended = blend_underlays(scene, level, defs)
        for x in range(BORDER, BORDER + SQUARE):
            for y in range(BORDER, BORDER + SQUARE):
                add_tile(
                    sink,
                    f"terrain_{draw_level(level, x, y)}",
                    scene,
                    defs,
                    pack.textures,
                    level,
                    x,
                    y,
                    blended,
                    BORDER,
                    BORDER,
                )

    models: dict = {}
    interactive_trees: list[dict] = []
    tile_flags_grid = [[FLAG_WALKABLE for _ in range(SQUARE)] for _ in range(SQUARE)]

    # Base terrain flags (water, blocked tiles, bridges, indoor roofs)
    for lx in range(SQUARE):
        for ly in range(SQUARE):
            sx, sy = lx + BORDER, ly + BORDER
            f0 = scene.flags[0][sx][sy]
            f1 = scene.flags[1][sx][sy]
            ov = scene.overlays[0][sx][sy] - 1
            od = defs.overlay(ov) if ov >= 0 else None
            is_bridge = (f1 & 2) != 0
            is_water = (od is not None and od.texture == 1)
            if is_bridge:
                tile_flags_grid[lx][ly] |= FLAG_BRIDGE
            elif is_water:
                tile_flags_grid[lx][ly] |= FLAG_BLOCKED_WATER
            elif (f0 & 1) != 0:
                tile_flags_grid[lx][ly] |= FLAG_BLOCKED_WATER
            if (f0 & 4) != 0:
                tile_flags_grid[lx][ly] |= FLAG_INDOOR

    tree_seq = 1
    for lid, lx, ly, level, shape, rot in sorted(locs, key=lambda e: 0 if e[4] <= 3 else 1):
        if level >= LEVELS:
            continue
        loc = defs.loc(lid)
        x, y = lx + BORDER, ly + BORDER
        dl = draw_level(level, x, y)

        # Strip interactive choppable trees from static objects_0 on core 50_50!
        if strip_choppable_trees and dl == 0 and shape in (10, 11) and lid in CHOPPABLE_TREE_LOCS:
            tier, stump_lid = CHOPPABLE_TREE_LOCS[lid]
            sx_t = loc.size_x if rot not in (1, 3) else loc.size_y
            sy_t = loc.size_y if rot not in (1, 3) else loc.size_x
            H0 = scene.heights[0]
            x0, x1 = (sx_t >> 1) + x, min(scene.size, ((sx_t + 1) >> 1) + x)
            y0, y1 = (sy_t >> 1) + y, min(scene.size, ((sy_t + 1) >> 1) + y)
            ch = (H0[x1][y1] + H0[x0][y1] + H0[x0][y0] + H0[x1][y0]) >> 2

            wx = (lx + sx_t * 0.5) * TILE_SIZE_METERS
            wy = (-ch * UNIT) * TILE_SIZE_METERS
            wz = -(ly + sy_t * 0.5) * TILE_SIZE_METERS

            center_tile_x = min(SQUARE - 1, lx + (sx_t // 2))
            center_tile_y = min(SQUARE - 1, ly + (sy_t // 2))

            for bx in range(lx, min(SQUARE, lx + sx_t)):
                for by in range(ly, min(SQUARE, ly + sy_t)):
                    tile_flags_grid[bx][by] |= FLAG_BLOCKED_OBJECT

            interactive_trees.append(
                {
                    "id": f"lum_{tier}_{tree_seq:02d}",
                    "loc_id": lid,
                    "stump_loc_id": stump_lid,
                    "tier": tier,
                    "display_name": loc.name or "Tree",
                    "tile": [center_tile_x, center_tile_y],
                    "sw_tile": [lx, ly],
                    "footprint": [sx_t, sy_t],
                    "rotation": rot,
                    "world_pos": [round(wx, 4), round(wy, 4), round(wz, 4)],
                    "osrs_tile": [rx * SQUARE + center_tile_x, ry * SQUARE + center_tile_y],
                    "intact_mesh": f"res://private_assets/osrs/objects/loc_{lid}.glb",
                    "stump_mesh": f"res://private_assets/osrs/objects/loc_{stump_lid}.glb",
                }
            )
            tree_seq += 1
            continue

        # Mark solid centrepiece objects on ground plane
        if dl == 0 and loc is not None and loc.clip_type != 0:
            is_door_or_gate = any(
                a and any(w in a.lower() for w in ("open", "close", "climb", "pass"))
                for a in (loc.actions or [])
            )
            if shape in (10, 11) and not is_door_or_gate:
                sx_o = loc.size_x if rot not in (1, 3) else loc.size_y
                sy_o = loc.size_y if rot not in (1, 3) else loc.size_x
                for bx in range(lx, min(SQUARE, lx + sx_o)):
                    for by in range(ly, min(SQUARE, ly + sy_o)):
                        if (tile_flags_grid[bx][by] & FLAG_BRIDGE) == 0:
                            tile_flags_grid[bx][by] |= FLAG_BLOCKED_OBJECT

        place_loc(pack, models, scene, lid, x, y, level, shape, rot, BORDER, BORDER, dl)

    g, level_nodes = write_scene_nodes(pack, sink, models)
    kids = [g.node(f"level_{dl}", children=nodes) for dl, nodes in sorted(level_nodes.items())]
    root = g.node(f"region_{rx}_{ry}", children=kids)
    g.add_root(root)
    rel = f"maps/{rx}_{ry}.glb"
    g.write(pack._path(rel))

    if not strip_choppable_trees:
        return {"region_key": f"{rx}_{ry}", "file": rel}

    # Build calibrated 1.20 m/tile corner heights for all 4 levels
    heights_by_plane = [
        [
            [
                round((-scene.heights[lvl][gx + BORDER][gy + BORDER] * UNIT) * TILE_SIZE_METERS, 4)
                for gy in range(SQUARE + 1)
            ]
            for gx in range(SQUARE + 1)
        ]
        for lvl in range(LEVELS)
    ]

    # Authentic OSRS Lumbridge Castle Courtyard spawn: (3222, 3218) -> local (22, 18)
    spawn_tile = [22, 18]
    sh = 0.25 * (
        heights_by_plane[0][22][18]
        + heights_by_plane[0][23][18]
        + heights_by_plane[0][23][19]
        + heights_by_plane[0][22][19]
    )
    spawn_world = [
        round((spawn_tile[0] + 0.5) * TILE_SIZE_METERS, 4),
        round(sh, 4),
        round(-(spawn_tile[1] + 0.5) * TILE_SIZE_METERS, 4),
    ]

    meta = {
        "region_id": region_id,
        "region_key": f"{rx}_{ry}",
        "grid_size": SQUARE,
        "tile_size_meters": TILE_SIZE_METERS,
        "osrs_unit_to_meters": OSRS_UNIT_TO_METERS,
        "osrs_world_origin": [rx * SQUARE, ry * SQUARE],
        "z_sign": -1,
        "spawn_tile": spawn_tile,
        "spawn_world_pos": spawn_world,
        "spawn_yaw_deg": -90.0,
        "neighbor_regions": [
            {"key": "49_50", "offset_tiles": [-64, 0]},
            {"key": "51_50", "offset_tiles": [64, 0]},
            {"key": "50_49", "offset_tiles": [0, -64]},
            {"key": "50_51", "offset_tiles": [0, 64]},
        ],
        "stair_interactables": [
            {"tile": [4, 7], "name": "South Castle Spiral Staircase"},
            {"tile": [4, 29], "name": "North Castle Spiral Staircase"},
        ],
        "npcs": [
            {"slug": "hans", "name": "Hans", "tile": [21, 21], "plane": 0, "patrol_radius": 4},
            {"slug": "man", "name": "Man", "tile": [24, 16], "plane": 0, "patrol_radius": 3},
            {"slug": "woman", "name": "Woman", "tile": [14, 45], "plane": 0, "patrol_radius": 2},
            {"slug": "bob", "name": "Bob", "tile": [30, 4], "plane": 0, "patrol_radius": 1},
            {"slug": "duke_horacio", "name": "Duke Horacio", "tile": [10, 20], "plane": 1, "patrol_radius": 2},
            {"slug": "banker", "name": "Banker", "tile": [7, 21], "plane": 2, "patrol_radius": 0},
            {"slug": "goblin", "name": "Goblin", "tile": [46, 26], "plane": 0, "patrol_radius": 3},
            {"slug": "goblin", "name": "Goblin", "tile": [48, 32], "plane": 0, "patrol_radius": 3},
            {"slug": "chicken", "name": "Chicken", "tile": [37, 48], "plane": 0, "patrol_radius": 2},
            {"slug": "cow", "name": "Cow", "tile": [55, 48], "plane": 0, "patrol_radius": 3},
        ],
        "trees": interactive_trees,
        "corner_heights": heights_by_plane[0],
        "heights_by_plane": heights_by_plane,
        "tile_flags": tile_flags_grid,
    }
    with (Path(pack.out) / "maps" / f"{rx}_{ry}.json").open("w", encoding="utf-8") as f:
        json.dump(meta, f)
    print(f"[osrs_extract] Region {rx}_{ry}: {len(interactive_trees)} interactive real OSRS trees extracted.")
    return meta


def sync_godot_class_cache(project_root: Path) -> None:
    entries = []
    for gd in sorted(project_root.rglob("*.gd")):
        if ".godot" in gd.parts or "tools" in gd.parts:
            continue
        txt = gd.read_text(encoding="utf-8")
        m_cls = re.search(r"^class_name\s+([A-Za-z0-9_]+)", txt, re.M)
        if not m_cls:
            continue
        m_ext = re.search(r"^extends\s+([A-Za-z0-9_]+)", txt, re.M)
        base = m_ext.group(1) if m_ext else "RefCounted"
        is_tool = "true" if re.search(r"^@tool\b", txt, re.M) else "false"
        rel = "res://" + gd.relative_to(project_root).as_posix()
        entries.append((m_cls.group(1), base, is_tool, rel))
    entries.sort(key=lambda x: x[0])
    godot_dir = project_root / ".godot"
    godot_dir.mkdir(exist_ok=True)
    blocks = [
        "{\n"
        f"\"base\": &\"{base}\",\n"
        f"\"class\": &\"{cls_name}\",\n"
        "\"icon\": \"\",\n"
        "\"is_abstract\": false,\n"
        f"\"is_tool\": {is_tool},\n"
        "\"language\": &\"GDScript\",\n"
        f"\"path\": \"{rel}\"\n"
        "}"
        for cls_name, base, is_tool, rel in entries
    ]
    (godot_dir / "global_script_class_cache.cfg").write_text(
        "list=[" + ", ".join(blocks) + "]\n", encoding="utf-8"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Extract real OSRS Lumbridge + Woodcutting assets")
    parser.add_argument("--project-root", type=Path, default=HERE.parent.parent)
    parser.add_argument("--cache-dir", type=Path, default=HERE / "cache")
    args = parser.parse_args()

    project_root: Path = args.project_root.resolve()
    cache_dir: Path = args.cache_dir.resolve()
    out_dir: Path = project_root / "private_assets" / "osrs"

    if not cache_dir.is_dir():
        sys.exit(f"Missing OSRS cache at {cache_dir}; run fetch_cache.py first.")

    t0 = time.time()
    rev_file = cache_dir / "REVISION"
    rev = int(rev_file.read_text().strip()) if rev_file.exists() else 243

    xteas = {}
    keys_file = cache_dir / "keys.json"
    if keys_file.exists():
        raw = json.loads(keys_file.read_text())
        if isinstance(raw, list):
            for e in raw:
                xteas[int(e.get("group", e.get("archive", e.get("mapsquare", 0))))] = e.get("key", e.get("keys"))

    out_dir.mkdir(parents=True, exist_ok=True)
    cache = Cache(str(cache_dir), xteas)
    pack = Pack(cache, str(out_dir), rev)

    print(f"[osrs_extract] Decoding live OSRS cache (revision {rev})...")
    export_items_and_held_axes(pack, out_dir)
    export_standalone_trees_and_stumps(pack, out_dir)

    # Export authentic OSRS base player character model with idle/walk/run animations
    from osrsx.anim import seq_frames
    from osrsx.export import write_skinned
    from osrsx.pack import DEFAULT_KITS, PLAYER_CORE
    skel, _ = pack.player_skeleton()
    rig = pack._player_rig()
    body_meshes = []
    for part, k in enumerate(DEFAULT_KITS):
        kit = pack.defs.idk(k)
        m = pack._merged(kit.models, (kit.recolor_from, kit.recolor_to), (kit.retexture_from, kit.retexture_to))
        if m:
            body_meshes.append((f"body_{part}", m))
    p_clips = []
    for cname, sid in PLAYER_CORE.items():
        s = pack.defs.seq(sid)
        if s and not s.skeletal and s.frame_ids:
            fr = seq_frames(s, pack.anims)
            if fr:
                p_clips.append((cname, rig, fr, True))
    write_skinned(pack._path("player", "player_base.glb"), body_meshes, skel, p_clips, pack.textures)
    print(f"[osrs_extract] Exported player/player_base.glb ({len(body_meshes)} parts, {len(p_clips)} clips)")

    # Extract core Lumbridge 50_50 (stripping choppable trees so runtime TreeNodes swap cleanly!)
    export_lumbridge_region(pack, (50 << 8) | 50, strip_choppable_trees=True)

    # Extract 4 surrounding horizon map squares so Lumbridge has full 360-degree OSRS vistas!
    for nrx, nry in ((49, 50), (51, 50), (50, 49), (50, 51)):
        export_lumbridge_region(pack, (nrx << 8) | nry, strip_choppable_trees=False)

    # Extract animated Lumbridge NPCs
    for slug_name, nid in LUMBRIDGE_NPCS.items():
        pack.npc(nid, slug_name, max_clips=6)

    # Extract OSRS UI fonts, hitsplats, and skill icons
    export_fonts(pack)
    export_hitsplats(pack)
    export_ui_sprites(pack)
    pack.save_manifest()

    sync_godot_class_cache(project_root)
    print(f"[osrs_extract] Complete in {time.time() - t0:.1f}s -> {out_dir}")


if __name__ == "__main__":
    main()
