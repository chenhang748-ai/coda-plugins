#!/usr/bin/env python3
"""往 Mach-O 可执行文件里追加一条 LC_LOAD_DYLIB。

等价于 insert_dylib 的最小实现，不依赖第三方包。只处理 arm64 的
thin Mach-O（iOS 主程序都是这种）。

原理：Mach-O 的 header + load commands 后面到第一个 section 的
文件偏移之间通常有一大段空白（页对齐留下的 slack），把新命令写在
sizeofcmds 之后即可，不需要搬动任何数据。
"""

import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
LC_LOAD_DYLIB = 0x0C
LC_ID_DYLIB = 0x0D

HEADER_SIZE = 32
DYLIB_COMMAND_SIZE = 24


def align8(value: int) -> int:
    return (value + 7) & ~7


def iter_commands(data: bytearray, ncmds: int):
    offset = HEADER_SIZE
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, offset)
        if cmdsize < 8:
            raise ValueError("load command 长度异常")
        yield offset, cmd, cmdsize
        offset += cmdsize


def first_section_offset(data: bytearray, ncmds: int) -> int:
    """返回所有 section 里最小的文件偏移，也就是 load commands 的可用上界。"""
    result = len(data)
    for offset, cmd, cmdsize in iter_commands(data, ncmds):
        if cmd != LC_SEGMENT_64:
            continue
        nsects = struct.unpack_from("<I", data, offset + 64)[0]
        sections = offset + 72
        for index in range(nsects):
            section = sections + index * 80
            size = struct.unpack_from("<Q", data, section + 40)[0]
            file_offset = struct.unpack_from("<I", data, section + 48)[0]
            if size > 0 and 0 < file_offset < result:
                result = file_offset
    return result


def existing_dylibs(data: bytearray, ncmds: int):
    names = []
    for offset, cmd, cmdsize in iter_commands(data, ncmds):
        if cmd not in (LC_LOAD_DYLIB, LC_ID_DYLIB):
            continue
        name_offset = struct.unpack_from("<I", data, offset + 8)[0]
        start = offset + name_offset
        end = offset + cmdsize
        names.append(bytes(data[start:end]).split(b"\x00", 1)[0].decode("utf-8", "ignore"))
    return names


def add_load_command_bytes(data: bytearray, dylib: str) -> bool:
    """就地给 data 里的 Mach-O 追加 LC_LOAD_DYLIB，已存在则返回 False。"""
    magic, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<IiiIIIII", data, 0)
    if magic != MH_MAGIC_64:
        raise SystemExit("不是 64 位 Mach-O")

    if dylib in existing_dylibs(data, ncmds):
        return False

    name = dylib.encode("utf-8") + b"\x00"
    cmdsize = align8(DYLIB_COMMAND_SIZE + len(name))
    command = struct.pack("<IIIIII", LC_LOAD_DYLIB, cmdsize, DYLIB_COMMAND_SIZE, 2, 0x10000, 0x10000)
    command += name
    command += b"\x00" * (cmdsize - len(command))

    end = HEADER_SIZE + sizeofcmds
    limit = first_section_offset(data, ncmds)
    if end + cmdsize > limit:
        raise SystemExit(f"load commands 后面只剩 {limit - end} 字节，放不下 {cmdsize} 字节的新命令")

    data[end:end + cmdsize] = command
    struct.pack_into("<II", data, 16, ncmds + 1, sizeofcmds + cmdsize)
    return True


def add_load_command(path: str, dylib: str) -> bool:
    with open(path, "rb") as handle:
        data = bytearray(handle.read())

    added = add_load_command_bytes(data, dylib)
    if not added:
        print(f"[skip] 已存在 {dylib}")
        return False

    with open(path, "wb") as handle:
        handle.write(data)
    print(f"[ok] {path} += {dylib}")
    return True


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("用法: add_load_command.py <Mach-O> <@executable_path/...dylib>")
    add_load_command(sys.argv[1], sys.argv[2])
