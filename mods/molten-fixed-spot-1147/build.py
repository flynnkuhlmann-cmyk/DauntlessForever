#!/usr/bin/env python3
# Dauntless Forever - Molten cell, fixed landing spot (1.14.7)
# Licence: AGPL-3.0-only.
"""Builds the pak from the original 1.14.7 (CL647472) cooked files, which are not included here.

  python3 build.py <folder with the original files> [output pak]

The folder needs .uasset and .uexp of: ce_molten_hearts_buff, projectile_target_modifier,
projectile_target_modifier_type, hm_b_aftershock.
"""
import hashlib, struct, sys
from pathlib import Path

DISTANCE = 300.0   # how far from the Slayer the first ball lands (100 = 1 m)
ANGLE = 180.0      # where: 0 = in front, 90 = right, 180 = behind, -90 = left
SPREAD = 450.0     # gap between balls: 2 balls = SPREAD/2, 3 balls = SPREAD/3 each

ASSET = 'Archon/Content/_shared/blueprints/cells/Buffs/ce_molten_hearts_buff'
PAK = 'zzzzzzzzzzzzzzzz_MoltenFixedSpot1147_P.pak'
ORIGINAL = {'.uasset': 'fad9130eade02ac5176c118ed18bd448675f25944d822ca316a332facb1dddf0',
            '.uexp': 'eb81aa3e91eb9d688b06f09b086868f2487cbca75ae5898573ebeb3de79eca32'}
FAR = 10000.0

# projectile_target_modifier_type: the enumerator names are not in step with their values
CLAMP_TO_SLAYER, PUSH, SPREAD_IN_LINE, TO_GROUND = (
    'projectile_target_modifier_type::NewEnumerator%d' % n for n in (12, 8, 3, 19))
# (type, amount, angle). Min and max are equal, so the game's random ranges always give the same number.
# The balls are spread while the target is far away, so the sway of the pelvis bone (where they are thrown from)
# cannot turn the line; then the target is pulled back.
MODIFIERS = [
    (CLAMP_TO_SLAYER, 0.0, 0.0),
    (PUSH, FAR, ANGLE),
    (SPREAD_IN_LINE, SPREAD, 90.0),
    (PUSH, FAR - DISTANCE, ANGLE + 180.0),
    (PUSH, SPREAD / 2, ANGLE - 90.0),   # puts ball 1 exactly on the spot, for any number of balls
    (TO_GROUND, 0.0, 0.0),
]


def fstring(b, o):
    n = struct.unpack_from('<i', b, o)[0]
    assert n > 0
    return b[o + 4:o + 3 + n].decode(), o + 4 + n


def names(u):
    """[(text, serialized entry with its hashes)], end offset"""
    count, o = struct.unpack_from('<II', u, 41)
    out = []
    for _ in range(count):
        text, end = fstring(u, o)
        out.append((text, bytes(u[o:end + 4])))
        o = end + 4
    return out, o


