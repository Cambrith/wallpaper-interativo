#!/usr/bin/env python3
"""Servidor falso de org.freedesktop.Notifications para testar pomodoro.py num barramento privado.

Variáveis: FAKE_MODE = action | closed | none, FAKE_ACTION (id do botão), FAKE_LOG (arquivo JSON-lines).
Imprime READY quando o nome foi adquirido.
"""
import json
import os
import sys

from gi.repository import Gio, GLib

XML = """<node><interface name="org.freedesktop.Notifications">
<method name="Notify"><arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/>
<arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/>
<arg type="i" direction="in"/><arg type="u" direction="out"/></method>
<method name="CloseNotification"><arg type="u" direction="in"/></method>
<signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
<signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
</interface></node>"""

NID = 7
MODE = os.environ.get("FAKE_MODE", "none")
LOG = os.environ.get("FAKE_LOG")


def log(entry):
    if LOG:
        with open(LOG, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(entry) + "\n")


def on_call(conn, sender, path, iface, method, params, invocation):
    if method == "Notify":
        app, _rid, icon, title, body, actions, _hints, timeout = params.unpack()
        log({"m": "Notify", "app": app, "title": title, "body": body, "actions": actions, "timeout": timeout})
        invocation.return_value(GLib.Variant("(u)", (NID,)))

        def emit():
            if MODE == "action":
                conn.emit_signal(None, path, iface, "ActionInvoked", GLib.Variant("(us)", (NID, os.environ.get("FAKE_ACTION", "iniciar"))))
            elif MODE == "closed":
                conn.emit_signal(None, path, iface, "NotificationClosed", GLib.Variant("(uu)", (NID, 2)))
            return False

        if MODE in ("action", "closed"):
            GLib.timeout_add(300, emit)
    elif method == "CloseNotification":
        log({"m": "Close", "id": params.unpack()[0]})
        invocation.return_value(None)


def on_bus(conn, name):
    node = Gio.DBusNodeInfo.new_for_xml(XML)
    conn.register_object("/org/freedesktop/Notifications", node.interfaces[0], on_call, None, None)


def on_name(conn, name):
    print("READY", flush=True)


loop = GLib.MainLoop()
Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.Notifications", Gio.BusNameOwnerFlags.NONE, on_bus, on_name, lambda *_: sys.exit(1))
loop.run()
