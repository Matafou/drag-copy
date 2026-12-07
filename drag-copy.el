;;; drag-copy.el --- Copy or move mouse-selected text to point  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Pierre Courtieu

;; Author: Pierre Courtieu <Pierre.Courtieu@lecnam.net>
;; Maintainer: Pierre Courtieu <Pierre.Courtieu@lecnam.net>
;; Version: 0.3.0
;; Package-Requires: ((emacs "26.1"))
;; Keywords: mouse, convenience
;; URL: https://github.com/Matafou/drag-copy

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Select some text with the mouse, anywhere, and have it inserted at
;; point as soon as the button is released -- without moving point,
;; without touching the region, and without text properties.  The
;; selection follows the standard Emacs click rules (`mouse-start-end'):
;; drag to select characters, double-click to select words (or a whole
;; sexp / string when clicking on a delimiter), triple-click to select
;; lines; a double or triple click with no drag is enough.
;;
;; This is a self-contained take on the idea of the built-in
;; `mouse-copy.el' (`mouse-drag-secondary-pasting' and
;; `mouse-drag-secondary-moving'), which follows the same click rules.
;; The differences are:
;;
;; - the secondary selection (Emacs' and the system's) is not used,
;;   and stays available for other purposes;
;; - the inserted text is plain (no text properties), and the kill
;;   ring is left alone unless asked otherwise (moving with
;;   `mouse-copy.el' goes through `kill-region');
;; - a double or triple click is a single operation: one undo step
;;   cancels it (one in each buffer when moving text between two
;;   buffers), and it adds at most one entry to the kill ring;
;; - moving inserts first and deletes the source afterwards, undoing
;;   the insertion if the deletion fails.
;;
;; Like `mouse-copy.el', dragging above or below the window scrolls it
;; (see `drag-copy-auto-scroll').
;;
;; Usage:
;;
;;   (drag-copy-mode 1)
;;
;; With the default `drag-copy-mode-map':
;;
;;   C-mouse-1   (drag, double, triple)  copy the selected text to point
;;   C-S-mouse-1 (drag, double, triple)  move the selected text to point
;;
;; Note that this shadows the default C-down-mouse-1 binding
;; (`mouse-buffer-menu').  To use other buttons, set the options
;; `drag-copy-copy-button' and `drag-copy-move-button', for instance:
;;
;;   (setopt drag-copy-copy-button 's-mouse-1
;;           drag-copy-move-button 's-S-mouse-1)
;;
;; or, without the mode, call `drag-copy-bind' on any keymap.
;;
;; History:
;;
;; This brings back a feature that XEmacs had out of the box:
;; `mouse-track-insert', bound to C-button1, and
;; `mouse-track-delete-and-insert', bound to C-Sh-button1.  As with
;; XEmacs' `mouse-track', the selection was by characters, words or
;; lines depending on the click count, and point did not move: the
;; selected text was inserted at point as soon as the button was
;; released (and, for the second command, deleted from its original
;; place).  The default bindings of `drag-copy-mode' are the same.
;; GNU Emacs never had an equivalent in its default configuration;
;; `mouse-copy.el' (see above) is the closest built-in approximation.

;;; Code:

(require 'seq)

(defgroup drag-copy nil
  "Copy or move mouse-selected text to point."
  :group 'mouse
  :prefix "drag-copy-")

(defcustom drag-copy-face 'secondary-selection
  "Face used to highlight the text being selected."
  :type 'face)

(defcustom drag-copy-kill-ring-save 'move
  "Whether copied or moved text is also pushed to the `kill-ring'.
nil means never, t means always, and `move' means only when the
text is moved."
  :type '(choice (const :tag "Never" nil)
                 (const :tag "Always" t)
                 (const :tag "Only when moving" move)))

(defcustom drag-copy-wait-for-triple-click t
  "Whether a double click waits to see if a triple click follows.
A triple click is a double click followed by a third one.  Without
waiting, a triple click would first insert the word (on the
double click), then the line.  When non-nil, after a double click
with no drag, the insertion is delayed until either another event
arrives or `double-click-time' has elapsed; if that event is the
third click, the word is not inserted."
  :type 'boolean)

(defcustom drag-copy-auto-scroll t
  "Whether dragging above or below the window scrolls it.
Scrolling uses `mouse-scroll-subr', like the standard mouse
commands: see `mouse-scroll-delay' and `mouse-scroll-min-lines'."
  :type 'boolean)

;;;; Helpers

(defconst drag-copy--click-modifiers '(click drag down double triple)
  "Event modifiers that describe the click, not the keyboard.")

(defun drag-copy--key-modifiers (event)
  "Return the keyboard modifiers (control, shift...) of EVENT."
  (seq-remove (lambda (m) (memq m drag-copy--click-modifiers))
              (event-modifiers event)))

(defun drag-copy--basic-type (event)
  "Return the basic type of EVENT, like `event-basic-type'.
Unlike `event-basic-type', this also works for an event symbol that
Emacs has not parsed yet (e.g. a fresh `C-mouse-1'): `event-basic-type'
returns nil for it, whereas `event-modifiers' parses it first."
  (ignore (event-modifiers event))
  (event-basic-type event))

(defun drag-copy--same-modifiers-p (e1 e2)
  "Non-nil if events E1 and E2 have the same keyboard modifiers."
  (let ((m1 (drag-copy--key-modifiers e1))
        (m2 (drag-copy--key-modifiers e2)))
    (and (= (length m1) (length m2))
         (seq-every-p (lambda (m) (memq m m2)) m1))))

(defun drag-copy--click-mode (event)
  "Return the `mouse-start-end' mode for EVENT: 0 char, 1 word, 2 line."
  (mod (1- (event-click-count event)) 3))

(defun drag-copy--usable-posn-p (posn window)
  "Non-nil if POSN is a buffer position in the text area of WINDOW.
Fringes and margins are accepted (they map to line starts/ends);
mode line, header line, scroll bars, etc. are not."
  (and (eq (posn-window posn) window)
       (memq (posn-area posn)
             '(nil left-fringe right-fringe left-margin right-margin))
       (integerp (posn-point posn))))

(defun drag-copy--release-p (event down-event)
  "Non-nil if EVENT releases the button pressed in DOWN-EVENT.
Keyboard modifiers are ignored: the user may release Control
before the mouse button."
  (and (consp event)
       (eq (drag-copy--basic-type event)
           (drag-copy--basic-type down-event))
       ;; Note: double and triple clicks have no `click' modifier.
       (not (memq 'down (event-modifiers event)))))

(defun drag-copy--ignorable-event-p (event)
  "Non-nil if EVENT may occur during a drag and should be ignored."
  (memq (car-safe event)
        '(select-window switch-frame help-echo focus-in focus-out)))

(defun drag-copy--double-click-timeout ()
  "Seconds to wait for a potential triple click, or nil not to wait."
  (cond ((integerp double-click-time) (/ double-click-time 1000.0))
        ((eq double-click-time t) 0.5)
        (t nil)))

(defun drag-copy--next-click-pending-p (down-event)
  "Wait briefly and return non-nil if the next click follows DOWN-EVENT.
The event read, if any, is pushed back to `unread-command-events',
so that it is executed normally (typically by this very package,
with a higher click count)."
  (let* ((timeout (drag-copy--double-click-timeout))
         (next (and timeout (read-event nil nil timeout))))
    (when next
      (push next unread-command-events)
      (and (consp next)
           (memq 'down (event-modifiers next))
           (eq (drag-copy--basic-type next)
               (drag-copy--basic-type down-event))
           (= (event-click-count next) (1+ (event-click-count down-event)))
           (drag-copy--same-modifiers-p next down-event)))))

;;;; Tracking the mouse

(defun drag-copy--scroll-amount (window)
  "Return how many lines to scroll WINDOW, given the mouse position.
Return a negative number if the mouse is above WINDOW, a positive one
if it is below (or on its mode line), and nil otherwise.  This is the
computation done by `mouse-drag-secondary'."
  (let* ((pos (mouse-position))
         (row (cddr pos))
         (edges (window-edges window))
         (top (nth 1 edges))
         (bottom (if (window-minibuffer-p window)
                     (nth 3 edges)
                   (1- (nth 3 edges))))) ; Do not count the mode line.
    (when (and row (eq (car pos) (window-frame window)))
      (cond ((< row top) (- row top))
            ((>= row bottom) (1+ (- row bottom)))))))

(defun drag-copy--scroll (window buffer jump ov start update-to)
  "Scroll WINDOW showing BUFFER by JUMP lines until new input arrives.
OV is the selection overlay and START the position where the drag
started.  UPDATE-TO is a function of a buffer position that sets the
selection from START to that position, by characters, words or lines."
  (let* ((far-edge (lambda ()
                     (if (> jump 0) (overlay-end ov) (overlay-start ov))))
         (adjust (lambda () (funcall update-to (funcall far-edge)))))
    (with-current-buffer buffer
      ;; `mouse-scroll-subr' stretches OV from START to the newly
      ;; visible text, by characters; ADJUST rounds the selection to
      ;; words or lines.  ADJUST is not supported before Emacs 27.
      (if (>= (or (cdr (func-arity 'mouse-scroll-subr)) 0) 5)
          (mouse-scroll-subr window jump ov start adjust)
        (mouse-scroll-subr window jump ov start)))
    (funcall adjust)))


(defun drag-copy--track (down-event)
  "Track the mouse after DOWN-EVENT and return the selected text range.
Return a list (BUFFER BEG END RELEASE-EVENT), or nil if the drag
was aborted.  An event other than mouse motion or the matching
button release aborts the drag and is pushed back to
`unread-command-events'."
  (let* ((posn (event-start down-event))
         (window (posn-window posn)))
    (when (and (windowp window) (drag-copy--usable-posn-p posn window))
      (let* ((buffer (window-buffer window))
             (start (posn-point posn))
             (mode (drag-copy--click-mode down-event))
             (range (with-current-buffer buffer
                      (mouse-start-end start start mode)))
             (ov (make-overlay (car range) (cadr range) buffer))
             (update-to (lambda (pos)
                          (let ((r (with-current-buffer buffer
                                     (mouse-start-end start pos mode))))
                            (move-overlay ov (car r) (cadr r)))))
             (update (lambda (p)
                       (when (drag-copy--usable-posn-p p window)
                         (funcall update-to (posn-point p)))))
             result)
        (overlay-put ov 'face drag-copy-face)
        (overlay-put ov 'window window)
        (unwind-protect
            (track-mouse
              ;; As `mouse-drag-track': with `track-mouse' set to t,
              ;; events over the tool bar or the tab bar are reported
              ;; as happening there, which breaks a drag started in the
              ;; window body below these bars (bug#51794).  Any other
              ;; non-nil value behaves as t in older Emacsen.
              (setq track-mouse 'drag-tracking)
              (let (event done)
                (while (not done)
                  (setq event (read-event))
                  (cond
                   ((mouse-movement-p event)
                    (let ((p (event-start event)))
                      (if (drag-copy--usable-posn-p p window)
                          (funcall update-to (posn-point p))
                        (let ((jump (and drag-copy-auto-scroll
                                         (drag-copy--scroll-amount window))))
                          (when jump
                            (drag-copy--scroll window buffer jump ov start
                                               update-to))))))
                   ((drag-copy--ignorable-event-p event))
                   ((drag-copy--release-p event down-event)
                    ;; Motion events may be coalesced: trust the release.
                    (funcall update (event-end event))
                    (setq result (list buffer (overlay-start ov)
                                       (overlay-end ov) event)
                          done t))
                   (t
                    (push event unread-command-events)
                    (setq done t))))))
          (delete-overlay ov))
        result))))

;;;; Inserting

(defun drag-copy--transfer (buffer beg end &optional move)
  "Insert at point the text between BEG and END in BUFFER.
The text is inserted without properties.  If MOVE is non-nil,
delete the source text afterwards.  The insertion is done first,
so that nothing is lost if the destination is read-only; if the
deletion then fails, the insertion is undone.  Moving text into
itself does nothing.  Return the text, or nil if nothing was done."
  (let ((text (with-current-buffer buffer
                (buffer-substring-no-properties beg end))))
    (unless (and move (eq buffer (current-buffer)) (< beg (point) end))
      (barf-if-buffer-read-only)
      (let ((src-beg (with-current-buffer buffer (copy-marker beg t)))
            (src-end (with-current-buffer buffer (copy-marker end nil)))
            (ins-beg (point-marker)))
        (unwind-protect
            (progn
              (push-mark nil t)
              (insert text)
              (when move
                (condition-case err
                    (with-current-buffer buffer
                      (delete-region src-beg src-end))
                  (error
                   (delete-region ins-beg (+ ins-beg (length text)))
                   (signal (car err) (cdr err)))))
              (when (if (eq drag-copy-kill-ring-save 'move)
                        move
                      drag-copy-kill-ring-save)
                (kill-new text))
              text)
          (set-marker src-beg nil)
          (set-marker src-end nil)
          (set-marker ins-beg nil))))))

(defun drag-copy--run (down-event move)
  "Select text from DOWN-EVENT and copy it (or MOVE it) to point."
  (let ((dest (point-marker))
        sel)
    (unwind-protect
        (setq sel (drag-copy--track down-event))
      ;; Scrolling the selected window during the drag moves its
      ;; point: go back to the insertion point.
      (goto-char dest)
      (set-marker dest nil))
    (pcase sel
      (`(,buffer ,beg ,end ,release)
       (unless (or (= beg end)
                   (and drag-copy-wait-for-triple-click
                        (= (drag-copy--click-mode down-event) 1)
                        (not (memq 'drag (event-modifiers release)))
                        (drag-copy--next-click-pending-p down-event)))
         (drag-copy--transfer buffer beg end move))))))

;;;; Commands

;;;###autoload
(defun drag-copy (event)
  "Select text with the mouse and insert a copy of it at point.
EVENT must be a button-down event.  Drag to select characters;
double-click (and optionally drag) to select words, or a whole
sexp or string when clicking on a delimiter; triple-click to
select lines.  Point does not move to the clicked window."
  (interactive "e")
  (drag-copy--run event nil))

;;;###autoload
(defun drag-copy-move (event)
  "Select text with the mouse and move it to point.
Like `drag-copy' (which see for EVENT), but delete the source."
  (interactive "e")
  (drag-copy--run event t))

;;;###autoload
(defun drag-copy-bind (map button command)
  "Bind COMMAND to single, double and triple presses of BUTTON in MAP.
BUTTON is a click event symbol with keyboard modifiers, such as
`C-mouse-1' or `M-S-mouse-2'.  The corresponding release events
are bound to `ignore', so that they do nothing if the drag is
aborted.  All three click counts must be bound: when
only the single-click binding exists, Emacs runs it for double
clicks too, but with the click count erased from the event."
  (let* ((ev button)
         (mods (drag-copy--key-modifiers ev))
         (base (drag-copy--basic-type ev)))
    (dolist (count '(nil double triple))
      (let ((keymods (append mods (and count (list count)))))
        (define-key map (vector (event-convert-list
                                 (append keymods (list 'down base))))
          command)
        (define-key map (vector (event-convert-list
                                 (append keymods (list base))))
          #'ignore)
        (define-key map (vector (event-convert-list
                                 (append keymods (list 'drag base))))
          #'ignore)))))

;;;; Minor mode

(defvar drag-copy-mode-map (make-sparse-keymap)
  "Keymap for `drag-copy-mode'.
It is rebuilt from `drag-copy-copy-button' and `drag-copy-move-button'
when the package is loaded and whenever one of these options is set
with `setopt' or Customize; bindings added to it by hand are then lost.")

(defvar drag-copy-copy-button)
(defvar drag-copy-move-button)

(defun drag-copy--update-map ()
  "Rebuild `drag-copy-mode-map' from the button options."
  (setcdr drag-copy-mode-map nil)
  (let ((copy (and (boundp 'drag-copy-copy-button) drag-copy-copy-button))
        (move (and (boundp 'drag-copy-move-button) drag-copy-move-button)))
    (when copy (drag-copy-bind drag-copy-mode-map copy #'drag-copy))
    (when move (drag-copy-bind drag-copy-mode-map move #'drag-copy-move))))

(defun drag-copy--set-button (symbol value)
  "Set SYMBOL to VALUE, a mouse button or nil, and update the keymap."
  (unless (or (null value)
              (and (symbolp value)
                   (string-match-p
                    "\\`mouse-[0-9]+\\'"
                    (symbol-name (drag-copy--basic-type value)))))
    (user-error "%s: not a mouse button: %S" symbol value))
  (set-default symbol value)
  (drag-copy--update-map))

(defcustom drag-copy-copy-button 'C-mouse-1
  "Mouse button, with modifiers, copying text in `drag-copy-mode'.
For instance `C-mouse-1' (the default, as in XEmacs) or `s-mouse-1'.
Single, double and triple presses are all bound.  nil means no
button.  After the package is loaded, set this option with
`setopt' or Customize (not `setq'), so that the keymap is updated."
  :type '(choice (const :tag "None" nil)
                 (symbol :tag "Button (e.g. C-mouse-1)"))
  :set #'drag-copy--set-button)

(defcustom drag-copy-move-button 'C-S-mouse-1
  "Mouse button, with modifiers, moving text in `drag-copy-mode'.
See `drag-copy-copy-button'."
  :type '(choice (const :tag "None" nil)
                 (symbol :tag "Button (e.g. C-S-mouse-1)"))
  :set #'drag-copy--set-button)

;;;###autoload
(define-minor-mode drag-copy-mode
  "Global minor mode to copy or move mouse-selected text to point.
\\<drag-copy-mode-map>
\\{drag-copy-mode-map}"
  :global t
  :keymap drag-copy-mode-map
  :group 'drag-copy)

(provide 'drag-copy)
;;; drag-copy.el ends here
