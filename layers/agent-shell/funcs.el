;;; funcs.el --- agent-shell layer funcs  -*- lexical-binding: t; -*-

(defun agent-shell/new-shell ()
  "Start a new agent shell without showing the session picker."
  (interactive)
  (let ((agent-shell-session-strategy 'new)
        (agent-shell-context-sources nil))
    (agent-shell-new-shell)))

(defun agent-shell/new-shell-other-window ()
  "Start a new agent shell in another window without the session picker."
  (interactive)
  (let ((agent-shell-display-action '(display-buffer-pop-up-window)))
    (agent-shell/new-shell)))

(defun agent-shell/new-shell-with-session-picker ()
  "Start an agent shell and offer new or resumable sessions."
  (interactive)
  (let ((agent-shell-session-strategy 'prompt))
    (agent-shell-new-shell)))

;;; funcs.el ends here
