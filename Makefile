EMACS ?= emacs
BATCH  = $(EMACS) -Q --batch -L .
EL     = drag-copy.el
TESTS  = test/drag-copy-test.el

# package-lint is fetched from MELPA into a local directory on first use.
DEPS   = .deps
LINT_INIT = --eval "(progn (require 'package) \
  (setq package-user-dir (expand-file-name \"$(DEPS)\")) \
  (add-to-list 'package-archives '(\"melpa\" . \"https://melpa.org/packages/\") t) \
  (package-initialize) \
  (unless (package-installed-p 'package-lint) \
    (package-refresh-contents) (package-install 'package-lint)))"

.PHONY: all compile test checkdoc lint clean gif

all: compile checkdoc test

compile:
	$(BATCH) --eval "(setq byte-compile-error-on-warn t)" \
	  -f batch-byte-compile $(EL)

# </dev/null: in batch mode, a stray read-event reads stdin; EOF makes
# it fail instead of hanging.
test:
	$(BATCH) -L test -l $(TESTS) -f ert-run-tests-batch-and-exit </dev/null

checkdoc:
	$(BATCH) --eval "(checkdoc-file \"$(EL)\")"

lint:
	$(BATCH) $(LINT_INIT) --eval "(require 'package-lint)" \
	  -f package-lint-batch-and-exit $(EL)

# Regenerate the demo GIF (needs Xvfb, xdotool, ffmpeg, ImageMagick).
gif:
	doc/demo/make-gif.sh doc/drag-copy.gif

clean:
	rm -f *.elc test/*.elc doc/demo/*.elc
