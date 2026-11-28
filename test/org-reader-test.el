;;; org-reader-test.el --- Tests for org-reader -*- lexical-binding: t; -*-

;;; Commentary:
;; Run with: make test

;;; Code:

(require 'ert)
(require 'org-reader)

(defvar org-clipper-color-labels)

(defmacro org-reader-test-with (content &rest body)
  "Run BODY in an Org buffer containing CONTENT; | marks point."
  (declare (indent 1) (debug t))
  `(with-temp-buffer
     (insert ,content)
     (org-mode)
     (goto-char (point-min))
     (when (search-forward "|" nil t)
       (delete-char -1))
     ,@body))

(defconst org-reader-test-clip "#+title: Example
#+filetags: :article:
* Example
** Highlights
#+begin_quote
extensible, customizable
#+end_quote
- Note :: core idea
- Color :: green
- Source :: [[https://example.com/#:~:text=x][jump to highlight]]

#+begin_quote
=user-lisp/= subdirectory
#+end_quote
** Content
GNU Emacs is an extensible,
customizable, free/libre text editor.

- New =user-lisp/= subdirectory of your config
")

(ert-deftest org-reader-test-resolve-color ()
  (should (equal (org-reader-resolve-color "Yellow") "yellow"))
  (should (equal (org-reader-resolve-color "pink") "purple"))
  (should-not (org-reader-resolve-color "chartreuse"))
  (let ((org-clipper-color-labels '(("green" . "idea") ("purple" . "question"))))
    (should (equal (org-reader-resolve-color "idea") "green"))
    (should (equal (org-reader-resolve-color "Question") "purple")))
  (should (eq (org-reader-color-face "blue") 'org-reader-hl-blue))
  (should (eq (org-reader-color-face "nonsense") 'org-reader-hl-yellow)))

(ert-deftest org-reader-test-all-color-faces-exist ()
  (dolist (c (org-reader--color-names))
    (should (facep (org-reader-color-face c)))))

(ert-deftest org-reader-test-highlight-region ()
  (org-reader-test-with "Some |plain text here."
    (let ((beg (point)))
      (org-reader-highlight-region beg (+ beg 10) "blue")
      (should (equal (buffer-string) "Some [[hl:blue][plain text]] here.")))))

(ert-deftest org-reader-test-highlight-region-trims-and-splits ()
  (org-reader-test-with "| first para\n\nsecond para \n"
    (org-reader-highlight-region (point-min) (point-max) "aqua")
    (should (equal (buffer-string)
                   " [[hl:aqua][first para]]\n\n[[hl:aqua][second para]] \n"))))

(ert-deftest org-reader-test-highlight-refuses-links ()
  (org-reader-test-with "See [[https://x.org][x]] now"
    (should-error (org-reader-highlight-region (point-min) (point-max) "red")
                  :type 'user-error)))

(ert-deftest org-reader-test-link-at-point-and-note ()
  (org-reader-test-with "A [[hl:orange][hot |take]][fn:: disagree] b"
    (let ((hl (org-reader--link-at-point)))
      (should (equal (plist-get hl :color) "orange"))
      (should (equal (plist-get hl :text) "hot take"))
      (should (equal (plist-get hl :note) "disagree")))))

(ert-deftest org-reader-test-change-and-remove ()
  (org-reader-test-with "A [[hl:orange][hot |take]] b"
    (org-reader-change-color "purple")
    (should (equal (buffer-string) "A [[hl:purple][hot take]] b"))
    (org-reader-remove-highlight)
    (should (equal (buffer-string) "A hot take b"))))

(ert-deftest org-reader-test-annotate ()
  (org-reader-test-with "A [[hl:green][id|ea]] b"
    (org-reader-annotate "mine")
    (should (equal (buffer-string) "A [[hl:green][idea]][fn:: mine] b"))
    (goto-char 5)
    (org-reader-annotate "edited")
    (should (equal (buffer-string) "A [[hl:green][idea]][fn:: edited] b"))
    (goto-char 5)
    (org-reader-remove-highlight t)
    (should (equal (buffer-string) "A idea b"))))

(ert-deftest org-reader-test-section-quotes-quote-style ()
  (org-reader-test-with org-reader-test-clip
    (let ((qs (org-reader-section-quotes)))
      (should (= 2 (length qs)))
      (should (equal (plist-get (car qs) :text) "extensible, customizable"))
      (should (equal (plist-get (car qs) :color) "green"))
      (should (equal (plist-get (car qs) :note) "core idea"))
      (should (equal (plist-get (cadr qs) :color) "yellow")))))

(ert-deftest org-reader-test-section-quotes-list-and-subheading ()
  (let ((org-clipper-color-labels '(("blue" . "reference"))))
    (org-reader-test-with "* Page
** Highlights
- first quoted words (reference)
  - my note
- second quoted words
*** third quoted… :purple:
#+begin_quote
third quoted words
#+end_quote
** Body
first quoted words, second quoted words and third quoted words.
"
      (let ((qs (org-reader-section-quotes)))
        (should (equal (mapcar (lambda (q) (plist-get q :color)) qs)
                       '("blue" "yellow" "purple")))
        (should (equal (plist-get (car qs) :note) "my note"))))))

(ert-deftest org-reader-test-annotation-style-no-double-paint ()
  (org-reader-test-with "* P
** Highlights
#+begin_quote
plain words here
#+end_quote
- Color :: purple
** Annotations
- /plain words here/ :: my note
** Body
Some plain words here.
"
    (let ((qs (org-reader-section-quotes)))
      (should (equal (plist-get (cadr qs) :text) "/plain words here/"))
      (should (equal (plist-get (cadr qs) :note) "my note")))
    (org-reader-refresh-highlights)
    (let ((hls (org-reader-highlights)))
      (should (= 1 (length hls)))
      (should (equal (plist-get (car hls) :color) "purple")))))

(ert-deftest org-reader-test-quote-matching-across-markup ()
  (org-reader-test-with org-reader-test-clip
    (org-reader-refresh-highlights)
    (let ((hls (org-reader-highlights)))
      (should (= 2 (length hls)))
      (should (string-match-p "extensible,\ncustomizable" (plist-get (car hls) :text)))
      (should (equal (plist-get (car hls) :note) "core idea"))
      ;; Matches are in the body, after the Highlights section.
      (should (> (plist-get (car hls) :beg)
                 (save-excursion (goto-char (point-min))
                                 (search-forward "** Content")))))))

(ert-deftest org-reader-test-materialize-on-change ()
  (org-reader-test-with org-reader-test-clip
    (org-reader-refresh-highlights)
    (goto-char (plist-get (car (org-reader-highlights)) :beg))
    (forward-char 2)
    (org-reader-change-color "red")
    (goto-char (point-min))
    (should (search-forward "[[hl:red][extensible,\ncustomizable]][fn:: core idea]" nil t))))

(ert-deftest org-reader-test-link-highlight-skips-quote-paint ()
  (org-reader-test-with "* P\n** Highlights\n#+begin_quote\nhot take\n#+end_quote\n** Body\nA [[hl:blue][hot take]] here\n"
    (org-reader-refresh-highlights)
    (let ((hls (org-reader-highlights)))
      (should (= 1 (length hls)))
      (should (eq 'link (plist-get (car hls) :source))))))

(ert-deftest org-reader-test-navigation ()
  (org-reader-test-with "|x [[hl:blue][one]] y [[hl:red][two]] z"
    (org-reader-next-highlight)
    (should (looking-at "one"))
    (org-reader-next-highlight)
    (should (looking-at "two"))
    (should-error (org-reader-next-highlight) :type 'user-error)
    (org-reader-previous-highlight)
    (should (looking-at "one"))))

(ert-deftest org-reader-test-block-bounds ()
  (org-reader-test-with "* H\nFirst paragraph\nstill first.\n\nSecond |paragraph.\n\n- item one\n  continued\n- item two\n"
    (pcase-let ((`(,b ,e . ,_) (org-reader-block-bounds)))
      (should (equal (buffer-substring b e) "Second paragraph.")))
    (search-forward "continued")
    (pcase-let ((`(,b ,e . ,_) (org-reader-block-bounds)))
      (should (equal (buffer-substring b e) "- item one\n  continued")))
    (goto-char (point-min))
    (pcase-let ((`(,b ,e . ,_) (org-reader-block-bounds)))
      (should (equal (buffer-substring b e) "* H")))))

