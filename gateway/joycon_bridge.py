#!/usr/bin/env python3
"""Malcom's Cafe Joy-Con 网关：树莓派读 Joy-Con 原始 HID 报告，WebSocket 推给电视。

背景：这台电视（Android 6）和这台 Joy-Con（第三方）都不支持内核 hid-nintendo 驱动，
驱动在 "enable rumble" 处超时（ret=-110），因此改为 hid-generic + 用户态解析原始报告。

用法（树莓派上）：
    python3 joycon_bridge.py                 # 默认 ws://0.0.0.0:8767
    python3 joycon_bridge.py --stdout        # 同时把快照打到标准输出，便于调试
    python3 joycon_bridge.py --probe         # 逐字节打印变化，用于重新标定偏移

依赖：websockets（语音网关已装），系统需允许读写 /dev/hidraw*（见 docs/部署.md）

协议（服务端 → 客户端，JSON 文本帧，约 30Hz）：
    {"ts": 1234.5, "buttons": ["A", "ZR"], "stick": {"x": 0.0, "y": -0.82},
     "tilt": {"pitch": 12.3, "roll": -4.5}, "force": 0, "connected": true}

force 恒为 0：实测该第三方手柄的 0x30 报告里没有 Ring-Con 应变字段（见 README 的验证记录），
原装 Joy-Con 接入后在此填充即可，客户端协议不用改。
"""

from __future__ import annotations

import argparse
import asyncio
import glob
import json
import os
import select
import struct
import sys
import threading
import time

try:
    import websockets
except ImportError:  # pragma: no cover
    print("缺少依赖：pip3 install websockets", file=sys.stderr)
    raise

# 中性震动数据（握手包必须带，否则手柄不回 ACK）
RUMBLE_NEUTRAL = bytes([0x00, 0x01, 0x40, 0x40, 0x00, 0x01, 0x40, 0x40])

# 报告 0x30 的字节偏移（实测这台第三方 Joy-Con，与官方手册略有差异）
OFF_BTN_RIGHT = 3
OFF_BTN_SHARED = 4
OFF_BTN_LEFT = 5
OFF_STICK = 9          # 9=RX 10=RY 11=LX 12=LY
OFF_IMU = 13           # 13~48：3 组 IMU 采样，每组 12 字节
IMU_SAMPLES = 3

RIGHT_BUTTONS = ["Y", "X", "B", "A", "SR", "SL", "R", "ZR"]
SHARED_BUTTONS = ["MINUS", "PLUS", "RSTICK", "LSTICK", "HOME", "CAPTURE"]
LEFT_BUTTONS = ["DOWN", "UP", "RIGHT", "LEFT", "SR", "SL", "L", "ZL"]

STICK_SPAN = 110.0     # 原始值到 -1..1 的粗略跨度，用于归一化
CENTER_SAMPLES = 40    # 启动时采集的中位值样本数


def find_joycon() -> str | None:
    """在所有 hidraw 节点里找 HID_NAME 含 Joy-Con 的那个。"""
    for uevent in glob.glob("/sys/class/hidraw/hidraw*/device/uevent"):
        try:
            text = open(uevent, encoding="utf-8", errors="ignore").read()
        except OSError:
            continue
        if "Joy-Con" in text:
            node = "/dev/" + uevent.split("/")[4]
            if os.path.exists(node):
                return node
    return None


