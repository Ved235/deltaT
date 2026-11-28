#!/usr/bin/env python3
"""
BlueProx — Cross-Platform Bluetooth LE Laptop Proximity Detector (macOS & Windows)

How it works:
1. BLE Advertiser (`bless`):
   Broadcasts a custom 128-bit BLE GATT Service UUID with prefix
   `7b4e1001-9f42-4c68-8e1a-XXXXXXXXXXXX`, encoding this laptop's OS
   (macOS / Windows / Linux) and 5-char hostname tag directly inside the UUID.
   Why inside the UUID?
   - macOS CoreBluetooth randomizes MAC addresses and strips ManufacturerData
     from peripheral advertisements, preserving ONLY ServiceUUIDs & LocalName.
   - Windows WinRT often drops LocalName from primary adv packets due to the
     31-byte BLE payload limit, preserving ServiceUUIDs.
   Encoding identity in the 128-bit Service UUID works 100% across Mac <-> Windows!

2. BLE Scanner (`bleak`):
   Runs continuous rapid BLE scan cycles to receive live RSSI updates on both
   macOS CoreBluetooth and Windows WinRT. Automatically locks onto peer laptops
   advertising our Service UUID prefix (or lets the user pin ANY nearby BLE
   device like a phone, watch, or laptop).

3. Multipath-Resistant RSSI Filtering:
   Combines a rolling upper-half trimmed mean (rejecting deep single-channel
   multipath fades across BLE channels 37/38/39) with a 1D Kalman filter and
   calibratable log-distance path-loss model.
"""

from __future__ import annotations

import asyncio
import json
import math
import mimetypes
import os
import platform
import re
import socket
import sys
import threading
import time
from collections import deque
from pathlib import Path
from typing import Any, Optional
from urllib.parse import parse_qs, urlparse

from bleak import BleakScanner
from bless import (
    BlessServer,
    GATTAttributePermissions,
    GATTCharacteristicProperties,
)

BASE_DIR = Path(__file__).resolve().parent
PORT = int(os.environ.get("PORT", "8080"))

# Custom 128-bit Service UUID prefix shared by all BlueProx laptops
UUID_PREFIX = "7b4e1001-9f42-4c68-8e1a-"
CHAR_UUID = "7b4e1002-9f42-4c68-8e1a-000000000001"

OS_CODES = {"Darwin": 1, "Windows": 2, "Linux": 3}
CODE_TO_OS = {1: "macOS", 2: "Windows", 3: "Linux"}

COMPANY_IDS = {
    0x004C: "Apple",
    0x0006: "Microsoft",
    0x00E0: "Google",
    0x0075: "Samsung",
    0x0002: "Intel",
    0x0059: "Nordic",
    0x0087: "Garmin",
    0x0157: "Xiaomi",
    0x009E: "Bose",
    0x012D: "Sony",
}


def build_local_identity() -> tuple[str, str, str]:
    """Builds (service_uuid, display_name, os_label) for this laptop."""
    sys_name = platform.system()
    os_code = OS_CODES.get(sys_name, 9)
    os_label = CODE_TO_OS.get(os_code, sys_name)

    raw_host = socket.gethostname().split(".")[0]
    clean = re.sub(r"[^A-Za-z0-9]", "", raw_host)[:5] or "Lap"
    padded = clean.ljust(5, "_")[:5].encode("ascii", errors="replace")
    suffix_hex = f"{os_code:02x}" + padded.hex()
    service_uuid = f"{UUID_PREFIX}{suffix_hex}".lower()
    display_name = f"{os_label}-{clean}"
    return service_uuid, display_name, os_label


