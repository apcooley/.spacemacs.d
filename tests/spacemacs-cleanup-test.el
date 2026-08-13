;;; -*- lexical-binding: t; -*-
;;; spacemacs-cleanup-test.el --- ert tests for spacemacs startup cleanup

(require 'ert)

(defconst spacemacs-test-dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory containing this test file.")

(defconst spacemacs-dir
  (expand-file-name ".." spacemacs-test-dir)
  "Root of the .spacemacs.d directory.")

(defun spacemacs-test--search-file (filename string)
  "Return non-nil if STRING appears in FILENAME relative to `spacemacs-dir'."
  (with-temp-buffer
    (insert-file-contents (expand-file-name filename spacemacs-dir))
    (goto-char (point-min))
    (search-forward string nil t)))

(defun spacemacs-test--read-additional-packages ()
  "Parse dotspacemacs-additional-packages from init.el and return the symbol list."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "init.el" spacemacs-dir))
    (goto-char (point-min))
    (re-search-forward "dotspacemacs-additional-packages")
    (skip-syntax-forward " \t")
    (let ((sexp (read (current-buffer))))
      (if (eq (car-safe sexp) 'quote)
          (cadr sexp)
        sexp))))

;;; Fix 1: additional-packages swap

(ert-deftest test-additional-packages-includes-ligature ()
  "dotspacemacs-additional-packages should include ligature."
  (should (memq 'ligature (spacemacs-test--read-additional-packages))))

(ert-deftest test-additional-packages-includes-markdown-preview-mode ()
  "dotspacemacs-additional-packages should include markdown-preview-mode."
  (should (memq 'markdown-preview-mode
                (spacemacs-test--read-additional-packages))))

(ert-deftest test-additional-packages-excludes-emmet-mode ()
  "dotspacemacs-additional-packages should not include emmet-mode (html layer owns it)."
  (should-not (memq 'emmet-mode (spacemacs-test--read-additional-packages))))

(ert-deftest test-additional-packages-excludes-pet ()
  "dotspacemacs-additional-packages should not include pet (python layer owns it)."
  (should-not (memq 'pet (spacemacs-test--read-additional-packages))))

(ert-deftest test-additional-packages-keeps-existing ()
  "dotspacemacs-additional-packages should retain the six non-removed packages."
  (let ((packages (spacemacs-test--read-additional-packages)))
    (dolist (pkg '(ox-reveal vega-view org-superstar beancount org-ql ob-mermaid))
      (should (memq pkg packages)))))

;;; Fix 2: remove :ensure t

(ert-deftest test-no-ensure-t-in-user-config-org ()
  "user-config.org should not contain :ensure t (Spacemacs manages packages)."
  (should-not (spacemacs-test--search-file "user-config.org" ":ensure t")))

(ert-deftest test-no-ensure-t-in-user-config-el ()
  "user-config.el (tangled output) should not contain :ensure t."
  (should-not (spacemacs-test--search-file "user-config.el" ":ensure t")))

;;; Fix 3: delete invalid default face

(ert-deftest test-no-nil-background-in-init-el ()
  "init.el should not have :background nil in custom-set-faces."
  (should-not (spacemacs-test--search-file "init.el" ":background nil")))

;;; Fix 4: file+datetree -> file+olp+datetree

(ert-deftest test-datetree-uses-olp-in-user-config-org ()
  "user-config.org should use file+olp+datetree, not the deprecated file+datetree."
  (should (spacemacs-test--search-file "user-config.org" "file+olp+datetree"))
  (should-not (spacemacs-test--search-file "user-config.org" "file+datetree")))

(ert-deftest test-datetree-uses-olp-in-capture-templates ()
  "capture-templates.el should use file+olp+datetree, not the deprecated file+datetree."
  (should (spacemacs-test--search-file "capture-templates.el" "file+olp+datetree"))
  (should-not (spacemacs-test--search-file "capture-templates.el" "file+datetree")))

;;; spacemacs-cleanup-test.el ends here
