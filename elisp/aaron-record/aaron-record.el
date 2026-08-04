;;; aaron-record.el --- Multi-mode audio recording via record.sh -*- lexical-binding: t; -*-

;; Author: Aaron Cooley
;; Keywords: tools, multimedia

;;; Commentary:
;;
;; Emacs integration for scripts/record.sh — a multi-mode audio capture
;; pipeline that records via ffmpeg + BlackHole and transcribes via Cohere
;; Transcribe.
;;
;; Three modes:
;;   --meeting   System audio + mic (default; for recording calls)
;;   --capture   System audio only (for recording YouTube, etc.)
;;   --dictate   Mic only (for voice notes / Karpathy-style rambles)
;;
;; Keymap (SPC R):
;;   SPC R m     Start meeting recording (or prompt stop if recording)
;;   SPC R c     Start capture recording (or prompt stop)
;;   SPC R d     Start dictation recording (or prompt stop)
;;   SPC R R     DWIM: start meeting (or prompt stop)
;;   SPC R e     End + transcribe to disk (or "no recording" message)
;;   SPC R k     Kill/discard recording (or "no recording" message)
;;   SPC R b     End + transcribe + open in buffer (async)
;;              (or open most recent transcript if not recording)
;;   SPC R y     End + transcribe + yank at point (async)
;;              (or yank most recent transcript if not recording)
;;   SPC R p     Same as y (for Vim-brain muscle memory)
;;
;; When recording and SPC R m/c/d/R is pressed, a minibuffer prompt appears:
;;   [e]nd [k]ill [b]uffer [y]ank [q]uit?

;;; Code:

