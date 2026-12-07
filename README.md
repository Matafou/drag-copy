# drag-copy

![drag-copy demo: copying and moving text to point with C-mouse-1 and C-S-mouse-1](doc/drag-copy.gif)

Select text with the mouse, anywhere, and have it inserted **at point** as
soon as the button is released, without moving point, without touching the
region, and without text properties.  The selection follows the standard
Emacs click rules (`mouse-start-end`): drag to select characters,
double-click to select words (or a whole sexp or string when clicking on a
delimiter), triple-click to select lines; a double or triple click with no
drag is enough.

It is a self-contained take on the idea of the built-in `mouse-copy.el`
(`mouse-drag-secondary-pasting` and `mouse-drag-secondary-moving`), which
follows the same click rules.  The differences are:

- the secondary selection is not used: `mouse-copy.el` works by dragging
  out a secondary selection (`mouse-drag-secondary`) and so overwrites
  both Emacs' secondary selection and the system `SECONDARY` selection.
  `drag-copy` leaves them alone, free for other uses (`M-mouse-1` /
  `M-mouse-2`, other programs).  Only the highlight face is borrowed
  by default (see `drag-copy-face`);
- the inserted text is plain, and the kill ring is left alone when
  copying (unless configured otherwise); moving with `mouse-copy.el` goes
  through `kill-region`;
