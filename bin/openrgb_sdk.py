"""Minimal OpenRGB SDK client (network protocol v3), standard library only.

Enough for agent-kit's lighting cues: list controllers and their modes,
switch a controller to a mode without saving it to the device's flash,
stream per-LED colors in Direct mode, and load a saved OpenRGB profile.
"""
import socket
import struct

HEADER = struct.Struct("<4sIII")  # magic, device index, packet id, payload size
PROTOCOL = 3

REQUEST_CONTROLLER_COUNT = 0
REQUEST_CONTROLLER_DATA = 1
REQUEST_PROTOCOL_VERSION = 40
SET_CLIENT_NAME = 50
DEVICE_LIST_UPDATED = 100
REQUEST_LOAD_PROFILE = 152
UPDATE_LEDS = 1050
UPDATE_MODE = 1101


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def take(self, fmt):
        s = struct.Struct("<" + fmt)
        values = s.unpack_from(self.data, self.pos)
        self.pos += s.size
        return values if len(values) > 1 else values[0]

    def string(self):
        n = self.take("H")
        raw = self.data[self.pos:self.pos + n]
        self.pos += n
        return raw.rstrip(b"\0").decode("utf-8", "replace")


class Mode:
    FIELDS = ("value", "flags", "speed_min", "speed_max", "brightness_min", "brightness_max",
              "colors_min", "colors_max", "speed", "brightness", "direction", "color_mode")

    def __init__(self, r):
        self.name = r.string()
        self.value = r.take("i")
        (self.flags, self.speed_min, self.speed_max, self.brightness_min, self.brightness_max,
         self.colors_min, self.colors_max, self.speed, self.brightness, self.direction,
         self.color_mode) = r.take("11I")
        self.colors = [r.take("I") for _ in range(r.take("H"))]

    def pack(self):
        name = self.name.encode() + b"\0"
        out = struct.pack("<H", len(name)) + name
        out += struct.pack("<i11I", self.value, self.flags, self.speed_min, self.speed_max,
                           self.brightness_min, self.brightness_max, self.colors_min,
                           self.colors_max, self.speed, self.brightness, self.direction,
                           self.color_mode)
        out += struct.pack("<H", len(self.colors)) + b"".join(struct.pack("<I", c) for c in self.colors)
        return out


class Controller:
    def __init__(self, index, data):
        r = Reader(data)
        r.take("I")  # size
        self.index = index
        self.type = r.take("i")
        self.name = r.string()
        self.vendor = r.string()
        self.description = r.string()
        self.version = r.string()
        self.serial = r.string()
        self.location = r.string()
        n_modes = r.take("H")
        self.active_mode = r.take("i")
        self.modes = [Mode(r) for _ in range(n_modes)]
        self.zones = []
        for _ in range(r.take("H")):
            zname = r.string()
            r.take("i")  # zone type
            r.take("3I")  # leds min/max/count
            matrix_len = r.take("H")
            if matrix_len:
                r.pos += matrix_len  # height, width and the map, all inside matrix_len
            self.zones.append(zname)
        self.leds = []
        for _ in range(r.take("H")):
            self.leds.append(r.string())
            r.take("I")
        self.colors = [r.take("I") for _ in range(r.take("H"))]

    def mode_index(self, *names):
        lowered = [m.name.lower() for m in self.modes]
        for n in names:
            if n.lower() in lowered:
                return lowered.index(n.lower())
        return None


def rgb(r, g, b):
    """OpenRGB packs colors as 0x00BBGGRR."""
    return (int(b) & 255) << 16 | (int(g) & 255) << 8 | (int(r) & 255)


class Client:
    def __init__(self, host="127.0.0.1", port=6739, name="agent-kit", timeout=3.0):
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self._send(0, SET_CLIENT_NAME, name.encode() + b"\0")
        self.protocol = min(PROTOCOL, self._request(0, REQUEST_PROTOCOL_VERSION,
                                                    struct.pack("<I", PROTOCOL), "I"))

    def close(self):
        self.sock.close()

    def _send(self, dev, pid, payload=b""):
        self.sock.sendall(HEADER.pack(b"ORGB", dev, pid, len(payload)) + payload)

    def _recv_exact(self, n):
        buf = b""
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("OpenRGB closed the connection")
            buf += chunk
        return buf

    def _reply(self, pid):
        while True:
            magic, dev, got, size = HEADER.unpack(self._recv_exact(HEADER.size))
            data = self._recv_exact(size)
            if got == pid:
                return data
            # DEVICE_LIST_UPDATED and other notifications: skip

    def _request(self, dev, pid, payload=b"", fmt=None):
        self._send(dev, pid, payload)
        data = self._reply(pid)
        return struct.unpack_from("<" + fmt, data)[0] if fmt else data

    def controllers(self):
        count = self._request(0, REQUEST_CONTROLLER_COUNT, b"", "I")
        return [Controller(i, self._request(i, REQUEST_CONTROLLER_DATA, struct.pack("<I", self.protocol)))
                for i in range(count)]

    def set_mode(self, ctrl, index, colors=None):
        """Switch modes for this session only (UPDATE_MODE, never SAVE_MODE)."""
        mode = ctrl.modes[index]
        if colors is not None and mode.colors:
            mode.colors = (list(colors) + [colors[-1]] * len(mode.colors))[:len(mode.colors)]
        body = struct.pack("<i", index) + mode.pack()
        self._send(ctrl.index, UPDATE_MODE, struct.pack("<I", len(body) + 4) + body)
        ctrl.active_mode = index

    def set_leds(self, ctrl, colors):
        body = struct.pack("<H", len(colors)) + b"".join(struct.pack("<I", c) for c in colors)
        self._send(ctrl.index, UPDATE_LEDS, struct.pack("<I", len(body) + 4) + body)

    def load_profile(self, name):
        self._send(0, REQUEST_LOAD_PROFILE, name.encode() + b"\0")


if __name__ == "__main__":
    import sys
    c = Client(port=int(sys.argv[1]) if len(sys.argv) > 1 else 6739)
    print(f"protocol {c.protocol}")
    for ctrl in c.controllers():
        print(f"[{ctrl.index}] {ctrl.name}: {len(ctrl.leds)} LEDs, zones {ctrl.zones}, "
              f"active mode {ctrl.modes[ctrl.active_mode].name if ctrl.modes else '-'}")
        for i, m in enumerate(ctrl.modes):
            print(f"     {i:2} {m.name:<18} colors {m.colors_min}-{m.colors_max} "
                  f"speed {m.speed_min}-{m.speed_max} brightness {m.brightness_min}-{m.brightness_max}")
    c.close()
