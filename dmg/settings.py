# Installer window, read by dmgbuild (see build.sh). The white names under the icons are part of
# background.png: Finder always writes its own in black, so those are kept small on a dark area.
import os
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
background = defines["background"]
format = "UDZO"
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
window_rect = ((200, 200), (760, 512))  # 480 of picture + 32 of title bar
icon_size = 112
text_size = 10
icon_locations = {os.path.basename(app): (140, 222), "Applications": (530, 222)}
