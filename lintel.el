;;; lintel.el --- A native Mac toolbar in the title bar -*- lexical-binding: t; -*-

;; Copyright (C) 2026 James Cole

;; Author: James Cole
;; Version: 0.3.0
;; Package-Requires: ((emacs "31.1"))
;; Keywords: frames, mouse
;; URL: https://github.com/jamescoleuk/emacs-lintel
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; A Swift module puts real Mac controls on the window that holds an Emacs
;; frame.  Emacs still draws everything inside the window.
;;
;; `lintel-mode' puts `lintel-items' in the title bar.  Call `lintel-refresh'
;; when a label or badge changes.  `lintel-subtitle' says what is below the
;; title.
;;
;; A click cannot call Lisp directly, because Emacs lets a module run Lisp only
;; while Lisp is calling the module.  So Swift writes each click to a pipe, and
;; the pipe's filter queues it as an input event.  The command then runs from
;; the ordinary command loop, as it would from a key.

;;; Code:

(require 'map)
(require 'seq)
(require 'subr-x)

(declare-function lintel--connect "lintel-module" (process))
(declare-function lintel--set "lintel-module" (frame-id json))
(declare-function lintel--remove "lintel-module" (frame-id))
(declare-function lintel--subtitle-set "lintel-module" (frame-id text))

(defgroup lintel nil
  "A native Mac toolbar in the title bar."
  :group 'frames
  :prefix "lintel-")

(defconst lintel--directory
  (file-name-directory
   (file-truename
    (concat (file-name-sans-extension (or load-file-name buffer-file-name)) ".el")))
  "The folder of the source, where the module is.
Elpaca loads a compiled copy from another folder, which links to the source.")

;;; Module and channel

(defconst lintel--module-version "0.3.0"
  "The release whose compiled module this code works with.")

(defconst lintel--module-checksum
  "ea8cc09ff3bb06030d4e681126b038382e84aba8c8a1a145b15771095bdbb823"
  "The SHA-256 checksum of that module.  `make stamp' writes it.")

(defun lintel--release-file ()
  "Where the module from the release goes."
  (expand-file-name (format "lintel-module-%s.dylib" lintel--module-version)
                    lintel--directory))

(defun lintel--module-file ()
  "The module to load: your own build if there is one, else the release."
  (let ((built (expand-file-name "lintel-module.dylib" lintel--directory)))
    (if (file-exists-p built) built (lintel--release-file))))

