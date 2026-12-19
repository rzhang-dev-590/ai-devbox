#!/bin/bash
set -euo pipefail
# shellcheck source=/dev/null
. "${DBX_LIB:-/usr/local/lib/devbox}/lib.sh"
# desc: GUI development without a desktop: Xvfb + screenshots (xshot), GTK/Qt/SDL/OpenGL/X11 headers, Tk.  dev=0 skips the -dev packages
dbx_apt_need xvfb xauth x11-utils x11-xserver-utils xdotool xclip imagemagick mesa-utils libgl1-mesa-dri \
  python3-tk fonts-noto-cjk fonts-noto-color-emoji fonts-dejavu libxtst6 libxrender1 libxi6
if [ "$(dbx_opt dev 1)" = 1 ]; then
  dbx_apt_need libgtk-3-dev libgtk-4-dev qt6-base-dev qt6-tools-dev tk-dev libsdl2-dev libx11-dev libxext-dev libxrandr-dev \
    libxi-dev libxcursor-dev libglu1-mesa-dev libglfw3-dev
fi
