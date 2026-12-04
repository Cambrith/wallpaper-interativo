#!/usr/bin/env python3
"""
Ponte MPRIS2 (D-Bus) para o player do papel de parede.

Expõe org.mpris.MediaPlayer2.cambrith_wallpaper no barramento de sessão e conversa
com a camada QML via servidor HTTP local (127.0.0.1) autenticado por token.

Modos:
  --ensure   garante um daemon ativo e imprime {"ok": true, "port": ..., "token": ..., "pid": ...}
  --daemon   executa o serviço D-Bus + HTTP (encerra sozinho se ficar sem contato)
  --stop     encerra o daemon ativo, se existir
"""
import argparse
import hashlib
import json
import os
import secrets
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from gi.repository import Gio, GLib

BUS_NAME = "org.mpris.MediaPlayer2.cambrith_wallpaper"
OBJ_PATH = "/org/mpris/MediaPlayer2"
DEFAULT_STATE_FILE = Path.home() / ".cache" / "cambrith-wallpaper" / "mpris.json"

MPRIS_XML = """
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek">
      <arg direction="in" name="Offset" type="x"/>
    </method>
    <method name="SetPosition">
      <arg direction="in" name="TrackId" type="o"/>
      <arg direction="in" name="Position" type="x"/>
    </method>
    <method name="OpenUri">
      <arg direction="in" name="Uri" type="s"/>
    </method>
    <signal name="Seeked">
      <arg name="Position" type="x"/>
    </signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>
"""


def track_object_path(url):
    if not url:
        return "/org/mpris/MediaPlayer2/TrackList/NoTrack"
    digest = hashlib.md5(url.encode("utf-8")).hexdigest()[:16]
    return f"/org/mpris/MediaPlayer2/Track/{digest}"


