# Settings for dmgbuild. Paths are relative to the repository root.
format = "UDZO"
filesystem = "HFS+"
files = ["build/启动台.app"]
symlinks = {"Applications": "/Applications"}
background = "build/Artwork/Install.png"
icon = "build/Artwork/AppIcon.icns"
window_rect = ((180, 150), (680, 404))
icon_locations = {"启动台.app": (169, 187), "Applications": (511, 187)}
icon_size = 140
text_size = 15
default_view = "icon-view"
show_icon_preview = True
show_sidebar = False
show_toolbar = False
show_status_bar = False
show_pathbar = False
