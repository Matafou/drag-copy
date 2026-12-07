#!/bin/bash
# Record the drag-copy demo and write it as an animated GIF.
#
# Usage: doc/demo/make-gif.sh [OUT.gif]      (default: doc/drag-copy.gif)
#
# Runs "emacs -Q" with demo-init.el on a virtual X display (Xvfb), so
# nothing shows on your screen and your mouse is not touched.  Gestures
# are played with xdotool and recorded with ffmpeg; clicks and keys are
# then drawn on the recording by overlay.py.
#
# Needs: Xvfb, xdotool, ffmpeg, ImageMagick (magick), python3, and the
# DejaVu fonts.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out=$(realpath -m "${1:-$here/../drag-copy.gif}")
work=$(mktemp -d)
display=:${DEMO_DISPLAY:-99}
export DISPLAY=$display DEMO_SERVER=drag-copy-demo-$$
xvfb_pid= ffmpeg_pid=

cleanup() {
  [ -n "$ffmpeg_pid" ] && kill -INT "$ffmpeg_pid" 2>/dev/null || true
  emacsclient -s "$DEMO_SERVER" --eval '(kill-emacs)' >/dev/null 2>&1 || true
  [ -n "$xvfb_pid" ] && kill "$xvfb_pid" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

# Images for clicks and keys.
magick -size 44x44 xc:none -stroke "#e01b24" -strokewidth 4 \
       -fill "rgba(224,27,36,0.25)" -draw "circle 22,22 22,4" "$work/ring.png"
for k in Ctrl RET; do
  magick -size 76x34 xc:none -fill "#241f31" -draw "roundrectangle 0,0 75,33 8,8" \
         -fill white -font DejaVu-Sans-Bold -pointsize 18 -gravity center \
         -annotate +0+0 "$k" "$work/badge-$k.png"
done

Xvfb "$display" -screen 0 820x460x24 -nolisten tcp >"$work/xvfb.log" 2>&1 &
xvfb_pid=$!
sleep 1

emacs -Q -l "$here/demo-init.el" >"$work/emacs.log" 2>&1 </dev/null &
for _ in $(seq 50); do
  emacsclient -s "$DEMO_SERVER" --eval t >/dev/null 2>&1 && break
  sleep 0.2
done

ec() { emacsclient -s "$DEMO_SERVER" --eval "$1"; }
ec '(x-focus-frame nil)' >/dev/null
xdotool windowfocus "$(xdotool search --name ' - GNU Emacs' | head -1)"

# --- The scenario ------------------------------------------------------

log=$work/events.log
: >"$log"
caption() { ec "(demo-caption \"$1\")" >/dev/null; }
xy() { ec "(let ((w (demo-win \"greet.el\"))) (demo-xy w $1))" | tr -d '()'; }
find() { echo "(demo-find w \"$1\")"; }
logev() { echo "$(date +%s.%N) $*" >>"$log"; }
where() {   # current pointer position "X Y"
  local X Y SCREEN WINDOW
  eval "$(xdotool getmouselocation --shell)"
  echo "$X $Y"
}

# Move the pointer smoothly from where it is to ($1, $2), in $3 steps.
glide() {
  local x0 y0 i n=${3:-24}
  read -r x0 y0 < <(where)
  for i in $(seq 1 "$n"); do
    xdotool mousemove $((x0 + ($1 - x0) * i / n)) $((y0 + ($2 - y0) * i / n))
    sleep 0.03
  done
}
ctrl_down() { xdotool keydown ctrl; logev ctrl-down; }
ctrl_up() { xdotool keyup ctrl; logev ctrl-up; }
press() { xdotool mousedown 1; logev press "$(where)"; }
release() { xdotool mouseup 1; logev release "$(where)"; }
ret() { xdotool key Return; logev key-RET; }

ec '(demo-setup)' >/dev/null
caption "drag-copy: select text with the mouse, it is inserted at point"
xdotool mousemove 600 110
sleep 0.5

ffmpeg -loglevel error -y -f x11grab -draw_mouse 1 -framerate 20 \
       -video_size 820x460 -i "$display" -c:v libx264 -preset ultrafast \
       -qp 0 -copyts "$work/demo.mkv" &
ffmpeg_pid=$!
sleep 0.7
sleep 2.5

caption "C-mouse-1 drag: copy text to point"
read -r x1 y1 < <(xy "$(find '\"Say')")
read -r x2 y2 < <(xy "(+ $(find 'NAME.\"') 6)")
glide "$x1" "$y1"
sleep 0.4; ctrl_down; sleep 0.5
press; sleep 0.2
glide "$x2" "$y2" 18
sleep 0.4; release
sleep 0.3; ctrl_up
sleep 1.0; ret; sleep 1.5

caption "C-mouse-1 double-click on a paren: copy the whole sexp"
read -r x y < <(xy "$(find '(capitalize')")
glide "$x" "$y"
sleep 0.4; ctrl_down; sleep 0.5
press; sleep 0.06; release
sleep 0.12
press; sleep 0.06; release
sleep 0.3; ctrl_up
sleep 2.0

caption "Point stayed in notes.el, the mouse never went there."
sleep 3.5

kill -INT "$ffmpeg_pid"
wait "$ffmpeg_pid" || true
ffmpeg_pid=

# Sanity check: what was inserted in the destination buffer.
ec '(with-current-buffer "notes.el" (buffer-substring-no-properties (point-min) (point-max)))'

python3 -I "$here/overlay.py" "$work" "$work/demo.mkv" "$out"
