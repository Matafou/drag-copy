"""Draw clicks and keys onto the demo recording, then make the GIF.

Usage: overlay.py WORKDIR VIDEO OUT.gif

WORKDIR contains events.log (lines "WALLCLOCK KIND [X Y]", written by
make-gif.sh) and the images ring.png, badge-Ctrl.png, badge-RET.png.
VIDEO must have been recorded with ffmpeg -copyts, so that its start
time is the wall-clock time of its first frame.
"""
import subprocess
import sys

workdir, video, out = sys.argv[1:4]
start = float(subprocess.check_output(
    ['ffprobe', '-v', 'error', '-show_entries', 'format=start_time',
     '-of', 'csv=p=0', video]).decode())

RING_S = 0.35            # how long a click ring stays visible (s)
RING_R = 22              # ring radius (px)
BADGE_X, BADGE_Y = 712, 150

rings, badges, ctrl_from = [], [], None
for line in open(f'{workdir}/events.log'):
    stamp, kind, *args = line.split()
    t = float(stamp) - start
    if kind in ('press', 'release'):
        x, y = map(int, args)
        rings.append((t, t + RING_S, x - RING_R, y - RING_R))
    elif kind == 'ctrl-down':
        ctrl_from = t
    elif kind == 'ctrl-up':
        badges.append(('Ctrl', ctrl_from, t))
    elif kind == 'key-RET':
        badges.append(('RET', t, t + 0.6))


def split(src, label, n):
    """Filter splitting input SRC into N streams LABEL0, LABEL1..."""
    return f'[{src}]split={max(n, 1)}' + ''.join(
        f'[{label}{i}]' for i in range(max(n, 1)))


n_ctrl = sum(name == 'Ctrl' for name, _, _ in badges)
f = ['[0:v]setpts=PTS-STARTPTS[v0]',
     split('1:v', 'r', len(rings)),
     split('2:v', 'c', n_ctrl),
     split('3:v', 'k', len(badges) - n_ctrl)]
# (input stream, x, y, from, to) for each image to draw.
overlays, n_c, n_k = [], 0, 0
for name, a, b in badges:
    if name == 'Ctrl':
        src, n_c = f'c{n_c}', n_c + 1
    else:
        src, n_k = f'k{n_k}', n_k + 1
    overlays.append((src, BADGE_X, BADGE_Y, a, b))
overlays += [(f'r{i}', x, y, a, b) for i, (a, b, x, y) in enumerate(rings)]
cur, k = 'v0', 0
for src, x, y, a, b in overlays:
    k += 1
    f.append(f"[{cur}][{src}]overlay={x}:{y}:shortest=1:"
             f"enable='between(t,{a:.3f},{b:.3f})'[v{k}]")
    cur = f'v{k}'
f += [f'[{cur}]fps=10,scale=656:-1:flags=lanczos,split[g1][g2]',
      '[g1]palettegen=max_colors=64:stats_mode=diff[p]',
      '[g2][p]paletteuse=dither=none:diff_mode=rectangle[out]']

subprocess.check_call(
    ['ffmpeg', '-loglevel', 'error', '-y', '-i', video,
     '-loop', '1', '-i', f'{workdir}/ring.png',
     '-loop', '1', '-i', f'{workdir}/badge-Ctrl.png',
     '-loop', '1', '-i', f'{workdir}/badge-RET.png',
     '-filter_complex', ';'.join(f), '-map', '[out]', '-loop', '0', out])
print(f'{len(rings)} clicks, {len(badges)} keys drawn -> {out}')
