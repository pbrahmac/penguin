# dmgbuild settings for Penguin.
#
# Invoked by scripts/make-dmg.sh:
#   python3 -m dmgbuild -s scripts/dmg-settings.py \
#       -D app=/path/to/Penguin.app \
#       -D background=/path/to/dmg-background.png \
#       -D volume_icon=/path/to/AppIcon.icns \
#       "Penguin" Penguin-0.1.1.dmg

import os.path

app = defines['app']
appname = os.path.basename(app)

volume_name = defines.get('volume_name', 'Penguin')
background = defines['background']
volume_icon = defines.get('volume_icon')

format = 'UDZO'
filesystem = 'HFS+'

files = [app]
symlinks = {'Applications': '/Applications'}

icon = volume_icon
background = background

window_rect = ((180, 160), (600, 400))
default_view = 'icon-view'
icon_size = 112
text_size = 13
label_pos = 'bottom'
arrange_by = 'none'

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_locations = {
    appname: (165, 210),
    'Applications': (435, 210),
}
