;;; funcs.el --- agent-shell layer funcs  -*- lexical-binding: t; -*-

(defun agent-shell/new-shell ()
  "Start a new agent shell without showing the session picker."
  (interactive)
  (let ((agent-shell-session-strategy 'new)
        (agent-shell-context-sources nil))
    (agent-shell-new-shell)))

;;; funcs.el ends here
