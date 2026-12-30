#!/usr/bin/env python3
"""Extract entitlements.plist from an arm64 Mach-O's DER entitlements blob."""
import plistlib
import struct
import sys
from pathlib import Path


def tlv(data, pos):
    tag = data[pos]
    length = data[pos + 1]
    pos += 2
    if length & 0x80:
        n = length & 0x7F
        length = int.from_bytes(data[pos:pos + n], "big")
        pos += n
    return tag, data[pos:pos + length], pos + length


def decode_value(tag, body):
    if tag == 0x0C:
        return body.decode("utf-8")
    if tag == 0x01:
        return body != b"\x00"
    if tag == 0x02:
        return int.from_bytes(body, "big")
    if tag == 0x30:  # SEQUENCE -> array
        pos = 0
        items = []
        while pos < len(body):
            t, v, pos = tlv(body, pos)
            items.append(decode_value(t, v))
        return items
    return body.hex()


def find_der(blob):
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags = struct.unpack_from("<IIIIIII", blob, 0)
    if magic != 0xFEEDFACF:
        raise ValueError("expected thin 64-bit Mach-O")
    off = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", blob, off)
        if cmd == 0x1D:
            dataoff, datasize = struct.unpack_from("<II", blob, off + 8)
            sig = blob[dataoff:dataoff + datasize]
            if struct.unpack_from(">I", sig, 0)[0] == 0xFADE0CC0:
                nslots = struct.unpack_from(">I", sig, 8)[0]
                for i in range(nslots):
                    typ, slot_off = struct.unpack_from(">II", sig, 12 + 8 * i)
                    if typ == 7:
                        sm, sl = struct.unpack_from(">II", sig, slot_off)
                        if sm == 0xFADE7172:
                            return sig[slot_off + 8:slot_off + sl]
                        if sm == 0xFADE7171:
                            return sig[slot_off + 8:slot_off + sl]
        off += size
    return None


def parse_der(der):
    outer_tag, outer, _ = tlv(der, 0)
    result = {}
    pos = 0
    while pos < len(outer):
        tag, body, pos = tlv(outer, pos)
        if not (tag & 0x80 and (tag & 0x60) == 0x20):
            continue
        j = 0
        while j < len(body):
            _, seq, j = tlv(body, j)
            k = 0
            while k < len(seq):
                _, key, k = tlv(seq, k)
                vt, val, k = tlv(seq, k)
                result[key.decode("utf-8")] = decode_value(vt, val)
    return result


def main():
    blob = Path(sys.argv[1]).read_bytes()
    der = find_der(blob)
    if not der:
        raise SystemExit("no DER entitlements found")
    ent = parse_der(der)
    out = Path(sys.argv[2])
    out.write_bytes(plistlib.dumps(ent, fmt=plistlib.FMT_XML))
    print(f"wrote {out}: {len(ent)} keys, team={ent.get('com.apple.developer.team-identifier')}, appid={ent.get('application-identifier')}")


if __name__ == "__main__":
    main()
