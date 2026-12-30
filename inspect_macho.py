#!/usr/bin/env python3
"""Inspect a Mach-O slice: header, load commands, cryptid, dylibs, segments."""
import struct
import sys
from pathlib import Path

LC_REQ_DYLD = 0x80000000
LC_SEGMENT_64 = 0x19
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_CODE_SIGNATURE = 0x1D
LC_ENCRYPTION_INFO_64 = 0x2C
LC_BUILD_VERSION = 0x32
LC_MAIN = 0x80000028

CMDS = {
    LC_SEGMENT_64: "LC_SEGMENT_64",
    LC_LOAD_DYLIB: "LC_LOAD_DYLIB",
    LC_LOAD_WEAK_DYLIB: "LC_LOAD_WEAK_DYLIB",
    LC_REEXPORT_DYLIB: "LC_REEXPORT_DYLIB",
    LC_CODE_SIGNATURE: "LC_CODE_SIGNATURE",
    LC_ENCRYPTION_INFO_64: "LC_ENCRYPTION_INFO_64",
    LC_BUILD_VERSION: "LC_BUILD_VERSION",
    LC_MAIN: "LC_MAIN",
}

FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABFFE
MH_MAGIC_64 = 0xFEEDFACF
MH_CIGAM_64 = 0xCEFAEDFE


def slices(data):
    magic = struct.unpack_from(">I", data, 0)[0]
    if magic in (FAT_MAGIC, FAT_MAGIC_64):
        nfat = struct.unpack_from(">I", data, 4)[0]
        wide = magic == FAT_MAGIC_64
        for i in range(nfat):
            off = 8 + i * (32 if wide else 20)
            if wide:
                cputype, cpusubtype, offset, size, align = struct.unpack_from(">IIQQI", data, off)
            else:
                cputype, cpusubtype, offset, size, align = struct.unpack_from(">IIIII", data, off)
            yield (cputype, cpusubtype), data[offset:offset + size]
    else:
        yield None, data


def inspect(label, blob):
    magic = struct.unpack_from("<I", blob, 0)[0]
    if magic != MH_MAGIC_64:
        print(f"{label}: unexpected magic {magic:#x}")
        return
    cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIII", blob, 4)
    print(f"\n=== {label} ===")
    print(f"cputype={cputype:#x} cpusubtype={cpusubtype:#x} filetype={filetype} "
          f"ncmds={ncmds} sizeofcmds={sizeofcmds} flags={flags:#x}")
    off = 32
    for i in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", blob, off)
        name = CMDS.get(cmd, f"0x{cmd:#x}")
        extra = ""
        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB):
            noff = struct.unpack_from("<I", blob, off + 8)[0]
            path = blob[off + noff:off + cmdsize].split(b"\0", 1)[0].decode("utf-8", "replace")
            extra = f" -> {path}"
        elif cmd == LC_SEGMENT_64:
            segname = blob[off + 8:off + 24].split(b"\0", 1)[0].decode("utf-8", "replace")
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", blob, off + 24)
            nsects = struct.unpack_from("<I", blob, off + 64)[0]
            extra = f" {segname} vmaddr={vmaddr:#x} vmsize={vmsize:#x} fileoff={fileoff:#x} filesize={filesize:#x} nsects={nsects}"
        elif cmd == LC_ENCRYPTION_INFO_64:
            crypoff, cryptsize, cryptid = struct.unpack_from("<III", blob, off + 8)
            extra = f" cryptoff={crypoff:#x} cryptsize={cryptsize:#x} cryptid={cryptid}"
        elif cmd == LC_CODE_SIGNATURE:
            dataoff, datasize = struct.unpack_from("<II", blob, off + 8)
            extra = f" dataoff={dataoff:#x} datasize={datasize:#x}"
        elif cmd == LC_BUILD_VERSION:
            platform, minos, sdk, ntools = struct.unpack_from("<IIII", blob, off + 8)
            extra = f" platform={platform} minos={minos:#x} sdk={sdk:#x} ntools={ntools}"
        print(f"  [{i:3d}] {name:24s} cmdsize={cmdsize:5d}{extra}")
        off += cmdsize
    print(f"header end={off} (32+sizeofcmds={32 + sizeofcmds})")


def main():
    path = Path(sys.argv[1])
    data = path.read_bytes()
    for cpu, blob in slices(data):
        label = f"{path.name}" + (f" cpu={cpu[0]:#x}/{cpu[1]:#x}" if cpu else "")
        inspect(label, blob)


if __name__ == "__main__":
    main()
