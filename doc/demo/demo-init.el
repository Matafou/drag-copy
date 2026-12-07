;;; demo-init.el --- Emacs setup for the drag-copy demo GIF  -*- lexical-binding: t; -*-

;;; Commentary:

;; Loaded by make-gif.sh in "emacs -Q" on a virtual X display.  Not
;; part of the package.

;;; Code:

(add-to-list 'load-path
             (expand-file-name "../.." (file-name-directory
                                        (or load-file-name buffer-file-name))))
(require 'drag-copy)
(drag-copy-mode 1)

(setq inhibit-startup-screen t
      ring-bell-function #'ignore
      use-dialog-box nil
      frame-resize-pixelwise t)
(tool-bar-mode -1)
(scroll-bar-mode -1)
(blink-cursor-mode -1)
(setq make-pointer-invisible nil)   ; keep the mouse pointer visible when typing
(setq x-pointer-shape x-pointer-left-ptr) ; arrow over text too, more visible
(add-hook 'emacs-startup-hook (lambda () (set-mouse-color "black")))
(setq-default cursor-in-non-selected-windows nil)
(set-face-attribute 'default nil :family "DejaVu Sans Mono" :height 140)
(setq-default mode-line-format
              '(" " mode-line-buffer-identification))

(require 'server)
(setq server-name (or (getenv "DEMO_SERVER") "drag-copy-demo"))
(server-start)

(defun demo-xy (window pos &optional dx)
  "Screen coordinates (X Y) of the middle of the char at POS in WINDOW.
DX shifts horizontally by that many characters."
  ;; Not `window-absolute-pixel-position': with a header line, it is
  ;; one line too low here.
  (let ((xy (posn-x-y (posn-at-point pos window)))
        (inside (window-inside-pixel-edges window))
        (native (frame-edges nil 'native-edges)))
    (list (+ (nth 0 native) (nth 0 inside) (car xy)
             (/ (frame-char-width) 2)
             (* (or dx 0) (frame-char-width)))
          (+ (nth 1 native) (nth 1 inside) (cdr xy)
             (/ (frame-char-height) 2)))))

(defun demo-find (window string &optional nth)
  "Position of the start of the NTH (default 1st) STRING in WINDOW's buffer."
  (with-current-buffer (window-buffer window)
    (save-excursion
      (goto-char (point-min))
      (search-forward string nil nil (or nth 1))
      (match-beginning 0))))

(defun demo-setup ()
  (set-frame-position nil 0 0)
  (set-frame-size nil 804 433 t)
  (delete-other-windows)
  (let ((src (get-buffer-create "greet.el"))
        (dst (get-buffer-create "notes.el")))
    (with-current-buffer src
      (emacs-lisp-mode)
      (erase-buffer)
      (setq header-line-format
            '(:eval (propertize (concat " " demo--caption)
                                'face '(:weight bold :foreground "white"
                                        :background "#1a5fb4"))))
      (insert ";; Source\n\n"
              "(defun greet (name)\n"
              "  \"Say hello to NAME.\"\n"
              "  (message \"Hello, %s!\" (capitalize name)))\n\n"
              "(greet \"world\")\n"
              "(greet \"Emacs\")\n")
      (goto-char (point-min)))
    (with-current-buffer dst
      (emacs-lisp-mode)
      (erase-buffer)
      (insert ";; Destination: point stays here\n\n")
      (goto-char (point-max)))
    (switch-to-buffer src)
    (let ((bottom (split-window nil nil 'below)))
      (set-window-buffer bottom dst)
      (window-resize (selected-window) (- 11 (window-total-height)))
      (select-window bottom)
      (goto-char (point-max))))
  (message ""))

(defvar demo--caption "")

(defun demo-caption (text)
  "Show TEXT in the header line of the source window."
  (setq demo--caption text)
  (force-mode-line-update t)
  (redisplay t))

(defun demo-win (name)
  (get-buffer-window name))

(add-hook 'emacs-startup-hook #'demo-setup)

;;; demo-init.el ends here
