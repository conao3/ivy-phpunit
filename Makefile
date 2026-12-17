EMACS ?= emacs
ELISP_FILES = ivy-phpunit.el tests/ivy-phpunit-test.el tests/check-docs.el

.PHONY: check checkdoc
check: checkdoc
	@set -eu; tmp=$$(mktemp -d .ivy-phpunit-check.XXXXXXXX); \
	trap 'rm -rf -- "$$tmp"' EXIT; \
	cp ivy-phpunit.el "$$tmp/"; \
	cp -R tests "$$tmp/"; \
	"$(EMACS)" -Q --batch -f package-initialize -L "$$tmp" \
	  --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile "$$tmp/ivy-phpunit.el" "$$tmp/tests/ivy-phpunit-test.el" \
	  "$$tmp/tests/check-docs.el"; \
	"$(EMACS)" -Q --batch -f package-initialize -L "$$tmp" \
	  -l "$$tmp/tests/ivy-phpunit-test.elc" -f ert-run-tests-batch-and-exit

checkdoc:
	"$(EMACS)" -Q --batch -l tests/check-docs.el $(ELISP_FILES)