def decode_peer_uuid(uuids: list[str]) -> Optional[dict[str, str]]:
    """Checks if any advertised service UUID matches our BlueProx prefix."""
    for u in uuids:
        ul = u.lower()
        if ul.startswith(UUID_PREFIX) and len(ul) == 36:
            suffix = ul[len(UUID_PREFIX):]
            try:
                os_code = int(suffix[:2], 16)
                tag_bytes = bytes.fromhex(suffix[2:])
                tag = tag_bytes.decode("ascii", errors="ignore").rstrip("_")
                os_label = CODE_TO_OS.get(os_code, "Peer")
                return {
                    "uuid": ul,
                    "os": os_label,
                    "tag": tag or "Laptop",
                    "label": f"{os_label} ({tag or 'Laptop'})",
                }
            except ValueError:
                return {"uuid": ul, "os": "Peer", "tag": "Laptop", "label": "BlueProx Peer"}
    return None


class KalmanRSSI:
    """
    Two-stage BLE RSSI filter:
    1) Rolling 2.8s window upper-half trimmed average to reject deep multipath fades
       on individual BLE advertising channels (37/38/39).
    2) 1D Kalman filter for smooth, low-lag tracking.
    """

    def __init__(self, q: float = 0.45, r: float = 4.5) -> None:
        self.q = q  # Process variance
        self.r = r  # Measurement variance
        self.x: Optional[float] = None
        self.p: float = 1.0
        self.samples: deque[tuple[float, int]] = deque(maxlen=60)
        self.history: deque[dict[str, float]] = deque(maxlen=180)

    def update(self, raw_rssi: int, now: float) -> float:
        if raw_rssi >= 0 or raw_rssi < -115:
            # Ignore invalid sentinel RSSI values (e.g. 127 on CoreBluetooth when unavailable)
            return self.x if self.x is not None else -80.0

        self.samples.append((now, raw_rssi))
        while self.samples and now - self.samples[0][0] > 2.8:
            self.samples.popleft()

        recent = sorted(v for _, v in self.samples)
        if len(recent) >= 4:
            # Drop bottom 35% (destructive multipath nulls) and top 10% (spikes)
            lo = int(len(recent) * 0.35)
            hi = max(lo + 1, int(math.ceil(len(recent) * 0.90)))
            despiked = sum(recent[lo:hi]) / (hi - lo)
        else:
            despiked = sum(recent) / len(recent)

        if self.x is None:
            self.x = despiked
            self.p = 2.0
        else:
            # Predict
            self.p += self.q
            # Update
            k = self.p / (self.p + self.r)
            self.x = self.x + k * (despiked - self.x)
            self.p = (1.0 - k) * self.p

        self.history.append({
            "t": round(now, 2),
            "raw": float(raw_rssi),
            "filtered": round(self.x, 2),
        })
        return self.x

    def packet_rate(self, now: float) -> float:
        recent_count = sum(1 for t, _ in self.samples if now - t <= 3.0)
        return round(recent_count / 3.0, 1)


class DeviceRecord:
    def __init__(self, key: str) -> None:
        self.key = key
        self.address = key
        self.name = "Unknown BLE Device"
        self.vendor = ""
        self.is_peer_laptop = False
        self.peer_os = ""
        self.peer_uuid = ""
        self.raw_rssi: int = -90
        self.filtered_rssi: float = -90.0
        self.last_seen: float = 0.0
        self.kalman = KalmanRSSI()