(require 'cl-lib)

;; ── Configuration ─────────────────────────────────────────────────────────────

(defcustom aaron-record-script-dir
  (expand-file-name "scripts"
    (if (boundp 'my/org-home) my/org-home "~/org/my-org"))
  "Directory containing record.sh."
  :type 'directory
  :group 'aaron-record)

(defcustom aaron-record-transcripts-dir
  (expand-file-name "roam/sources/transcripts"
    (if (boundp 'my/org-home) my/org-home "~/org/my-org"))
  "Directory where transcripts are saved."
  :type 'directory
  :group 'aaron-record)

(defcustom aaron-record-skip-warning t
  "If non-nil, pass --skip-warning to record.sh (skip consent dialog).
Aaron doesn't need the consent dialog when launching from Emacs.
Set to nil if you want the consent warning for meeting recordings."
  :type 'boolean
  :group 'aaron-record)

(defcustom aaron-record-pid-file "/tmp/meeting-record.pid"
  "PID file used by record.sh to track recording state."
  :type 'file
  :group 'aaron-record)

;; ── State detection ───────────────────────────────────────────────────────────

(defun aaron/record--active-p ()
  "Return non-nil if a recording is currently in progress."
  (when (file-exists-p aaron-record-pid-file)
    (let ((pid (string-trim
                (with-temp-buffer
                  (insert-file-contents aaron-record-pid-file)
                  (buffer-string)))))
      (and (not (string-empty-p pid))
           (integerp (ignore-errors (string-to-number pid)))
           (eq 0 (call-process "kill" nil nil nil "-0" pid))))))

;; ── Start recording ───────────────────────────────────────────────────────────

(defun aaron/record--start (mode)
  "Start recording in MODE (\"meeting\", \"capture\", or \"dictate\").
Signals an error if ffmpeg fails to start."
  (let* ((script (expand-file-name "record.sh" aaron-record-script-dir))
         (args (if aaron-record-skip-warning
                   (list script (format "--%s" mode) "--skip-warning")
                 (list script (format "--%s" mode)))))
    (let ((result (apply #'call-process "bash" nil nil nil args)))
      (if (eq result 0)
          (message "Recording started (%s mode)" mode)
        (error "Failed to start recording (exit %d)" result)))))

;; ── Stop recording ────────────────────────────────────────────────────────────

(defun aaron/record--stop ()
  "Stop recording and transcribe to disk. Non-blocking.
macOS notification fires when transcription is complete."
  (let ((proc (start-process "record-end" nil "bash"
                             (expand-file-name "record.sh" aaron-record-script-dir)
                             "--end")))
    (set-process-sentinel proc
      (lambda (_proc event)
        (cond
         ((string-match-p "^finished" event)
          (message "Transcription complete"))
         ((string-match-p "^exited" event)
          (message "Transcription failed")))))))

(defun aaron/record--discard ()
  "Cancel recording and discard audio. Synchronous (fast)."
  (let ((result (call-process "bash" nil nil nil
                              (expand-file-name "record.sh" aaron-record-script-dir)
                              "--discard")))
    (if (eq result 0)
        (message "Recording discarded")
      (error "Failed to discard recording (exit %d)" result))))

(defun aaron/record--end-and-yank ()
  "Stop recording, transcribe, then yank transcript at point when done.
Uses the buffer and position from when the command was invoked."
  (let ((buf (current-buffer))
        (pt (point))
        (proc (start-process "record-end" nil "bash"
                             (expand-file-name "record.sh" aaron-record-script-dir)
                             "--end")))
    (message "Recording stopped. Transcribing (will yank when done)...")
    (set-process-sentinel proc
      (lambda (_proc event)
        (cond
         ((string-match-p "^finished" event)
          (let ((file (aaron/record--latest-transcript)))
            (if file
                (with-current-buffer buf
                  (save-excursion
                    (goto-char pt)
                    (insert-file-contents file))
                  (message "Transcript yanked at point"))
              (message "No transcript found after transcription"))))
         ((string-match-p "^exited" event)
          (message "Transcription failed")))))))

(defun aaron/record--end-and-buffer ()
  "Stop recording, transcribe, then open transcript in a buffer when done."
  (let ((proc (start-process "record-end" nil "bash"
                             (expand-file-name "record.sh" aaron-record-script-dir)
                             "--end")))
    (message "Recording stopped. Transcribing (will open buffer when done)...")
    (set-process-sentinel proc
      (lambda (_proc event)
        (cond
         ((string-match-p "^finished" event)
          (let ((file (aaron/record--latest-transcript)))
            (if file
                (with-current-buffer (find-file-noselect file)
                  (display-buffer (current-buffer))
                  (message "Transcript opened in buffer"))
              (message "No transcript found after transcription"))))
         ((string-match-p "^exited" event)
          (message "Transcription failed")))))))

;; ── Find and use most recent transcript ────────────────────────────────────────

(defun aaron/record--latest-transcript ()
  "Return path to most recently modified .txt file in transcripts dir, or nil."
  (let* ((dir aaron-record-transcripts-dir)
         (files (when (file-directory-p dir)
                  (directory-files dir t "\\`[^.].*\\.txt\\'"))))
    (when files
      (car (sort files
                 (lambda (a b)
                   (time-less-p
                    (file-attribute-modification-time (file-attributes b))
                    (file-attribute-modification-time (file-attributes a)))))))))

(defun aaron/record--yank-latest ()
  "Insert most recent transcript at point."
  (let ((file (aaron/record--latest-transcript)))
    (if file
        (progn
          (insert-file-contents file)
          (message "Yanked: %s" (file-name-nondirectory file)))
      (message "No transcripts found in %s" aaron-record-transcripts-dir))))

(defun aaron/record--open-latest ()
  "Open most recent transcript in a buffer."
  (let ((file (aaron/record--latest-transcript)))
    (if file
        (progn
          (find-file file)
          (message "Opened: %s" (file-name-nondirectory file)))
      (message "No transcripts found in %s" aaron-record-transcripts-dir))))

;; ── Minibuffer prompt when recording ──────────────────────────────────────────

(defun aaron/record--prompt-stop ()
  "Prompt for stop action when recording is active."
  (let ((choice (read-char-choice
                 "Recording in progress. [e]nd [k]ill [b]uffer [y]ank [q]uit? "
                 '(?e ?k ?b ?y ?q))))
    (cond
     ((eq choice ?e) (aaron/record--stop))
     ((eq choice ?k) (aaron/record--discard))
     ((eq choice ?b) (aaron/record--end-and-buffer))
     ((eq choice ?y) (aaron/record--end-and-yank))
     ((eq choice ?q) (message "Cancelled")))))

;; ── Public commands ───────────────────────────────────────────────────────────

(defun aaron/record--start-or-prompt (mode)
  "If not recording, start in MODE. If recording, prompt for stop action."
  (if (aaron/record--active-p)
      (aaron/record--prompt-stop)
    (aaron/record--start mode)))

(defun aaron/record-meeting ()
  "Start meeting recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt "meeting"))

(defun aaron/record-capture ()
  "Start capture recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt "capture"))

(defun aaron/record-dictate ()
  "Start dictation recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt "dictate"))

(defun aaron/record-dwim ()
  "DWIM: start meeting recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt "meeting"))

(defun aaron/record-end ()
  "Stop recording and transcribe to disk.
Does nothing (with message) if no recording is in progress."
  (interactive)
  (if (aaron/record--active-p)
      (aaron/record--stop)
    (message "No recording in progress")))

(defun aaron/record-kill ()
  "Cancel recording and discard audio.
Does nothing (with message) if no recording is in progress."
  (interactive)
  (if (aaron/record--active-p)
      (aaron/record--discard)
    (message "No recording in progress")))

(defun aaron/record-end-and-buffer ()
  "Stop recording, transcribe, open in buffer when done.
If not recording, opens most recent existing transcript."
  (interactive)
  (if (aaron/record--active-p)
      (aaron/record--end-and-buffer)
    (aaron/record--open-latest)))

(defun aaron/record-yank ()
  "Stop recording, transcribe, yank at point when done.
If not recording, yanks most recent existing transcript."
  (interactive)
  (if (aaron/record--active-p)
      (aaron/record--end-and-yank)
    (aaron/record--yank-latest)))

(defun aaron/record-paste ()
  "Alias for `aaron/record-yank' (for Vim-brain muscle memory)."
  (interactive)
  (aaron/record-yank))

(provide 'aaron-record)
;;; aaron-record.el ends here
