#!/usr/bin/env python3
"""ELM327 Wi-Fi adapter simulator for testing Apex OBD without a car.

Listens on TCP like a Wi-Fi OBD2 adapter and answers AT commands and OBD2
requests from a simulated petrol car that idles, accelerates through the
gears, cruises and brakes in a loop. No dependencies beyond Python 3.8+.

    python3 tool/elm327_sim.py                  # 0.0.0.0:35000
    python3 tool/elm327_sim.py --port 35001 -v  # print every command

Then in the app: Connect -> Wi-Fi -> your computer's LAN IP, port 35000.
(Phone and computer must be on the same network.)

Fault injection, to see how the app copes with a flaky adapter:
    --drop-prompt-every N   omit the final '>' on every Nth OBD reply
    --no-data-every N       answer NO DATA to every Nth OBD request
"""
import argparse
import asyncio
import math
import random
import time

ENGINE_PIDS = {0x01, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
               0x10, 0x11, 0x14, 0x1F, 0x21, 0x2F, 0x31, 0x33, 0x42, 0x46,
               0x49, 0x5C, 0xA6}
TCM_PIDS = {0x01}
VIN = "SIMULATOR00000042"


class Car:
    """A drive cycle: idle, accelerate, cruise, brake; repeats every 60 s."""

    def __init__(self):
        self.t0 = time.monotonic()
        self.stored = ["P0301", "P0420"]
        self.pending = ["P0171"]
        self.permanent = ["P0420"]
        self.mil = True
        self.cleared = False
        self.freeze = {"dtc": "P0301", 0x0C: 2140, 0x0D: 62, 0x05: 88, 0x04: 41.2}
        self.odometer = 48231.4
        self.fuel = 63.0
        self.last = self.t0

    def state(self):
        now = time.monotonic()
        t = now - self.t0
        dt = now - self.last
        self.last = now
        phase = t % 60
        if phase < 8:
            speed, thr = 0.0, 0.0
        elif phase < 25:
            speed, thr = (phase - 8) / 17 * 120, 85.0
        elif phase < 45:
            speed, thr = 120 + 3 * math.sin(phase), 28.0
        else:
            speed, thr = max(0.0, 120 - (phase - 45) / 15 * 120), 0.0
        gear_ratio = [0, 3.6, 2.1, 1.5, 1.2, 1.0, 0.84]
        gear = 1 if speed < 20 else 2 if speed < 45 else 3 if speed < 70 else 4 if speed < 95 else 5 if speed < 115 else 6
        rpm = 800 + random.uniform(-15, 15) if speed < 1 else max(900, speed / 3.6 * 60 * 4.1 * gear_ratio[gear] / (2 * math.pi * 0.315))
        mapk = 31 if thr < 1 else 101 * (0.27 + 0.71 * thr / 100)
        iat = 24 + 10 * math.exp(-speed / 40)
        maf = mapk * 1000 / (287.05 * (iat + 273.15)) * 0.002 * 0.88 * rpm / 120 * 1000
        coolant = min(89.0, 45 + t * 0.6)
        self.odometer += speed * dt / 3600
        self.fuel = max(0.0, self.fuel - maf / 14.7 / 745 * dt / 50 * 100)
        return {
            0x04: mapk / 101 * 97, 0x05: coolant, 0x06: random.uniform(-3, 3), 0x07: 3.1,
            0x0B: mapk, 0x0C: rpm, 0x0D: speed, 0x0E: 10 + 20 * (1 - thr / 100),
            0x0F: iat, 0x10: maf, 0x11: thr * 0.92 + 4, 0x14: 0.45 + 0.4 * math.sin(t * 7.5),
            0x1F: t, 0x21: 37, 0x2F: self.fuel, 0x31: 0 if self.cleared else 812,
            0x33: 101, 0x42: 14.2 + random.uniform(-0.04, 0.04), 0x46: 18,
            0x49: thr * 0.8 + 14.5, 0x5C: coolant - 5, 0xA6: self.odometer,
        }


def b(v):
    return max(0, min(255, int(round(v))))


def w(v):
    v = max(0, min(65535, int(round(v))))
    return [v >> 8, v & 0xFF]