(ert-deftest org-reader-test-quote-block-is-one-block ()
  (org-reader-test-with "Intro.\n\n#+begin_quote\nOne.\n\nT|wo.\n#+end_quote\n\nAfter.\n"
    (pcase-let ((`(,b ,e . ,_) (org-reader-block-bounds)))
      (should (string-prefix-p "#+begin_quote" (buffer-substring b e)))
      (should (string-suffix-p "#+end_quote" (buffer-substring b e))))))

(ert-deftest org-reader-test-focus-overlays ()
  (org-reader-test-with "Para one.\n\nPara |two.\n\nPara three.\n"
    (org-reader-focus-mode 1)
    (org-reader--focus-update)
    (pcase-let ((`(,before ,after ,_) org-reader--focus-overlays))
      (should (= (overlay-end before) (line-beginning-position)))
      (should (= (overlay-start after) (save-excursion (search-forward "two.") (point)))))
    (org-reader-focus-mode -1)
    (should-not org-reader--focus-overlays)))

(ert-deftest org-reader-test-mode-toggle-restores ()
  (org-reader-test-with org-reader-test-clip
    (let ((ls line-spacing))
      (org-reader-mode 1)
      (should (equal line-spacing org-reader-line-spacing))
      (should org-reader-focus-mode)
      (should (= 2 (length (org-reader-highlights))))
      (should org-hide-emphasis-markers)
      (org-reader-mode -1)
      (should (equal line-spacing ls))
      (should-not org-reader-focus-mode)
      (should-not org-reader--remaps)
      (should (= 0 (length (org-reader-highlights)))))))

