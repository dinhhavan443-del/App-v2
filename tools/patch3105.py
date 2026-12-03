#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
patch3105.py - công cụ giải mã / soi / đóng gói lại file .3105 (3105 PatchPackage v9)

Định dạng gói:
    "3105PATCH\\0"  (10 byte)
    binary plist: {schemaVersion, packageID, isPasswordProtected,
                   publicContentKey(32B), keyFingerprint(32B), encryptedPayload}
    encryptedPayload = AES-256-GCM combined = nonce(12) | ciphertext | tag(16)
    AAD  = "3105PATCH/v{schemaVersion}/payload/{packageID}"
    key  = publicContentKey
    keyFingerprint = SHA256(publicContentKey)

Nội dung giải mã: binary plist {project:{...rules...}, replacementDigests}

Dùng:
    python3 patch3105.py info    Goi.3105
    python3 patch3105.py extract Goi.3105 outdir/
    python3 patch3105.py diff    A.3105 B.3105
    python3 patch3105.py pack    --name "Neck X" --author me \\
        --bundle com.dts.freefireth \\
        --path "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.XXX~3D" \\
        --file assetindexer.bin -o MyPatch.3105
    python3 patch3105.py apply   Goi.3105 <container_path>   # ghi file vào container game
"""
import sys, os, struct, plistlib, hashlib, uuid, datetime, argparse

MAGIC = b"3105PATCH\x00"


# ---------- crypto (pure python AES-GCM nếu không có cryptography) ----------

def _aesgcm():
    try:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        return AESGCM
    except Exception:
        return None


def decrypt_package(raw: bytes):
    assert raw.startswith(MAGIC), "không phải gói .3105"
    env = plistlib.loads(raw[len(MAGIC):])
    ver = env["schemaVersion"]
    pid = env["packageID"]
    key = env["publicContentKey"]
    payload = env["encryptedPayload"]
    aad = f"3105PATCH/v{ver}/payload/{pid}".encode()

    AESGCM = _aesgcm()
    if AESGCM:
        pt = AESGCM(key).decrypt(payload[:12], payload[12:], aad)
    else:  # fallback: cần pycryptodome
        from Crypto.Cipher import AES
        ct, tag = payload[12:-16], payload[-16:]
        c = AES.new(key, AES.MODE_GCM, nonce=payload[:12])
        c.update(aad)
        pt = c.decrypt_and_verify(ct, tag)

    assert hashlib.sha256(key).digest() == env["keyFingerprint"], "keyFingerprint không khớp"
    inner = plistlib.loads(pt)
    return env, inner


def encrypt_package(project, digests, version=9, pid=None):
    pid = pid or str(uuid.uuid4()).upper()
    key = os.urandom(32)
    inner = {"project": project, "replacementDigests": digests}
    plain = plistlib.dumps(inner, fmt=plistlib.FMT_BINARY)

    AESGCM = _aesgcm()
    aad = f"3105PATCH/v{version}/payload/{pid}".encode()
    nonce = os.urandom(12)
    if AESGCM:
        combined = nonce + AESGCM(key).encrypt(nonce, plain, aad)
    else:
        from Crypto.Cipher import AES
        nonce = os.urandom(12)
        c = AES.new(key, AES.MODE_GCM, nonce=nonce)
        c.update(aad)
        ct, tag = c.encrypt_and_digest(plain)
        combined = nonce + ct + tag

    env = {
        "schemaVersion": version,
        "packageID": pid,
        "isPasswordProtected": False,
        "publicContentKey": key,
        "keyFingerprint": hashlib.sha256(key).digest(),
        "encryptedPayload": combined,
    }
    return MAGIC + plistlib.dumps(env, fmt=plistlib.FMT_BINARY)


# ---------- unity bundle (UnityFS) ----------

def unity_extract(data: bytes, outdir: str):
    """Tách file serialized (CAB-...) ra khỏi UnityFS bundle."""
    import lz4.block
    p = 8
    ver = struct.unpack(">I", data[p:p + 4])[0]; p += 4

    def cstr(p):
        e = data.index(b"\0", p)
        return data[p:e].decode(), e + 1

    uver, p = cstr(p)
    urev, p = cstr(p)
    size = struct.unpack(">q", data[p:p + 8])[0]; p += 8
    cinfo, ucinfo, flags = struct.unpack(">III", data[p:p + 12]); p += 12
    comp = flags & 0x3F
    at_end = bool(flags & 0x80)

    if at_end:
        raw = data[len(data) - cinfo:]
        data_start, data_end = p, len(data) - cinfo
    else:
        # blocksInfo nằm ngay sau header (có thể có 1 khối 16-byte hash ở trước)
        raw = data[p:p + cinfo]
        data_start, data_end = p + cinfo, len(data)

    bi = raw if comp == 0 else lz4.block.decompress(raw, uncompressed_size=ucinfo)
    q = 16
    nblk = struct.unpack(">I", bi[q:q + 4])[0]; q += 4
    blocks = []
    for _ in range(nblk):
        u, c, f = struct.unpack(">IIH", bi[q:q + 10]); q += 10
        blocks.append((u, c, f))
    nnode = struct.unpack(">I", bi[q:q + 4])[0]; q += 4
    nodes = []
    for _ in range(nnode):
        off, sz, fl = struct.unpack(">qqI", bi[q:q + 20]); q += 20
        e = bi.index(b"\0", q); name = bi[q:e].decode(); q = e + 1
        nodes.append((off, sz, fl, name))

    pos = data_start
    buf = bytearray()
    for u, c, f in blocks:
        chunk = data[pos:pos + c]; pos += c
        cf = f & 0x3F
        buf += chunk if cf == 0 else lz4.block.decompress(chunk, uncompressed_size=u)

    os.makedirs(outdir, exist_ok=True)
    out = []
    for off, sz, fl, name in nodes:
        path = os.path.join(outdir, name)
        open(path, "wb").write(bytes(buf[off:off + sz]))
        out.append(path)
    return {"unity": uver, "revision": urev, "nodes": [n[3] for n in nodes], "files": out}


def native_versions(data: bytes):
    try:
        return data[0x12:0x24].split(b"\0")[0].decode()
    except Exception:
        return "?"


# ---------- lệnh ----------

def cmd_info(args):
    raw = open(args.package, "rb").read()
    env, inner = decrypt_package(raw)
    proj = inner["project"]
    print(f"file        : {args.package} ({len(raw)} B)")
    print(f"packageID   : {env['packageID']}")
    print(f"schema      : v{env['schemaVersion']}  password={env['isPasswordProtected']}")
    print(f"name        : {proj.get('name')}   author: {proj.get('author')}")
    print(f"updated     : {proj.get('updatedAt')}")
    print(f"bundleIDs   : {', '.join(proj.get('bundleIdentifiers') or [])}")
    for r in proj.get("rules") or []:
        d = r.get("replacementData") or b""
        print(f"\n  rule {r.get('id')}")
        print(f"    op      : {r.get('operation')}")
        print(f"    bundle  : {r.get('bundleID')}")
        print(f"    path    : {r.get('relativePath')}")
        print(f"    size    : {len(d)} B  sha256={hashlib.sha256(d).hexdigest()[:16]}")
        if d[:7] == b"UnityFS":
            print(f"    bundle  : UnityFS (Unity {native_versions(d)})")
        print(f"    digest  : {inner.get('replacementDigests', {}).get(r.get('id'), b'')[:8].hex()}")


def cmd_extract(args):
    raw = open(args.package, "rb").read()
    env, inner = decrypt_package(raw)
    os.makedirs(args.outdir, exist_ok=True)
    for r in inner["project"].get("rules") or []:
        d = r["replacementData"]
        name = os.path.basename(r["relativePath"])
        path = os.path.join(args.outdir, name)
        open(path, "wb").write(d)
        print(f"ghi {path} ({len(d)} B)")
        if d[:7] == b"UnityFS":
            info = unity_extract(d, os.path.join(args.outdir, "unity_" + name[:16]))
            print(f"  unity {info['unity']} {info['revision']} → {info['files']}")


def cmd_diff(args):
    a_raw = open(args.a, "rb").read()
    b_raw = open(args.b, "rb").read()
    ea, ia = decrypt_package(a_raw)
    eb, ib = decrypt_package(b_raw)
    ra = ia["project"]["rules"][0]["replacementData"]
    rb = ib["project"]["rules"][0]["replacementData"]
    print(f"A: {ia['project'].get('name')} | {ia['project'].get('author')} | {len(ra)} B | {ra[:24]!r}")
    print(f"B: {ib['project'].get('name')} | {ib['project'].get('author')} | {len(rb)} B | {rb[:24]!r}")
    if len(ra) != len(rb):
        print("kích thước khác nhau → bundle khác cấu trúc")
    diffs = [i for i in range(min(len(ra), len(rb))) if ra[i] != rb[i]]
    print(f"số byte khác: {len(diffs)}")
    rng = []
    for i in diffs:
        if rng and i - rng[-1][1] <= 8:
            rng[-1][1] = i
        else:
            rng.append([i, i])
    for s, e in rng:
        seg_a, seg_b = ra[s:e + 1], rb[s:e + 1]
        print(f"\n @ {hex(s)}  ({e - s + 1} B)")
        print(f"   A {seg_a.hex()}")
        print(f"   B {seg_b.hex()}")
        print(f"   A txt {seg_a!r}")
        print(f"   B txt {seg_b!r}")
        fa = [round(struct.unpack('<f', seg_a[k:k + 4])[0], 4) for k in range(0, len(seg_a) - 3, 4)]
        fb = [round(struct.unpack('<f', seg_b[k:k + 4])[0], 4) for k in range(0, len(seg_b) - 3, 4)]
        print(f"   A f32 {fa}")
        print(f"   B f32 {fb}")


def cmd_pack(args):
    data = open(args.file, "rb").read()
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M:%S.%f")
    rule_id = str(uuid.uuid4()).upper()
    project = {
        "id": str(uuid.uuid4()).upper(),
        "name": args.name,
        "author": args.author,
        "isPrivate": False,
        "createdAt": now,
        "updatedAt": now,
        "bundleIdentifiers": [args.bundle],
        "appGroupIdentifiers": [],
        "systemAppGroupIdentifiers": [],
        "settings": [],
        "directories": [{
            "id": str(uuid.uuid4()).upper(),
            "containerKind": "application",
            "bundleID": args.bundle,
            "relativePath": os.path.dirname(args.path),
        }],
        "rules": [{
            "id": rule_id,
            "operation": "replace",
            "containerKind": "application",
            "bundleID": args.bundle,
            "relativePath": args.path,
            "replacementFilename": os.path.basename(args.path),
            "replacementData": data,
        }],
    }
    digests = {rule_id: hashlib.sha256(data).digest()}
    pkg = encrypt_package(project, digests)
    open(args.output, "wb").write(pkg)
    print(f"đóng gói xong: {args.output} ({len(pkg)} B)")
    print(f"  bundle {args.bundle}")
    print(f"  path   {args.path}")


def cmd_apply(args):
    raw = open(args.package, "rb").read()
    env, inner = decrypt_package(raw)
    container = args.container
    n = 0
    for r in inner["project"].get("rules") or []:
        dest = os.path.join(container, r["relativePath"])
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        if os.path.exists(dest):
            bak = dest + ".bak"
            if not os.path.exists(bak):
                open(bak, "wb").write(open(dest, "rb").read())
                print(f"backup → {bak}")
        open(dest, "wb").write(r["replacementData"])
        print(f"ghi {dest} ({len(r['replacementData'])} B)")
        n += 1
    print(f"xong {n} file")


def main():
    ap = argparse.ArgumentParser(description="Giải mã / soi / đóng gói file .3105")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("info"); p.add_argument("package"); p.set_defaults(fn=cmd_info)
    p = sub.add_parser("extract"); p.add_argument("package"); p.add_argument("outdir"); p.set_defaults(fn=cmd_extract)
    p = sub.add_parser("diff"); p.add_argument("a"); p.add_argument("b"); p.set_defaults(fn=cmd_diff)
    p = sub.add_parser("pack")
    p.add_argument("--name", required=True); p.add_argument("--author", default="me")
    p.add_argument("--bundle", required=True); p.add_argument("--path", required=True)
    p.add_argument("--file", required=True); p.add_argument("-o", "--output", required=True)
    p.set_defaults(fn=cmd_pack)
    p = sub.add_parser("apply"); p.add_argument("package"); p.add_argument("container"); p.set_defaults(fn=cmd_apply)

    a = ap.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