class MprisService:
    def __init__(self, state_file, idle_timeout, bus_name=BUS_NAME):
        self.state_file = Path(state_file)
        self.idle_timeout = float(idle_timeout)
        self.bus_name = bus_name
        self.token = secrets.token_hex(32)
        self.lock = threading.Lock()
        self.cond = threading.Condition(self.lock)
        self.commands = []
        self.last_seen = time.monotonic()
        self.stopping = False
        self.loop = GLib.MainLoop()
        self.conn = None
        self.owner_id = 0
        self.reg_ids = []
        self.httpd = None
        self.port = 0

        self.state = {
            "playing": False,
            "url": "",
            "title": "",
            "artist": "",
            "album": "",
            "cover": "",
            "pos": 0.0,
            "dur": 0.0,
            "volume": 0.6,
            "shuffle": True,
            "repeatCount": 0,
            "canGoNext": False,
            "canGoPrev": False,
            "pos_ts": time.monotonic(),
        }
        self._last_root_props = {}
        self._last_player_props = {}

    def touch(self):
        self.last_seen = time.monotonic()

    def push_command(self, cmd, arg=None):
        with self.cond:
            self.commands.append({"cmd": cmd, "arg": arg})
            self.cond.notify_all()

    def take_commands(self, wait_secs=20.0):
        deadline = time.monotonic() + wait_secs
        with self.cond:
            self.touch()
            while not self.commands and not self.stopping:
                rem = deadline - time.monotonic()
                if rem <= 0:
                    break
                self.cond.wait(timeout=rem)
            out = list(self.commands)
            self.commands.clear()
            self.touch()
            return out

    def update_state(self, data):
        with self.lock:
            self.touch()
            for k in (
                "playing",
                "url",
                "title",
                "artist",
                "album",
                "cover",
                "pos",
                "dur",
                "volume",
                "shuffle",
                "repeatCount",
                "canGoNext",
                "canGoPrev",
            ):
                if k in data:
                    self.state[k] = data[k]
            if "pos" in data or "playing" in data:
                self.state["pos_ts"] = time.monotonic()
        GLib.idle_add(self._emit_changes)

    def _playback_status(self, st):
        if st["playing"]:
            return "Playing"
        if st["url"]:
            return "Paused"
        return "Stopped"

    def _current_pos_us(self, st):
        pos = max(0.0, float(st.get("pos") or 0.0))
        if st["playing"]:
            pos += max(0.0, time.monotonic() - st["pos_ts"])
        dur = float(st.get("dur") or 0.0)
        if dur > 0:
            pos = min(dur, pos)
        return int(round(pos * 1_000_000))

    def _metadata_dict(self, st):
        url = st.get("url") or ""
        meta = {
            "mpris:trackid": GLib.Variant("o", track_object_path(url)),
            "mpris:length": GLib.Variant("x", max(0, int(round(float(st.get("dur") or 0.0) * 1_000_000)))),
        }
        if st.get("title"):
            meta["xesam:title"] = GLib.Variant("s", str(st["title"]))
        if st.get("artist"):
            meta["xesam:artist"] = GLib.Variant("as", [str(st["artist"])])
        if st.get("album"):
            meta["xesam:album"] = GLib.Variant("s", str(st["album"]))
        if st.get("cover"):
            meta["mpris:artUrl"] = GLib.Variant("s", str(st["cover"]))
        return meta

    def _player_props(self):
        with self.lock:
            st = dict(self.state)
        has_track = bool(st.get("url"))
        can_move = bool(st.get("canGoNext"))
        can_prev = bool(st.get("canGoPrev"))
        loop_status = "Track" if int(st.get("repeatCount") or 0) != 0 else "None"
        return {
            "PlaybackStatus": GLib.Variant("s", self._playback_status(st)),
            "LoopStatus": GLib.Variant("s", loop_status),
            "Rate": GLib.Variant("d", 1.0),
            "Shuffle": GLib.Variant("b", bool(st.get("shuffle"))),
            "Metadata": GLib.Variant("a{sv}", self._metadata_dict(st)),
            "Volume": GLib.Variant("d", max(0.0, min(1.0, float(st.get("volume") or 0.0)))),
            "Position": GLib.Variant("x", self._current_pos_us(st)),
            "MinimumRate": GLib.Variant("d", 1.0),
            "MaximumRate": GLib.Variant("d", 1.0),
            "CanGoNext": GLib.Variant("b", can_move),
            "CanGoPrevious": GLib.Variant("b", can_prev),
            "CanPlay": GLib.Variant("b", has_track or can_move),
            "CanPause": GLib.Variant("b", has_track),
            "CanSeek": GLib.Variant("b", has_track and float(st.get("dur") or 0.0) > 0),
            "CanControl": GLib.Variant("b", True),
        }

    def _root_props(self):
        return {
            "CanQuit": GLib.Variant("b", False),
            "CanRaise": GLib.Variant("b", False),
            "HasTrackList": GLib.Variant("b", False),
            "Identity": GLib.Variant("s", "Papel de parede interativo"),
            "DesktopEntry": GLib.Variant("s", "plasmashell"),
            "SupportedUriSchemes": GLib.Variant("as", ["file"]),
            "SupportedMimeTypes": GLib.Variant(
                "as",
                ["audio/flac", "audio/mpeg", "audio/ogg", "audio/opus", "audio/mp4", "audio/wav"],
            ),
        }

    def _emit_changes(self):
        if not self.conn:
            return False
        props = self._player_props()
        changed = {}
        for k, v in props.items():
            if k == "Position":
                continue
            prev = self._last_player_props.get(k)
            if prev is None or not prev.equal(v):
                changed[k] = v
        self._last_player_props = props
        if changed:
            try:
                self.conn.emit_signal(
                    None,
                    OBJ_PATH,
                    "org.freedesktop.DBus.Properties",
                    "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", ("org.mpris.MediaPlayer2.Player", changed, [])),
                )
            except GLib.Error:
                pass
        return False

    def _emit_seeked(self, pos_us):
        if not self.conn:
            return
        try:
            self.conn.emit_signal(
                None,
                OBJ_PATH,
                "org.mpris.MediaPlayer2.Player",
                "Seeked",
                GLib.Variant("(x)", (int(pos_us),)),
            )
        except GLib.Error:
            pass

    def _on_method_call(self, _conn, _sender, _obj_path, iface, method, params, invocation):
        if iface == "org.mpris.MediaPlayer2":
            invocation.return_value(None)
            return
        if iface != "org.mpris.MediaPlayer2.Player":
            invocation.return_value(None)
            return
        if method == "PlayPause":
            self.push_command("toggle")
        elif method == "Play":
            self.push_command("play")
        elif method == "Pause":
            self.push_command("pause")
        elif method == "Stop":
            self.push_command("stop")
        elif method == "Next":
            self.push_command("next")
        elif method == "Previous":
            self.push_command("prev")
        elif method == "Seek":
            offset_us = params.unpack()[0]
            self.push_command("seekOffset", offset_us / 1_000_000.0)
            with self.lock:
                st = dict(self.state)
            new_us = max(0, self._current_pos_us(st) + int(offset_us))
            self._emit_seeked(new_us)
        elif method == "SetPosition":
            track_id, pos_us = params.unpack()
            with self.lock:
                cur_id = track_object_path(self.state.get("url") or "")
            if track_id == cur_id:
                self.push_command("setPos", max(0.0, pos_us / 1_000_000.0))
                self._emit_seeked(max(0, int(pos_us)))
        elif method == "OpenUri":
            pass
        invocation.return_value(None)

    def _on_get_prop(self, _conn, _sender, _obj_path, iface, prop_name):
        if iface == "org.mpris.MediaPlayer2":
            return self._root_props().get(prop_name)
        if iface == "org.mpris.MediaPlayer2.Player":
            return self._player_props().get(prop_name)
        return None

    def _on_set_prop(self, _conn, _sender, _obj_path, iface, prop_name, value):
        if iface != "org.mpris.MediaPlayer2.Player":
            return False
        v = value.unpack()
        if prop_name == "Volume":
            pct = max(0, min(100, round(float(v) * 100)))
            self.push_command("setVolume", pct)
            return True
        if prop_name == "Shuffle":
            self.push_command("setShuffle", bool(v))
            return True
        if prop_name == "LoopStatus":
            self.push_command("setRepeat", -1 if v == "Track" else 0)
            return True
        return prop_name == "Rate"

    def _on_bus_acquired(self, conn, _name):
        self.conn = conn
        info = Gio.DBusNodeInfo.new_for_xml(MPRIS_XML)
        for iface in info.interfaces:
            rid = conn.register_object(
                OBJ_PATH,
                iface,
                self._on_method_call,
                self._on_get_prop,
                self._on_set_prop,
            )
            self.reg_ids.append(rid)
        self._last_player_props = self._player_props()

    def _start_http(self):
        svc = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, fmt, *args):
                return

            def _auth(self):
                tok = self.headers.get("X-Token", "")
                if not secrets.compare_digest(tok, svc.token):
                    self._send(403, {"ok": False, "erro": "token inválido"})
                    return False
                return True

            def _send(self, code, payload):
                body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
                self.send_response(code)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(body)

            def _read_json(self):
                n = int(self.headers.get("Content-Length", "0") or 0)
                if n <= 0 or n > 262144:
                    return {}
                raw = self.rfile.read(n)
                return json.loads(raw.decode("utf-8"))

            def do_GET(self):
                if not self._auth():
                    return
                if self.path == "/health":
                    svc.touch()
                    self._send(200, {"ok": True, "pid": os.getpid()})
                elif self.path == "/poll":
                    cmds = svc.take_commands(wait_secs=20.0)
                    self._send(200, {"ok": True, "commands": cmds})
                else:
                    self._send(404, {"ok": False})

            def do_POST(self):
                if not self._auth():
                    return
                if self.path == "/state":
                    try:
                        data = self._read_json()
                        svc.update_state(data)
                        self._send(200, {"ok": True})
                    except Exception as e:  # noqa: BLE001
                        self._send(400, {"ok": False, "erro": str(e)[:120]})
                elif self.path == "/shutdown":
                    self._send(200, {"ok": True})
                    svc.request_stop()
                else:
                    self._send(404, {"ok": False})

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.httpd.daemon_threads = True
        self.port = self.httpd.server_address[1]
        t = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        t.start()

    def _write_state_file(self):
        self.state_file.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.state_file.with_suffix(".tmp")
        fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"port": self.port, "token": self.token, "pid": os.getpid()}, f)
        os.replace(tmp, self.state_file)
        os.chmod(self.state_file, 0o600)

    def _remove_state_file(self):
        try:
            if self.state_file.exists():
                info = json.loads(self.state_file.read_text())
                if info.get("pid") == os.getpid():
                    self.state_file.unlink(missing_ok=True)
        except (OSError, ValueError):
            pass

    def _watchdog(self):
        if self.stopping:
            return False
        if (time.monotonic() - self.last_seen) > self.idle_timeout:
            self.request_stop()
            return False
        return True

    def request_stop(self):
        with self.cond:
            self.stopping = True
            self.cond.notify_all()
        GLib.idle_add(self.loop.quit)

    def run_daemon(self):
        self._start_http()
        self.owner_id = Gio.bus_own_name(
            Gio.BusType.SESSION,
            self.bus_name,
            Gio.BusNameOwnerFlags.REPLACE | Gio.BusNameOwnerFlags.ALLOW_REPLACEMENT,
            self._on_bus_acquired,
            None,
            None,
        )
        self._write_state_file()
        GLib.timeout_add_seconds(max(1, min(10, int(self.idle_timeout // 3) or 1)), self._watchdog)
        try:
            self.loop.run()
        finally:
            self._remove_state_file()
            if self.httpd:
                self.httpd.shutdown()
                self.httpd.server_close()
            if self.conn:
                for rid in self.reg_ids:
                    self.conn.unregister_object(rid)
            if self.owner_id:
                Gio.bus_unown_name(self.owner_id)


def _http_call(port, token, path, method="GET", timeout=1.5):
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}{path}",
        data=b"{}" if method == "POST" else None,
        method=method,
        headers={"X-Token": token, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


def read_healthy(state_file):
    try:
        info = json.loads(Path(state_file).read_text())
        res = _http_call(info["port"], info["token"], "/health", "GET", timeout=1.0)
        if res.get("ok"):
            return info
    except (OSError, ValueError, KeyError, urllib.error.URLError):
        pass
    return None


def cmd_ensure(state_file, idle_timeout, bus_name):
    info = read_healthy(state_file)
    if info:
        return {"ok": True, **info}
    cmd = [
        sys.executable,
        "-I",
        str(Path(__file__).resolve()),
        "--daemon",
        "--state-file",
        str(state_file),
        "--idle-timeout",
        str(idle_timeout),
        "--bus-name",
        bus_name,
    ]
    subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    for _ in range(30):
        time.sleep(0.1)
        info = read_healthy(state_file)
        if info:
            return {"ok": True, **info}
    return {"ok": False, "erro": "MPRIS não iniciou a tempo"}


def cmd_stop(state_file):
    info = read_healthy(state_file)
    if not info:
        return {"ok": True, "stopped": False}
    try:
        _http_call(info["port"], info["token"], "/shutdown", "POST", timeout=1.5)
    except (OSError, urllib.error.URLError):
        pass
    return {"ok": True, "stopped": True}


def main():
    ap = argparse.ArgumentParser()
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--ensure", action="store_true")
    mode.add_argument("--daemon", action="store_true")
    mode.add_argument("--stop", action="store_true")
    ap.add_argument("--state-file", default=str(DEFAULT_STATE_FILE))
    ap.add_argument("--idle-timeout", type=float, default=45.0)
    ap.add_argument("--bus-name", default=BUS_NAME)
    a = ap.parse_args()

    if a.daemon:
        MprisService(a.state_file, a.idle_timeout, a.bus_name).run_daemon()
    elif a.ensure:
        print(json.dumps(cmd_ensure(a.state_file, a.idle_timeout, a.bus_name), ensure_ascii=False))
    else:
        print(json.dumps(cmd_stop(a.state_file), ensure_ascii=False))


if __name__ == "__main__":
    main()
