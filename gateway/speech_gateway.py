#!/usr/bin/env python3
"""Malcom's Cafe 语音网关（树莓派 4B + 领夹麦）。

链路：领夹麦 → ALSA(arecord) → Vosk 离线识别 → WebSocket 推文本 → 电视游戏自动选品

协议（与 scripts/autoload/speech_service.gd 对应）：
1. 电视启动后广播 UDP 8766：DONGDONG_CAFE_DISCOVER
2. 网关回：DONGDONG_CAFE_GATEWAY ws://<树莓派IP>:8765
3. 网关推送：{"type":"speech","text":"apple","final":true}

用法：
  # 正常模式（树莓派，先 arecord -l 查设备号）
  python3 speech_gateway.py --device plughw:1,0

  # 无麦克风时自测（Mac 上验证电视端通道，每 5 秒循环发单词）
  python3 speech_gateway.py --mock-words "apple,cake,milk" --mock-interval 5
"""

import argparse
import asyncio
import json
import queue
import socket
import subprocess
import sys
import threading

try:
    import websockets
except ImportError:
    sys.exit("缺少依赖：pip3 install websockets  (识别还需 pip3 install vosk)")

DISCOVER_REQUEST = "DONGDONG_CAFE_DISCOVER"
DISCOVER_REPLY = "DONGDONG_CAFE_GATEWAY"

clients = set()


def local_ip():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("8.8.8.8", 80))
        return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        sock.close()


async def ws_handler(connection):
    clients.add(connection)
    peer = getattr(connection, "remote_address", "?")
    print("电视已连接:", peer, flush=True)
    try:
        async for _ in connection:
            pass
    finally:
        clients.discard(connection)
        print("电视断开:", peer, flush=True)


async def broadcast(text):
    text = text.strip()
    if not text or not clients:
        return
    message = json.dumps({"type": "speech", "text": text, "final": True}, ensure_ascii=False)
    for connection in list(clients):
        try:
            await connection.send(message)
        except Exception:  # noqa: BLE001
            clients.discard(connection)
    print("→ 电视:", text, flush=True)


class Discovery(asyncio.DatagramProtocol):
    def __init__(self, url):
        self.url = url
        self.transport = None

    def connection_made(self, transport):
        self.transport = transport

    def datagram_received(self, data, addr):
        if data.decode(errors="ignore").strip() != DISCOVER_REQUEST:
            return
        reply = ("%s %s" % (DISCOVER_REPLY, self.url)).encode()
        self.transport.sendto(reply, addr)
        print("电视发现请求 <-", addr, "已回复", self.url, flush=True)


def recognizer_loop(args, loop):
    """arecord 原始 PCM → Vosk 流式识别 → 通过 asyncio 广播。"""
    try:
        from vosk import KaldiRecognizer, Model
    except ImportError:
        print("缺少 vosk：pip3 install vosk", flush=True)
        sys.exit(1)

    model = Model(args.model)
    rec = KaldiRecognizer(model, args.sample_rate)
    rec.SetWords(False)

    cmd = [
        "arecord", "-q", "-D", args.device,
        "-f", "S16_LE", "-r", str(args.sample_rate), "-c", "1", "-t", "raw",
    ]
    print("开始录音:", " ".join(cmd), flush=True)
    last_partial = ""
    idle_chunks = 0
    while True:
        # 录音必须由单独线程持续排空，识别（lgraph 模型）慢的时候否则会 overrun 丢音
        process = subprocess.Popen(
            cmd, stdout=subprocess.PIPE, bufsize=0, stderr=subprocess.DEVNULL
        )
        chunks = queue.Queue(maxsize=240)

        def pump(proc=process, sink=chunks):
            while True:
                data = proc.stdout.read(4000)
                if not data:
                    break
                try:
                    sink.put(data, timeout=1.0)
                except queue.Full:
                    # 识别严重滞后时丢块，保证 ALSA 缓冲不被拖垮
                    pass
            try:
                sink.put(None, timeout=1.0)
            except queue.Full:
                pass

        threading.Thread(target=pump, daemon=True).start()
        while True:
            chunk = chunks.get()
            if chunk is None:
                print("录音进程退出，重新启动", flush=True)
                last_partial = ""
                idle_chunks = 0
                break
            if rec.AcceptWaveform(chunk):
                text = json.loads(rec.Result()).get("text", "")
                if text:
                    asyncio.run_coroutine_threadsafe(broadcast(text), loop)
                if last_partial:
                    print(flush=True)
                last_partial = ""
                idle_chunks = 0
                continue
            partial = json.loads(rec.PartialResult()).get("partial", "")
            if partial and partial != last_partial:
                print("\r…", partial, end="", flush=True)
                last_partial = partial
                idle_chunks = 0
                # 短句（如 I'm fine）常常等不到端点，部分结果也推给电视，由游戏取最贴近的一条
                asyncio.run_coroutine_threadsafe(broadcast(partial), loop)
            elif last_partial:
                idle_chunks += 1
                # 4000 字节约 0.125 秒：1.2 秒没有新词就把最后一句定稿补发
                if idle_chunks * 0.125 >= 1.2:
                    text = last_partial
                    last_partial = ""
                    idle_chunks = 0
                    print(flush=True)
                    asyncio.run_coroutine_threadsafe(broadcast(text), loop)


async def mock_loop(words, interval):
    index = 0
    while True:
        await asyncio.sleep(interval)
        await broadcast(words[index % len(words)])
        index += 1


async def mock_stdin_loop():
    while True:
        line = await asyncio.get_running_loop().run_in_executor(None, sys.stdin.readline)
        if not line:
            await asyncio.sleep(0.5)
            continue
        await broadcast(line)


async def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--device", default="default", help="ALSA 设备，arecord -l 查看")
    parser.add_argument("--model", default="models/vosk-model-small-en-us-0.15")
    parser.add_argument("--sample-rate", type=int, default=16000)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--discover-port", type=int, default=8766)
    parser.add_argument("--advertise-host", default="", help="电视访问用的地址，默认自动探测")
    parser.add_argument("--mock-words", default="", help="逗号分隔，循环发送，用于无麦克风自测")
    parser.add_argument("--mock-interval", type=float, default=5.0)
    parser.add_argument("--mock", action="store_true", help="从 stdin 读单词发送")
    args = parser.parse_args()

    loop = asyncio.get_running_loop()
    url = "ws://%s:%d" % (args.advertise_host or local_ip(), args.port)
    await websockets.serve(ws_handler, "0.0.0.0", args.port)
    await loop.create_datagram_endpoint(
        lambda: Discovery(url), local_addr=("0.0.0.0", args.discover_port)
    )
    print("网关就绪:", url, "（UDP 发现端口 %d）" % args.discover_port, flush=True)

    if args.mock_words:
        words = [w.strip() for w in args.mock_words.split(",") if w.strip()]
        await mock_loop(words, args.mock_interval)
    elif args.mock:
        await mock_stdin_loop()
    else:
        await loop.run_in_executor(None, recognizer_loop, args, loop)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\n已退出")
