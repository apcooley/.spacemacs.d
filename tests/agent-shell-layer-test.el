;;; agent-shell-layer-test.el --- tests for agent-shell layer helpers -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)

(defvar agent-shell-session-strategy nil)
(defvar agent-shell-display-action nil)
(defvar agent-shell-context-sources nil)

(load (expand-file-name "../layers/agent-shell/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest agent-shell-new-shell-forces-new-session ()
  (let (strategy context-sources)
    (cl-letf (((symbol-function 'agent-shell-new-shell)
               (lambda ()
                 (setq strategy agent-shell-session-strategy
                       context-sources agent-shell-context-sources))))
      (agent-shell/new-shell))
    (should (eq strategy 'new))
    (should-not context-sources)))

(ert-deftest agent-shell-new-shell-dialog-prompts-for-session ()
  (let (strategy)
    (cl-letf (((symbol-function 'agent-shell-new-shell)
               (lambda () (setq strategy agent-shell-session-strategy))))
      (agent-shell/new-shell-with-session-picker))
    (should (eq strategy 'prompt))))

(ert-deftest agent-shell-new-shell-other-window-uses-pop-up-window ()
  (let (display-action)
    (cl-letf (((symbol-function 'agent-shell-new-shell)
               (lambda () (setq display-action agent-shell-display-action))))
      (agent-shell/new-shell-other-window))
    (should (equal display-action '(display-buffer-pop-up-window)))))

;;; agent-shell-layer-test.el ends here
