;;; drag-copy-test.el --- Tests for drag-copy  -*- lexical-binding: t; -*-

;;; Commentary:

;; Mouse events are synthesized; `read-event' is replaced by a function
;; popping events from a list, so that the tests never block in batch
;; mode.  When the list is empty, a `read-event' with a timeout returns
;; nil (the timeout elapsed), one without a timeout is a test failure.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'drag-copy)

(defvar drag-copy-test--events nil
  "Events returned by the fake `read-event'.")

(defun drag-copy-test--read-event (&optional _prompt _inherit timeout)
  "Fake `read-event': pop `drag-copy-test--events'.
The symbol `QUIT' in the list signals `quit'.  TIMEOUT is honored
by returning nil when no event is left."
  (cond
   (drag-copy-test--events
    (let ((ev (pop drag-copy-test--events)))
      (if (eq ev 'QUIT) (signal 'quit nil) ev)))
   (timeout nil)
   (t (error "Test bug: read-event called with no event left"))))

(defun drag-copy-test--posn (pos &optional area window)
  "A posn for buffer position POS in WINDOW, in AREA (nil = text)."
  (list (or window (selected-window)) (or area pos) '(0 . 0) 0 nil pos
        nil nil nil nil))

(defun drag-copy-test--ev (type pos &optional count area)
  "A mouse event of TYPE at POS with click COUNT, in AREA."
  (if count
      (list type (drag-copy-test--posn pos area) count)
    (list type (drag-copy-test--posn pos area))))