class JoyConReader(threading.Thread):
    """后台线程：打开 hidraw、握手、解析报告，把最新快照放进 self.snapshot。"""

    def __init__(self, path: str, probe: bool = False) -> None:
        super().__init__(daemon=True)
        self.path = path
        self.probe = probe
        self.snapshot: dict = {"ts": 0.0, "buttons": [], "stick": {"x": 0.0, "y": 0.0},
                               "tilt": {"pitch": 0.0, "roll": 0.0}, "force": 0,
                               "connected": False}
        self._lock = threading.Lock()
        self._fd: int | None = None
        self._center = None
        self._center_buf: list[tuple[int, int, int, int]] = []
        self._last_probe: bytes | None = None

    # ---------- 硬件 ----------
    def _open(self) -> bool:
        try:
            self._fd = os.open(self.path, os.O_RDWR | os.O_NONBLOCK)
        except OSError as exc:
            print(f"[JOYCON] 打开 {self.path} 失败：{exc}", file=sys.stderr)
            return False
        self._send(0x03, [0x30])   # 设置输入报告模式 = 全量 0x30
        time.sleep(0.05)
        self._send(0x40, [0x01])   # 启用 IMU
        print("[JOYCON] 已发送初始化指令（mode=0x30, imu=on）", file=sys.stderr)
        return True

    def _send(self, subcmd: int, args: bytes | list[int]) -> None:
        if self._fd is None:
            return
        try:
            os.write(self._fd, bytes([0x01]) + RUMBLE_NEUTRAL + bytes([subcmd]) + bytes(args))
        except OSError as exc:
            print(f"[JOYCON] 发送子命令 0x{subcmd:02x} 失败：{exc}", file=sys.stderr)

    # ---------- 解析 ----------
    def _bits(self, value: int, names: list[str]) -> list[str]:
        return [name for index, name in enumerate(names) if value & (1 << index)]

    @staticmethod
    def _deadzone(value: float, threshold: float = 0.18) -> float:
        """摇杆回中不精准，抖动区间直接归零，避免菜单自己乱跑。"""
        return 0.0 if abs(value) < threshold else value

    @staticmethod
    def _int16(data: bytes, offset: int) -> int:
        return struct.unpack_from("<h", data, offset)[0]

    def _parse(self, data: bytes) -> None:
        raw = (data[OFF_STICK], data[OFF_STICK + 1], data[OFF_STICK + 2], data[OFF_STICK + 3])
        if self._center is None:
            self._center_buf.append(raw)
            if len(self._center_buf) >= CENTER_SAMPLES:
                self._center = tuple(
                    sorted(column)[len(column) // 2] for column in zip(*self._center_buf)
                )
                print(f"[JOYCON] 摇杆中位标定完成：{self._center}", file=sys.stderr)
            return

        if self.probe:
            if self._last_probe is not None and data != self._last_probe:
                diff = [f"{i}:{self._last_probe[i]:02x}->{data[i]:02x}"
                        for i in range(min(len(data), len(self._last_probe)))
                        if data[i] != self._last_probe[i]]
                print("[PROBE] " + " ".join(diff), file=sys.stderr)
            self._last_probe = data

        buttons = (self._bits(data[OFF_BTN_RIGHT], RIGHT_BUTTONS)
                   + self._bits(data[OFF_BTN_SHARED], SHARED_BUTTONS)
                   + self._bits(data[OFF_BTN_LEFT], LEFT_BUTTONS))

        rx = self._deadzone((raw[0] - self._center[0]) / STICK_SPAN)
        ry = self._deadzone((raw[1] - self._center[1]) / STICK_SPAN)

        # 取最后一条 IMU 采样算俯仰/横滚（单位：度）
        imu_off = OFF_IMU + (IMU_SAMPLES - 1) * 12
        ax = self._int16(data, imu_off)
        ay = self._int16(data, imu_off + 2)
        az = self._int16(data, imu_off + 4)
        pitch = 57.2958 * (ax / max(1.0, ((ay * ay + az * az) ** 0.5)))
        roll = 57.2958 * (ay / max(1.0, ((ax * ax + az * az) ** 0.5)))

        with self._lock:
            self.snapshot = {
                "ts": round(time.time(), 3),
                "buttons": buttons,
                "stick": {"x": round(max(-1.0, min(1.0, rx)), 3),
                          "y": round(max(-1.0, min(1.0, ry)), 3)},
                "tilt": {"pitch": round(pitch, 1), "roll": round(roll, 1)},
                "force": 0,
                "connected": True,
            }

    # ---------- 主循环 ----------
    def run(self) -> None:
        while True:
            if not self._open():
                time.sleep(2)
                continue
            try:
                while True:
                    ready, _, _ = select.select([self._fd], [], [], 0.5)
                    if not ready:
                        continue
                    try:
                        data = os.read(self._fd, 362)
                    except BlockingIOError:
                        continue
                    except OSError:
                        raise
                    if data and data[0] == 0x30 and len(data) >= 49:
                        self._parse(data)
            except OSError as exc:
                print(f"[JOYCON] 连接中断：{exc}，2 秒后重连", file=sys.stderr)
            finally:
                with self._lock:
                    self.snapshot["connected"] = False
                if self._fd is not None:
                    try:
                        os.close(self._fd)
                    except OSError:
                        pass
                    self._fd = None
            time.sleep(2)

    def current(self) -> dict:
        with self._lock:
            return dict(self.snapshot)


async def broadcast(reader: JoyConReader, port: int, echo: bool) -> None:
    clients: set = set()

    async def handler(ws, _path=None):
        clients.add(ws)
        peer = ws.remote_address
        print(f"[JOYCON] 电视已连接：{peer}", file=sys.stderr)
        try:
            await ws.wait_closed()
        finally:
            clients.discard(ws)
            print(f"[JOYCON] 电视断开：{peer}", file=sys.stderr)

    async def pump() -> None:
        last: dict | None = None
        last_push = 0.0
        while True:
            snap = reader.current()
            now = time.time()
            changed = last is None or snap["buttons"] != last["buttons"] \
                or abs(snap["stick"]["x"] - last["stick"]["x"]) > 0.02 \
                or abs(snap["stick"]["y"] - last["stick"]["y"]) > 0.02 \
                or abs(snap["tilt"]["pitch"] - last["tilt"]["pitch"]) > 1.0 \
                or abs(snap["tilt"]["roll"] - last["tilt"]["roll"]) > 1.0 \
                or snap["connected"] != last["connected"]
            if changed or now - last_push > 0.5:
                text = json.dumps(snap, ensure_ascii=False)
                if echo:
                    print(text, flush=True)
                if clients:
                    await asyncio.gather(*(ws.send(text) for ws in list(clients)),
                                         return_exceptions=True)
                last, last_push = snap, now
            await asyncio.sleep(0.033)

    async with websockets.serve(handler, "0.0.0.0", port):
        print(f"[JOYCON] 网关就绪：ws://0.0.0.0:{port}（设备 {reader.path}）", file=sys.stderr)
        await pump()


def main() -> None:
    parser = argparse.ArgumentParser(description="Joy-Con → WebSocket 网关")
    parser.add_argument("--device", help="hidraw 路径，默认自动发现")
    parser.add_argument("--port", type=int, default=8767)
    parser.add_argument("--stdout", action="store_true", help="同时打印快照")
    parser.add_argument("--probe", action="store_true", help="逐帧打印原始报告，用于标定偏移")
    args = parser.parse_args()

    path = args.device or find_joycon()
    if not path:
        print("未找到 Joy-Con 的 hidraw 节点，请先蓝牙连接手柄", file=sys.stderr)
        raise SystemExit(1)

    reader = JoyConReader(path, probe=args.probe)
    reader.start()
    try:
        asyncio.run(broadcast(reader, args.port, args.stdout))
    except KeyboardInterrupt:
        print("\n[JOYCON] 已停止", file=sys.stderr)


if __name__ == "__main__":
    main()
