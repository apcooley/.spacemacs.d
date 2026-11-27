;;; aaron-record.el --- Multi-mode audio recording via record.sh -*- lexical-binding: t; -*-

;; Author: Aaron Cooley
;; Keywords: tools, multimedia

;;; Commentary:
;;
;; Emacs integration for meeting audio capture with two backends.
;;
;; Meeting mode (default) drives the Absalom recorder
;; (~/source/absalom): channel-separated mic + system stems captured
;; through FFmpeg with Apple Voice Processing echo cancellation on the
;; mic by default, then transcribed via the `absalom transcribe` CLI
;; into an attributed spliced transcript (channel-as-speaker:
;; Aaron / Remote / Both). Stop is non-blocking; transcription runs
;; async and reports via macOS notification on completion.
;;
;; Capture mode (system audio only) and dictate mode (mic only) still
;; drive the vendored record pipeline (installed at
;; ~/.radar/core/scripts/record by `radar install'; the legacy workspace
;; scripts directory stays as a fallback), which also owns the plain-text
;; transcripts in roam/sources/transcripts/.
;;
;; Keymap (SPC R):
;;   SPC R m     Start meeting recording via Absalom (or prompt stop if recording)
;;   SPC R c     Start capture recording, legacy (or prompt stop)
;;   SPC R d     Start dictation recording, legacy (or prompt stop)
;;   SPC R R     DWIM: start meeting (or prompt stop)
;;   SPC R s     Show recording status (state, label, elapsed time)
;;   SPC R e     End + transcribe to disk (or "no recording" message)
;;   SPC R k     Kill/discard recording (or "no recording" message)
;;   SPC R b     End + transcribe + open spliced transcript in buffer (async)
;;              (or open most recent transcript if not recording)
;;   SPC R y     End + transcribe + yank at point (async)
;;              (or yank most recent transcript if not recording)
;;   SPC R p     Same as y (for Vim-brain muscle memory)
;;
;; When recording and SPC R m/c/d/R is pressed, a minibuffer prompt appears:
;;   [e]nd [k]ill [b]uffer [y]ank [q]uit?

;;; Code:

(require 'cl-lib)
(require 'iso8601)

;; ── Configuration ─────────────────────────────────────────────────────────────

(defcustom aaron-record-script-dir
  (let* ((installed (expand-file-name "core/scripts/record" "~/.radar"))
         (org-scripts (expand-file-name "org/my-org/scripts" "~"))
         (candidates (list installed org-scripts
                           (expand-file-name "scripts"
                             (if (boundp 'my/org-home) my/org-home "~/.radar/workspace")))))
    (or (cl-find-if
         (lambda (dir)
           (and (file-directory-p dir)
                (file-exists-p (expand-file-name "record.sh" dir))))
         candidates)
        installed))
  "Directory containing the record.sh pipeline.
Checked in order: the radar-installed vendored pipeline at
~/.radar/core/scripts/record, the legacy org scripts directory
at ~/org/my-org/scripts (current home of record.sh), and the
my/org-home based scripts directory as the last fallback."
  :type 'directory
  :group 'aaron-record)

(defcustom aaron-record-transcripts-dir
  (expand-file-name "roam/sources/transcripts"
    (if (boundp 'my/org-home) my/org-home "~/.radar/workspace"))
  "Directory where legacy transcripts are saved."
  :type 'directory
  :group 'aaron-record)

(defcustom aaron-record-skip-warning t
  "If non-nil, pass --skip-warning to record.sh (skip consent dialog).
Set to nil if you want the consent warning for meeting recordings."
  :type 'boolean
  :group 'aaron-record)

(defcustom aaron-record-pid-file "/tmp/meeting-record.pid"
  "PID file used by the legacy record.sh to track recording state."
  :type 'file
  :group 'aaron-record)

(defcustom aaron-absalom-bin
  (expand-file-name ".venv/bin/absalom" "~/source/absalom")
  "Path to the Absalom CLI."
  :type 'file
  :group 'aaron-record)

(defcustom aaron-absalom-recordings-dir
  (expand-file-name "~/.local/share/absalom/recordings")
  "Directory where Absalom writes recording dirs."
  :type 'directory
  :group 'aaron-record)

(defcustom aaron-absalom-secrets-file
  (expand-file-name "~/.secrets/cohere-api-key")
  "Last-resort fallback holding the Cohere API key for transcription.
The stop command resolves COHERE_API_KEY from the environment, then the radar
secrets 1Password item (op read), then this file. Read into COHERE_API_KEY for
the async transcribe process only; never logged."
  :type 'file
  :group 'aaron-record)

(defcustom aaron-record-speaker-names
  '(("aaron" . "Aaron") ("remote" . "Remote") ("overlap" . "Both"))
  "Channel label to display name mapping passed to `absalom transcribe --names'."
  :type '(alist :key-type string :value-type string)
  :group 'aaron-record)

;; ── State detection ───────────────────────────────────────────────────────────

(defun aaron/record--legacy-active-p ()
  "Return non-nil if the legacy record.sh pipeline is recording."
  (when (file-exists-p aaron-record-pid-file)
    (let ((pid (string-trim
                (with-temp-buffer
                  (insert-file-contents aaron-record-pid-file)
                  (buffer-string)))))
      (and (not (string-empty-p pid))
           (integerp (ignore-errors (string-to-number pid)))
           (eq 0 (call-process "kill" nil nil nil "-0" pid))))))

(defun aaron/record--absalom-status-output ()
  "Return the raw output of `absalom record status', or nil.
Nil means the CLI is missing, not executable, or exited non-zero."
  (when (and (file-exists-p aaron-absalom-bin)
             (file-executable-p aaron-absalom-bin))
    (with-temp-buffer
      (when (eq 0 (ignore-errors
                    (call-process aaron-absalom-bin nil t nil
                                  "record" "status")))
        (buffer-string)))))

(defun aaron/record--status-fields ()
  "Return the Absalom recorder status as an alist of (KEY . VALUE).
`absalom record status' prints one `key: value' pair per line.
Returns nil when the CLI is unavailable."
  (let ((output (aaron/record--absalom-status-output)))
    (when output
      (let (fields)
        (dolist (line (split-string output "\n" t))
          (when (string-match "\\`\\([a-z_]+\\):[ \t]*\\(.*\\)\\'" line)
            (push (cons (match-string 1 line)
                        (string-trim (match-string 2 line)))
                  fields)))
        (nreverse fields)))))

(defun aaron/record--absalom-state ()
  "Return the Absalom recorder state string, or nil.
Possible values are \"recording\", \"stale\", and \"inactive\"."
  (cdr (assoc "status" (aaron/record--status-fields))))

(defun aaron/record--absalom-status ()
  "Return (RECORDING-P . RECORDING-ID-OR-NIL) from the Absalom recorder."
  (let* ((fields (aaron/record--status-fields))
         (state (cdr (assoc "status" fields))))
    (cons (equal state "recording")
          (and (equal state "recording")
               (cdr (assoc "recording_id" fields))))))

(defun aaron/record--format-duration (seconds)
  "Format SECONDS as a compact duration string."
  (let ((secs (max 0 (floor seconds))))
    (cond ((< secs 60) (format "%ds" secs))
          ((< secs 3600) (format "%dm %02ds" (/ secs 60) (% secs 60)))
          (t (format "%dh %02dm" (/ secs 3600) (/ (% secs 3600) 60))))))

(defun aaron/record--elapsed-seconds (started-at)
  "Return whole seconds elapsed since ISO 8601 STARTED-AT, or nil."
  (condition-case nil
      (max 0 (floor (- (float-time)
                       (float-time (encode-time (iso8601-parse started-at))))))
    (error nil)))

(defun aaron/record--backend ()
  "Return which backend is recording: absalom, legacy, or nil."
  (let ((abs (aaron/record--absalom-status)))
    (if (car abs)
        'absalom
      (if (aaron/record--legacy-active-p)
          'legacy
        nil))))

;; ── Notifications ─────────────────────────────────────────────────────────────

(defun aaron/record--notify (title message)
  "Show a macOS notification (same channel as the old record.sh helper)."
  (start-process "aaron-record-notify" nil "osascript" "-e"
                 (format "display notification \"%s\" with title \"%s\""
                         (replace-regexp-in-string "\"" "" message)
                         title)))

;; ── Absalom backend ───────────────────────────────────────────────────────────

(defun aaron/record--absalom-start ()
  "Start an Absalom meeting recording (mic + system stems, AEC by default)."
  (let* ((ts (format-time-string "meeting-%Y%m%d-%H%M%S"))
         (result (call-process aaron-absalom-bin nil nil nil
                               "record" "start" ts)))
    (if (eq result 0)
        (progn
          (message "Absalom recording started (%s)" ts)
          (aaron/record--notify "Recorder" (format "Recording started (%s)" ts)))
      (error "Failed to start Absalom recording (exit %d)" result))))

(defun aaron/record--absalom-stop-command ()
  "Build the async stop+transcribe shell command for Absalom."
  (let ((bin aaron-absalom-bin)
        (dir aaron-absalom-recordings-dir)
        (names (mapconcat
                (lambda (pair) (format "--names %s=%s" (car pair) (cdr pair)))
                aaron-record-speaker-names
                " ")))
    (format "set -e
%s record stop
rid=$(ls -t %s | head -1)
d=\"%s/$rid\"
export COHERE_API_KEY=\"${COHERE_API_KEY:-$(op read 'op://pj3jbb7sc53jweh5xbyszruhnq/g6ucf4becljhx5coqgtxxgcgba/credential' 2>/dev/null || cat %s 2>/dev/null)}\"
%s transcribe \"$d\" %s
echo \"TRANSCRIPT: $d/transcript-spliced.md\""
            bin dir dir aaron-absalom-secrets-file bin names)))

(defun aaron/record--absalom-async (label on-transcript)
  "Stop the Absalom recording and transcribe, running LABEL async.
ON-TRANSCRIPT takes the spliced transcript path once done."
  (let* ((buf (generate-new-buffer (format " *absalom-%s*" label)))
         (proc (start-process-shell-command
                (format "absalom-%s" label) buf
                (aaron/record--absalom-stop-command))))
    (message "Absalom recording stopped. Transcribing (%s when done)..." label)
    (set-process-sentinel
     proc
     (lambda (proc _event)
       (let ((result (with-current-buffer (process-buffer proc)
                       (buffer-string))))
         (if (string-match "TRANSCRIPT: \\([^\n]+\\)" result)
             (progn
               (aaron/record--notify "Recorder" "Transcription complete")
               (funcall on-transcript (match-string 1 result)))
           (aaron/record--notify "Recorder" "Transcription failed")
           (message "Absalom transcription failed: see buffer %s"
                    (buffer-name (process-buffer proc)))))))))

(defun aaron/record--absalom-discard ()
  "Discard the active Absalom recording."
  (let ((result (call-process aaron-absalom-bin nil nil nil
                              "record" "discard")))
    (if (eq result 0)
        (progn
          (message "Absalom recording discarded")
          (aaron/record--notify "Recorder" "Recording discarded"))
      (error "Failed to discard Absalom recording (exit %d)" result))))

;; ── Legacy record.sh backend ──────────────────────────────────────────────────

(defun aaron/record--legacy-start (mode)
  "Start legacy recording in MODE (\"capture\" or \"dictate\")."
  (let* ((script (expand-file-name "record.sh" aaron-record-script-dir))
         (args (if aaron-record-skip-warning
                   (list script (format "--%s" mode) "--skip-warning")
                 (list script (format "--%s" mode)))))
    (let ((result (apply #'call-process "bash" nil nil nil args)))
      (if (eq result 0)
          (message "Recording started (%s mode)" mode)
        (error "Failed to start recording (exit %d)" result)))))

(defun aaron/record--legacy-end-async (label on-transcript)
  "Run record.sh --end asynchronously, then call ON-TRANSCRIPT with the new file.
LABEL names the process buffer. The path is parsed from the transcription
output, so a fresh dictation is used instead of whatever happens to be the
newest transcript on disk."
  (let* ((script (expand-file-name "record.sh" aaron-record-script-dir))
         (buf (generate-new-buffer (format " *record-%s*" label)))
         (proc (start-process "record-end" buf "bash" script "--end")))
    (message "Recording stopped. Transcribing...")
    (set-process-sentinel
     proc
     (lambda (proc event)
       (cond
        ((string-match-p "^finished" event)
         (let* ((out (with-current-buffer (process-buffer proc)
                       (buffer-string)))
                (file (when (string-match
                             "Transcript saved to:[ \t]*\n?[ \t]*\\([^ \n]+\\)"
                             out)
                        (string-trim (match-string 1 out)))))
           (unless (and file (file-exists-p file))
             (setq file (aaron/record--latest-legacy)))
           (if file
               (funcall on-transcript file)
             (message "No transcript found after transcription"))))
        ((string-match-p "^exited" event)
         (message "Transcription failed; see %s" (buffer-name (process-buffer proc)))
         (display-buffer (process-buffer proc))))))))

(defun aaron/record--legacy-stop ()
  "Stop legacy recording and transcribe to disk. Non-blocking."
  (aaron/record--legacy-end-async
   "end"
   (lambda (file) (message "Transcript ready: %s" file))))

(defun aaron/record--legacy-discard ()
  "Cancel the legacy recording and discard audio. Synchronous (fast)."
  (let ((result (call-process "bash" nil nil nil
                              (expand-file-name "record.sh" aaron-record-script-dir)
                              "--discard")))
    (if (eq result 0)
        (message "Recording discarded")
      (error "Failed to discard recording (exit %d)" result))))

(defun aaron/record--legacy-end-and-yank ()
  "Stop the legacy recording, transcribe, then yank transcript at point."
  (let ((buf (current-buffer))
        (pt (point)))
    (aaron/record--legacy-end-async
     "yank"
     (lambda (file)
       (with-current-buffer buf
         (save-excursion
           (goto-char pt)
           (insert-file-contents file))
         (message "Transcript yanked at point"))))))

(defun aaron/record--legacy-end-and-buffer ()
  "Stop the legacy recording, transcribe, then open transcript in a buffer."
  (aaron/record--legacy-end-async
   "buffer"
   (lambda (file)
     (with-current-buffer (find-file-noselect file)
       (display-buffer (current-buffer))
       (message "Transcript opened in buffer")))))

;; ── Find and use most recent transcript ────────────────────────────────────────

(defun aaron/record--latest-spliced ()
  "Return path to most recently modified spliced transcript, or nil.
Searches the Absalom recordings tree and the transcripts directory."
  (let* ((files (append
                 (when (file-directory-p aaron-absalom-recordings-dir)
                   (directory-files-recursively
                    aaron-absalom-recordings-dir "transcript-spliced\\.md\\'"))
                 (when (file-directory-p aaron-record-transcripts-dir)
                   (directory-files
                    aaron-record-transcripts-dir t "transcript-spliced\\.md\\'")))))
    (when files
      (car (sort files
                 (lambda (a b)
                   (time-less-p
                    (file-attribute-modification-time (file-attributes b))
                    (file-attribute-modification-time (file-attributes a)))))))))

(defun aaron/record--latest-legacy ()
  "Return path to most recently modified legacy .txt transcript, or nil."
  (let* ((dir aaron-record-transcripts-dir)
         (files (when (file-directory-p dir)
                  (directory-files dir t "\\`[^.].*\\.txt\\'"))))
    (when files
      (car (sort files
                 (lambda (a b)
                   (time-less-p
                    (file-attribute-modification-time (file-attributes b))
                    (file-attribute-modification-time (file-attributes a)))))))))

(defun aaron/record--latest-transcript ()
  "Return the most recently modified transcript of any kind.
Spliced meeting transcripts and legacy dictate/capture transcripts are
compared by modification time, so a fresh dictation beats an older meeting."
  (let ((spliced (aaron/record--latest-spliced))
        (legacy (aaron/record--latest-legacy)))
    (cond
     ((and spliced legacy)
      (if (time-less-p
           (file-attribute-modification-time (file-attributes legacy))
           (file-attribute-modification-time (file-attributes spliced)))
          spliced
        legacy))
     (spliced spliced)
     (legacy legacy))))

(defun aaron/record--yank-latest ()
  "Insert most recent transcript at point."
  (let ((file (aaron/record--latest-transcript)))
    (if file
        (progn
          (insert-file-contents file)
          (message "Yanked: %s" (file-name-nondirectory file)))
      (message "No transcripts found"))))

(defun aaron/record--open-latest ()
  "Open most recent transcript in a buffer."
  (let ((file (aaron/record--latest-transcript)))
    (if file
        (progn
          (find-file file)
          (message "Opened: %s" (file-name-nondirectory file)))
      (message "No transcripts found"))))

;; ── Minibuffer prompt when recording ──────────────────────────────────────────

(defun aaron/record--prompt-stop ()
  "Prompt for stop action when recording is active."
  (let ((choice (read-char-choice
                 "Recording in progress. [e]nd [k]ill [b]uffer [y]ank [q]uit? "
                 '(?e ?k ?b ?y ?q))))
    (cond
     ((eq choice ?e) (aaron/record-end))
     ((eq choice ?k) (aaron/record-kill))
     ((eq choice ?b) (aaron/record-end-and-buffer))
     ((eq choice ?y) (aaron/record-yank))
     ((eq choice ?q) (message "Cancelled")))))

;; ── Public commands ───────────────────────────────────────────────────────────

(defun aaron/record--start-or-prompt (legacy-mode)
  "If not recording, start meeting (Absalom) or LEGACY-MODE capture.
If recording, prompt for the stop action."
  (pcase (aaron/record--backend)
    ('absalom (aaron/record--prompt-stop))
    ('legacy (aaron/record--prompt-stop))
    (_ (if (eq legacy-mode 'meeting)
           (aaron/record--absalom-start)
         (aaron/record--legacy-start (symbol-name legacy-mode))))))

(defun aaron/record-meeting ()
  "Start Absalom meeting recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt 'meeting))

(defun aaron/record-capture ()
  "Start legacy capture recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt 'capture))

(defun aaron/record-dictate ()
  "Start legacy dictate recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt 'dictate))

(defun aaron/record-dwim ()
  "DWIM: start meeting recording, or prompt stop action if recording."
  (interactive)
  (aaron/record--start-or-prompt 'meeting))

(defun aaron/record-status ()
  "Show the current recording status.
Reports the Absalom recorder state with the recording label, elapsed
time, and output directory, and falls back to the legacy record.sh
pipeline when Absalom is not recording."
  (interactive)
  (let* ((fields (aaron/record--status-fields))
         (state (cdr (assoc "status" fields)))
         (id (cdr (assoc "recording_id" fields)))
         (started (cdr (assoc "started_at" fields)))
         (pid (cdr (assoc "pid" fields)))
         (root (cdr (assoc "root" fields))))
    (cond
     ((equal state "recording")
      (let ((elapsed (and started (aaron/record--elapsed-seconds started))))
        (message "Absalom recording: %s (%s elapsed, pid %s)%s"
                 id
                 (if elapsed (aaron/record--format-duration elapsed) "unknown")
                 (or pid "?")
                 (if root (format "\n%s" root) ""))))
     ((equal state "stale")
      (message "Absalom state is stale: %s (pid %s is gone).\nDiscard the partial audio with SPC R k."
               id (or pid "?")))
     ((aaron/record--legacy-active-p)
      (message "Legacy record.sh recording is active (pid file %s)."
               aaron-record-pid-file))
     ((null fields)
      (message "Absalom status unavailable (%s missing or failing); no recording in progress."
               aaron-absalom-bin))
     (t
      (message "No recording in progress (Absalom %s)." (or state "inactive"))))))

(defun aaron/record-end ()
  "Stop recording and transcribe to disk (backend-aware)."
  (interactive)
  (pcase (aaron/record--backend)
    ('absalom (aaron/record--absalom-async
               "end" (lambda (file) (message "Transcript ready: %s" file))))
    ('legacy (aaron/record--legacy-stop))
    (_ (if (equal (aaron/record--absalom-state) "stale")
           (message "Absalom state is stale; discard it with SPC R k")
         (message "No recording in progress")))))

(defun aaron/record-kill ()
  "Cancel recording and discard audio (backend-aware).
Also clears a stale Absalom state left behind by a crashed recorder."
  (interactive)
  (pcase (aaron/record--backend)
    ('absalom (aaron/record--absalom-discard))
    ('legacy (aaron/record--legacy-discard))
    (_ (if (equal (aaron/record--absalom-state) "stale")
           (aaron/record--absalom-discard)
         (message "No recording in progress")))))

(defun aaron/record-end-and-buffer ()
  "Stop recording, transcribe, open in buffer when done.
If not recording, opens most recent existing transcript."
  (interactive)
  (pcase (aaron/record--backend)
    ('absalom (aaron/record--absalom-async
               "buffer"
               (lambda (file)
                 (with-current-buffer (find-file-noselect file)
                   (display-buffer (current-buffer))
                   (message "Transcript opened in buffer")))))
    ('legacy (aaron/record--legacy-end-and-buffer))
    (_ (aaron/record--open-latest))))

(defun aaron/record-yank ()
  "Stop recording, transcribe, yank at point when done.
If not recording, yanks most recent existing transcript."
  (interactive)
  (pcase (aaron/record--backend)
    ('absalom (let ((buf (current-buffer))
                    (pt (point)))
                (aaron/record--absalom-async
                 "yank"
                 (lambda (file)
                   (with-current-buffer buf
                     (save-excursion
                       (goto-char pt)
                       (insert-file-contents file))
                     (message "Transcript yanked at point"))))))
    ('legacy (aaron/record--legacy-end-and-yank))
    (_ (aaron/record--yank-latest))))

(defun aaron/record-paste ()
  "Alias for `aaron/record-yank' (for Vim-brain muscle memory)."
  (interactive)
  (aaron/record-yank))

(provide 'aaron-record)
;;; aaron-record.el ends here
