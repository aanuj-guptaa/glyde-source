# Layout of the download window, read by dmgbuild (see release.sh).
# The background is drawn by Resources/make-dmg-background.swift (600 x 380 points).
import os.path

app_name = defines.get("app_name", "Glyde")
app_path = defines["app_path"]
note_path = defines.get("note_path", "")

format = "UDZO"
compression_level = 9
filesystem = "HFS+"

files = [app_path] + ([note_path] if note_path else [])
symlinks = {"Applications": "/Applications"}

background = defines["background"]
window_rect = ((200, 140), (600, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

icon_size = 128
text_size = 13
arrange_by = None
icon_locations = {
    os.path.basename(app_path): (160, 180),
    "Applications": (440, 180),
}
if note_path:
    icon_locations[os.path.basename(note_path)] = (300, 330)
