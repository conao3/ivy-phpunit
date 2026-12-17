;;; check-docs.el --- Check Ivy PHPUnit documentation -*- lexical-binding: t -*-

;;; Commentary:

;; This batch driver treats Checkdoc diagnostics as errors.

;;; Code:

(require 'checkdoc)
(require 'cl-lib)

(defun ivy-phpunit-check-docs (files)
  "Check the documentation of FILES and fail on any diagnostic."
  (let ((count 0))
    (cl-letf (((symbol-function 'checkdoc-error)
               (lambda (position message)
                 (setq count (1+ count))
                 (princ (format "%s:%d: %s\n" buffer-file-name
                                (line-number-at-pos (or position (point-min)))
                                message)))))
      (dolist (file files)
        (with-temp-buffer
          (setq buffer-file-name file)
          (insert-file-contents file)
          (emacs-lisp-mode)
          (checkdoc-current-buffer t))))
    (if (= count 0)
        (princ (format "Checkdoc: %d files, no diagnostics.\n" (length files)))
      (error "Checkdoc reported %d diagnostic(s)" count))))

(when noninteractive
  (let ((files command-line-args-left))
    (setq command-line-args-left nil)
    (unless files
      (error "Pass at least one file"))
    (ivy-phpunit-check-docs files)))

;;; check-docs.el ends here
