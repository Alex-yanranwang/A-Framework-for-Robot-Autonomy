#!/bin/bash
# Start VNC stack inside the container (Xvfb, fluxbox, x11vnc, noVNC)
export DISPLAY=:99

pgrep -f Xvfb > /dev/null || (nohup Xvfb :99 -screen 0 1280x720x24 > /dev/null 2>&1 &)
sleep 0.5

mkdir -p ~/.fluxbox
cat > ~/.fluxbox/apps <<'APPS'
[app] (.*) {1}
  [Maximized] {yes}
APPS
pgrep -f fluxbox > /dev/null || (DISPLAY=:99 nohup fluxbox > /dev/null 2>&1 &)
pgrep -f x11vnc > /dev/null || (nohup x11vnc -display :99 -forever -nopw -shared -rfbport 5900 > /dev/null 2>&1 &)
pgrep -f websockify > /dev/null || (nohup websockify --web /usr/share/novnc 6080 localhost:5900 > /dev/null 2>&1 &)
sleep 1

echo "VNC stack running."