class ProximityState:
    def __init__(self) -> None:
        self.local_uuid, self.local_name, self.local_os = build_local_identity()
        self.advertising = False
        self.adv_error: Optional[str] = None
        self.scanning = False
        self.scan_error: Optional[str] = None

        self.devices: dict[str, DeviceRecord] = {}
        self.selected_key: Optional[str] = None
        self.auto_select_peer: bool = True

        # Log-distance path-loss calibration: RSSI(d) = rssi_1m - 10 * n * log10(d)
        self.rssi_at_05m: float = -49.0
        self.rssi_at_3m: float = -69.0

        self.sse_queues: set[asyncio.Queue[str]] = set()

    def estimate_distance(self, rssi: float) -> tuple[float, str]:
        # Interpolate log-distance model from (0.5m, rssi_at_05m) and (3.0m, rssi_at_3m)
        span = max(6.0, self.rssi_at_05m - self.rssi_at_3m)
        log_ratio = math.log10(3.0 / 0.5)  # ~0.77815
        ten_n = span / log_ratio
        raw_d = 0.5 * (10.0 ** ((self.rssi_at_05m - rssi) / ten_n))
        dist = max(0.1, min(15.0, raw_d))

        if dist <= 0.65:
            zone = "VERY_CLOSE"
        elif dist <= 1.8:
            zone = "CLOSE"
        elif dist <= 4.0:
            zone = "MEDIUM"
        else:
            zone = "FAR"
        return round(dist, 2), zone

    def on_advertisement(self, device: Any, adv_data: Any) -> None:
        now = time.time()
        rssi = getattr(adv_data, "rssi", None)
        if rssi is None:
            rssi = getattr(device, "rssi", -85)
        if rssi >= 0 or rssi < -115:
            return

        uuids = list(getattr(adv_data, "service_uuids", []) or [])
        # Ignore our own advertisement if OS loops it back
        if self.local_uuid in [u.lower() for u in uuids]:
            return

        peer_info = decode_peer_uuid(uuids)
        # Key peer laptops by their stable BlueProx Service UUID so macOS MAC rotation never splits them!
        key = peer_info["uuid"] if peer_info else str(device.address)

        rec = self.devices.get(key)
        if rec is None:
            rec = DeviceRecord(key)
            self.devices[key] = rec

        rec.address = str(device.address)
        rec.raw_rssi = int(rssi)
        rec.last_seen = now
        rec.filtered_rssi = rec.kalman.update(int(rssi), now)

        # Resolve friendly name & vendor
        local_name = getattr(adv_data, "local_name", None) or getattr(device, "name", None)
        mfg = getattr(adv_data, "manufacturer_data", {}) or {}
        for comp_id in mfg.keys():
            if comp_id in COMPANY_IDS:
                rec.vendor = COMPANY_IDS[comp_id]
                break

        if peer_info:
            rec.is_peer_laptop = True
            rec.peer_os = peer_info["os"]
            rec.peer_uuid = peer_info["uuid"]
            rec.name = peer_info["label"]
            rec.vendor = "BlueProx Laptop"
            if self.auto_select_peer and self.selected_key != key:
                self.selected_key = key
        elif local_name:
            rec.name = local_name
        elif rec.vendor and rec.name == "Unknown BLE Device":
            rec.name = f"{rec.vendor} Device ({rec.address[-5:]})"
        elif rec.name == "Unknown BLE Device":
            rec.name = f"BLE Device ({rec.address[-5:]})"

    def prune_stale(self, now: float) -> None:
        stale = [
            k for k, d in self.devices.items()
            if now - d.last_seen > 25.0 and k != self.selected_key
        ]
        for k in stale:
            del self.devices[k]

    def snapshot(self) -> dict[str, Any]:
        now = time.time()
        self.prune_stale(now)

        # Sort: BlueProx peer laptops first, then by filtered RSSI descending
        sorted_devs = sorted(
            self.devices.values(),
            key=lambda d: (1 if d.is_peer_laptop else 0, d.filtered_rssi),
            reverse=True,
        )

        target_rec = self.devices.get(self.selected_key) if self.selected_key else None
        target_payload = None
        if target_rec:
            age = now - target_rec.last_seen
            stale = age > 6.0
            dist_m, zone = self.estimate_distance(target_rec.filtered_rssi)
            if stale:
                zone = "OUT_OF_RANGE"
            target_payload = {
                "key": target_rec.key,
                "name": target_rec.name,
                "vendor": target_rec.vendor,
                "address": target_rec.address,
                "isPeerLaptop": target_rec.is_peer_laptop,
                "peerOs": target_rec.peer_os,
                "rawRssi": target_rec.raw_rssi,
                "filteredRssi": round(target_rec.filtered_rssi, 1),
                "distanceM": None if stale else dist_m,
                "zone": zone,
                "ageSec": round(age, 1),
                "pktRate": target_rec.kalman.packet_rate(now),
                "history": list(target_rec.kalman.history),
            }

        dev_list = []
        for d in sorted_devs[:35]:
            age = now - d.last_seen
            dist_m, zone = self.estimate_distance(d.filtered_rssi)
            dev_list.append({
                "key": d.key,
                "name": d.name,
                "vendor": d.vendor,
                "address": d.address,
                "isPeerLaptop": d.is_peer_laptop,
                "peerOs": d.peer_os,
                "rawRssi": d.raw_rssi,
                "filteredRssi": round(d.filtered_rssi, 1),
                "distanceM": dist_m if age <= 6.0 else None,
                "zone": "OUT_OF_RANGE" if age > 6.0 else zone,
                "ageSec": round(age, 1),
            })

        return {
            "local": {
                "name": self.local_name,
                "os": self.local_os,
                "uuid": self.local_uuid,
                "advertising": self.advertising,
                "advError": self.adv_error,
                "scanning": self.scanning,
                "scanError": self.scan_error,
            },
            "calibration": {
                "rssi05m": round(self.rssi_at_05m, 1),
                "rssi3m": round(self.rssi_at_3m, 1),
            },
            "selectedKey": self.selected_key,
            "autoSelectPeer": self.auto_select_peer,
            "target": target_payload,
            "devices": dev_list,
            "serverTime": round(now, 2),
        }


