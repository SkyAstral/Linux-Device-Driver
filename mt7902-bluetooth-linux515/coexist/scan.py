#!/usr/bin/python3
import ctypes
import socket
import struct
import sys
from pathlib import Path


def command(channel, index, opcode, payload=b""):
    # 管理通道的命令头依次为操作码、控制器编号和数据长度。
    channel.sendall(struct.pack("<HHH", opcode, index, len(payload)) + payload)
    while True:
        data = channel.recv(4096)
        event, device, size = struct.unpack_from("<HHH", data)
        if device != index or event not in (1, 2) or data[6:8] != struct.pack("<H", opcode):
            continue
        if data[8] or event != 1:
            sys.exit(f"蓝牙管理命令失败，状态 {data[8]}")
        return data[9:]


def read_scan(channel, index):
    data = command(channel, index, 0x004b)
    values = {}
    while data:
        key, size = struct.unpack_from("<HB", data)
        values[key] = int.from_bytes(data[3:3 + size], "little")
        data = data[3 + size:]
    return values[13], values[14]


def main():
    # 仅调整本机 MT7902 的后台扫描，每单位 0.625 毫秒。
    name = sys.argv[1]
    path = Path("/sys/class/bluetooth") / name / "device"
    if (path / "driver").resolve().name != "btusb_mt7902":
        sys.exit("蓝牙驱动不匹配")
    index = int(name[3:])
    with socket.socket(socket.AF_BLUETOOTH, socket.SOCK_RAW, socket.BTPROTO_HCI) as channel:
        channel.settimeout(4)
        address = struct.pack("HHH", socket.AF_BLUETOOTH, 0xffff, 3)
        if ctypes.CDLL(None).bind(channel.fileno(), address, len(address)) != 0:
            sys.exit("无法绑定蓝牙管理通道")
        print("原扫描参数", read_scan(channel, index))
        target = (1600, 8)
        payload = struct.pack("<HBHHBH", 13, 2, target[0], 14, 2, target[1])
        command(channel, index, 0x004c, payload)
        actual = read_scan(channel, index)
        print("当前扫描参数", actual)
        if actual != target:
            sys.exit("扫描参数回读失败")


if __name__ == "__main__":
    main()

