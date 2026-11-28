EMACS ?= emacs
ORG_DIR ?=
LOADPATH = -L . $(if $(ORG_DIR),-L $(ORG_DIR))

.PHONY: all compile test checkdoc lint clean

all: compile checkdoc test

compile:
	$(EMACS) -Q --batch $(LOADPATH) --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile org-reader.el

test:
	$(EMACS) -Q --batch $(LOADPATH) -L test -l org-reader-test -f ert-run-tests-batch-and-exit

checkdoc:
	$(EMACS) -Q --batch --eval '(progn (require (quote checkdoc)) (setq checkdoc-diagnostic-buffer "*warn*") (checkdoc-file "org-reader.el"))'

# Needs package-lint on the load path: make lint PACKAGE_LINT_DIR=/path/to/package-lint
lint:
	$(EMACS) -Q --batch -L $(PACKAGE_LINT_DIR) \
	  --eval "(progn (require 'package) (setq package-user-dir (make-temp-file \"elpa\" t)) (setq package-archives '((\"gnu\" . \"https://elpa.gnu.org/packages/\"))) (package-initialize) (package-refresh-contents) (require 'package-lint))" \
	  -f package-lint-batch-and-exit org-reader.el

clean:
	rm -f *.elc test/*.elc