state = ProximityState()


def _advertiser_worker() -> None:
    """
    Runs BlessServer in its own dedicated daemon thread + event loop because
    BlessServerCoreBluetooth calls `threading.Event().wait()` synchronously
    in `__init__` while waiting for Bluetooth power-on, which would otherwise
    block the main asyncio HTTP server when Bluetooth is turned off!
    """
    while not state.scanning:
        # Wait until BleakScanner confirms Bluetooth adapter is powered ON & authorized
        if state.scan_error:
            state.adv_error = "Waiting for Bluetooth adapter to power ON"
        time.sleep(1.0)

    adv_loop = asyncio.new_event_loop()
    asyncio.set_event_loop(adv_loop)

    async def _run_adv() -> None:
        try:
            # Keep BLE LocalName <= 8 chars AND pass prioritize_local_name=False on macOS
            # so CoreBluetooth's 28-byte adv limit NEVER strips our 128-bit Service UUID!
            short_ble_name = f"BP-{state.local_name[-4:]}"[:8]
            server = BlessServer(name=short_ble_name, loop=adv_loop)
            server.read_request_func = lambda characteristic, **kwargs: bytearray(b"BP")
            server.write_request_func = lambda characteristic, value, **kwargs: None

            await server.add_new_service(state.local_uuid)
            await server.add_new_characteristic(
                state.local_uuid,
                CHAR_UUID,
                GATTCharacteristicProperties.read,
                bytearray(state.local_name.encode("utf-8")),
                GATTAttributePermissions.readable,
            )
            start_kwargs: dict[str, Any] = {}
            if sys.platform == "darwin":
                start_kwargs["prioritize_local_name"] = False

            await server.start(**start_kwargs)
            state.advertising = True
            state.adv_error = None
            print(f"[BLE TX] Advertising BlueProx beacon as '{state.local_name}' ({state.local_uuid})")

            while True:
                await asyncio.sleep(3600)
        except Exception as exc:
            state.advertising = False
            state.adv_error = str(exc)
            print(f"[BLE TX] Advertiser warning: {exc}")

    adv_loop.run_until_complete(_run_adv())


async def advertiser_task() -> None:
    """Launches the isolated BLE advertiser worker thread."""
    t = threading.Thread(target=_advertiser_worker, name="ble-advertiser", daemon=True)
    t.start()
    while True:
        await asyncio.sleep(3600)


