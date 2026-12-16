#!/usr/bin/env python3
"""Points OBS at the decoder and starts its virtual camera, through obs-websocket. Closes OBS too.

The camera can only start once macOS has it ready. OBS's own --startvirtualcam fires while OBS is
still loading. If macOS hasn't confirmed the camera extension by then, it fails with an error
window and is never tried again.
"""
import base64
import hashlib
import json
import os
import signal
import socket
import struct
import subprocess
import sys
import time
from pathlib import Path

OBS = Path.home() / "Library/Application Support/obs-studio"
CONFIG = OBS / "plugin_config/obs-websocket/config.json"
COLLECTION = "BifrostCam"
SOURCE = "Phone camera"
FILTER = "BifrostCam colour"
# Holds the process id of the OBS that BifrostCam opened.
OPENED = OBS / "bifrostcam.pid"
NOT_READY = 207
MANUAL = "in OBS, choose BifrostCam under Scene Collection, then Start Virtual Camera."


def say(message):
    print(f"bifrostcam: {message}", flush=True)


def read_config():
    try:
        return json.loads(CONFIG.read_text())
    except (OSError, ValueError):
        return {}


def enable():
    """Only works while OBS is closed. OBS fills in the rest, including a random password."""
    config = read_config()
    if not config.get("server_enabled"):
        config["server_enabled"] = True
        CONFIG.parent.mkdir(parents=True, exist_ok=True)
        CONFIG.write_text(json.dumps(config, indent=2))


def sha256(text):
    return base64.b64encode(hashlib.sha256(text.encode()).digest()).decode()


class ObsSocket:
    def __init__(self, port, password):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.reader = self.sock.makefile("rb")
        key = base64.b64encode(os.urandom(16)).decode()
        self.sock.sendall(
            f"GET / HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\n"
            f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n".encode()
        )
        if b" 101 " not in self.reader.readline():
            raise ConnectionError("not a websocket server")
        while self.reader.readline() not in (b"\r\n", b""):
            pass

        identify = {"rpcVersion": 1, "eventSubscriptions": 0}
        auth = self.receive(0).get("authentication")
        if auth:
            identify["authentication"] = sha256(sha256(password + auth["salt"]) + auth["challenge"])
        self.send(1, identify)
        self.receive(2)

    def read(self, size):
        data = self.reader.read(size)
        if len(data) < size:
            raise ConnectionError("OBS closed the connection")
        return data

    def send_frame(self, opcode, payload):
        size = len(payload)
        length = bytes([0x80 | size]) if size < 126 else b"\xfe" + struct.pack(">H", size)
        mask = os.urandom(4)
        masked = bytes(byte ^ mask[i % 4] for i, byte in enumerate(payload))
        self.sock.sendall(bytes([0x80 | opcode]) + length + mask + masked)

    def send(self, op, data):
        self.send_frame(1, json.dumps({"op": op, "d": data}).encode())

    def receive(self, op):
        while True:
            opcode, size = self.read(2)
            if size == 126:
                size = struct.unpack(">H", self.read(2))[0]
            elif size == 127:
                size = struct.unpack(">Q", self.read(8))[0]
            payload = self.read(size)
            if opcode & 0x0F == 8:
                raise ConnectionError(payload[2:].decode(errors="replace") or "OBS refused the connection")
            if opcode & 0x0F == 9:
                self.send_frame(10, payload)
            elif opcode & 0x0F == 1:
                message = json.loads(payload)
                if message["op"] == op:
                    return message["d"]

    def request(self, name, **data):
        while True:
            self.send(6, {"requestType": name, "requestId": name, "requestData": data})
            response = self.receive(7)
            status = response["requestStatus"]
            if status["result"]:
                return response.get("responseData", {})
            if status["code"] != NOT_READY:
                raise ConnectionError(status.get("comment", f"{name} failed"))
            time.sleep(1)


def connect(timeout):
    deadline = time.monotonic() + timeout
    while True:
        # OBS writes the password on its first launch, so read it again every time.
        config = read_config()
        if config.get("server_enabled") is False:
            return None
        try:
            return ObsSocket(config.get("server_port", 4455), config.get("server_password", ""))
        except OSError:
            if time.monotonic() > deadline:
                raise
            time.sleep(1)


def wait_for_extension():
    """Waits as long as macOS is waiting for the user's approval."""
    log = max((OBS / "logs").glob("*.txt"))
    deadline = time.monotonic() + 30
    asked = False
    while True:
        text = log.read_text(errors="replace")
        if "Camera Extension activated successfully" in text:
            return True
        if not asked and "Camera Extension user approval required" in text:
            asked = True
            say("allow the OBS virtual camera in System Settings; it starts by itself after that.")
        if not asked and time.monotonic() > deadline:
            return False
        time.sleep(1)


def wait_for_device():
    """After the approval, the camera takes a few seconds more to exist for other programs."""
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        cameras = subprocess.run(
            ["/usr/sbin/system_profiler", "SPCameraDataType"], capture_output=True, text=True
        ).stdout
        if "OBS Camera Extension" in cameras:
            time.sleep(2)  # OBS can see it slightly later than we do.
            return True
        time.sleep(1)
    return False


