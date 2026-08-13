;;; agent-shell-layer-test.el --- tests for agent-shell layer helpers -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)

(defvar agent-shell-session-strategy nil)
(defvar agent-shell-context-sources nil)

(load (expand-file-name "../layers/agent-shell/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest agent-shell-new-shell-forces-new-session-without-context ()
  (let (strategy context-sources)
    (cl-letf (((symbol-function 'agent-shell-new-shell)
               (lambda ()
                 (setq strategy agent-shell-session-strategy
                       context-sources agent-shell-context-sources))))
      (agent-shell/new-shell))
    (should (eq strategy 'new))
    (should-not context-sources)))

;;; agent-shell-layer-test.el ends here