(ert-deftest org-reader-test-auto-enable ()
  (let ((file (make-temp-file "org-reader" nil ".org")))
    (unwind-protect
        (progn
          (dolist (case '(("#+filetags: :reader:article:\n* x\n" . t)
                          ("#+filetags: :article:\n* x\n" . nil)
                          ("#+reader: t\n* x\n" . t)
                          ("#+reader: off\n* x\n" . nil)))
            (with-temp-buffer
              (insert (car case))
              (setq buffer-file-name file)
              (org-mode)
              (should (eq (and (org-reader-wants-mode-p) t) (cdr case)))
              (set-buffer-modified-p nil)
              (setq buffer-file-name nil)))
          (with-temp-buffer
            (insert ":PROPERTIES:\n:ROAM_REFS: https://x\n:END:\n#+title: x\n")
            (setq buffer-file-name file)
            (org-mode)
            (should-not (org-reader-wants-mode-p))
            (let ((org-reader-auto-enable-roam-refs t))
              (should (org-reader-wants-mode-p)))
            (let ((org-reader-auto-enable-directories
                   (list (file-name-directory file))))
              (should (org-reader-wants-mode-p)))
            (set-buffer-modified-p nil)
            (setq buffer-file-name nil)))
      (delete-file file))))

(ert-deftest org-reader-test-export-html ()
  (org-reader-test-with "Hi [[hl:green][there]] you"
    (let ((html (org-export-string-as (buffer-string) 'html t)))
      (should (string-match-p "<mark class=\"org-hl org-hl-green\" style=\"background:#b8bb26\">there</mark>" html)))
    (let ((txt (org-export-string-as (buffer-string) 'ascii t)))
      (should (string-match-p "Hi there you" txt)))))

(ert-deftest org-reader-test-link-face ()
  (org-reader-test-with "x [[hl:aqua][word]] y"
    (font-lock-ensure)
    (search-forward "wor")
    (should (memq 'org-reader-hl-aqua (ensure-list (get-text-property (point) 'face))))))

(ert-deftest org-reader-test-loose-color ()
  (should (equal (org-reader--resolve-color-loosely "question (purple)") "purple"))
  (should (equal (org-reader--resolve-color-loosely "Blue") "blue"))
  (should-not (org-reader--resolve-color-loosely "whatever")))

(ert-deftest org-reader-test-reflow ()
  (org-reader-test-with "|* Head\nline one\nline two\n\n- item a\n  wrapped\n- item b\n\n#+begin_src sh\necho 1\necho 2\n#+end_src\n| a |\n| b |\n"
    (let ((org-reader-enable-center nil))
      (org-reader-mode 1)
      (font-lock-ensure)
      (cl-flet ((joined (s) (save-excursion
                              (goto-char (point-min))
                              (search-forward s)
                              (equal (get-text-property (point) 'display) " "))))
        (should-not (joined "* Head"))
        (should (joined "line one"))
        (should-not (joined "line two"))
        (should (joined "item a"))
        (should-not (joined "wrapped"))
        (should-not (joined "echo 1"))
        (should-not (joined "| a |")))
      (org-reader-mode -1)
      (goto-char (point-min))
      (search-forward "line one")
      (should-not (get-text-property (point) 'display)))))

(ert-deftest org-reader-test-reflow-follows-edits ()
  (org-reader-test-with "|one\ntwo\n"
    (let ((org-reader-enable-center nil))
      (org-reader-mode 1)
      (font-lock-ensure)
      (should (equal (get-text-property 4 'display) " "))
      (goto-char 5)
      (insert "- ")
      (font-lock-ensure 5 (point-max))
      (should-not (get-text-property 4 'display)))))

(ert-deftest org-reader-test-pretty-notes-cleanup ()
  (org-reader-test-with "|A [[hl:green][idea]][fn:: a note\nover two lines] b\n"
    (let ((org-reader-enable-center nil))
      (org-reader-mode 1)
      (font-lock-ensure)
      (search-forward "[fn::")
      (should (equal (get-text-property (1- (point)) 'display) " ✎ "))
      (org-reader-mode -1)
      (should-not (text-property-any (point-min) (point-max) 'org-reader-fl t))
      (should-not (get-text-property (1- (point)) 'display)))))

(ert-deftest org-reader-test-inline-images ()
  "Reading mode shows image links inline (graphic frames only) and undoes it."
  (with-temp-buffer
    (org-mode)
    (insert "* Clip\n[[file:attachments/x.png]]\n")
    (let (shown removed)
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'org-display-inline-images) (lambda (&rest a) (setq shown a)))
                ((symbol-function 'org-remove-inline-images) (lambda (&rest _) (setq removed t))))
        (org-reader-mode 1)
        (should (equal shown '(t t)))
        (should (equal org-image-actual-width (list org-reader-image-max-width)))
        (org-reader-mode -1)
        (should removed)
        (should-not (local-variable-p 'org-image-actual-width))))
    (let ((org-reader-inline-images nil) shown)
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'org-display-inline-images) (lambda (&rest a) (setq shown t))))
        (org-reader-mode 1)
        (should-not shown)
        (org-reader-mode -1)))))

(provide 'org-reader-test)
;;; org-reader-test.el ends here