- a double or triple click is a single, clean operation: one undo step
  cancels it (one in each buffer when moving text between two buffers),
  and it adds at most one entry to the kill ring.  See
  [Multiple clicks](#multiple-clicks) for the details;
- moving inserts the text first and deletes the source afterwards,
  undoing the insertion if the deletion fails.

Like `mouse-copy.el`, dragging above or below the window scrolls it.

## History: XEmacs' `mouse-track-insert`

This brings back a feature that XEmacs had out of the box, with the same
default bindings:

| XEmacs command                  | XEmacs binding  | drag-copy        |
|---------------------------------|-----------------|------------------|
| `mouse-track-insert`            | `C-button1`     | `drag-copy`      |
| `mouse-track-delete-and-insert` | `C-Sh-button1`  | `drag-copy-move` |

As with XEmacs' `mouse-track`, the selection unit (characters, words,
lines) depends on the click count, point does not move, and the selected
text is inserted at point as soon as the button is released (and, for the
second command, deleted from its original place).  See the
[XEmacs manual, "Additional Mouse Operations"](https://www.sxemacs.org/docs/sxemacs/Additional-Mouse-Operations.html)
(SXEmacs copy) and XEmacs'
[`lisp/mouse.el`](https://sources.debian.org/src/xemacs21/21.4.24-9/lisp/mouse.el).
GNU Emacs never had an equivalent in its default configuration;
`mouse-copy.el` is the closest built-in approximation.

## Installation

### With package-vc

Directly from this git repository, with Emacs 30 and `use-package`.
The `release` branch holds the published version (`main` is for
development):

```elisp
(use-package drag-copy
  :vc (:url "https://github.com/Matafou/drag-copy"
       :branch "release" :rev :newest)
  :config (drag-copy-mode 1))
```

`:rev :newest` matters: without it, `use-package` checks out the last
commit that changed the `Version:` header, outside of any branch, and
`package-vc-upgrade` then fails ("You are not currently on a branch").

or, with Emacs 29 or later, once:

```elisp
(package-vc-install
 '(drag-copy :url "https://github.com/Matafou/drag-copy" :branch "release"))
```

then `(drag-copy-mode 1)` in your init file.  Update with
`M-x package-vc-upgrade RET drag-copy`.

### Pinning a revision

Updating with `package-vc-upgrade` installs, and byte-compiles, whatever
has been pushed, without review.  If you prefer to review the code
before running it, pin a commit by its full hash (unlike a branch or a
tag, a hash cannot be moved to other code):

```elisp
(use-package drag-copy
  :vc (:url "https://github.com/Matafou/drag-copy"
       :rev "<full commit hash>")
  :config (drag-copy-mode 1))
```

To update, review the changes, then move the pin by hand:

```sh
cd ~/.emacs.d/elpa/drag-copy
git fetch origin
git log -p HEAD..origin/release     # review
git checkout <new full commit hash>
```

then `M-x package-vc-rebuild RET drag-copy`, restart Emacs, and put the
new hash in your init file (it is only used for fresh installations).
Do not use `package-vc-upgrade` on a pinned package: the checkout is not
on a branch, so `git pull` fails.

The package being a single, short file, installing it as a local file
(see below) and reading it once is an even simpler way to know exactly
what you run.

### As a local file, without package.el

The package is a single file, `drag-copy.el`, with no dependency.  Put it
in some directory, for instance by cloning the repository (update later
with `git pull`):

```sh
git clone -b release https://github.com/Matafou/drag-copy \
    ~/.emacs.d/site-lisp/drag-copy
```

or by just downloading
[`drag-copy.el`](https://raw.githubusercontent.com/Matafou/drag-copy/release/drag-copy.el)
into, say, `~/.emacs.d/site-lisp/drag-copy/`.  Then, in your init file:

```elisp
(add-to-list 'load-path "~/.emacs.d/site-lisp/drag-copy")
(require 'drag-copy)
(drag-copy-mode 1)
```

Optionally, byte-compile the file (`M-x byte-compile-file`).  If you do,
recompile after each update, or set `load-prefer-newer` to `t` so that
an outdated `.elc` is never loaded instead of a newer `.el`.

## Usage

With `drag-copy-mode` on:

| Gesture                            | Effect                              |
|------------------------------------|-------------------------------------|
| `C-mouse-1` drag                   | copy the selected characters to point |
| `C-mouse-1` double click (+ drag)  | copy the word(s) / sexp to point    |
| `C-mouse-1` triple click (+ drag)  | copy the line(s) to point           |
| `C-S-mouse-1`, same gestures       | move the text to point              |

Any other key or button pressed during the drag cancels it (and is then
executed normally); `C-g` cancels too.

This shadows the default `C-down-mouse-1` binding (`mouse-buffer-menu`).

### Using other buttons

Set the options `drag-copy-copy-button` and `drag-copy-move-button`
(a click event with its modifiers, or `nil` for none), for instance to
use Super instead of Control:

```elisp
(setopt drag-copy-copy-button 's-mouse-1
        drag-copy-move-button 's-S-mouse-1)
(drag-copy-mode 1)
```

or with `M-x customize-group RET drag-copy`.  The keymap of the mode is
rebuilt accordingly.  Use `setopt` (Emacs 29+) or
`customize-set-variable` rather than `setq`, which only works if done
before the package is loaded.

With `use-package`, use its `:custom` keyword.  The values are set
before the package is loaded, so the keymap is built directly with the
right buttons.  These are the defaults (Control), to be replaced by the
buttons of your choice:

```elisp
(use-package drag-copy
  :vc (:url "https://github.com/Matafou/drag-copy"
       :branch "release" :rev :newest)
  :custom
  (drag-copy-copy-button 'C-mouse-1)
  (drag-copy-move-button 'C-S-mouse-1)
  :config
  (drag-copy-mode 1))
```

Which modifier?  With mouse-1, in Emacs 30 by default:

| Modifier       | Default binding                              | Note                         |
|----------------|----------------------------------------------|------------------------------|
| `C-` (default) | `mouse-buffer-menu`                          | as in XEmacs                 |
| `C-S-`         | free                                         | default for moving           |
| `M-`, `M-S-`   | secondary selection (`mouse-drag-secondary`) | Alt-click often taken by the window manager |
| `C-M-`         | rectangular region (`mouse-drag-region-rectangle`) | not recommended        |
| `s-`, `s-S-`   | free                                         | Super-click may be taken by the window manager |
| `H-`, `A-`     | free                                         | need a key mapped to Hyper / Alt |

Another button (`mouse-2`, `mouse-3`, extra buttons such as `mouse-8`)
works too.

Alternatively, do not enable the mode at all and bind the commands
directly, in the global map or any other keymap:

```elisp
(drag-copy-bind global-map 'M-mouse-1 #'drag-copy)
(drag-copy-bind global-map 'M-S-mouse-1 #'drag-copy-move)
```

`drag-copy-bind` binds the single, double and triple press events, and
the corresponding release events to `ignore`.  Binding the three press
events is necessary: when only the single-click binding exists, Emacs
uses it for double clicks too, but erases the click count from the event.

## Customization

- `drag-copy-copy-button` (default `C-mouse-1`) and
  `drag-copy-move-button` (default `C-S-mouse-1`): see
  [Using other buttons](#using-other-buttons).
- `drag-copy-kill-ring-save`: also push the text to the kill ring:
  `nil` (never), `t` (always), `move` (only when moving, the default).
- `drag-copy-wait-for-triple-click` (default `t`): after a double click
  without drag, wait up to `double-click-time` for a third click before
  inserting the word.  Without it, a triple click inserts the word, then the
  line.  Set to `nil` for instant word copy if you never triple-click.
- `drag-copy-face` (default `secondary-selection`): highlight of the text
  being selected.
- `drag-copy-auto-scroll` (default `t`): dragging above or below the
  window scrolls it, as with the standard mouse commands (speed:
  `mouse-scroll-delay`, `mouse-scroll-min-lines`).  The insertion point
  does not move, even when dragging in the window where it is.

## Multiple clicks

Emacs sends a triple click as a double click (press and release) followed
by a third press.  To insert the line only, after a double click without
drag `drag-copy` waits up to `double-click-time` (500 ms by default) for a
third press before inserting the word.  The cost is this delay when
copying a word; set `drag-copy-wait-for-triple-click` to `nil` to avoid
it if you never triple-click.

`mouse-copy.el` does not wait, so its triple click is a double click
followed by a third one.  When copying, the word is inserted, then
replaced by the line: two undo steps are needed to cancel it.  When
moving, the word is moved, then the rest of its line: the kill ring
gets two entries, and the line arrives in pieces.

The double and triple presses must be bound explicitly, which
`drag-copy-mode` and `drag-copy-bind` do.  When only the single press is
bound, as `mouse-copy.el` suggests (`M-down-mouse-1`), Emacs runs the
command for double and triple clicks as well, but with the click count
erased from the event: words and lines are then not selected unless the
`double-` and `triple-` events are bound too.

## Notes

- Moving is safe: the text is inserted first and the source deleted after;
  if the source is read-only, the insertion is undone.  Within one buffer a
  move is a single undo step.  Moving text into itself does nothing.
- The selection is limited to the window where the drag started.  It
  scrolls vertically only.

## Development

```sh
make            # compile (warnings are errors), checkdoc, test
make lint       # package-lint (downloaded from MELPA into .deps/)
make gif        # regenerate doc/drag-copy.gif
```

Tests are plain ERT and run in batch mode: mouse events are synthesized
and `read-event` is replaced by a queue.

The demo GIF is recorded by `doc/demo/make-gif.sh` in `emacs -Q` on a
virtual X display (nothing shows on your screen, your mouse is not
touched): gestures are played with `xdotool`, recorded with `ffmpeg`,
and clicks and keys are drawn afterwards by `doc/demo/overlay.py`.  It
needs Xvfb, xdotool, ffmpeg, ImageMagick and python3.

Branches: `main` is for development, `release` is what users get.  To
publish a new version:

1. bump the `Version:` header of `drag-copy.el`, add an entry to
   [Changes](#changes), and commit on `main`;
2. push `main` and wait for the CI to pass;
3. fast-forward `release` to `main`: `git push origin main:release`;
4. optionally, tag it: `git tag -s v0.3.0`, then push the tag.

## Changes

- 0.3.0: dragging above or below the window scrolls it (option
  `drag-copy-auto-scroll`), the selection keeping its unit (characters,
  words, lines).
- 0.2.0: options `drag-copy-copy-button` and `drag-copy-move-button` to
  choose the buttons (with `setopt`, Customize or `use-package`'s
  `:custom`).
- 0.1.0: initial version.

## License

GPL-3.0-or-later.
