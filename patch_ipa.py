#!/usr/bin/env python3
"""Patch a decrypted iOS IPA (arm64 Mach-O) with an LC_LOAD_WEAK_DYLIB entry.

Strips the existing LC_CODE_SIGNATURE and its trailing signature bytes, writes
the new dylib load command into the zero padding between the load commands and
the first __TEXT section, and repacks Payload/*.app. Runs on Windows, macOS, Linux.
"""
import argparse
import shutil
import struct
import sys
import zipfile
from pathlib import Path

LC_SEGMENT_64 = 0x19
LC_SYMTAB = 0x2
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_CODE_SIGNATURE = 0x1D
MH_MAGIC_64 = 0xFEEDFACF


def align(x, a):
    return (x + a - 1) & ~(a - 1)


def dylib_command(path, weak=True):
    raw = path.encode("utf-8")
    size = align(len(raw) + 1, 8)
    cmd = LC_LOAD_WEAK_DYLIB if weak else 0xC
    return struct.pack("<IIIIII", cmd, 24 + size, 24, 0, 0, 0) + raw.ljust(size, b"\0")


def patch_macho(blob: bytes, dylib_path: str) -> bytes:
    blob = bytearray(blob)
    if struct.unpack_from("<I", blob, 0)[0] != MH_MAGIC_64:
        raise ValueError("expected thin 64-bit Mach-O (run on the decrypted slice)")
    cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIII", blob, 4)
    if cputype != 0x0100000C:
        raise ValueError(f"expected arm64, got cputype {cputype:#x}")

    commands_offset = 32
    cmds_end = commands_offset + sizeofcmds
    raw_cmds = []
    parsed = []
    off = commands_offset
    for i in range(ncmds):
        cmd, size = struct.unpack_from("<II", blob, off)
        raw = blob[off:off + size]
        if len(raw) != size:
            raise ValueError("truncated load command")
        raw_cmds.append(raw)
        parsed.append((cmd, size, off))
        off += size
    if off != cmds_end:
        raise ValueError("sizeofcmds mismatch")

    # Cryptid check.
    for cmd, size, lc_off in parsed:
        if cmd == 0x2C:
            cryptid = struct.unpack_from("<I", blob, lc_off + 16)[0]
            if cryptid != 0:
                raise ValueError("FairPlay encrypted (cryptid=1); decrypt first")

    # First section offset bounds how far load commands may grow.
    first_section = len(blob)
    for cmd, size, lc_off in parsed:
        if cmd == LC_SEGMENT_64:
            nsects = struct.unpack_from("<I", blob, lc_off + 64)[0]
            so = lc_off + 72
            for _ in range(nsects):
                sect_off = struct.unpack_from("<I", blob, so + 40)[0]
                if sect_off > cmds_end:
                    first_section = min(first_section, sect_off)
                so += 80

    # Strip existing code signature (command + trailing signature data).
    new_size = len(blob)
    cut = 0
    kept = []
    for cmd, size, lc_off in parsed:
        raw = bytearray(blob[lc_off:lc_off + size])
        if cmd == LC_CODE_SIGNATURE:
            dataoff, datasize = struct.unpack_from("<II", raw, 8)
            cut = datasize
            if dataoff + datasize == new_size:
                new_size = dataoff
            else:
                blob[dataoff:dataoff + datasize] = b"\0" * datasize
            continue
        kept.append(raw)

    # Adjust __LINKEDIT filesize/vmsize to match the truncated file.
    if cut:
        for raw in kept:
            if struct.unpack_from("<I", raw, 0)[0] == LC_SEGMENT_64 and raw[8:24].rstrip(b"\0") == b"__LINKEDIT":
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", raw, 24)
                filesize -= cut
                struct.pack_into("<Q", raw, 32, align(filesize, 0x1000))
                struct.pack_into("<Q", raw, 48, filesize)
                break

    # Adjust LC_SYMTAB strsize when the string table butts against the signature.
    for raw in kept:
        if struct.unpack_from("<I", raw, 0)[0] == LC_SYMTAB:
            symoff, nsyms, stroff, strsize = struct.unpack_from("<IIII", raw, 8)
            diff = stroff + strsize - new_size
            if -0x10 <= diff <= 0:
                struct.pack_into("<I", raw, 20, strsize - diff)

    # Append our dylib command; verify it fits in the zero padding.
    new_command = dylib_command(dylib_path, weak=True)
    new_ncmds = len(kept) + 1
    new_sizeofcmds = sum(len(c) for c in kept) + len(new_command)
    if commands_offset + new_sizeofcmds > first_section:
        raise ValueError("not enough zero padding between load commands and __text")
    padding_start = commands_offset + new_sizeofcmds
    if set(blob[padding_start:padding_start + 16]) != {0}:
        raise ValueError(f"target padding at {padding_start:#x} is not zeroed: {bytes(blob[padding_start:padding_start+16]).hex()}")

    out = bytearray(blob[:new_size])
    struct.pack_into("<II", out, 16, new_ncmds, new_sizeofcmds)
    pos = commands_offset
    for raw in kept:
        out[pos:pos + len(raw)] = raw
        pos += len(raw)
    out[pos:pos + len(new_command)] = new_command
    return bytes(out)


def patch_ipa(src: Path, dst: Path, dylib_path: str, dylib_file: Path | None):
    with zipfile.ZipFile(src, "r") as zin:
        names = zin.namelist()
        app = next((n for n in names if n.startswith("Payload/") and n.endswith(".app/Info.plist")), None)
        if not app:
            raise ValueError("no Payload/*.app/Info.plist in ipa")
        app_dir = app.rsplit("/", 1)[0]
        info = zin.read(app)
        # CFBundleExecutable from a binary plist is a short ASCII string after the key.
        import plistlib
        exe = plistlib.loads(info)["CFBundleExecutable"]
        bin_name = f"{app_dir}/{exe}"
        print(f"app: {app_dir}  executable: {exe}  entries: {len(names)}")

        patched = patch_macho(zin.read(bin_name), dylib_path)
        print(f"macho: {len(zin.read(bin_name))} -> {len(patched)} bytes, signature stripped")

        dst.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(dst, "w") as zout:
            for item in zin.infolist():
                if item.filename == bin_name:
                    zout.writestr(item, patched)
                else:
                    zout.writestr(item, zin.read(item.filename))
            if dylib_file and dylib_file.is_file():
                target = f"{app_dir}/Frameworks/libExodusCustom.dylib"
                if target in names:
                    raise ValueError(f"{target} already exists in ipa")
                zout.write(dylib_file, target)
                print(f"added: {target}")
            else:
                print("NOTE: Frameworks/libExodusCustom.dylib not supplied; inject with build_dylib.sh + patch_ipa.sh on macOS")
    print(f"wrote: {dst} ({dst.stat().st_size} bytes)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ipa")
    ap.add_argument("-o", "--output", required=True)
    ap.add_argument("--dylib-path", default="@executable_path/Frameworks/libExodusCustom.dylib")
    ap.add_argument("--dylib-file", type=Path)
    a = ap.parse_args()
    patch_ipa(Path(a.ipa), Path(a.output), a.dylib_path, a.dylib_file)


if __name__ == "__main__":
    main()