(defun drag-copy-test--move (pos &optional area)
  "A mouse motion event to POS, in AREA."
  (list 'mouse-movement (drag-copy-test--posn pos area)))

(defun drag-copy-test--drag (type from to &optional count)
  "A drag release event of TYPE from FROM to TO with click COUNT."
  (append (list type (drag-copy-test--posn from) (drag-copy-test--posn to))
          (and count (list count))))

(defmacro drag-copy-test--with (src-text dst-text &rest body)
  "Run BODY with buffer `src' showing SRC-TEXT in the selected window.
BODY runs in buffer `dst' containing DST-TEXT, point at its end."
  (declare (indent 2) (debug t))
  `(let ((src (generate-new-buffer "src"))
         (dst (generate-new-buffer "dst"))
         (kill-ring nil)
         (kill-ring-yank-pointer nil)
         (unread-command-events nil)
         (drag-copy-test--events nil)
         (drag-copy-kill-ring-save 'move)
         (drag-copy-wait-for-triple-click t)
         (old-buf (window-buffer (selected-window))))
     (ignore src dst)
     (unwind-protect
         (cl-letf (((symbol-function 'read-event)
                    #'drag-copy-test--read-event))
           (with-current-buffer src (insert ,src-text))
           (set-window-buffer (selected-window) src)
           (with-current-buffer dst
             (insert ,dst-text)
             ,@body))
       (set-window-buffer (selected-window) old-buf)
       (kill-buffer src)
       (kill-buffer dst))))

(defun drag-copy-test--press (command down &rest events)
  "Run COMMAND on DOWN, with EVENTS queued.  Return remaining events."
  (setq drag-copy-test--events events)
  (funcall command down)
  drag-copy-test--events)

(defun drag-copy-test--no-overlay (buffer)
  "Assert that BUFFER has no overlay left."
  (with-current-buffer buffer
    (should-not (overlays-in (point-min) (point-max)))))

;;;; Selection

(ert-deftest drag-copy-test-drag-chars ()
  (drag-copy-test--with "foo bar baz" ">"
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 5 1)
                           (drag-copy-test--move 6)
                           (drag-copy-test--move 8)
                           (drag-copy-test--drag 'C-drag-mouse-1 5 8))
    (should (equal (buffer-string) ">bar"))
    (should (= (point) 5))
    (should (equal (with-current-buffer src (buffer-string)) "foo bar baz"))
    (should-not kill-ring)
    (drag-copy-test--no-overlay src)))

(ert-deftest drag-copy-test-drag-backwards ()
  (drag-copy-test--with "foo bar baz" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 8 1)
                           (drag-copy-test--move 5)
                           (drag-copy-test--drag 'C-drag-mouse-1 8 5))
    (should (equal (buffer-string) "bar"))))

(ert-deftest drag-copy-test-release-position-wins ()
  "Motion events may be coalesced: the release position is used."
  (drag-copy-test--with "foo bar baz" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--move 2)
                           (drag-copy-test--drag 'C-drag-mouse-1 1 8))
    (should (equal (buffer-string) "foo bar"))))

(ert-deftest drag-copy-test-simple-click-does-nothing ()
  (drag-copy-test--with "foo bar" "x"
    (should-not (drag-copy-test--press #'drag-copy
                                       (drag-copy-test--ev 'C-down-mouse-1 2 1)
                                       (drag-copy-test--ev 'C-mouse-1 2 1)))
    (should (equal (buffer-string) "x"))
    (should-not unread-command-events)))

(ert-deftest drag-copy-test-double-click-word ()
  "A double click with no drag copies the word, after a timeout."
  (drag-copy-test--with "foo bar baz" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-double-down-mouse-1 6 2)
                           (drag-copy-test--ev 'C-double-mouse-1 6 2))
    (should (equal (buffer-string) "bar"))))

(ert-deftest drag-copy-test-double-click-then-other-event ()
  "An event after a double click is not a triple click: it is replayed."
  (drag-copy-test--with "foo bar baz" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-double-down-mouse-1 6 2)
                           (drag-copy-test--ev 'C-double-mouse-1 6 2)
                           ?a)
    (should (equal (buffer-string) "bar"))
    (should (equal unread-command-events '(?a)))))

(ert-deftest drag-copy-test-double-click-drag-words ()
  (drag-copy-test--with "foo bar baz qux" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-double-down-mouse-1 6 2)
                           (drag-copy-test--move 10)
                           (drag-copy-test--drag 'C-double-drag-mouse-1 6 10 2))
    (should (equal (buffer-string) "bar baz"))))

(ert-deftest drag-copy-test-double-click-sexp ()
  (drag-copy-test--with "(a (b c) d) e" ""
    (with-current-buffer src (emacs-lisp-mode))
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-double-down-mouse-1 4 2)
                           (drag-copy-test--ev 'C-double-mouse-1 4 2))
    (should (equal (buffer-string) "(b c)"))))

(ert-deftest drag-copy-test-triple-click-line-only ()
  "A triple click copies the line, not the word and then the line."
  (drag-copy-test--with "foo bar\nsecond\n" ""
    (should-not
     (drag-copy-test--press #'drag-copy
                            (drag-copy-test--ev 'C-down-mouse-1 6 1)
                            (drag-copy-test--ev 'C-mouse-1 6 1)))
    (let ((triple (drag-copy-test--ev 'C-triple-down-mouse-1 6 3)))
      (drag-copy-test--press #'drag-copy
                             (drag-copy-test--ev 'C-double-down-mouse-1 6 2)
                             (drag-copy-test--ev 'C-double-mouse-1 6 2)
                             triple)
      (should (equal (buffer-string) ""))
      (should (equal unread-command-events (list triple)))
      (setq unread-command-events nil)
      (drag-copy-test--press #'drag-copy triple
                             (drag-copy-test--ev 'C-triple-mouse-1 6 3)))
    (should (equal (buffer-string) "foo bar\n"))))

(ert-deftest drag-copy-test-triple-click-other-modifiers ()
  "A third click with other modifiers is not our triple click."
  (drag-copy-test--with "foo bar" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-double-down-mouse-1 6 2)
                           (drag-copy-test--ev 'C-double-mouse-1 6 2)
                           (drag-copy-test--ev 'triple-down-mouse-1 6 3))
    (should (equal (buffer-string) "bar"))))

(ert-deftest drag-copy-test-no-wait-option ()
  (drag-copy-test--with "foo bar" ""
    (setq drag-copy-wait-for-triple-click nil)
    (should (equal (drag-copy-test--press
                    #'drag-copy
                    (drag-copy-test--ev 'C-double-down-mouse-1 6 2)
                    (drag-copy-test--ev 'C-double-mouse-1 6 2)
                    ?a)
                   '(?a)))
    (should (equal (buffer-string) "bar"))))

(ert-deftest drag-copy-test-no-properties ()
  (drag-copy-test--with "" ""
    (with-current-buffer src
      (insert (propertize "bold" 'face 'bold 'read-only t)))
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--drag 'C-drag-mouse-1 1 5))
    (should (equal (buffer-string) "bold"))
    (should-not (text-properties-at 1))))

;;;; Event handling during the drag

(ert-deftest drag-copy-test-control-released-first ()
  "Releasing Control before the button still completes the drag."
  (drag-copy-test--with "foo bar" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--drag 'drag-mouse-1 1 4))
    (should (equal (buffer-string) "foo"))))

(ert-deftest drag-copy-test-key-aborts ()
  "A key pressed during the drag aborts it and is replayed."
  (drag-copy-test--with "foo bar" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--move 4)
                           ?a)
    (should (equal (buffer-string) ""))
    (should (equal unread-command-events '(?a)))
    (drag-copy-test--no-overlay src)))

(ert-deftest drag-copy-test-other-button-aborts ()
  (drag-copy-test--with "foo bar" ""
    (let ((other (drag-copy-test--ev 'mouse-3 4)))
      (drag-copy-test--press #'drag-copy
                             (drag-copy-test--ev 'C-down-mouse-1 1 1)
                             (drag-copy-test--move 4)
                             other)
      (should (equal (buffer-string) ""))
      (should (equal unread-command-events (list other))))))

(ert-deftest drag-copy-test-quit-cleans-up ()
  (drag-copy-test--with "foo bar" ""
    ;; `should-error' does not catch `quit', which is not an `error'.
    (should (eq (condition-case nil
                    (drag-copy-test--press
                     #'drag-copy
                     (drag-copy-test--ev 'C-down-mouse-1 1 1)
                     (drag-copy-test--move 4)
                     'QUIT)
                  (quit 'quit))
                'quit))
    (should (equal (buffer-string) ""))
    (drag-copy-test--no-overlay src)))

(ert-deftest drag-copy-test-ignorable-events ()
  (drag-copy-test--with "foo bar" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (list 'select-window
                                 (drag-copy-test--posn 3))
                           (drag-copy-test--drag 'C-drag-mouse-1 1 4))
    (should (equal (buffer-string) "foo"))))

(ert-deftest drag-copy-test-mode-line-ignored ()
  "Motion over the mode line does not change the selection."
  (drag-copy-test--with "foo bar" ""
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--move 4)
                           (drag-copy-test--move 8 'mode-line)
                           (list 'C-drag-mouse-1 (drag-copy-test--posn 1)
                                 (drag-copy-test--posn 8 'mode-line)))
    (should (equal (buffer-string) "foo"))))

;;;; Moving and the kill ring

(ert-deftest drag-copy-test-copy-kill-ring-option ()
  (drag-copy-test--with "foo bar" ""
    (setq drag-copy-kill-ring-save t)
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--drag 'C-drag-mouse-1 1 4))
    (should (equal kill-ring '("foo")))))

(ert-deftest drag-copy-test-move-other-buffer ()
  (drag-copy-test--with "foo bar" ">"
    (drag-copy-test--press #'drag-copy-move
                           (drag-copy-test--ev 'C-S-down-mouse-1 1 1)
                           (drag-copy-test--drag 'C-S-drag-mouse-1 1 5))
    (should (equal (buffer-string) ">foo "))
    (should (equal (with-current-buffer src (buffer-string)) "bar"))
    (should (equal kill-ring '("foo ")))))

(ert-deftest drag-copy-test-move-no-kill-option ()
  (drag-copy-test--with "foo bar" ""
    (setq drag-copy-kill-ring-save nil)
    (drag-copy-test--press #'drag-copy-move
                           (drag-copy-test--ev 'C-S-down-mouse-1 1 1)
                           (drag-copy-test--drag 'C-S-drag-mouse-1 1 4))
    (should (equal (buffer-string) "foo"))
    (should-not kill-ring)))

(ert-deftest drag-copy-test-move-into-read-only ()
  "Moving into a read-only buffer fails without losing the source."
  (drag-copy-test--with "foo bar" ""
    (setq buffer-read-only t)
    (should-error (drag-copy-test--press
                   #'drag-copy-move
                   (drag-copy-test--ev 'C-S-down-mouse-1 1 1)
                   (drag-copy-test--drag 'C-S-drag-mouse-1 1 4))
                  :type 'buffer-read-only)
    (should (equal (with-current-buffer src (buffer-string)) "foo bar"))
    (should-not kill-ring)))

(ert-deftest drag-copy-test-move-from-read-only ()
  "Moving from a read-only buffer fails and inserts nothing."
  (drag-copy-test--with "foo bar" "x"
    (with-current-buffer src (setq buffer-read-only t))
    (should-error (drag-copy-test--press
                   #'drag-copy-move
                   (drag-copy-test--ev 'C-S-down-mouse-1 1 1)
                   (drag-copy-test--drag 'C-S-drag-mouse-1 1 4))
                  :type 'buffer-read-only)
    (should (equal (buffer-string) "x"))
    (should (equal (with-current-buffer src (buffer-string)) "foo bar"))
    (should-not kill-ring)))

(ert-deftest drag-copy-test-copy-from-read-only ()
  (drag-copy-test--with "foo bar" ""
    (with-current-buffer src (setq buffer-read-only t))
    (drag-copy-test--press #'drag-copy
                           (drag-copy-test--ev 'C-down-mouse-1 1 1)
                           (drag-copy-test--drag 'C-drag-mouse-1 1 4))
    (should (equal (buffer-string) "foo"))))

(defmacro drag-copy-test--same-buffer (text point from to expected)
  "Move FROM..TO to POINT in a buffer containing TEXT; expect EXPECTED."
  `(drag-copy-test--with ,text ""
     (with-current-buffer src
       (goto-char ,point)
       (drag-copy-test--press #'drag-copy-move
                              (drag-copy-test--ev 'C-S-down-mouse-1 ,from 1)
                              (drag-copy-test--drag 'C-S-drag-mouse-1
                                                    ,from ,to))
       (should (equal (buffer-string) ,expected)))))

(ert-deftest drag-copy-test-move-same-buffer ()
  ;; Source after point.
  (drag-copy-test--same-buffer "abc XYZ" 1 5 8 "XYZabc ")
  ;; Source before point.
  (drag-copy-test--same-buffer "XYZ abc" 8 1 4 " abcXYZ")
  ;; Point at either boundary of the source: no change.
  (drag-copy-test--same-buffer "abcXYZdef" 4 4 7 "abcXYZdef")
  (drag-copy-test--same-buffer "abcXYZdef" 7 4 7 "abcXYZdef")
  ;; Point strictly inside the source: nothing happens.
  (drag-copy-test--same-buffer "abcXYZdef" 5 4 7 "abcXYZdef"))

(ert-deftest drag-copy-test-move-same-buffer-single-undo ()
  (drag-copy-test--with "" ""
    (with-current-buffer src
      (buffer-enable-undo)
      (insert "abc XYZ")
      (undo-boundary)
      (goto-char 1)
      (drag-copy-test--press #'drag-copy-move
                             (drag-copy-test--ev 'C-S-down-mouse-1 5 1)
                             (drag-copy-test--drag 'C-S-drag-mouse-1 5 8))
      (should (equal (buffer-string) "XYZabc "))
      (undo-boundary)
      (let ((last-command nil)) (undo))
      (should (equal (buffer-string) "abc XYZ")))))

;;;; Key bindings

(ert-deftest drag-copy-test-bindings ()
  (dolist (b '(([C-down-mouse-1] . drag-copy)
               ([C-double-down-mouse-1] . drag-copy)
               ([C-triple-down-mouse-1] . drag-copy)
               ([C-S-down-mouse-1] . drag-copy-move)
               ([C-S-double-down-mouse-1] . drag-copy-move)
               ([C-S-triple-down-mouse-1] . drag-copy-move)
               ([C-mouse-1] . ignore)
               ([C-double-mouse-1] . ignore)
               ([C-triple-drag-mouse-1] . ignore)))
    (should (eq (lookup-key drag-copy-mode-map (car b)) (cdr b)))))

(ert-deftest drag-copy-test-mode-activates-map ()
  (let ((was drag-copy-mode))
    (unwind-protect
        (progn
          (drag-copy-mode 1)
          (should (eq (key-binding [C-double-down-mouse-1]) 'drag-copy))
          (drag-copy-mode -1)
          (should-not (eq (key-binding [C-double-down-mouse-1]) 'drag-copy)))
      (drag-copy-mode (if was 1 -1)))))

(ert-deftest drag-copy-test-bind-custom-button ()
  (let ((map (make-sparse-keymap)))
    (drag-copy-bind map 'M-S-mouse-2 #'drag-copy-move)
    (should (eq (lookup-key map [M-S-down-mouse-2]) 'drag-copy-move))
    (should (eq (lookup-key map [M-S-triple-down-mouse-2]) 'drag-copy-move))
    (should (eq (lookup-key map [M-S-double-drag-mouse-2]) 'ignore))))

;;;; Auto-scroll

(defvar drag-copy-test--scroll-calls nil
  "Jumps passed to the fake `mouse-scroll-subr'.")

(defmacro drag-copy-test--with-scroll (row far &rest body)
  "Run BODY with the mouse at frame ROW and a fake `mouse-scroll-subr'.
The fake scroll moves point to FAR, the far edge of the newly visible
text, stretches the overlay to it and calls ADJUST, as the real one
does."
  (declare (indent 2) (debug t))
  `(let ((drag-copy-test--scroll-calls nil))
     (cl-letf (((symbol-function 'mouse-position)
                (lambda () (cons (selected-frame) (cons 0 ,row))))
               ((symbol-function 'mouse-scroll-subr)
                (lambda (_window jump &optional overlay start adjust)
                  (push jump drag-copy-test--scroll-calls)
                  (goto-char ,far)
                  (move-overlay overlay (min start ,far) (max start ,far))
                  (when adjust (funcall adjust)))))
       ,@body)))

(defun drag-copy-test--bottom-row ()
  "A frame row below the text area of the selected window."
  (+ 2 (nth 3 (window-edges))))

(ert-deftest drag-copy-test-scroll-down ()
  "Dragging below the window scrolls it and extends the selection."
  (drag-copy-test--with "foo bar baz qux" ""
    (drag-copy-test--with-scroll (drag-copy-test--bottom-row) 12
      (drag-copy-test--press
       #'drag-copy
       (drag-copy-test--ev 'C-down-mouse-1 1 1)
       (drag-copy-test--move 4)
       (drag-copy-test--move 12 'mode-line)
       (list 'C-drag-mouse-1 (drag-copy-test--posn 1)
             (drag-copy-test--posn 12 'mode-line)))
      ;; Two rows below the window, mode line excluded.
      (should (equal drag-copy-test--scroll-calls
                     (list (- (drag-copy-test--bottom-row)
                              (1- (nth 3 (window-edges)))
                              -1))))
      (should (equal (buffer-string) "foo bar baz"))
      (drag-copy-test--no-overlay src))))

(ert-deftest drag-copy-test-scroll-up-by-lines ()
  "A triple click dragged above the window selects whole lines."
  (drag-copy-test--with "l1\nl2\nl3\n" ""
    (drag-copy-test--with-scroll -2 2
      (drag-copy-test--press
       #'drag-copy
       (drag-copy-test--ev 'C-triple-down-mouse-1 8 3)
       (drag-copy-test--move 2 'header-line)
       (list 'C-triple-drag-mouse-1 (drag-copy-test--posn 8)
             (drag-copy-test--posn 2 'header-line) 3))
      (should (equal drag-copy-test--scroll-calls
                     (list (- -2 (nth 1 (window-edges))))))
      (should (equal (buffer-string) "l1\nl2\nl3\n")))))

(ert-deftest drag-copy-test-scroll-disabled ()
  (drag-copy-test--with "foo bar baz qux" ""
    (let ((drag-copy-auto-scroll nil))
      (drag-copy-test--with-scroll (drag-copy-test--bottom-row) 12
        (drag-copy-test--press
         #'drag-copy
         (drag-copy-test--ev 'C-down-mouse-1 1 1)
         (drag-copy-test--move 4)
         (drag-copy-test--move 12 'mode-line)
         (list 'C-drag-mouse-1 (drag-copy-test--posn 1)
               (drag-copy-test--posn 12 'mode-line)))
        (should-not drag-copy-test--scroll-calls)
        (should (equal (buffer-string) "foo"))))))

(ert-deftest drag-copy-test-no-scroll-beside-window ()
  "Leaving the window sideways does not scroll."
  (drag-copy-test--with "foo bar baz qux" ""
    (drag-copy-test--with-scroll 1 12
      (drag-copy-test--press
       #'drag-copy
       (drag-copy-test--ev 'C-down-mouse-1 1 1)
       (drag-copy-test--move 4)
       (drag-copy-test--move 12 'vertical-line)
       (list 'C-drag-mouse-1 (drag-copy-test--posn 1)
             (drag-copy-test--posn 12 'vertical-line)))
      (should-not drag-copy-test--scroll-calls)
      (should (equal (buffer-string) "foo")))))

(ert-deftest drag-copy-test-scroll-keeps-insertion-point ()
  "Scrolling the selected window moves its point; insertion does not."
  (drag-copy-test--with "foo bar baz qux" ""
    (with-current-buffer src
      (goto-char (point-max))
      (drag-copy-test--with-scroll (drag-copy-test--bottom-row) 12
        (drag-copy-test--press
         #'drag-copy
         (drag-copy-test--ev 'C-down-mouse-1 1 1)
         (drag-copy-test--move 12 'mode-line)
         (list 'C-drag-mouse-1 (drag-copy-test--posn 1)
               (drag-copy-test--posn 12 'mode-line))))
      (should (equal (buffer-string) "foo bar baz quxfoo bar baz"))
      (should (= (point) (point-max))))))

;;;; Mouse tracking mode

(ert-deftest drag-copy-test-track-mouse-drag-tracking ()
  "Events are read with `track-mouse' set to `drag-tracking', then reset."
  (drag-copy-test--with "foo bar" ""
    (let ((seen nil)
          (orig (symbol-function 'read-event)))
      (cl-letf (((symbol-function 'read-event)
                 (lambda (&rest args)
                   (push track-mouse seen)
                   (apply orig args))))
        (drag-copy-test--press #'drag-copy
                               (drag-copy-test--ev 'C-down-mouse-1 1 1)
                               (drag-copy-test--move 4)
                               (drag-copy-test--drag 'C-drag-mouse-1 1 4)))
      (should (equal seen '(drag-tracking drag-tracking)))
      (should-not track-mouse)
      (should (equal (buffer-string) "foo")))))

;;;; Button options

(defmacro drag-copy-test--with-buttons (&rest body)
  "Run BODY, then restore the button options and the keymap."
  (declare (indent 0) (debug t))
  `(let ((copy drag-copy-copy-button)
         (move drag-copy-move-button))
     (unwind-protect (progn ,@body)
       (customize-set-variable 'drag-copy-copy-button copy)
       (customize-set-variable 'drag-copy-move-button move))))

(ert-deftest drag-copy-test-basic-type-fresh-symbol ()
  "The basic type of a never-parsed event symbol is found."
  (let ((sym (intern "C-H-A-s-mouse-7")))
    (should (eq (drag-copy--basic-type sym) 'mouse-7))))

(ert-deftest drag-copy-test-button-options-rebuild-map ()
  (drag-copy-test--with-buttons
    (customize-set-variable 'drag-copy-copy-button 's-mouse-1)
    (customize-set-variable 'drag-copy-move-button 's-S-mouse-3)
    (should (eq (lookup-key drag-copy-mode-map [s-double-down-mouse-1])
                'drag-copy))
    (should (eq (lookup-key drag-copy-mode-map [s-S-triple-down-mouse-3])
                'drag-copy-move))
    (should (eq (lookup-key drag-copy-mode-map [s-drag-mouse-1]) 'ignore))
    (should-not (lookup-key drag-copy-mode-map [C-down-mouse-1]))
    (should-not (lookup-key drag-copy-mode-map [C-S-down-mouse-1])))
  ;; Restored.
  (should (eq (lookup-key drag-copy-mode-map [C-down-mouse-1]) 'drag-copy)))

(ert-deftest drag-copy-test-button-option-nil ()
  (drag-copy-test--with-buttons
    (customize-set-variable 'drag-copy-move-button nil)
    (should (eq (lookup-key drag-copy-mode-map [C-down-mouse-1]) 'drag-copy))
    (should-not (lookup-key drag-copy-mode-map [C-S-down-mouse-1]))))

(ert-deftest drag-copy-test-button-option-invalid ()
  (drag-copy-test--with-buttons
    (should-error (customize-set-variable 'drag-copy-copy-button 'C-x)
                  :type 'user-error)
    (should-error (customize-set-variable 'drag-copy-copy-button "C-mouse-1")
                  :type 'user-error)
    (should (eq drag-copy-copy-button 'C-mouse-1))
    (should (eq (lookup-key drag-copy-mode-map [C-down-mouse-1])
                'drag-copy))))

(ert-deftest drag-copy-test-button-option-setq-before-load ()
  "A plain `setq' before loading the package is taken into account."
  (let* ((lib (locate-library "drag-copy"))
         (out (with-temp-buffer
                (call-process
                 (expand-file-name invocation-name invocation-directory)
                 nil t nil "-Q" "--batch"
                 "--eval" "(setq drag-copy-copy-button 'M-mouse-2)"
                 "-l" lib
                 "--eval"
                 "(princ (list (lookup-key drag-copy-mode-map [M-triple-down-mouse-2]) (lookup-key drag-copy-mode-map [C-down-mouse-1]) (lookup-key drag-copy-mode-map [C-S-down-mouse-1])))")
                (buffer-string))))
    (should (string-match-p "(drag-copy nil drag-copy-move)" out))))

(provide 'drag-copy-test)
;;; drag-copy-test.el ends here
