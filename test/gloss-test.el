;;; gloss-test.el --- Tests without a network or an AI -*- lexical-binding: t; -*-

(require 'ert)
(require 'gloss)
(require 'clankers-testing)
(require 'cl-lib)

(defun gloss-test--wait ()
  "Wait for the answer and return the text of the answer buffer."
  (with-current-buffer "*Gloss*"
    (clankers-testing-wait (clankers-chat-request gloss--chat))
    (buffer-string)))

(defun gloss-test--sent ()
  "Return the system prompt and messages of the latest request as text."
  (let ((request (car clankers-testing-requests)))
    (concat (clankers-request-system request)
            (mapconcat (lambda (turn) (format "\n%s: %s" (car turn) (cdr turn)))
                       (clankers-request-turns request)))))

(defmacro gloss-test--in (mode text mark &rest body)
  "Select MARK in TEXT with MODE, then run BODY."
  (declare (indent 3))
  `(save-window-excursion
     (with-temp-buffer
       (insert ,text)
       (funcall ,mode)
       (transient-mark-mode 1)
       (goto-char (point-min))
       (search-forward ,mark)
       (push-mark (match-beginning 0) t t)
       (switch-to-buffer (current-buffer))
       (unwind-protect (progn ,@body)
         (when (get-buffer "*Gloss*") (kill-buffer "*Gloss*"))))))

(ert-deftest gloss-sends-the-definition-around-the-mark ()
  (gloss-test--in #'emacs-lisp-mode
      "(defun other () 'hidden)\n\n(defun mine (x)\n  (car x))\n\n(defun last () 'hidden)\n" "car"
    (let ((before (buffer-string)))
      (clankers-with-answers '("Because.")
        (gloss-ask "Why car?")
        (should (equal "> Why car?\n\nBecause." (gloss-test--wait)))
        (let ((sent (gloss-test--sent)))
          (should (string-search "(defun mine (x)\n  ([[MARKED]]car[[/MARKED]] x))" sent))
          (should (string-search "emacs-lisp, line 4" sent))
          (should (string-search "\nuser: Why car?" sent))
          (should-not (string-search "hidden" sent))))
      (should (eq major-mode 'gloss-mode))
      (let ((mark gloss--mark))
        (should (equal "car" (with-current-buffer (overlay-buffer mark)
                               (buffer-substring (overlay-start mark) (overlay-end mark)))))
        (quit-window)
        (should-not (overlay-buffer mark)))
      (should (equal before (buffer-string))))))

(ert-deftest gloss-limits-context-in-any-text ()
  (gloss-test--in #'text-mode (concat (make-string 9000 ?a) " needle " (make-string 9000 ?b)) "needle"
    (let ((gloss-context-limit 200))
      (should (< (length (gloss--describe (region-beginning) (region-end))) 400))))
  (gloss-test--in #'text-mode
      (mapconcat (lambda (n) (format "line%d" n)) (number-sequence 1 99) "\n") "line50"
    (let ((text (gloss--describe (region-beginning) (region-end))))
      (should (string-search "line35\n" text))
      (should (string-search "\nline65" text))
      (should-not (string-search "line34\n" text))
      (should-not (string-search "line66" text)))))

(ert-deftest gloss-follow-up-includes-earlier-turns ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '("first-answer" "second-answer")
      (gloss-ask "")
      (gloss-test--wait)
      (gloss-ask "And then?")
      (gloss-test--wait)
      (should (string-suffix-p "\nuser: Explain this.\nassistant: first-answer\nuser: And then?"
                               (gloss-test--sent))))))

(ert-deftest gloss-follow-up-can-point-into-the-answer ()
  (with-temp-buffer
    (insert "It holds an\nmemory address.")
    (gloss-mode)
    (setq gloss--chat (clankers-chat-create))
    (transient-mark-mode 1)
    (let (sent (answers '("" "why?" "")))
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (pop answers)))
                ((symbol-function 'gloss--send) (lambda (question) (push question sent))))
        (dotimes (_ 2)
          (goto-char (point-min))
          (search-forward "an\nmemory")
          (push-mark (match-beginning 0) t t)
          (call-interactively #'gloss-ask)
          (should-not (use-region-p)))
        (call-interactively #'gloss-ask))
      (should (equal (nreverse sent)
                     '("About \"an memory\" in your answer: explain this in simpler words."
                       "About \"an memory\" in your answer: why?"
                       "Explain that in simpler words."))))))

(ert-deftest gloss-explains-failures-and-keeps-them-out-of-the-conversation ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '((:error "not signed in" auth) "fine")
      (gloss-ask "Why?")
      (should (string-search "not signed in" (gloss-test--wait)))
      (gloss-ask "Again?")
      (gloss-test--wait)
      (should-not (string-search "Why?" (gloss-test--sent))))
    (let ((clankers-provider 'fake) clankers-app-settings
          (clankers-providers '((fake :command ("no-such-program-here")))))
      (should-error (gloss-ask "Once more?") :type 'user-error))))

(ert-deftest gloss-continues-after-an-error ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '((:error "usage limit reached" limit) "fine")
      (gloss-ask "Why?")
      (should (string-search "Press c" (gloss-test--wait)))
      (with-current-buffer "*Gloss*"
        (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "Ask fake again")))
          (gloss-continue)))
      (should (string-suffix-p "fine" (gloss-test--wait)))
      (with-current-buffer "*Gloss*"
        (should-error (gloss-continue) :type 'user-error)))))

(ert-deftest gloss-stops-when-asked ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '("late")
      (gloss-ask "Why?")
      (should-error (gloss-ask "Now?") :type 'user-error)
      (gloss-cancel)
      (should-not (string-search "late" (gloss-test--wait))))))

(ert-deftest gloss-refuses-private-files ()
  (dolist (name '("/home/me/.env" "/home/me/app/.env.local" "/home/me/.ssh/config" "/x/a.pem"))
    (with-temp-buffer
      (insert "token")
      (setq buffer-file-name name buffer-file-truename name)
      (should-error (call-interactively #'gloss-ask) :type 'user-error)
      (setq buffer-file-name nil)))
  (should-not (string-match-p gloss-private-files "/home/me/src/environment.rs")))

(ert-deftest gloss-follows-instructions-from-the-buffer ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '("a" "b")
      (setq gloss-extra-instructions (lambda () "Hints only."))
      (gloss-ask "Solve it")
      (gloss-test--wait)
      (should (string-search "Hints only.\n\nNo file, text" (gloss-test--sent)))
      (gloss-ask "Please")
      (gloss-test--wait)
      (should (string-search "Hints only." (gloss-test--sent))))))

(ert-deftest gloss-hides-markdown-symbols ()
  (with-temp-buffer
    (gloss-mode)
    (gloss--insert "> Why?\n\nA **big** `word`.\n```c\nint *p = a ** b;\n```\n")
    (font-lock-ensure)
    (should (equal (string-trim
                    (apply #'string
                           (seq-filter #'identity
                                       (mapcar (lambda (i) (unless (invisible-p i) (char-after i)))
                                               (number-sequence (point-min) (1- (point-max)))))))
                   "> Why?\n\nA big word.\nint *p = a ** b;"))))

(ert-deftest gloss-settings-belong-to-gloss ()
  (let (app)
    (cl-letf (((symbol-function 'clankers-menu) (lambda (&optional name) (setq app name))))
      (with-temp-buffer
        (gloss-mode)
        (call-interactively (key-binding "p"))))
    (should (eq app 'gloss))))

(ert-deftest gloss-refuses-private-files-from-everywhere ()
  (let* ((file (make-temp-file "gloss-" nil ".key" "secret")) (base (find-file-noselect file))
         (view (make-indirect-buffer base "gloss-view" t)))
    (unwind-protect
        (clankers-with-answers '("no")
          (dolist (buffer (list base view))
            (with-current-buffer buffer (should-error (gloss-ask "why?") :type 'user-error)))
          (should-not clankers-testing-requests))
      (kill-buffer view)
      (kill-buffer base)
      (delete-file file))))

(ert-deftest gloss-leaves-other-buffers-with-its-name-alone ()
  (let ((mine (get-buffer-create "*Gloss*")))
    (unwind-protect
        (clankers-with-answers '("answer")
          (with-current-buffer mine (insert "my notes"))
          (save-window-excursion
            (with-temp-buffer
              (insert "text")
              (gloss-ask "why?")
              (let ((answer (seq-find (lambda (buffer) (eq 'gloss-mode (buffer-local-value 'major-mode buffer)))
                                      (buffer-list))))
                (with-current-buffer answer
                  (clankers-testing-wait (clankers-chat-request gloss--chat)))
                (kill-buffer answer))))
          (should (equal "my notes" (with-current-buffer mine (buffer-string)))))
      (kill-buffer mine))))

(ert-deftest gloss-keeps-the-last-answer-if-a-question-cannot-start ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '("first")
      (let ((source (current-buffer)))
        (gloss-ask "one?")
        (gloss-test--wait)
        (setq clankers-providers '((fake :command ("no-such-program-here"))))
        (with-current-buffer source (should-error (gloss-ask "two?") :type 'user-error))
        (with-current-buffer "*Gloss*"
          (should (equal "> one?\n\nfirst" (buffer-string)))
          (should (= 2 (length (clankers-chat-turns gloss--chat))))
          (should (overlay-buffer gloss--mark)))))))

(ert-deftest gloss-continues-in-its-own-buffer ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '((:error "expired" auth) "again")
      (let ((source (current-buffer)) before)
        (gloss-ask "why?")
        (gloss-test--wait)
        (cl-letf (((symbol-function 'clankers-recover)
                   (lambda (_request function) (setq before function))))
          (with-current-buffer "*Gloss*" (gloss-continue)))
        ;; A sign-in ends while the user types somewhere else.
        (with-current-buffer source
          (funcall before)
          (should (equal "one two" (buffer-string))))
        (should (string-suffix-p "\n\n" (with-current-buffer "*Gloss*" (buffer-string))))))))

(ert-deftest gloss-shows-the-ai-that-answers ()
  (gloss-test--in #'text-mode "one two" "two"
    (clankers-with-answers '((:error "limit" limit) "ok")
      (push '(second :function clankers-testing--answer :local t) clankers-providers)
      (gloss-ask "why?")
      (gloss-test--wait)
      (with-current-buffer "*Gloss*"
        (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "Ask second")))
          (gloss-continue))
        (should (string-search "second is thinking" header-line-format))
        (gloss-test--wait)
        (should (string-search " second " header-line-format))))))

(provide 'gloss-test)
;;; gloss-test.el ends here
