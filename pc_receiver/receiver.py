"""
TV Console receiver for Windows, macOS and Linux.
Lets your phone control this computer over Wi-Fi: keys, typing, mouse, media,
and a gamepad — from the phone app OR from a plain web browser (no app needed).

Run:  python receiver.py

App:      in the phone app choose Scan Wi-Fi, pick this computer, enter the PIN.
Browser:  on the phone open  http://<this computer's IP>:8765/  and enter the PIN.
          (the receiver prints the exact address below)
"""
import asyncio
import json
import platform
import random
import socket
from pathlib import Path

import websockets
from websockets.datastructures import Headers
from websockets.http11 import Response

try:
    from pynput.keyboard import Controller as Keyboard, Key
    from pynput.mouse import Button, Controller as Mouse

    kb, ms = Keyboard(), Mouse()
    DRY_RUN = False
except Exception as e:  # no display / pynput unavailable: log instead of acting
    print(f"Note: keyboard/mouse control unavailable ({e}). Running in log-only mode.")
    Key = Button = None
    DRY_RUN = True


class _LogKb:
    def tap(self, k):
        print("key tap:", k)

    def type(self, s):
        print("type:", s)

    def press(self, k):
        print("key down:", k)

    def release(self, k):
        print("key up:", k)


class _LogMs:
    def move(self, dx, dy):
        print("mouse move:", dx, dy)

    def scroll(self, x, y):
        print("mouse scroll:", y)

    def press(self, b):
        print("mouse press:", b)

    def release(self, b):
        print("mouse release:", b)


if DRY_RUN:
    kb, ms = _LogKb(), _LogMs()

PORT = 8765
PIN = f"{random.randint(0, 9999):04d}"
CONSOLE_PAGE = Path(__file__).with_name("console.html")

# names match the app's TvKey enum
KEYS = {}
if not DRY_RUN:
    KEYS = {
        "up": Key.up, "down": Key.down, "left": Key.left, "right": Key.right,
        "ok": Key.enter, "back": Key.esc, "home": Key.cmd, "menu": Key.tab,
        "volUp": Key.media_volume_up, "volDown": Key.media_volume_down,
        "mute": Key.media_volume_mute, "playPause": Key.media_play_pause,
        "chUp": Key.page_up, "chDown": Key.page_down, "backspace": Key.backspace,
    }
    BUTTONS = {1: Button.left, 2: Button.right, 4: Button.middle}
else:
    KEYS = {name: name for name in (
        "up", "down", "left", "right", "ok", "back", "home", "menu",
        "volUp", "volDown", "mute", "playPause", "chUp", "chDown", "backspace")}
    BUTTONS = {1: "left", 2: "right", 4: "middle"}

# Keys the web gamepad may hold down (down/up messages). Anything not listed
# here is ignored, so a web page can only press ordinary keyboard keys.
NAMED_KEYS = {}
if not DRY_RUN:
    NAMED_KEYS = {
        "space": Key.space, "enter": Key.enter, "esc": Key.esc, "tab": Key.tab,
        "shift": Key.shift, "ctrl": Key.ctrl, "alt": Key.alt,
        "up": Key.up, "down": Key.down, "left": Key.left, "right": Key.right,
        "backspace": Key.backspace,
    }
else:
    NAMED_KEYS = {name: name for name in (
        "space", "enter", "esc", "tab", "shift", "ctrl", "alt",
        "up", "down", "left", "right", "backspace")}


def hold_key(name):
    """Map a down/up key name to a pynput key, or None if not allowed."""
    if name in KEYS:
        return KEYS[name]
    if name in NAMED_KEYS:
        return NAMED_KEYS[name]
    if len(name) == 1 and name.isalnum():
        return name if DRY_RUN else name  # pynput accepts a character as-is
    return None


def local_ip() -> str:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


def _http(status, reason, content_type, body: bytes) -> Response:
    return Response(
        status, reason,
        Headers({"Content-Type": content_type, "Content-Length": str(len(body))}),
        body,
    )


def process_request(connection, request):
    """Serve the web console over plain HTTP; let WebSocket upgrades through."""
    if request.headers.get("Upgrade", "").lower() == "websocket":
        return None
    if request.path in ("/", "/console.html"):
        if CONSOLE_PAGE.exists():
            return _http(200, "OK", "text/html; charset=utf-8",
                         CONSOLE_PAGE.read_bytes())
        return _http(404, "Not Found", "text/plain; charset=utf-8",
                     b"console.html is missing next to receiver.py")
    return _http(404, "Not Found", "text/plain; charset=utf-8", b"Not found")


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
            elif t == "down":
                k = hold_key(str(m.get("k", "")))
                if k is not None:
                    kb.press(k)
            elif t == "up":
                k = hold_key(str(m.get("k", "")))
                if k is not None:
                    kb.release(k)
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
    azc = None
    try:
        from zeroconf import ServiceInfo
        from zeroconf.asyncio import AsyncZeroconf

        name = platform.node() or "Computer"
        info = ServiceInfo(
            "_tvconsole._tcp.local.",
            f"{name}._tvconsole._tcp.local.",
            addresses=[socket.inet_aton(ip)],
            port=PORT,
        )
        azc = AsyncZeroconf()
        await azc.async_register_service(info)
    except Exception as e:  # discovery is a nicety; the IP address still works
        print(f"Note: Wi-Fi discovery (mDNS) unavailable ({e}). Connect by IP instead.")
    print(f"TV Console receiver running on {ip}:{PORT}")
    print(f"PIN: {PIN}   (enter this in the app, or in the web console)")
    print(f"Web console (no app needed):  http://{ip}:{PORT}/")
    async with websockets.serve(handle, "0.0.0.0", PORT, process_request=process_request):
        await asyncio.Future()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
