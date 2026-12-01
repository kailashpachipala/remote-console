"""
TV Console receiver for Windows, macOS and Linux.
Lets your phone control this computer over Wi-Fi: keys, typing, mouse, media.

Run:  python receiver.py
Then in the app: Scan Wi-Fi, pick this computer, enter the PIN shown here.
"""
import asyncio
import json
import platform
import random
import socket

import websockets
from pynput.keyboard import Controller as Keyboard, Key
from pynput.mouse import Button, Controller as Mouse
from zeroconf import ServiceInfo
from zeroconf.asyncio import AsyncZeroconf

PORT = 8765
PIN = f"{random.randint(0, 9999):04d}"

kb, ms = Keyboard(), Mouse()

# names match the app's TvKey enum
KEYS = {
    "up": Key.up, "down": Key.down, "left": Key.left, "right": Key.right,
    "ok": Key.enter, "back": Key.esc, "home": Key.cmd, "menu": Key.tab,
    "volUp": Key.media_volume_up, "volDown": Key.media_volume_down,
    "mute": Key.media_volume_mute, "playPause": Key.media_play_pause,
    "chUp": Key.page_up, "chDown": Key.page_down, "backspace": Key.backspace,
}
BUTTONS = {1: Button.left, 2: Button.right, 4: Button.middle}


def local_ip() -> str:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


async def handle(ws):
    # The first message must carry the PIN. Anything else is dropped.
    try:
        hello = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
    except Exception:
        return
    if hello.get("t") != "hello" or str(hello.get("pin")) != PIN:
        await ws.send(json.dumps({"ok": False}))
        return
    await ws.send(json.dumps({"ok": True}))
    print("Phone connected")

    held = 0
    async for raw in ws:
        try:
            m = json.loads(raw)
            t = m.get("t")
            if t == "key" and m.get("k") in KEYS:
                kb.tap(KEYS[m["k"]])
            elif t == "text":
                kb.type(str(m.get("s", "")))
            elif t == "mouse":
                dx, dy, w = int(m.get("dx", 0)), int(m.get("dy", 0)), int(m.get("w", 0))
                if dx or dy:
                    ms.move(dx, dy)
                if w:
                    ms.scroll(0, w)
                b = int(m.get("b", 0))
                for bit, btn in BUTTONS.items():
                    if b & bit and not held & bit:
                        ms.press(btn)
                    elif held & bit and not b & bit:
                        ms.release(btn)
                held = b
        except Exception as e:  # keep running on a bad message
            print("Ignored:", e)
    print("Phone disconnected")


async def main():
    ip = local_ip()
    name = platform.node() or "Computer"
    info = ServiceInfo(
        "_tvconsole._tcp.local.",
        f"{name}._tvconsole._tcp.local.",
        addresses=[socket.inet_aton(ip)],
        port=PORT,
    )
    azc = AsyncZeroconf()
    await azc.async_register_service(info)
    print(f"TV Console receiver running on {ip}:{PORT}")
    print(f"PIN: {PIN}   (enter this in the phone app)")
    async with websockets.serve(handle, "0.0.0.0", PORT):
        await asyncio.Future()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