async def scanner_task() -> None:
    """
    Continuously cycles 0.85s Bleak scan bursts so BOTH macOS CoreBluetooth
    (which otherwise deduplicates advertisements per scan session) and
    Windows WinRT deliver fresh live RSSI packets multiple times per second.
    """
    while True:
        scanner: Optional[BleakScanner] = None
        try:
            scanner = BleakScanner(detection_callback=state.on_advertisement)
            await scanner.start()
            state.scanning = True
            state.scan_error = None
            await asyncio.sleep(0.85)
            await scanner.stop()
            await asyncio.sleep(0.05)
        except asyncio.CancelledError:
            if scanner:
                try:
                    await scanner.stop()
                except Exception:
                    pass
            raise
        except Exception as exc:
            state.scanning = False
            state.scan_error = str(exc)
            await asyncio.sleep(2.5)


async def broadcaster_task() -> None:
    """Pushes 5 Hz live telemetry snapshots to all connected browser tabs."""
    while True:
        await asyncio.sleep(0.2)
        if not state.sse_queues:
            continue
        payload = f"data: {json.dumps(state.snapshot())}\n\n"
        dead = []
        for q in state.sse_queues:
            try:
                if q.full():
                    _ = q.get_nowait()
                q.put_nowait(payload)
            except Exception:
                dead.append(q)
        for q in dead:
            state.sse_queues.discard(q)


