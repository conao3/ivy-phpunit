;;; ivy-phpunit-test.el --- Offline tests for ivy-phpunit -*- lexical-binding: t -*-

;;; Commentary:
;; The unit tests use fixture listings and stub the completion UI.  Set
;; IVY_PHPUNIT_TEST_EXECUTABLE to also run the local PHPUnit smoke test.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'ivy-phpunit)

(defconst ivy-phpunit-test--project
  (expand-file-name "fixtures/sample project/"
                    (file-name-directory load-file-name))
  "Path to the self-contained PHPUnit fixture project.")

(defmacro ivy-phpunit-test--select (choice command &rest body)
  "Choose CHOICE in Ivy for COMMAND while evaluating BODY."
  (declare (indent 2))
  (let ((selected (make-symbol "selected"))
        (caller (make-symbol "caller")))
    `(let ((,selected ,choice)
           (,caller ,command))
       (cl-letf (((symbol-function 'ivy-read)
                  (lambda (_prompt candidates &rest args)
                    (should (member ,selected candidates))
                    (should (plist-get args :require-match))
                    (should (eq (plist-get args :caller) ,caller))
                    (funcall (plist-get args :action) ,selected))))
         ,@body))))

(ert-deftest ivy-phpunit-test-listing-parses-methods-and-data-sets ()
  (let ((output (concat "PHPUnit 13\n\nAvailable tests:\r\n"
                        " - LegacyTest::testPlain\r\n"
                        " - \\Demo_Area\\Example_Test::_test_value#0\r\n"
                        " - Demo_Area\\Example_Test::_test_value\"quoted case\"\n"
                        " - Demo_Area\\Example_Test::_test_value with data set #1\n"
                        " - Demo_Area\\Example_Test::_test_value with data set \"example\"\n"
                        " - Example_Test::test_other \n"
                        " - unrelated-tests.phpt\n"
                        " - LegacyTest::invalid-name\n")))
    (should (equal (ivy-phpunit--parse-tests output)
                   '(("Example_Test" "test_other")
                     ("Demo_Area\\Example_Test" "_test_value")
                     ("LegacyTest" "testPlain"))))))

(ert-deftest ivy-phpunit-test-programmatic-class-list-still-returns-pairs ()
  (cl-letf (((symbol-function 'phpunit--execute)
             (lambda (args)
               (should (equal args "--list-tests"))
               " - LegacyTest::testOne\n - LegacyTest::testTwo\n")))
    (should (equal (ivy-phpunit-list-test-classes)
                   '(("LegacyTest" "testTwo") ("LegacyTest" "testOne"))))))

(ert-deftest ivy-phpunit-test-class-picker-deduplicates-classes ()
  (cl-letf (((symbol-function 'phpunit--execute)
             (lambda (_args)
               " - X\\Case_Test::testOne\n - X\\Case_Test::testTwo\n - X\\Case_TestExtra::testOne\n"))
            ((symbol-function 'ivy-read)
             (lambda (_prompt candidates &rest args)
               (should (equal candidates '("X\\Case_TestExtra" "X\\Case_Test")))
               (should (plist-get args :require-match))
               (funcall (plist-get args :action) "X\\Case_Test")))
            ((symbol-function 'phpunit-run) #'identity))
    (should (equal (ivy-phpunit-test-class)
                   (concat "--filter "
                           (shell-quote-argument "/^X\\\\Case_Test::/"))))))

(ert-deftest ivy-phpunit-test-project-picker-runs-an-exact-method ()
  (cl-letf (((symbol-function 'phpunit--execute)
             (lambda (_args)
               (concat " - A\\Case_Test::test_total#0\n"
                       " - A\\Case_Test::test_total#1\n"
                       " - B\\Case_Test::test_total\n"
                       " - A\\Case_Test::test_total_extra\n")))
            ((symbol-function 'phpunit-run) #'identity))
    (ivy-phpunit-test--select "A\\Case_Test::test_total"
        'ivy-phpunit-test-project-function
      (should (equal (ivy-phpunit-test-project-function)
                     (concat "--filter "
                             (shell-quote-argument
                              "/^A\\\\Case_Test::test_total(?: with data set |$)/")))))))

(ert-deftest ivy-phpunit-test-visit-picker-opens-the-selected-source ()
  (let ((file (expand-file-name "tests/first/Invoice_Test.php"
                                ivy-phpunit-test--project)))
    (cl-letf (((symbol-function 'phpunit-get-root-directory)
               (lambda () ivy-phpunit-test--project))
              ((symbol-function 'phpunit--execute)
               (lambda (_args) " - Fixture\\First_Area\\Invoice_Test::test_total\n"))
              ((symbol-function 'completing-read)
               (lambda (_prompt choices _predicate require-match &rest _)
                 (should require-match)
                 (should (equal (mapcar #'car choices)
                                '("tests/first/Invoice_Test.php"
                                  "tests/second/Invoice_Test.php")))
                 "tests/first/Invoice_Test.php"))
              ((symbol-function 'find-file) #'identity))
      (ivy-phpunit-test--select "Fixture\\First_Area\\Invoice_Test"
          'ivy-phpunit-list-test-classes
        (should (equal (call-interactively #'ivy-phpunit-list-test-classes)
                       file))))))

(ert-deftest ivy-phpunit-test-source-location-matches-the-whole-filename ()
  (let ((directory (expand-file-name "tests/first/" ivy-phpunit-test--project)))
    (cl-letf (((symbol-function 'phpunit-get-root-directory)
               (lambda () directory)))
      (should (equal (ivy-phpunit--class-to-file-path "Fixture\\Invoice_Test")
                     (expand-file-name "Invoice_Test.php" directory)))
      (should-error (ivy-phpunit--class-to-file-path "Fixture\\Test")
                    :type 'user-error))))

(ert-deftest ivy-phpunit-test-current-buffer-keeps-ignore-list-and-key ()
  (with-temp-buffer
    (let ((file (expand-file-name "tests with spaces/Invoice_Test.php")))
      (setq buffer-file-name file)
      (let ((ivy-phpunit-ignorelist '("setUp" "not_selected")))
        (insert "class Invoice_Test {\n"
                "    protected function setUp() {}\n"
                "    public function not_selected() {}\n"
                "    public function test_total() {}\n"
                "}\n")
        (goto-char (point-min))
        (narrow-to-region (point-min) (line-end-position))
        (should (equal (ivy-phpunit--find-funcs) '("test_total")))
        (cl-letf (((symbol-function 'phpunit-run) #'identity))
          (ivy-phpunit-test--select "test_total" 'ivy-phpunit-select-test
            (should (equal (ivy-phpunit-test-function)
                           (concat "--filter "
                                   (shell-quote-argument
                                    "/::test_total(?: with data set |$)/")
                                   " " (shell-quote-argument file))))))))))

(ert-deftest ivy-phpunit-test-current-buffer-skips-commented-declarations ()
  (with-temp-buffer
    ;; A PHP-like syntax table without adding php-mode as a test dependency.
    (let ((table (make-syntax-table)))
      (modify-syntax-entry ?/ ". 124b" table)
      (modify-syntax-entry ?* ". 23" table)
      (modify-syntax-entry ?\n "> b" table)
      (set-syntax-table table))
    (insert "/*\npublic function test_hidden() {}\n*/\n"
            "public function test_visible() {}\n")
    (should (equal (ivy-phpunit--find-funcs) '("test_visible")))))

(ert-deftest ivy-phpunit-test-missing-candidates-do-not-open-ivy ()
  (cl-letf (((symbol-function 'phpunit--execute)
             (lambda (_args) "Could not load configuration file"))
            ((symbol-function 'ivy-read)
             (lambda (&rest _) (ert-fail "Unexpected Ivy prompt"))))
    (should-not (ivy-phpunit-list-test-classes))
    (should-error (call-interactively #'ivy-phpunit-list-test-classes)
                  :type 'user-error)
    (should-error (ivy-phpunit-test-class) :type 'user-error)
    (should-error (ivy-phpunit-test-project-function) :type 'user-error)
    (with-temp-buffer
      (should-error (ivy-phpunit-test-function) :type 'user-error)
      (setq buffer-file-name (expand-file-name "EmptyTest.php"))
      (should-error (ivy-phpunit-test-function) :type 'user-error))))

(defun ivy-phpunit-test--assert-run (buffer count)
  "Assert BUFFER reports exactly COUNT passing PHP tests."
  (unwind-protect
      (let ((deadline (+ (float-time) 10)))
        (while (and (get-buffer-process buffer) (< (float-time) deadline))
          (accept-process-output (get-buffer-process buffer) 0.1))
        (should-not (get-buffer-process buffer))
        (with-current-buffer buffer
          (should (string-match-p (format "OK (%d tests?, %d assertions?)"
                                          count count)
                                  (buffer-string)))))
    (when (buffer-live-p buffer)
      (let ((process (get-buffer-process buffer)))
        (when process
          (delete-process process)))
      (kill-buffer buffer))))

(ert-deftest ivy-phpunit-test-real-runner-entry-points ()
  (let ((executable (getenv "IVY_PHPUNIT_TEST_EXECUTABLE")))
    (skip-unless executable)
    (let ((phpunit-default-program executable)
          (default-directory ivy-phpunit-test--project)
          (file (expand-file-name "tests/first/Invoice_Test.php"
                                  ivy-phpunit-test--project)))
      (should (= 3 (length (ivy-phpunit-list-test-classes))))
      (ivy-phpunit-test--select "Fixture\\First_Area\\Invoice_Test::test_total"
          'ivy-phpunit-test-project-function
        (ivy-phpunit-test--assert-run (ivy-phpunit-test-project-function) 2))
      (ivy-phpunit-test--select "Fixture\\First_Area\\Invoice_Test"
          'ivy-phpunit-test-class
        (ivy-phpunit-test--assert-run (ivy-phpunit-test-class) 3))
      (with-temp-buffer
        (insert-file-contents file)
        (setq buffer-file-name file)
        (set-buffer-modified-p nil)
        (goto-char (point-min))
        (ivy-phpunit-test--select "test_total" 'ivy-phpunit-select-test
          (ivy-phpunit-test--assert-run (ivy-phpunit-test-function) 2))))))

(provide 'ivy-phpunit-test)

;;; ivy-phpunit-test.el ends here
