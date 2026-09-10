;;; packages.el --- agent-shell layer packages  -*- lexical-binding: t; -*-

(defvar agent-shell-line-numbers 'visual
  "Line number type to use in agent-shell buffers.

Value is passed to `display-line-numbers' (nil, t, \\='relative, \\='visual)
and overrides the global `dotspacemacs-line-numbers' type in agent-shell
buffers.")

(defconst agent-shell-packages
  '(
    (agent-shell :location "~/source/agent-shell"
                :variables agent-shell-line-numbers 'relative)
    shell-maker
    acp))

(defun agent-shell/init-shell-maker ()
  "shell-maker is a dependency of agent-shell — no own config needed."
  (use-package shell-maker))

(defun agent-shell/init-acp ()
  "acp (Agent Client Protocol) is a dependency of agent-shell — no own config needed."
  (use-package acp))

(defun agent-shell/init-agent-shell ()
  "Initialize agent-shell package and bind SPC $ a keymap.

`SPC $' is the established Spacemacs 'AI' prefix (used by
github-copilot, llm-client, openai, whisper layers). agent-shell
takes the `a' sub-prefix."
  (use-package agent-shell
    :hook (agent-shell-mode . (lambda ()
                             (setq-local display-line-numbers-type agent-shell-line-numbers)))
    :config
    (setq agent-shell-opencode-environment
           (agent-shell-make-environment-variables
            "OPENCODE_DB" "opencode.db"))
    (setq agent-shell-preferred-agent-config
          (agent-shell-opencode-make-agent-config))
    (setq agent-shell-session-restore-verbosity 'full)

    (spacemacs/declare-prefix "$ a" "agent-shell")

    (spacemacs/set-leader-keys
      "$ a n" #'agent-shell/new-shell
      "$ a N" #'agent-shell/new-shell-other-window
      "$ a d" #'agent-shell/new-shell-with-session-picker
      "$ a a" #'agent-shell
      "$ a o" #'agent-shell-other-buffer
      "$ a r" #'agent-shell-resume-session
      "$ a s" #'agent-shell-viewport-search-history
      "$ a f" #'agent-shell-fork
      "$ a i" #'agent-shell-interrupt
      "$ a t" #'agent-shell-toggle
      "$ a l" #'agent-shell-view-acp-logs
      "$ a R" #'agent-shell-restart
      "$ a b" #'agent-shell-switch-buffer
      "$ a v" #'agent-shell-view-traffic
      "$ a T" #'agent-shell-open-transcript
      "$ a c" #'agent-shell-copy-session-id
      "$ a m" #'agent-shell-copy-as-markdown
      "$ a p" #'agent-shell-prompt-compose
      "$ a w" #'agent-shell-new-worktree-shell
      "$ a g" #'agent-shell-goto-last-interaction
      "$ a L" #'agent-shell-toggle-logging
      "$ a V" #'agent-shell-version
      "$ a q" #'agent-shell-prompt-queue
      "$ a Q" #'agent-shell-prompt-queue-remove)

    (which-key-add-key-based-replacements
      "SPC $ a"   "agent-shell"
      "SPC $ a n" "new-shell"
      "SPC $ a N" "new-shell-other-window"
      "SPC $ a d" "new-shell-dialog"
      "SPC $ a a" "open/resume"
      "SPC $ a o" "other-buffer"
      "SPC $ a r" "resume-session"
      "SPC $ a s" "search-history"
      "SPC $ a f" "fork"
      "SPC $ a i" "interrupt"
      "SPC $ a t" "toggle"
      "SPC $ a l" "view-logs"
      "SPC $ a R" "restart"
      "SPC $ a b" "switch-buffer"
      "SPC $ a v" "view-traffic"
      "SPC $ a T" "transcript"
      "SPC $ a c" "copy-session-id"
      "SPC $ a m" "copy-markdown"
      "SPC $ a p" "prompt-compose"
      "SPC $ a w" "worktree-shell"
      "SPC $ a g" "goto-last-interaction"
      "SPC $ a L" "toggle-logging"
      "SPC $ a V" "version"
      "SPC $ a q" "prompt-queue"
      "SPC $ a Q" "prompt-queue-remove")

    ;; Clear stale major-mode bindings before (re)declaring prefixes.
    ;; 's' was a command (set-session-config-option), now a send prefix.
    ;; declare-prefix-for-mode wraps the existing binding as (LABEL . <existing>);
    ;; if <existing> is a command (not a keymap), "s s" errors as non-prefix.
    (spacemacs/set-leader-keys-for-major-mode 'agent-shell-mode
      "s" nil "c" nil "d" nil "o" nil "k" nil "C-c" nil)

    (spacemacs/declare-prefix-for-mode 'agent-shell-mode "ms" "send")
    (spacemacs/declare-prefix-for-mode 'agent-shell-mode "mc" "copy")
    (spacemacs/declare-prefix-for-mode 'agent-shell-mode "md" "debug")

    (spacemacs/set-leader-keys-for-major-mode 'agent-shell-mode
      "?" #'agent-shell-help-menu
      "i" #'agent-shell-interrupt
      "f" #'agent-shell-fork
      "r" #'agent-shell-reload
      "R" #'agent-shell-restart
      "g" #'agent-shell-goto-last-interaction
      "b" #'agent-shell-switch-buffer
      "p" #'agent-shell-prompt-compose
      "w" #'agent-shell-new-worktree-shell
      "V" #'agent-shell-version
      "m" #'agent-shell-cycle-session-mode
      "M" #'agent-shell-set-session-model
      "t" #'agent-shell-set-session-thought-level
      "C" #'agent-shell-set-session-config-option
      "s s" #'agent-shell-send-dwim
      "s r" #'agent-shell-send-region
      "s f" #'agent-shell-send-file
      "s S" #'agent-shell-send-screenshot
      "s c" #'agent-shell-send-clipboard-image
      "c c" #'agent-shell-copy-session-id
      "c m" #'agent-shell-copy-as-markdown
      "c l" #'agent-shell-copy-link-url-at-point
      "c s" #'agent-shell-copy-source-block-at-point
      "d l" #'agent-shell-view-acp-logs
      "d v" #'agent-shell-view-traffic
      "d L" #'agent-shell-toggle-logging
      "d t" #'agent-shell-open-transcript
      "d r" #'agent-shell-reset-logs
      "d u" #'agent-shell-show-usage
      "q" #'agent-shell-prompt-queue
      "Q" #'agent-shell-prompt-queue-remove)

    (which-key-add-major-mode-key-based-replacements 'agent-shell-mode
      "?"   "help-menu"
      "i"   "interrupt"
      "f"   "fork"
      "r"   "reload"
      "R"   "restart"
      "g"   "goto-last-interaction"
      "b"   "switch-buffer"
      "p"   "prompt-compose"
      "w"   "worktree-shell"
      "V"   "version"
      "m"   "cycle-mode"
      "M"   "set-model"
      "t"   "set-thought"
      "C"   "set-option"
      "s s" "send-dwim"
      "s r" "send-region"
      "s f" "send-file"
      "s S" "send-screenshot"
      "s c" "send-clipboard-image"
      "c c" "copy-session-id"
      "c m" "copy-markdown"
      "c l" "copy-link-url"
      "c s" "copy-source-block"
      "d l" "view-logs"
      "d v" "view-traffic"
      "d L" "toggle-logging"
      "d t" "transcript"
      "d r" "reset-logs"
      "d u" "show-usage"
      "q"   "prompt-queue"
      "Q"   "prompt-queue-remove")))

;;; packages.el ends here
