#!/usr/bin/env python3
"""Pastille de dépôt AirDrop pour Noctalia (GTK3 + layer-shell).

L'API plugin de Noctalia ne reçoit que le drag & drop interne (dragSource ->
dropZone) : un fichier venu de Dolphin/Nautilus n'arrive jamais dans un widget
de barre. Cette pastille comble le manque : une petite surface layer-shell
ancrée sous l'icône AirDrop, qui accepte `text/uri-list` et envoie les fichiers
via l'IPC du plugin.

Usage :
    airdrop-droppad.py [--top 44] [--right 12]

Arrêt : SIGTERM (le script airdrop-ctl.sh s'en charge).
"""
import os
import subprocess
import sys
import urllib.parse

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, Gtk, GtkLayerShell  # noqa: E402

NOCTALIA = "/usr/bin/noctalia"
PLUGIN = "gilles/airdrop"

CSS = b"""
window { background: transparent; }
#pad {
  background: rgba(18, 18, 24, 0.72);
  border: 2px dashed rgba(255, 255, 255, 0.32);
  border-radius: 16px;
  padding: 10px 14px;
}
#pad.hover {
  background: rgba(38, 108, 214, 0.90);
  border-color: rgba(255, 255, 255, 0.95);
}
#title { color: #ffffff; font-size: 12px; font-weight: 600; }
#hint  { color: rgba(255, 255, 255, 0.60); font-size: 10px; }
#pad.hover #hint { color: rgba(255, 255, 255, 0.90); }
"""


def uri_to_path(uri: str):
    parsed = urllib.parse.urlparse(uri)
    if parsed.scheme != "file":
        return None
    path = urllib.parse.unquote(parsed.path)
    return path if os.path.exists(path) else None


class DropPad(Gtk.Window):
    def __init__(self, top: int, right: int):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.set_decorated(False)
        self.set_app_paintable(True)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_resizable(False)
        self.set_name("pad-window")

        GtkLayerShell.init_for_window(self)
        GtkLayerShell.set_namespace(self, "airdrop-droppad")
        GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.RIGHT, True)
        GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, top)
        GtkLayerShell.set_margin(self, GtkLayerShell.Edge.RIGHT, right)
        GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.NONE)

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        box.set_name("pad")
        title = Gtk.Label(label="AirDrop")
        title.set_name("title")
        hint = Gtk.Label(label="Déposer un fichier ici")
        hint.set_name("hint")
        box.pack_start(title, False, False, 0)
        box.pack_start(hint, False, False, 0)

        event_box = Gtk.EventBox()
        event_box.add(box)
        event_box.connect("button-release-event", self.on_click)
        self.add(event_box)

        event_box.drag_dest_set(
            Gtk.DestDefaults.ALL,
            [Gtk.TargetEntry.new("text/uri-list", 0, 0)],
            Gdk.DragAction.COPY,
        )
        event_box.connect("drag-motion", self.on_drag_motion)
        event_box.connect("drag-leave", self.on_drag_leave)
        event_box.connect("drag-data-received", self.on_drag_data)
        self._box = box

    # --- drag & drop -----------------------------------------------------
    def on_drag_motion(self, _w, _ctx, _x, _y, _time):
        self._box.get_style_context().add_class("hover")
        Gdk.drag_status(_ctx, Gdk.DragAction.COPY, _time)
        return True

    def on_drag_leave(self, _w, _ctx, _time):
        self._box.get_style_context().remove_class("hover")

    def on_drag_data(self, _w, ctx, _x, _y, data, _info, _time):
        self._box.get_style_context().remove_class("hover")
        paths = [p for p in (uri_to_path(u) for u in data.get_uris()) if p]
        ctx.finish(True, False, _time)
        if paths:
            self.send(paths)
        return True

    # --- actions ---------------------------------------------------------
    def send(self, paths):
        payload = "\n".join(paths)
        subprocess.Popen(
            [NOCTALIA, "msg", "plugin", f"{PLUGIN}:daemon", "all", "drop", payload],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    def on_click(self, _w, _ev):
        subprocess.Popen(
            [NOCTALIA, "msg", "panel-toggle", f"{PLUGIN}:panel"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return True


def main():
    top, right = 44, 12
    args = sys.argv[1:]
    for i, arg in enumerate(args):
        if arg == "--top" and i + 1 < len(args):
            top = int(args[i + 1])
        elif arg == "--right" and i + 1 < len(args):
            right = int(args[i + 1])

    pad = DropPad(top, right)
    pad.connect("destroy", Gtk.main_quit)
    pad.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
