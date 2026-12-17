;;; ivy-phpunit.el --- Select and run PHPUnit tests with Ivy -*- lexical-binding: t -*-

;; Copyright (C) 2018, 12pt

;; Author: 12pt
;; URL: https://github.com/conao3/ivy-phpunit
;; Version: 0.0.1
;; Keywords: convenience, tools
;; Package-Requires: ((emacs "25.1") (ivy "0.10.0") (phpunit "0.7.0"))

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:
;;
;; Use Ivy to run PHPUnit classes and methods or open test files.
;; Run M-x ivy-phpunit-test-function for the current buffer or
;; M-x ivy-phpunit-test-project-function for the entire project.

;;; Code:

(require 'ivy)
(require 'phpunit)

(defgroup ivy-phpunit nil
  "Quick running of PHPUnit tests."
  :group 'convenience
  :prefix "ivy-phpunit-")

(defcustom ivy-phpunit-ignorelist '("setUp" "tearDown")
  "Function names to omit when selecting methods in the current buffer."
  :type '(repeat string)
  :options '("setUpBeforeClass" "tearDownAfterClass")
  :group 'ivy-phpunit)

(defconst ivy-phpunit--identifier "[[:alpha:]_][[:alnum:]_]*"
  "Regular expression matching a PHP identifier in test listings.")

(defconst ivy-phpunit-list-tests
  (concat "^[ \t]*-[ \t]+\\\\?"
          "\\(?1:" ivy-phpunit--identifier
          "\\(?:\\\\" ivy-phpunit--identifier "\\)*\\)::"
          "\\(?2:" ivy-phpunit--identifier "\\)"
          "\\(?:[ \t]*\\(?:with data set[ \t]+\\)?"
          "\\(?:#[[:digit:]]+\\|\".*\"\\)\\)?[ \t]*\r?$")
  "Regular expression matching a class and method in PHPUnit's --list-tests.")

(defun ivy-phpunit--find-funcs ()
  "Return the non-ignored PHP function names in the current buffer."
  (let (funcs)
    (save-match-data
      (save-excursion
        (save-restriction
          (widen)
          (goto-char (point-min))
          (while (re-search-forward php-beginning-of-defun-regexp nil t)
            (let* ((name (match-string-no-properties 1))
                   (start (match-beginning 1))
                   (state (save-excursion (syntax-ppss start))))
              (unless (or (nth 3 state) (nth 4 state)
                          (member name ivy-phpunit-ignorelist)
                          (member name funcs))
                (push name funcs)))))))
    funcs))

(defun ivy-phpunit--pcre-quote (name)
  "Quote NAME for literal matching in a slash-delimited PCRE pattern."
  (replace-regexp-in-string
   (regexp-opt '("\\" "/" "." "^" "$" "*" "+" "?" "(" ")" "[" "]" "{" "}" "|"))
   (lambda (match) (concat "\\" match))
   name t t))

(defun ivy-phpunit--filter-args (classname &optional method)
  "Return PHPUnit filter arguments for CLASSNAME and optional METHOD.
If CLASSNAME is nil, match METHOD in any class in the selected file."
  (let ((pattern (concat (when classname
                           (concat "^" (ivy-phpunit--pcre-quote classname)))
                         "::"
                         (when method
                           (concat (ivy-phpunit--pcre-quote method)
                                   "(?: with data set |$)")))))
    (concat "--filter " (shell-quote-argument (concat "/" pattern "/")))))

(defun ivy-phpunit--test-func (func-name &optional filename)
  "Run FUNC-NAME in FILENAME, defaulting to the current buffer's file."
  (let ((file (or filename buffer-file-name)))
    (unless file
      (user-error "The current buffer is not visiting a file"))
    (setq file (expand-file-name file))
    (phpunit-run
     (concat (ivy-phpunit--filter-args nil func-name) " "
             (shell-quote-argument (or (file-remote-p file 'localname) file))))))

(defun ivy-phpunit--parse-tests (output)
  "Return unique (CLASS METHOD) pairs from PHPUnit --list-tests OUTPUT.
Preserve the historical reverse listing order for programmatic callers."
  (let ((pos 0)
        (case-fold-search nil)
        (seen (make-hash-table :test 'equal))
        matches)
    (save-match-data
      (while (string-match ivy-phpunit-list-tests output pos)
        (let ((test (list (match-string-no-properties 1 output)
                          (match-string-no-properties 2 output))))
          (unless (gethash test seen)
            (puthash test t seen)
            (push test matches)))
        (setq pos (match-end 0))))
    matches))

(defun ivy-phpunit--filter-classes (test-names)
  "Return the unique class names in TEST-NAMES, a list of (CLASS METHOD)."
  (delete-dups (mapcar #'car test-names)))

(defun ivy-phpunit--project-tests ()
  "Return test class and method names from the configured PHPUnit command."
  (ivy-phpunit--parse-tests (phpunit--execute "--list-tests")))

(defun ivy-phpunit--read-project (prompt candidates caller action)
  "Ask with PROMPT for one of CANDIDATES and call ACTION in Ivy CALLER."
  (unless candidates
    (user-error "PHPUnit listed no tests; check the project configuration"))
  (ivy-read prompt candidates :sort t :require-match t
            :caller caller :action action))

(defun ivy-phpunit--class-to-file-path (classname)
  "Find a source file for CLASSNAME by its exact, unqualified PHP filename.
When several files match, prompt with their project-relative paths."
  (let* ((root (phpunit-get-root-directory))
         (basename (car (last (split-string classname "\\\\" t))))
         (case-fold-search nil)
         (files (directory-files-recursively
                 root (concat "\\`" (regexp-quote (concat basename ".php"))
                              "\\'"))))
    (cond
     ((null files)
      (user-error "Cannot find %s.php under %s" basename root))
     ((null (cdr files)) (car files))
     (t
      (let ((choices (mapcar (lambda (file)
                               (cons (file-relative-name file root) file))
                             files)))
        (cdr (assoc (completing-read (format "File for %s: " classname)
                                     choices nil t)
                    choices)))))))

;;;###autoload
(defun ivy-phpunit-list-test-classes ()
  "Browse and open PHPUnit test classes in the current project.
When called from Lisp, return a list of (CLASS METHOD) pairs instead."
  (interactive)
  (let ((tests (ivy-phpunit--project-tests)))
    (if (called-interactively-p 'any)
        (ivy-phpunit--read-project
         "Edit a test: " (ivy-phpunit--filter-classes tests)
         'ivy-phpunit-list-test-classes
         (lambda (classname)
           (find-file (ivy-phpunit--class-to-file-path classname))))
      tests)))

;;;###autoload
(defun ivy-phpunit-test-class ()
  "Select and run a PHPUnit test class in the current project."
  (interactive)
  (ivy-phpunit--read-project
   "Class to test: " (ivy-phpunit--filter-classes (ivy-phpunit--project-tests))
   'ivy-phpunit-test-class
   (lambda (classname) (phpunit-run (ivy-phpunit--filter-args classname)))))

;;;###autoload
(defun ivy-phpunit-test-function ()
  "Select and run a PHP function from the current file."
  (interactive)
  (unless buffer-file-name
    (user-error "The current buffer is not visiting a file"))
  (let ((funcs (ivy-phpunit--find-funcs)))
    (unless funcs
      (user-error "No non-ignored PHP functions found in the current file"))
    (ivy-read "Function to test: " funcs :sort t :require-match t
              :caller 'ivy-phpunit-select-test :action #'ivy-phpunit--test-func)))

;;;###autoload
(defun ivy-phpunit-test-project-function ()
  "Select and run a PHPUnit test method from anywhere in the current project.
Selecting a parameterized method runs all of its data sets."
  (interactive)
  (ivy-phpunit--read-project
   "Project function to test: "
   (mapcar (lambda (test) (concat (car test) "::" (cadr test)))
           (ivy-phpunit--project-tests))
   'ivy-phpunit-test-project-function
   (lambda (selection)
     (let ((parts (split-string selection "::")))
       (phpunit-run (ivy-phpunit--filter-args (car parts) (cadr parts)))))))

(provide 'ivy-phpunit)

;;; ivy-phpunit.el ends here