def patch(src):
    u = bytearray((src / 'ce_molten_hearts_buff.uasset').read_bytes())
    x = bytearray((src / 'ce_molten_hearts_buff.uexp').read_bytes())
    for ext, data in (('.uasset', u), ('.uexp', x)):
        assert hashlib.sha256(data).hexdigest() == ORIGINAL[ext], 'not the original 1.14.7 file: ' + ext
    table, name_end = names(u)
    old_count = len(table)
    index = {t: i for i, (t, _) in enumerate(table)}
    donors = {}
    for f in ('projectile_target_modifier', 'projectile_target_modifier_type', 'hm_b_aftershock'):
        donors.update(names((src / (f + '.uasset')).read_bytes())[0])
    added = b''

    def nm(text):
        nonlocal added
        if text not in index:
            index[text] = len(index)
            added += donors[text]
        return struct.pack('<II', index[text], 0)

    def full(prefix):
        return next(t for t in donors if t.startswith(prefix))

    # 1. "N random targets, 1 ball each" -> "1 target, N balls": swap the two members the spawn code fills in.
    a = nm(next(t for t in index if t.startswith('ProjectilesPerTarget_')))
    b = nm(next(t for t in index if t.startswith('MaxTargetsToConsider_')))
    ex_count, ex_at = struct.unpack_from('<II', u, 57)

    def export(i):
        pos = ex_at + i * 104
        size, off = struct.unpack_from('<qq', u, pos + 28)
        return table[struct.unpack_from('<I', u, pos + 16)[0]][0], pos, size, off - len(u)

    exports = [export(i) for i in range(ex_count)]
    n, _, size, start = exports[0]
    assert n == 'ExecuteUbergraph_ce_molten_hearts_buff'
    # a bytecode field path: count 1, name, owner
    one = struct.pack('<I', 1)
    code = bytes(x[start:start + size])
    assert code.count(one + a) == code.count(one + b) == 2
    code = (one + b).join(p.replace(one + b, one + a) for p in code.split(one + a))
    assert len(code) == size
    x[start:start + size] = code

    # 2. the class default "Target Modifiers" (empty in the original)
    def prop(name, typ, payload, extra=b''):
        return nm(name) + nm(typ) + struct.pack('<II', len(payload), 0) + extra + b'\0' + payload

    items = b''
    for kind, amount, angle in MODIFIERS:
        items += prop(full('ModifierType_'), 'ByteProperty', nm(kind), nm('projectile_target_modifier_type'))
        for field, v in (('AmountMin_', amount), ('AmountMax_', amount), ('AngleMin_', angle), ('AngleMax_', angle)):
            items += prop(full(field), 'FloatProperty', struct.pack('<f', v))
        items += nm('None')
    # the struct's guid, exactly as another asset of the same build stores it
    du, dx = ((src / ('hm_b_aftershock' + e)).read_bytes() for e in ('.uasset', '.uexp'))
    dn = {t: i for i, (t, _) in enumerate(names(du)[0])}
    key = struct.pack('<II', dn['projectile_target_modifier'], 0)
    guids = {dx[p + 8:p + 24] for p in range(len(dx) - 24)
             if dx[p:p + 8] == key and dx[p - 16:p - 8] == struct.pack('<II', dn['StructProperty'], 0)}
    assert len(guids) == 1
    inner = prop('Target Modifiers', 'StructProperty', items, nm('projectile_target_modifier') + guids.pop())
    tag = prop('Target Modifiers', 'ArrayProperty', struct.pack('<I', len(MODIFIERS)) + inner, nm('StructProperty'))
    cdo = next(i for i, e in enumerate(exports) if e[0] == 'Default__ce_molten_hearts_buff_C')
    start = exports[cdo][3]
    x[start:start] = tag

    # 3. header: new names, moved offsets
    for i, (_, pos, size, _) in enumerate(exports):
        off = struct.unpack_from('<q', u, pos + 36)[0]
        moved = len(tag) if exports[i][3] > start else 0
        struct.pack_into('<qq', u, pos + 28, size + (len(tag) if i == cdo else 0), off + len(added) + moved)
    for pos in (24, 53, 61, 69, 73, 81, 85, 89, 165, 177, 189):
        v = struct.unpack_from('<I', u, pos)[0]
        if v >= name_end:
            struct.pack_into('<I', u, pos, v + len(added))
    assert struct.unpack_from('<I', u, 117)[0] == old_count
    for pos in (41, 117):
        struct.pack_into('<I', u, pos, len(index))
    bulk = struct.unpack_from('<q', u, 169)[0]
    struct.pack_into('<q', u, 169, bulk + len(added) + len(tag))
    u[name_end:name_end] = added
    return {ASSET + '.uasset': bytes(u), ASSET + '.uexp': bytes(x)}


def pack(files):
    """Pak version 3, not compressed, not encrypted (the same kind as HammerReload1147)."""
    def s(t):
        return struct.pack('<I', len(t) + 1) + t.encode() + b'\0'

    def entry(off, d):
        return struct.pack('<QQQI', off, len(d), len(d), 0) + hashlib.sha1(d).digest() + b'\0' + struct.pack('<I', 0)

    body, rows = b'', {}
    for name, d in files.items():
        rows[name] = s(name) + entry(len(body), d)
        body += entry(0, d) + d
    index = s('../../../') + struct.pack('<I', len(files)) + b''.join(rows[n] for n in sorted(rows))
    return body + index + struct.pack('<IIQQ', 0x5A6F12E1, 3, len(body), len(index)) + hashlib.sha1(index).digest()


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).with_name(PAK)
    data = pack(patch(Path(sys.argv[1])))
    out.write_bytes(data)
    print(out, len(data), hashlib.sha256(data).hexdigest().upper())