def point_at_decoder(obs, port):
    wanted = {
        "is_local_file": False,
        "input": f"tcp://127.0.0.1:{port}",
        "input_format": "yuv4mpegpipe",
        "ffmpeg_options": "fflags=nobuffer probesize=32 analyzeduration=0",
        "buffering_mb": 0,
        "reconnect_delay_sec": 1,
        "hw_decode": False,
        "clear_on_media_end": True,
    }
    current = obs.request("GetInputSettings", inputName=SOURCE)["inputSettings"]
    # Setting them again would restart the picture.
    if any(current.get(key) != value for key, value in wanted.items()):
        obs.request("SetInputSettings", inputName=SOURCE, inputSettings=wanted)


def colour(saturation, contrast, brightness):
    """Each from -100 to 100. Does nothing if OBS isn't open with BifrostCam's scenes."""
    obs = connect(timeout=0)
    if obs is None or obs.request("GetSceneCollectionList")["currentSceneCollectionName"] != COLLECTION:
        return
    filters = obs.request("GetSourceFilterList", sourceName=SOURCE)["filters"]
    target = {"sourceName": SOURCE, "filterName": FILTER}
    if FILTER not in [each["filterName"] for each in filters]:
        obs.request("CreateSourceFilter", filterKind="color_filter_v2", **target)
    # Gamma rather than OBS's own brightness, which washes out black and white.
    settings = {"saturation": saturation / 100, "contrast": contrast / 100, "gamma": brightness / 100}
    obs.request("SetSourceFilterSettings", filterSettings=settings, **target)
    obs.request("SetSourceFilterEnabled", filterEnabled=any(settings.values()), **target)


def use_60_fps(obs):
    """For profiles made when the default was 30. OBS only allows it with the camera off."""
    if obs.request("GetProfileList")["currentProfileName"] != COLLECTION:
        return
    video = obs.request("GetVideoSettings")
    if video["fpsNumerator"] / video["fpsDenominator"] >= 60:
        return
    if obs.request("GetVirtualCamStatus")["outputActive"]:
        obs.request("StopVirtualCam")
        time.sleep(1)
    obs.request("SetVideoSettings", fpsNumerator=60, fpsDenominator=1)


def start(port):
    obs = connect(timeout=60)
    if obs is None or obs.request("GetSceneCollectionList")["currentSceneCollectionName"] != COLLECTION:
        say(f"OBS was already open: {MANUAL}")
        return
    point_at_decoder(obs, port)
    use_60_fps(obs)
    if not obs.request("GetVirtualCamStatus")["outputActive"]:
        if not (wait_for_extension() and wait_for_device()):
            say(f"macOS didn't report the virtual camera as ready: {MANUAL}")
            return
        # Ask only once: every failed start opens another error window in OBS.
        obs.request("StartVirtualCam")
        deadline = time.monotonic() + 10
        while not obs.request("GetVirtualCamStatus")["outputActive"]:
            if time.monotonic() > deadline:
                say(f"the virtual camera didn't start: {MANUAL}")
                return
            time.sleep(0.5)
    say("virtual camera on. Choose OBS Virtual Camera in your video app.")


def obs_pid():
    return subprocess.run(["/usr/bin/pgrep", "-x", "OBS"], capture_output=True, text=True).stdout.strip()


def remember():
    """Run right after opening OBS, so that `close` knows it's ours."""
    deadline = time.monotonic() + 10
    while not (pid := obs_pid()) and time.monotonic() < deadline:
        time.sleep(0.2)
    OPENED.write_text(pid)


def close():
    """Closes the OBS that BifrostCam opened, unless it's being used for something else."""
    try:
        pid = OPENED.read_text()
    except FileNotFoundError:
        return
    if not pid or pid != obs_pid():
        OPENED.unlink()
        return
    obs = connect(timeout=3)
    if obs is None or obs.request("GetSceneCollectionList")["currentSceneCollectionName"] != COLLECTION:
        return
    if any(obs.request(name)["outputActive"] for name in ("GetRecordStatus", "GetStreamStatus")):
        say("OBS is recording or streaming, so it stays open.")
        return
    # With the camera still on, OBS asks for confirmation.
    if obs.request("GetVirtualCamStatus")["outputActive"]:
        obs.request("StopVirtualCam")
        deadline = time.monotonic() + 5
        while obs.request("GetVirtualCamStatus")["outputActive"] and time.monotonic() < deadline:
            time.sleep(0.1)
    os.kill(int(pid), signal.SIGTERM)
    OPENED.unlink()


if __name__ == "__main__":
    if sys.argv[1:] == ["enable"]:
        enable()
    elif sys.argv[1:] == ["remember"]:
        remember()
    elif len(sys.argv) == 5 and sys.argv[1] == "colour":
        try:
            colour(*map(float, sys.argv[2:]))
        except (OSError, ValueError) as error:
            say(f"couldn't change the colours: {error}")
    elif sys.argv[1:] == ["close"]:
        try:
            close()
        except (OSError, ValueError) as error:
            say(f"couldn't close OBS: {error}")
    elif len(sys.argv) == 3 and sys.argv[1] == "start":
        try:
            start(sys.argv[2])
        except (OSError, ValueError) as error:
            say(f"couldn't reach OBS ({error}): {MANUAL}")
    else:
        sys.exit("usage: vcam.py enable | remember | start PORT | close | colour SATURATION CONTRAST BRIGHTNESS")