def encode(pid, v, car):
    if pid == 0x01:
        return [(0x80 if car.mil else 0) | len(car.stored), 0x07, 0x65, 0x65 if car.cleared else 0x04]
    if pid in (0x05, 0x0F, 0x46, 0x5C):
        return [b(v + 40)]
    if pid in (0x04, 0x11, 0x2F, 0x49):
        return [b(v * 2.55)]
    if pid in (0x06, 0x07):
        return [b((v + 100) * 1.28)]
    if pid == 0x0C:
        return w(v * 4)
    if pid == 0x0E:
        return [b((v + 64) * 2)]
    if pid == 0x10:
        return w(v * 100)
    if pid == 0x14:
        return [b(v * 200), 0xFF]
    if pid in (0x1F, 0x21, 0x31):
        return w(v)
    if pid == 0x42:
        return w(v * 1000)
    if pid == 0xA6:
        x = int(round(v * 10))
        return [(x >> 24) & 0xFF, (x >> 16) & 0xFF, (x >> 8) & 0xFF, x & 0xFF]
    return [b(v)]  # 0x0B, 0x0D, 0x33


def mask(supported, base):
    out = [0, 0, 0, 0]
    for i in range(1, 33):
        if base + i in supported:
            out[(i - 1) // 8] |= 0x80 >> ((i - 1) % 8)
    return out


def dtc_bytes(code):
    d = [int(c, 16) for c in code[1:]]
    return ["PCBU".index(code[0]) << 6 | d[0] << 4 | d[1], d[2] << 4 | d[3]]


class Session:
    def __init__(self, car, args):
        self.car = car
        self.args = args
        self.obd_count = 0
        self.reset()

    def reset(self):
        self.echo, self.lf, self.spaces, self.headers = True, False, True, False
        self.header = "7DF"
        self.auto, self.found = True, False

    @property
    def eol(self):
        return "\r\n" if self.lf else "\r"

    def at(self, c):
        if c == "Z":
            self.reset()
            return self.eol + "ELM327 v1.5"
        if c == "I":
            return "ELM327 v1.5"
        if c == "RV":
            return "14.2V"
        if c == "DPN":
            return "A6" if self.auto else "6"
        if c == "DP":
            return ("AUTO, " if self.auto else "") + "ISO 15765-4 (CAN 11/500)"
        if c in ("E0", "E1"):
            self.echo = c == "E1"
        elif c in ("L0", "L1"):
            self.lf = c == "L1"
        elif c in ("S0", "S1"):
            self.spaces = c == "S1"
        elif c in ("H0", "H1"):
            self.headers = c == "H1"
        elif c == "D":
            self.reset()
        elif c.startswith("SP") or c.startswith("TP"):
            self.auto = c[2:] in ("0", "A0") or c[2:].startswith("A")
            self.found = not self.auto
        elif c.startswith("SH") and len(c) == 5:
            self.header = c[2:]
        elif c in ("M0", "M1", "AT0", "AT1", "AT2", "CAF0", "CAF1", "CFC1", "D0", "D1", "PC", "WS", "@1") or c.startswith("ST"):
            pass
        else:
            return "?"
        return "OK"

    def answer(self, ecu, req, values):
        engine = ecu == "7E8"
        supported = ENGINE_PIDS if engine else TCM_PIDS
        mode = req[0]
        if mode == 0x01:
            out = [0x41]
            for pid in req[1:7]:
                if pid in (0x00, 0x20, 0x40, 0x60, 0x80, 0xA0, 0xC0):
                    higher = any(p > pid + 0x20 for p in supported)
                    s = set(supported) | ({pid + 0x20} if higher else set())
                    if pid == 0 or any(pid < p <= pid + 0x20 for p in s):
                        out += [pid] + mask(s, pid)
                elif pid in supported:
                    out += [pid] + (encode(pid, values.get(pid, 0), self.car) if engine else [0, 0, 0, 0])
            return out if len(out) > 1 else None
        if mode == 0x02 and engine and len(req) >= 3:
            ff = self.car.freeze
            if req[1] == 0x02:
                return [0x42, 0x02, req[2]] + (dtc_bytes(ff["dtc"]) if ff else [0, 0])
            if ff and req[1] in ff:
                return [0x42, req[1], req[2]] + encode(req[1], ff[req[1]], self.car)
            return None
        if mode in (0x03, 0x07, 0x0A):
            codes = {0x03: self.car.stored, 0x07: self.car.pending, 0x0A: self.car.permanent}[mode] if engine else []
            return [0x40 + mode, len(codes)] + [x for c in codes for x in dtc_bytes(c)]
        if mode == 0x04:
            if engine:
                self.car.stored, self.car.pending = [], []
                self.car.mil, self.car.cleared, self.car.freeze = False, True, None
            return [0x44]
        if mode == 0x09 and engine and len(req) >= 2:
            if req[1] == 0x00:
                return [0x49, 0x00] + mask({0x02}, 0)
            if req[1] == 0x02:
                return [0x49, 0x02, 0x01] + list(VIN.encode())
            return None
        return [0x7F, mode, 0x11]

    def fmt(self, ecu, data):
        sep = " " if self.spaces else ""
        hx = lambda bs: sep.join(f"{x:02X}" for x in bs)
        if len(data) <= 7:
            return [f"{ecu}{sep}{hx([len(data)] + data)}" if self.headers else hx(data)]
        frames = [[0x10 | (len(data) >> 8), len(data) & 0xFF] + data[:6]]
        seq = 1
        for i in range(6, len(data), 7):
            chunk = data[i:i + 7]
            frames.append([0x20 | (seq & 0xF)] + chunk + [0] * (7 - len(chunk)))
            seq += 1
        if self.headers:
            return [f"{ecu}{sep}{hx(f)}" for f in frames]
        lines = [f"{len(data):03X}", f"0:{sep}{hx(data[:6])}"]
        for n, i in enumerate(range(6, len(data), 7), start=1):
            lines.append(f"{n & 0xF:X}:{sep}{hx(data[i:i + 7])}")
        return lines

    def handle(self, raw):
        """Returns (reply text, delay seconds)."""
        cmd = raw.strip().upper().replace(" ", "")
        prefix = raw + self.eol if self.echo else ""
        if cmd.startswith("AT"):
            body = self.at(cmd[2:])
            return f"{prefix}{body}{self.eol}{self.eol}>", 0.4 if cmd == "ATZ" else 0.01
        if not cmd or any(c not in "0123456789ABCDEF" for c in cmd) or len(cmd) < 2:
            return f"{prefix}?{self.eol}{self.eol}>", 0.01
        if len(cmd) % 2:
            cmd = cmd[:-1]  # response-count digit
        req = [int(cmd[i:i + 2], 16) for i in range(0, len(cmd), 2)]
        self.obd_count += 1
        delay = 0.03
        searching = ""
        if self.auto and not self.found:
            self.found, searching, delay = True, "SEARCHING..." + self.eol, 1.5
        targets = ["7E8", "7E9"] if self.header == "7DF" else (["7E8"] if self.header == "7E0" else ["7E9"] if self.header == "7E1" else [])
        a = self.args
        lines = []
        if not (a.no_data_every and self.obd_count % a.no_data_every == 0):
            values = self.car.state()
            for ecu in targets:
                data = self.answer(ecu, req, values)
                if data:
                    lines += self.fmt(ecu, data)
        body = self.eol.join(lines) if lines else "NO DATA"
        prompt = "" if a.drop_prompt_every and self.obd_count % a.drop_prompt_every == 0 else ">"
        return f"{prefix}{searching}{body}{self.eol}{self.eol}{prompt}", delay


async def serve(reader, writer, car, args):
    peer = writer.get_extra_info("peername")
    print(f"client connected: {peer}")
    session = Session(car, args)
    buf = b""
    try:
        while True:
            chunk = await reader.read(256)
            if not chunk:
                break
            buf += chunk
            while b"\r" in buf:
                line, buf = buf.split(b"\r", 1)
                text = line.decode("ascii", "replace").strip("\n")
                reply, delay = session.handle(text)
                if args.verbose:
                    print(f"> {text!r:20} < {reply.strip()!r}")
                await asyncio.sleep(delay)
                writer.write(reply.encode("ascii"))
                await writer.drain()
    except (ConnectionResetError, BrokenPipeError):
        pass
    finally:
        print(f"client disconnected: {peer}")
        writer.close()


async def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--host", default="0.0.0.0")
    p.add_argument("--port", type=int, default=35000)
    p.add_argument("-v", "--verbose", action="store_true")
    p.add_argument("--drop-prompt-every", type=int, default=0)
    p.add_argument("--no-data-every", type=int, default=0)
    args = p.parse_args()
    car = Car()
    server = await asyncio.start_server(lambda r, w: serve(r, w, car, args), args.host, args.port)
    print(f"ELM327 simulator listening on {args.host}:{args.port} (Ctrl+C to stop)")
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