(defun lintel-install-module ()
  "Download the compiled module from its GitHub release.
Keep it only if its checksum is the one in this file."
  (interactive)
  (let ((url (format "https://github.com/jamescoleuk/emacs-lintel/releases/download/v%s/lintel-module.dylib"
                     lintel--module-version))
        (partial (concat (lintel--release-file) ".part")))
    (message "Downloading the lintel module...")
    (unwind-protect
        (with-temp-buffer
          (set-buffer-multibyte nil)
          (unless (eq 0 (call-process "curl" nil t nil "--fail" "--location" "--silent"
                                      "--show-error" "--max-time" "30" "--output" partial url))
            (error "Cannot download the lintel module: %s" (string-trim (buffer-string))))
          (erase-buffer)
          (insert-file-contents-literally partial)
          (unless (equal (secure-hash 'sha256 (current-buffer)) lintel--module-checksum)
            (error "The downloaded lintel module does not match its checksum"))
          (rename-file partial (lintel--release-file) t))
      (when (file-exists-p partial) (delete-file partial)))
    (message "Downloading the lintel module...done")))

(defvar lintel--process nil "The pipe that carries clicks from Swift.")

(defun lintel--start ()
  "Load the module and open its channel, unless that is already done.
Download the module first if it is not here yet."
  (unless (featurep 'ns)
    (user-error "The toolbar needs the GUI Emacs for the Mac"))
  (unless (fboundp 'lintel--connect)
    (unless (file-exists-p (lintel--module-file))
      (lintel-install-module))
    (module-load (lintel--module-file)))
  (unless (process-live-p lintel--process)
    (setq lintel--process
          (make-pipe-process :name "lintel" :buffer nil :noquery t
                             :coding 'utf-8-unix
                             :filter (lintel--line-filter)))
    (lintel--connect lintel--process)))

(defun lintel--line-filter ()
  "A process filter that queues an input event for each whole line of JSON."
  (let ((pending ""))
    (lambda (_process text)
      (let ((lines (split-string (concat pending text) "\n")))
        (setq pending (car (last lines)))
        (dolist (line (butlast lines))
          (let ((event (json-parse-string line :object-type 'alist)))
            (setq unread-command-events
                  (append unread-command-events
                          (list (list 'lintel-click
                                      (lintel--frame (map-elt event 'frame))
                                      event))))))))))

(defun lintel--frame-id (frame)
  "The address of FRAME, by which Swift finds its window."
  (let ((name (prin1-to-string frame)))
    (string-match "0x[[:xdigit:]]+\\(?:>\\'\\)" name)
    (substring name (match-beginning 0) -1)))

(defun lintel--frame (id)
  "The live frame whose address is ID, or nil."
  (seq-find (lambda (frame) (equal (lintel--frame-id frame) id)) (frame-list)))

;;; Toolbar

(defvar lintel-mode)

(defcustom lintel-items
  '((find-file :label "Open" :symbol "folder" :command find-file :help "Open a file")
    (save :label "Save" :symbol "square.and.arrow.down" :command save-buffer :help "Save this file")
    space
    (buffers :label "Buffers" :symbol "square.on.square" :command switch-to-buffer
             :help "Switch to another buffer"))
  "Toolbar buttons, in order: (KEY . PLIST), or `space' to start a new group.
PLIST takes these properties:
  :label    the text under or in place of the icon
  :symbol   the name of an SF Symbol, Apple's icon set
  :command  the command to run
  :help     the tooltip, or a function that returns it
  :tint     a colour for the icon, as \"#RRGGBB\"
  :status   a function that returns a plist to lay over this one, for
            anything that changes.  Usually that is `:badge', which is a
            number, a short string, or t for a plain dot."
  :type '(repeat sexp))

(defcustom lintel-display 'icon
  "What a toolbar button shows: its icon, its label or both."
  :type '(choice (const icon) (const label) (const both)))

(defun lintel--item (item)
  "ITEM as an alist for JSON."
  (if (eq item 'space)
      '((key . "space"))
    (pcase-let* ((`(,key . ,plist) item)
                 (status (plist-get plist :status))
                 (plist (append (and status (funcall status)) plist))
                 (help (plist-get plist :help))
                 (badge (plist-get plist :badge)))
      (seq-filter #'cdr
                  `((key . ,(symbol-name key))
                    (label . ,(plist-get plist :label))
                    (symbol . ,(plist-get plist :symbol))
                    (tint . ,(plist-get plist :tint))
                    (help . ,(if (functionp help) (funcall help) help))
                    (badge . ,(if (eq badge t) "" (and badge (format "%s" badge)))))))))

(defun lintel--json ()
  "The whole toolbar as JSON."
  (json-serialize
   `((display . ,(symbol-name lintel-display))
     (items . ,(vconcat (mapcar #'lintel--item lintel-items))))))

(defun lintel--frames ()
  "Frames with a title bar to hold a toolbar."
  (seq-filter (lambda (frame)
                (and (eq (framep frame) 'ns)
                     (not (frame-parent frame))
                     (not (frame-parameter frame 'undecorated))
                     (not (eq (frame-parameter frame 'minibuffer) 'only))))
              (frame-list)))

(defun lintel-refresh (&rest _)
  "Show the current `lintel-items' on every frame.
It ignores its arguments, so it can sit on any hook."
  (interactive)
  (when lintel-mode
    (let ((json (lintel--json)))
      (dolist (frame (lintel--frames))
        (lintel--set (lintel--frame-id frame) json)))))

(defun lintel-run (event)
  "Run the command of the toolbar button that EVENT names, in its frame."
  (interactive "e")
  (pcase-let* ((`(,_ ,frame ,(map item)) event)
               (command (plist-get (alist-get (intern item) lintel-items) :command)))
    (when (frame-live-p frame) (select-frame-set-input-focus frame))
    (setq this-command command)
    ;; Unlike `command-execute', this keeps a prefix argument typed before the click.
    (call-interactively command)))

(keymap-global-set "<lintel-click>" #'lintel-run)

;;; The line below the title

(declare-function sash-title "ext:sash" (frame))
(declare-function sash-guest "ext:sash" (&optional frame))
(declare-function sash-name "ext:sash" (folder))
(declare-function sash-buffer "ext:sash" (&optional frame))

(defcustom lintel-subtitle #'lintel-project-subtitle
  "What the line below the title says, or nil if there is no such line.
This is a function that gets a frame, and returns a text or nil."
  :type '(choice (const :tag "Nothing" nil) function))

(defun lintel-project-subtitle (frame)
  "Say which buffer FRAME shows, if its title is a project from `sash'.
If the frame has no project, Emacs puts the buffer in the title."
  (when (and (fboundp 'sash-title) (sash-title frame))
    (let ((guest (sash-guest frame)))
      (concat (buffer-name (sash-buffer frame))
              (and guest (concat " — " (sash-name guest)))))))

;; Not a frame parameter, because a clone of a frame gets those too.
(defvar lintel--subtitles (make-hash-table :test 'eq :weakness 'key)
  "The text below the title of each frame.")

(defun lintel--subtitle-update (frame)
  "Show what `lintel-subtitle' says below the title of FRAME."
  (let ((text (or (and lintel-mode lintel-subtitle (funcall lintel-subtitle frame)) "")))
    (unless (equal text (gethash frame lintel--subtitles ""))
      (lintel--subtitle-set (lintel--frame-id frame) text)
      (puthash frame text lintel--subtitles))))

(defvar lintel--timer nil "Waits to update the lines below the titles.")

(defun lintel--follow (&rest _)
  "Update the lines below the titles once the current command is over."
  (unless (memq lintel--timer timer-list)
    (setq lintel--timer
          (run-at-time 0 nil (lambda () (mapc #'lintel--subtitle-update (lintel--frames)))))))

(defconst lintel--follow-hooks
  '( window-buffer-change-functions window-selection-change-functions
     after-set-visited-file-name-hook after-make-frame-functions sash-change-functions)
  "Hooks that run when the line below a title can be out of date.")

;;; The mode

;;;###autoload
(define-minor-mode lintel-mode
  "Toggle a native toolbar in the title bar of every frame.
It takes the place of `tool-bar-mode', which it turns off."
  :global t
  (if lintel-mode
      (condition-case err
          (progn
            (lintel--start)
            (tool-bar-mode -1)
            (add-hook 'after-make-frame-functions #'lintel-refresh)
            ;; Turning `tool-bar-mode' off strips any toolbar from the window.
            (add-hook 'tool-bar-mode-hook #'lintel-refresh)
            (dolist (hook lintel--follow-hooks) (add-hook hook #'lintel--follow))
            ;; A terminal gives its buffer a new name for each program.
            (advice-add 'rename-buffer :after #'lintel--follow)
            (lintel-refresh)
            (lintel--follow))
        (error
         (lintel-mode -1)
         (signal (car err) (cdr err))))
    (remove-hook 'after-make-frame-functions #'lintel-refresh)
    (remove-hook 'tool-bar-mode-hook #'lintel-refresh)
    (dolist (hook lintel--follow-hooks) (remove-hook hook #'lintel--follow))
    (advice-remove 'rename-buffer #'lintel--follow)
    (when (fboundp 'lintel--remove)
      (dolist (frame (lintel--frames))
        (lintel--subtitle-update frame)
        (lintel--remove (lintel--frame-id frame))))))

(provide 'lintel)
;;; lintel.el ends here