# Minimal zero-dependency async HTTP + SSE server
async def handle_http(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        req_line = await asyncio.wait_for(reader.readline(), timeout=5.0)
        if not req_line:
            writer.close()
            return
        parts = req_line.decode("utf-8", errors="replace").strip().split(" ")
        if len(parts) < 2:
            writer.close()
            return
        method, raw_target = parts[0], parts[1]

        headers: dict[str, str] = {}
        while True:
            hline = await asyncio.wait_for(reader.readline(), timeout=5.0)
            if not hline or hline in (b"\r\n", b"\n"):
                break
            decoded = hline.decode("utf-8", errors="replace").strip()
            if ":" in decoded:
                k, v = decoded.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        content_len = int(headers.get("content-length", "0"))
        body_bytes = await reader.readexactly(content_len) if content_len > 0 else b""

        parsed = urlparse(raw_target)
        path = parsed.path

        if method == "GET" and path == "/events":
            writer.write(
                b"HTTP/1.1 200 OK\r\n"
                b"Content-Type: text/event-stream\r\n"
                b"Cache-Control: no-cache\r\n"
                b"Connection: keep-alive\r\n\r\n"
            )
            await writer.drain()
            q: asyncio.Queue[str] = asyncio.Queue(maxsize=5)
            state.sse_queues.add(q)
            # Send immediate initial snapshot
            writer.write(f"data: {json.dumps(state.snapshot())}\n\n".encode("utf-8"))
            await writer.drain()
            try:
                while True:
                    chunk = await q.get()
                    writer.write(chunk.encode("utf-8"))
                    await writer.drain()
            except (ConnectionError, asyncio.CancelledError):
                pass
            finally:
                state.sse_queues.discard(q)
                writer.close()
            return

        if method == "POST" and path == "/api/select":
            data = json.loads(body_bytes.decode("utf-8") or "{}")
            key = data.get("key")
            if key == "__auto__":
                state.auto_select_peer = True
                # Pick first peer laptop if present
                for d in state.devices.values():
                    if d.is_peer_laptop:
                        state.selected_key = d.key
                        break
            else:
                state.selected_key = key
                state.auto_select_peer = False
            await send_json(writer, {"ok": True, "selectedKey": state.selected_key})
            return

        if method == "POST" and path == "/api/calibrate":
            data = json.loads(body_bytes.decode("utf-8") or "{}")
            mode = data.get("mode")
            target = state.devices.get(state.selected_key) if state.selected_key else None
            if mode == "reset":
                state.rssi_at_05m = -49.0
                state.rssi_at_3m = -69.0
            elif mode == "close" and target:
                state.rssi_at_05m = target.filtered_rssi
                if state.rssi_at_05m <= state.rssi_at_3m + 5.0:
                    state.rssi_at_3m = state.rssi_at_05m - 16.0
            elif mode == "far" and target:
                state.rssi_at_3m = target.filtered_rssi
                if state.rssi_at_05m <= state.rssi_at_3m + 5.0:
                    state.rssi_at_05m = state.rssi_at_3m + 16.0
            await send_json(writer, {
                "ok": True,
                "rssi05m": state.rssi_at_05m,
                "rssi3m": state.rssi_at_3m,
            })
            return

        if method == "POST" and path == "/api/uwb":
            # Optional webhook receiver for the iOS UWBProximity app!
            data = json.loads(body_bytes.decode("utf-8") or "{}")
            dist = data.get("distanceMeters")
            if isinstance(dist, (int, float)):
                now = time.time()
                key = "uwb-iphone-pair"
                rec = state.devices.get(key)
                if rec is None:
                    rec = DeviceRecord(key)
                    state.devices[key] = rec
                rec.is_peer_laptop = True
                rec.peer_os = "iPhone UWB"
                rec.vendor = "Apple U1/U2 Ultra-Wideband"
                rec.name = f"UWB: {data.get('localPhone', 'iPhone')} ↔ {data.get('peerPhone', 'iPhone')}"
                rec.address = f"{dist:.2f} m exact ToF"
                rec.last_seen = now
                # Convert exact UWB distance back into equivalent display RSSI while overriding distance directly
                pseudo_rssi = int(round(state.rssi_at_05m - 25.0 * math.log10(max(0.05, float(dist)) / 0.5)))
                rec.raw_rssi = pseudo_rssi
                rec.filtered_rssi = float(pseudo_rssi)
                rec.kalman.update(pseudo_rssi, now)
                if state.auto_select_peer:
                    state.selected_key = key
            await send_json(writer, {"ok": True})
            return

        if method == "GET" and path == "/api/state":
            await send_json(writer, state.snapshot())
            return

        # Serve static frontend files
        rel = "index.html" if path == "/" else path.lstrip("/")
        file_path = (BASE_DIR / rel).resolve()
        if not str(file_path).startswith(str(BASE_DIR)) or not file_path.is_file():
            writer.write(b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\n\r\nNot Found")
            await writer.drain()
            writer.close()
            return

        ctype, _ = mimetypes.guess_type(str(file_path))
        ctype = ctype or "application/octet-stream"
        content = file_path.read_bytes()
        header = (
            f"HTTP/1.1 200 OK\r\n"
            f"Content-Type: {ctype}; charset=utf-8\r\n"
            f"Content-Length: {len(content)}\r\n"
            f"Cache-Control: no-cache\r\n\r\n"
        ).encode("utf-8")
        writer.write(header + content)
        await writer.drain()
        writer.close()
    except Exception:
        try:
            writer.close()
        except Exception:
            pass


async def send_json(writer: asyncio.StreamWriter, obj: Any) -> None:
    raw = json.dumps(obj).encode("utf-8")
    header = (
        f"HTTP/1.1 200 OK\r\n"
        f"Content-Type: application/json\r\n"
        f"Content-Length: {len(raw)}\r\n"
        f"Cache-Control: no-cache\r\n\r\n"
    ).encode("utf-8")
    writer.write(header + raw)
    await writer.drain()
    writer.close()


async def main() -> None:
    server = await asyncio.start_server(handle_http, "0.0.0.0", PORT)
    print("\n========================================================")
    print(" BlueProx — Bluetooth LE Laptop Proximity (Mac & Win)")
    print("========================================================")
    print(f" Dashboard:  http://localhost:{PORT}")
    print(f" Local Node: {state.local_name}")
    print(f" BLE UUID:   {state.local_uuid}")
    print("========================================================\n")

    tasks = [
        asyncio.create_task(advertiser_task()),
        asyncio.create_task(scanner_task()),
        asyncio.create_task(broadcaster_task()),
    ]
    async with server:
        await asyncio.gather(server.serve_forever(), *tasks)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nStopped BlueProx.")
        sys.exit(0)
