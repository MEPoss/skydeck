# Installer window, read by dmgbuild (see build.sh). background.png has no names under the icons:
# Finder always writes its own, and a selected icon would show both. In black, small and on a dark
# area, they hardly show until then; the title already says what to do.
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
