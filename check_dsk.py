#!/usr/bin/env python3
"""Validate CPC DSK disk image structure for TRSDOS boot.

Verifies make_dsk.py output matches the boot_cpc.asm read logic:
  - Extended DSK header ("EXTENDED CPC DSK File", CPCEMU layout), 40 tracks, 1 side
  - Track-Info blocks with valid signature and track numbers
  - boot sector at T0S0 == build/boot_cpc.bin (padded to 512)
  - SYSRES sectors (T0S1.., 9/track, S1-S9) reconstruct boot_sysres.bin
    in the exact sequential order boot_cpc.asm reads them
"""
import sys

SECS_PER_TRACK = 9
SEC_SIZE = 512
LOGICAL_SECS_PER_CYL = 18   # 3 granules x 6 sectors


def track_size(d, t):
    return d[0x34 + t] * 256


def get_sector(d, track, sec_1based):
    base = 256
    for t in range(track):
        base += track_size(d, t)
    ns = d[base + 0x15]
    for i in range(ns):
        r = d[base + 0x18 + i * 8 + 2]
        if r == sec_1based:
            return d[base + 256 + i * SEC_SIZE: base + 256 + i * SEC_SIZE + SEC_SIZE]
    return None


def get_logical(d, cyl, lsec):
    """Read the first 256 bytes of a logical LS-DOS sector at (cyl, lsec).

    The DSK mirrors each 256-byte logical sector into a 512-byte physical
    sector: n = (cyl-20)*18 + lsec, track 20 + n//9, sector (n%9 + 1).
    """
    n = (cyl - 20) * LOGICAL_SECS_PER_CYL + lsec
    sec = get_sector(d, 20 + n // SECS_PER_TRACK, (n % SECS_PER_TRACK) + 1)
    return None if sec is None else sec[:256]


def load_bin(path):
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return None


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "trsdos_cpc.dsk"
    d = open(path, "rb").read()
    ok = True

    def ck(cond, msg):
        nonlocal ok
        if not cond:
            print(f"FAIL: {msg}")
            ok = False
        else:
            print(f"  ok: {msg}")

    # Extended DSK magic (34 bytes) and disk-information fields
    ck(d[0:34] == b'EXTENDED CPC DSK File\x0d\x0aDisk-Info\x0d\x0a',
       "Extended DSK magic (EXTENDED CPC DSK File)")
    ck(d[0x30] == 40, f"Tracks = {d[0x30]} (expect 40)")
    ck(d[0x31] == 1, f"Sides = {d[0x31]} (expect 1)")

    # Track-Info blocks: signature, track/side numbers, size-table consistency
    base = 256
    tinfo_ok = True
    for t in range(40):
        if (d[base:base + 13] != b'Track-Info\x0d\x0a\x00' or d[base + 0x10] != t
                or d[base + 0x11] != 0 or d[base + 0x14] != 2):
            tinfo_ok = False
        ns = d[base + 0x15]
        if track_size(d, t) != 256 + ns * SEC_SIZE:
            tinfo_ok = False
        base += track_size(d, t)
    ck(tinfo_ok and base == len(d), "Track-Info blocks valid (signature, track no., N=2, sizes)")

    # Boot sector at T0S0 matches boot_cpc.bin
    boot = load_bin("build/boot_cpc.bin")
    if boot is not None:
        ck(len(boot) <= SEC_SIZE, f"boot_cpc.bin size {len(boot)} <= 512")
        b0 = get_sector(d, 0, 0)
        ck(b0 is not None and b0[:len(boot)] == boot,
           f"T0S0 == build/boot_cpc.bin ({len(boot)} bytes)")
    else:
        ck(False, "build/boot_cpc.bin missing (run make first)")

    # SYSRES sectors in boot read order
    sysres = load_bin("build/sysres/boot_sysres.bin")
    if sysres is not None:
        nsec = (len(sysres) + SEC_SIZE - 1) // SEC_SIZE
        buf = bytearray()
        t, e = 0, 1
        for _ in range(nsec):
            sec = get_sector(d, t, e)
            if sec is None:
                break
            buf += sec
            e += 1
            if e > SECS_PER_TRACK:
                e, t = 1, t + 1
        ck(len(buf) == nsec * SEC_SIZE,
           f"Read {len(buf)} bytes across {len(buf)//SEC_SIZE} SYSRES sectors (expect {nsec})")
        ck(bytes(buf[:len(sysres)]) == sysres,
           "Sequential SYSRES read (boot_cpc order) matches boot_sysres.bin")
    else:
        ck(False, "build/sysres/boot_sysres.bin missing (run make first)")

    # ---- LS-DOS on-disk directory (logical mirror, dir cyl 20) ----
    gat = get_logical(d, 20, 0)
    if gat is not None:
        ck(gat[0xCC] == 17, f"LS-DOS GAT env sectors/track = {gat[0xCC]} (expect 17)")
        ck(gat[0xCD] == 0x00, f"LS-DOS GAT env heads = {gat[0xCD]} (single-sided)")
        ck(gat[0xD0:0xD8] == b"TRSDOS1 ", f"LS-DOS GAT disk name = {gat[0xD0:0xD8]}")

        hit = get_logical(d, 20, 1)
        if hit is not None:
            ck(hit[0] == 0x8D, f"LS-DOS HIT[0] = 0x{hit[0]:02X} (HELLO/CMD hash = 0x8D)")
            ck(hit[1] == 0xF8, f"LS-DOS HIT[1] = 0x{hit[1]:02X} (TRSMARK/CMD hash = 0xF8)")
            ck(hit[2] == 0xF7, f"LS-DOS HIT[2] = 0x{hit[2]:02X} (HELLO/ASM hash = 0xF7)")
            ck(hit[3] == 0x82, f"LS-DOS HIT[3] = 0x{hit[3]:02X} (TRSMARK/ASM hash = 0x82)")

    # Dir record for HELLO/CMD at logical slot 0 (dir cyl lsec 2)
    drec = get_logical(d, 20, 2)
    if drec is not None:
        r = drec[:32]
        ck(r[0] == 0x10, f"LS-DOS HELLO/CMD dir attrs = 0x{r[0]:02X} (assigned=0x10)")
        ck(r[5:13] == b"HELLO   " and r[13:16] == b"CMD",
           f"LS-DOS HELLO/CMD dir name/ext = {r[5:13]}/{r[13:16]}")
        ck(r[22] == 21 and (r[23] & 0x1F) == 0,
           f"LS-DOS HELLO/CMD extent cyl21 gran0 (alloc=0x{r[23]:02X})")

    # HELLO/CMD granule-0 data: logical cyl 21, lsec 0..5
    hello = load_bin("build/hello.cmd")
    if hello is not None:
        raw = bytearray()
        for lsec in range(6):
            raw += get_logical(d, 21, lsec)
        ck(bytes(raw[:len(hello)]) == hello,
           f"LS-DOS HELLO/CMD granule-0 data (cyl21 S0-5) matches hello.cmd ({len(hello)} bytes)")

    # TRSMARK/ASM granule-0 data: logical cyl 24, lsec 0..5 (first 1536 bytes)
    tsm_asm = load_bin("trsmark.asm")
    if tsm_asm is not None:
        raw = bytearray()
        for lsec in range(6):
            raw += get_logical(d, 24, lsec)
        expect = tsm_asm[:min(len(tsm_asm), 1536)]
        ck(bytes(raw[:len(expect)]) == expect,
           f"LS-DOS TRSMARK/ASM granule-0 data (cyl24 S0-5) matches first {len(expect)} bytes of trsmark.asm")

    # TRSMARK/ASM complete: sector i lives at cyl 24 + i//18, lsec i%18
    # (3 granules x 6 sectors per cylinder, granules laid out in order)
    if tsm_asm is not None:
        nsec = (len(tsm_asm) + 255) // 256
        raw = bytearray()
        for i in range(nsec):
            raw += get_logical(d, 24 + i // LOGICAL_SECS_PER_CYL, i % LOGICAL_SECS_PER_CYL) or b''
        ck(bytes(raw[:len(tsm_asm)]) == tsm_asm,
           f"LS-DOS TRSMARK/ASM complete ({len(tsm_asm)} bytes, {nsec} sectors from cyl 24) matches trsmark.asm")

    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
