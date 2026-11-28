;;; org-reader.el --- Distraction-free reading mode for clipped Org articles -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Octavio Sardi

;; Author: Octavio Sardi
;; Maintainer: Octavio Sardi
;; URL: https://github.com/OctavioSardi/org-reader.el
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1") (org "9.6"))
;; Keywords: outlines, wp, faces
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Org Reader turns an Org buffer into a comfortable reading view while
;; keeping it a normal, editable Org file.  It pairs with Org Web Clipper
;; (https://github.com/OctavioSardi/org-web-clipper), but works on any Org
;; file.
;;
;; `org-reader-mode' combines:
;;
;; - a reading font (variable pitch or a serif of your choice, larger, with
;;   extra line spacing) while code, tables and drawers stay monospaced;
;; - centred text with a configurable measure, using native window margins
;;   (`org-reader-center-mode');
;; - block focus: the paragraph, list item, quote or source block at point is
;;   shown at full brightness and everything else is dimmed
;;   (`org-reader-focus-mode');
;; - web highlights in their real colours.  Inline highlights are Org links
;;   of the form [[hl:COLOR][text]]; highlights that only exist as quotes in a
;;   "Highlights" section (the Org Web Clipper format) are found in the body
;;   text and painted with an overlay.
;;
;; Commands add, recolour, remove and annotate highlights, move between them
;; and list them.  See the README for keybindings and Doom Emacs setup.

;;; Code:

(require 'org)
(require 'org-element)
(require 'face-remap)
(require 'subr-x)
(require 'seq)
(require 'cl-lib)
(require 'color)

(defvar org-clipper-color-labels)
(defvar org-reader-mode)
(defvar hl-line-face)
(defvar org-reader-center-mode)
(defvar org-reader-focus-mode)

;;;; Customization

(defgroup org-reader nil
  "Distraction-free reading of Org files, with coloured highlights."
  :group 'org
  :prefix "org-reader-"
  :link '(url-link "https://github.com/OctavioSardi/org-reader.el"))

(defcustom org-reader-colors
  '(("yellow" . ?y) ("orange" . ?o) ("green" . ?g) ("aqua" . ?a)
    ("blue" . ?b) ("purple" . ?p) ("red" . ?r))
  "Highlight colours and the key used to pick each one.
Every colour NAME needs a face named `org-reader-hl-NAME'."
  :type '(alist :key-type string :value-type character))

(defcustom org-reader-color-aliases
  '(("pink" . "purple") ("magenta" . "purple") ("cyan" . "aqua")
    ("teal" . "aqua"))
  "Alist mapping other words to a colour in `org-reader-colors'.
Labels from `org-clipper-color-labels' (e.g. \"idea\" for green) are
recognised automatically when Org Web Clipper is loaded; add your own
labels here if it is not."
  :type '(alist :key-type string :value-type string))

(defcustom org-reader-default-color "yellow"
  "Colour used when a highlight does not record one."
  :type 'string)

(defcustom org-reader-font-family nil
  "Font family for reading, e.g. \"Literata\" or \"EB Garamond\".
nil means inherit from the `variable-pitch' face."
  :type '(choice (const :tag "Use variable-pitch" nil) string))

(defcustom org-reader-font-height 1.15
  "Height of the reading font relative to the default face."
  :type 'number)

(defcustom org-reader-line-spacing 0.3
  "Value of `line-spacing' while reading, or nil to leave it alone."
  :type '(choice (const nil) number))

(defcustom org-reader-fixed-pitch-faces
  '(org-block org-block-begin-line org-block-end-line org-code org-verbatim
    org-table org-formula org-meta-line org-document-info-keyword
    org-property-value org-special-keyword org-drawer org-date org-checkbox
    org-indent org-tag line-number line-number-current-line)
  "Faces that keep a monospaced font while the reading font is active."
  :type '(repeat face))

(defcustom org-reader-width 72
  "Width of the text column in reading-font characters."
  :type 'natnum)

(defcustom org-reader-enable-center t
  "Non-nil means `org-reader-mode' also turns on `org-reader-center-mode'."
  :type 'boolean)

(defcustom org-reader-enable-focus t
  "Non-nil means `org-reader-mode' also turns on `org-reader-focus-mode'."
  :type 'boolean)

(defcustom org-reader-dim-amount 0.55
  "How far dimmed text moves from the foreground towards the background.
0.0 means no dimming, 1.0 makes dimmed text invisible.  Only used when the
`org-reader-dim' face has no foreground of its own."
  :type 'number)

(defcustom org-reader-focus-container-types
  '(item quote-block verse-block center-block special-block
    footnote-definition table)
  "Org element types that are focused as a whole.
When point is inside one of these (for example a paragraph inside a list
item), the innermost such container is the focused block."
  :type '(repeat symbol))

(defcustom org-reader-variable-pitch-faces '(org-quote org-verse)
  "Faces that use the reading font even if the theme makes them monospaced."
  :type '(repeat face))

(defcustom org-reader-reflow t
  "Non-nil means display hard-wrapped paragraphs as flowing text.
Clipped articles are usually filled at 80 columns, which breaks lines
awkwardly in a proportional font.  Only the display changes: single
newlines inside paragraphs are shown as spaces; the file is untouched.
Headings, lists, tables, blocks, drawers and keywords are left alone."
  :type 'boolean)

(defcustom org-reader-pretty-notes t
  "Non-nil means show inline notes as \"✎ note\" instead of [fn:: note]."
  :type 'boolean)

(defcustom org-reader-paint-section-quotes t
  "Non-nil means also colour the quotes inside a highlights section."
  :type 'boolean)

(defcustom org-reader-hide-emphasis-markers t
  "Non-nil means hide *, /, = and similar markers while reading."
  :type 'boolean)

(defcustom org-reader-hide-leading-stars t
  "Non-nil means show a heading's last star only while reading.
This also keeps hidden stars hidden when dimmed."
  :type 'boolean)

(defcustom org-reader-hide-line-numbers t
  "Non-nil means turn off `display-line-numbers-mode' while reading."
  :type 'boolean)

(defcustom org-reader-disable-hl-line t
  "Non-nil means make the current-line highlight invisible while reading.
`hl-line-mode' and `global-hl-line-mode' use overlays, which would hide the
colour of highlights on the current line.  The modes stay on; only their
face changes to `org-reader-hl-line'."
  :type 'boolean)

(defcustom org-reader-highlight-section-names '("Highlights" "Annotations")
  "Heading titles of sections that list highlights as quotes.
Quotes found under such headings are matched against the rest of the entry
and painted in the body when `org-reader-match-quotes' is non-nil."
  :type '(repeat string))

(defcustom org-reader-match-quotes t
  "Non-nil means paint body text that matches quotes in a highlights section."
  :type 'boolean)

(defcustom org-reader-inline-images t
  "Non-nil: show the buffer's image links inline while reading.
Covers file: and attachment: links, including the local images that
Org Web Clipper 0.7 saves, and images used as link descriptions."
  :type 'boolean)

(defcustom org-reader-image-max-width 640
  "Widest inline image, in pixels, while reading (see `org-image-actual-width')."
  :type 'integer)

(defvar-local org-reader--images-shown nil
  "Non-nil when `org-reader-mode' turned inline images on in this buffer.")

(defun org-reader--show-images ()
  (when (and org-reader-inline-images (display-graphic-p)
             (not (bound-and-true-p org-inline-image-overlays)))
    (setq-local org-image-actual-width (list org-reader-image-max-width))
    (ignore-errors (org-display-inline-images t t))
    (setq org-reader--images-shown t)))

(defun org-reader--hide-images ()
  (when org-reader--images-shown
    (ignore-errors (org-remove-inline-images))
    (kill-local-variable 'org-image-actual-width)
    (setq org-reader--images-shown nil)))

(defcustom org-reader-auto-enable-tags '("reader")
  "File tags that turn on `org-reader-mode' in `org-reader-maybe-enable'."
  :type '(repeat string))

(defcustom org-reader-auto-enable-directories nil
  "Directories whose Org files open in `org-reader-mode'.
Used by `org-reader-maybe-enable', e.g. (\"~/org/clips/\")."
  :type '(repeat directory))

(defcustom org-reader-auto-enable-roam-refs nil
  "Non-nil means files with a top-level ROAM_REFS property open in reader mode.
Org Web Clipper writes ROAM_REFS on standalone article files."
  :type 'boolean)

(defcustom org-reader-keymap-prefix "C-c r"
  "Prefix key for `org-reader-command-map' in `org-reader-mode-map'.
Set to nil before loading to bind nothing.  Doom users usually bind the
commands under the local leader instead (see the README)."
  :type '(choice (const nil) key))

(defcustom org-reader-mode-hook nil
  "Hook run after `org-reader-mode' is turned on or off."
  :type 'hook)

;;;; Faces

(defface org-reader-face
  '((t :inherit variable-pitch))
  "Face for reading text.
`org-reader-font-family' and `org-reader-font-height' are applied on top.")

(defface org-reader-dim
  '((t))
  "Face for text outside the focused block.
Leave the foreground unset to compute one from `org-reader-dim-amount'.")

(defface org-reader-focus
  '((t))
  "Face added to the focused block (empty by default).")

(defface org-reader-note
  '((t :inherit (italic shadow) :height 0.9))
  "Face for inline notes ([fn:: ...]) while reading.")

(defface org-reader-hl-line
  '((t))
  "Face used for `hl-line-mode' while reading (empty by default).")

(defface org-reader-hl-yellow
  '((((class color) (background dark)) :background "#78612b" :extend nil)
    (((class color) (background light)) :background "#fbda83" :extend nil)
    (t :inverse-video t))
  "Face for yellow highlights (gruvbox).")

(defface org-reader-hl-orange
  '((((class color) (background dark)) :background "#794922")
    (((class color) (background light)) :background "#fcbe79")
    (t :inverse-video t))
  "Face for orange highlights (gruvbox).")

(defface org-reader-hl-green
  '((((class color) (background dark)) :background "#5f6027")
    (((class color) (background light)) :background "#ddd97f")
    (t :inverse-video t))
  "Face for green highlights (gruvbox).")

(defface org-reader-hl-aqua
  '((((class color) (background dark)) :background "#4f6248")
    (((class color) (background light)) :background "#cadba5")
    (t :inverse-video t))
  "Face for aqua highlights (gruvbox).")

(defface org-reader-hl-blue
  '((((class color) (background dark)) :background "#4b5853")
    (((class color) (background light)) :background "#c5cfb2")
    (t :inverse-video t))
  "Face for blue highlights (gruvbox).")

(defface org-reader-hl-purple
  '((((class color) (background dark)) :background "#694c54")
    (((class color) (background light)) :background "#e9c1b3")
    (t :inverse-video t))
  "Face for purple highlights (gruvbox).")

(defface org-reader-hl-red
  '((((class color) (background dark)) :background "#78352d")
    (((class color) (background light)) :background "#fba585")
    (t :inverse-video t))
  "Face for red highlights (gruvbox).")

(defconst org-reader--export-colors
  '(("yellow" . "#fabd2f") ("orange" . "#fe8019") ("green" . "#b8bb26")
    ("aqua" . "#8ec07c") ("blue" . "#83a598") ("purple" . "#d3869b")
    ("red" . "#fb4934"))
  "Gruvbox accents used when exporting highlights to HTML.")

;;;; Colours

(defun org-reader--color-names ()
  "Return the list of known colour names."
  (mapcar #'car org-reader-colors))

(defun org-reader-resolve-color (word)
  "Return the colour name for WORD, or nil if it is not a known colour.
WORD may be a colour, an alias from `org-reader-color-aliases' or a label
from `org-clipper-color-labels'."
  (when (and (stringp word) (not (string-empty-p (string-trim word))))
    (let ((w (downcase (string-trim word))))
      (cond
       ((assoc w org-reader-colors) w)
       ((cdr (assoc w org-reader-color-aliases)))
       ((and (boundp 'org-clipper-color-labels)
             (car (rassoc w (mapcar (lambda (c) (cons (car c) (downcase (cdr c))))
                                    org-clipper-color-labels)))))))))

(defun org-reader--resolve-color-loosely (text)
  "Resolve TEXT such as \"question (purple)\" or \"idea\" to a colour."
  (and (stringp text)
       (or (org-reader-resolve-color text)
           (seq-some #'org-reader-resolve-color
                     (reverse (split-string text "[][() \t,;/]+" t))))))

(defun org-reader-color-face (color)
  "Return the face for highlight COLOR (a colour, alias or label)."
  (let ((name (or (org-reader-resolve-color color) org-reader-default-color)))
    (intern (concat "org-reader-hl-" name))))

(defun org-reader--blend (c1 c2 alpha)
  "Mix colour C1 into C2; ALPHA 1.0 is all C1.  Return a hex string or nil."
  (let ((a (and c1 (color-values c1)))
        (b (and c2 (color-values c2))))
    (when (and a b)
      (apply #'format "#%02x%02x%02x"
             (cl-mapcar (lambda (x y) (round (/ (+ (* x alpha) (* y (- 1 alpha))) 257.0)))
                        a b)))))

(defun org-reader-read-color (&optional prompt)
  "Read a highlight colour with a single key, showing PROMPT."
  (let* ((choices (mapcar (lambda (c) (list (cdr c) (car c))) org-reader-colors))
         (answer (read-multiple-choice (or prompt "Highlight colour") choices)))
    (cadr answer)))

;;;; The hl: link type

(defconst org-reader--link-re
  "\\[\\[hl:\\([^]\n]*\\)\\]\\[\\(\\(?:.\\|\n\\)*?\\)\\]\\]"
  "Regexp matching an inline highlight link.
Group 1 is the colour, group 2 the highlighted text.")

(defconst org-reader--note-re
  "\\[fn::[ \t]*\\(\\(?:[^][]\\|\\[[^][]*\\]\\)*?\\)[ \t]*\\]"
  "Regexp matching an inline footnote used as a highlight note.")

;;;###autoload
(defun org-reader-hl-link-face (path)
  "Face for an hl link whose PATH is a colour."
  (list (org-reader-color-face path)))

;;;###autoload
(defun org-reader-hl-link-export (path desc backend &optional _info)
  "Export an hl link: PATH is the colour, DESC the text, BACKEND the exporter."
  (let* ((color (or (org-reader-resolve-color path) org-reader-default-color))
         (text (or desc "")))
    (cond
     ((org-export-derived-backend-p backend 'html)
      (format "<mark class=\"org-hl org-hl-%s\" style=\"background:%s\">%s</mark>"
              color (cdr (assoc color org-reader--export-colors)) text))
     ((org-export-derived-backend-p backend 'md)
      (format "<mark class=\"org-hl-%s\">%s</mark>" color text))
     ((org-export-derived-backend-p backend 'latex)
      (format "\\colorbox{%s}{%s}" (if (member color '("aqua")) "cyan" color) text))
     (t text))))

;;;###autoload
(defun org-reader-hl-link-follow (_path &optional _arg)
  "Act on the highlight at point (RET or click on an hl link)."
  (org-reader-highlight-dispatch))

;;;###autoload
(defun org-reader-hl-link-help (_window _object position)
  "Help echo for the hl link at POSITION."
  (save-excursion
    (goto-char position)
    (let ((hl (org-reader--link-at-point)))
      (if (and hl (plist-get hl :note))
          (format "%s highlight. Note: %s" (plist-get hl :color) (plist-get hl :note))
        (format "%s highlight" (or (plist-get hl :color) "Web"))))))

;; Registered when the package loads.  `org-reader-maybe-enable' on
;; `org-mode-hook' loads it with the first Org buffer, so hl links are
;; coloured from the start.
(org-link-set-parameters
 "hl"
 :face #'org-reader-hl-link-face
 :export #'org-reader-hl-link-export
 :follow #'org-reader-hl-link-follow
 :help-echo #'org-reader-hl-link-help)

;;;; Reading font, spacing and other buffer settings

(defvar-local org-reader--saved nil
  "Alist of settings changed by `org-reader-mode', restored on exit.")

(defvar-local org-reader--remaps nil
  "Face remapping cookies added by `org-reader-mode'.")

(defvar-local org-reader--visual-line nil
  "Whether `visual-line-mode' was on before reading.")
(defvar-local org-reader--line-numbers nil
  "Whether line numbers were turned off by `org-reader-mode'.")
(defvar-local org-reader--hl-line nil
  "Whether `org-reader-mode' changed the current-line face.")

(defconst org-reader--stars-keyword
  '("^\\(\\*+\\)\\*[ \t]"
    (1 '(face org-hide invisible org-reader-stars org-reader-fl t) prepend))
  "Font-lock keyword hiding all but the last star of a heading.")

(defun org-reader--save (var)
  "Remember the buffer-local value of VAR for restoring later."
  (unless (assq var org-reader--saved)
    (push (list var (local-variable-p var) (and (boundp var) (symbol-value var)))
          org-reader--saved)))

(defun org-reader--restore ()
  "Restore variables saved with `org-reader--save'."
  (dolist (entry org-reader--saved)
    (pcase-let ((`(,var ,was-local ,value) entry))
      (if was-local (set (make-local-variable var) value) (kill-local-variable var))))
  (setq org-reader--saved nil))

(defconst org-reader--no-join-re
  (concat "[ \t]*\\(?:$\\|#\\+\\|[|]\\|:[[:alnum:]_-]*:[ \t]*$\\|:END:\\|"
          "-----\\|[-+][ \t]\\|[0-9]+[.)][ \t]\\|\\[fn:[^]]+\\]\\)")
  "Regexp for lines that must not be joined to the previous line.")

(defconst org-reader--reflow-skip-faces
  '(org-block org-block-begin-line org-block-end-line org-meta-line org-table
    org-drawer org-property-value org-special-keyword org-verse)
  "Faces marking text that keeps its line breaks.")

(defun org-reader--joinable-p (nl)
  "Return non-nil if the newline at NL is a soft wrap inside a paragraph."
  (and (> nl (point-min))
       (< (1+ nl) (point-max))
       (not (memq (char-before nl) '(?\n ?\\)))
       (let ((faces (ensure-list (get-text-property (1- nl) 'face))))
         (not (seq-intersection faces org-reader--reflow-skip-faces)))
       (save-excursion
         (goto-char nl)
         (beginning-of-line)
         (not (or (looking-at org-outline-regexp)
                  (looking-at "[ \t]*\\(?:#\\+\\|[|]\\|:[[:alnum:]_-]*:\\)"))))
       (save-excursion
         (goto-char (1+ nl))
         (not (or (looking-at org-outline-regexp)
                  (looking-at org-reader--no-join-re))))))

(defun org-reader--reflow-matcher (limit)
  "Font-lock matcher finding soft-wrap newlines before LIMIT."
  (let (found)
    (while (and (not found) (search-forward "\n" limit t))
      (let ((nl (1- (point))))
        (when (org-reader--joinable-p nl)
          (set-match-data (list nl (save-excursion (skip-chars-forward " \t") (point))))
          (setq found t))))
    found))

(defvar font-lock-beg)
(defvar font-lock-end)

(defun org-reader--extend-region ()
  "Start refontification one line earlier.
Whether a newline is a soft wrap depends on the next line, so an edit at
the start of a line must also refresh the newline that precedes it."
  (let ((beg (save-excursion (goto-char font-lock-beg)
                             (forward-line -1)
                             (point))))
    (when (< beg font-lock-beg)
      (setq font-lock-beg beg)
      t)))

(defconst org-reader--reflow-keyword
  '(org-reader--reflow-matcher (0 '(face nil display " " org-reader-fl t) append))
  "Font-lock keyword showing soft-wrap newlines as spaces.")

(defconst org-reader--note-keyword
  '("\\(\\[fn::[ \t]*\\)\\(\\(?:[^][]\\|\\[[^][]*\\]\\)*?\\)[ \t]*\\(\\]\\)"
    (1 '(face org-reader-note display " ✎ " org-reader-fl t) t)
    (2 'org-reader-note t)
    (3 '(face org-reader-note invisible org-reader-stars org-reader-fl t) t))
  "Font-lock keyword showing inline notes as a quiet aside.")

(defun org-reader--reading-family ()
  "Return the font family used for reading text."
  (or org-reader-font-family
      (let ((f (face-attribute 'org-reader-face :family nil t)))
        (and (stringp f) f))))

(defun org-reader--setup-display ()
  "Apply the reading font, spacing and markup settings."
  (let* ((family (org-reader--reading-family))
         (spec (append (list :inherit 'org-reader-face :height org-reader-font-height)
                       (when family (list :family family)))))
    (push (apply #'face-remap-add-relative 'default spec) org-reader--remaps)
    (dolist (face org-reader-fixed-pitch-faces)
      (when (facep face)
        (push (face-remap-add-relative face :inherit 'fixed-pitch) org-reader--remaps)))
    (when family
      (dolist (face org-reader-variable-pitch-faces)
        (when (facep face)
          (push (face-remap-add-relative face :family family) org-reader--remaps)))))
  (when org-reader-line-spacing
    (org-reader--save 'line-spacing)
    (setq-local line-spacing org-reader-line-spacing))
  (org-reader--save 'org-reader--visual-line)
  (setq-local org-reader--visual-line (bound-and-true-p visual-line-mode))
  (visual-line-mode 1)
  (when (and org-reader-hide-line-numbers (bound-and-true-p display-line-numbers-mode))
    (setq-local org-reader--line-numbers t)
    (display-line-numbers-mode -1))
  (when org-reader-disable-hl-line
    (org-reader--save 'hl-line-face)
    (setq-local org-reader--hl-line t)
    (setq-local hl-line-face 'org-reader-hl-line)
    (org-reader--swap-hl-line-face 'org-reader-hl-line))
  (let ((refontify nil))
    (when org-reader-hide-emphasis-markers
      (org-reader--save 'org-hide-emphasis-markers)
      (setq-local org-hide-emphasis-markers t)
      (setq refontify t))
    (when (or org-reader-pretty-notes org-reader-hide-leading-stars)
      (add-to-invisibility-spec 'org-reader-stars))
    (when org-reader-pretty-notes
      (font-lock-add-keywords nil (list org-reader--note-keyword) 'append)
      (setq refontify t))
    (when (or org-reader-reflow org-reader-pretty-notes org-reader-hide-leading-stars)
      (org-reader--save 'font-lock-extra-managed-props)
      (setq-local font-lock-extra-managed-props
                  (seq-union font-lock-extra-managed-props '(display invisible org-reader-fl))))
    (when org-reader-reflow
      (add-hook 'font-lock-extend-region-functions #'org-reader--extend-region 90 t)
      (font-lock-add-keywords nil (list org-reader--reflow-keyword) 'append)
      (setq refontify t))
    (when org-reader-hide-leading-stars
      (font-lock-add-keywords nil (list org-reader--stars-keyword) 'append)
      (setq refontify t))
    (when refontify (font-lock-flush))))


(defun org-reader--remove-fl-props ()
  "Remove display and invisible properties added by our font-lock keywords."
  (with-silent-modifications
    (org-with-wide-buffer
     (let ((pos (point-min)))
       (while (setq pos (text-property-any pos (point-max) 'org-reader-fl t))
         (let ((end (or (next-single-property-change pos 'org-reader-fl) (point-max))))
           (remove-text-properties pos end '(display nil invisible nil org-reader-fl nil))
           (setq pos end)))))))

(defun org-reader--swap-hl-line-face (face)
  "Give existing current-line overlays in this buffer FACE."
  (dolist (ov (overlays-in (point-min) (point-max)))
    (when (memq (overlay-get ov 'face) '(hl-line org-reader-hl-line))
      (overlay-put ov 'face face))))

(defun org-reader--teardown-display ()
  "Undo `org-reader--setup-display'."
  (mapc #'face-remap-remove-relative org-reader--remaps)
  (setq org-reader--remaps nil)
  (let ((visual org-reader--visual-line))
    (unless visual (visual-line-mode -1)))
  (when org-reader--line-numbers
    (setq org-reader--line-numbers nil)
    (display-line-numbers-mode 1))
  (when org-reader--hl-line
    (setq org-reader--hl-line nil)
    (org-reader--swap-hl-line-face
     (or (cadr (alist-get 'hl-line-face org-reader--saved)) 'hl-line)))
  (font-lock-remove-keywords nil (list org-reader--reflow-keyword org-reader--note-keyword))
  (remove-hook 'font-lock-extend-region-functions #'org-reader--extend-region t)
  (remove-from-invisibility-spec 'org-reader-stars)
  (when org-reader-hide-leading-stars
    (font-lock-remove-keywords nil (list org-reader--stars-keyword)))
  (org-reader--remove-fl-props)
  (org-reader--restore)
  (font-lock-flush))

;;;; Centring with native margins

(defun org-reader--margin-columns (window)
  "Return the margin width, in columns, that centres the text in WINDOW."
  (with-selected-window window
    (let* ((char-px (max 1 (window-font-width window)))
           (frame-char (max 1 (frame-char-width (window-frame window))))
           (margins (window-margins window))
           (avail (+ (window-body-width window t)
                     (* frame-char (+ (or (car margins) 0) (or (cdr margins) 0)))))
           (text (* org-reader-width char-px)))
      (max 0 (floor (/ (- avail text) 2.0 frame-char))))))

(defun org-reader--update-margins (&optional _frame-or-window)
  "Recompute centring margins for every window showing the current buffer."
  (dolist (win (get-buffer-window-list (current-buffer) nil t))
    (with-current-buffer (window-buffer win)
      (when org-reader-center-mode
        (let ((m (org-reader--margin-columns win)))
          (unless (equal (window-margins win) (cons m m))
            (set-window-margins win m m)))))))

(defun org-reader--clear-margins ()
  "Remove centring margins from windows showing the current buffer."
  (dolist (win (get-buffer-window-list (current-buffer) nil t))
    (set-window-margins win nil nil)))

;;;###autoload
(define-minor-mode org-reader-center-mode
  "Centre the text column in the window using native margins.
The column is `org-reader-width' characters of the current font wide."
  :lighter nil
  (if org-reader-center-mode
      (progn
        (add-hook 'window-size-change-functions #'org-reader--update-margins nil t)
        (add-hook 'window-buffer-change-functions #'org-reader--update-margins nil t)
        (add-hook 'window-configuration-change-hook #'org-reader--update-margins nil t)
        (add-hook 'text-scale-mode-hook #'org-reader--update-margins nil t)
        (org-reader--update-margins))
    (remove-hook 'window-size-change-functions #'org-reader--update-margins t)
    (remove-hook 'window-buffer-change-functions #'org-reader--update-margins t)
    (remove-hook 'window-configuration-change-hook #'org-reader--update-margins t)
    (remove-hook 'text-scale-mode-hook #'org-reader--update-margins t)
    (org-reader--clear-margins)))

;;;; Block focus

(defvar-local org-reader--focus-overlays nil
  "The two dimming overlays (before and after the focused block).")

(defvar-local org-reader--focus-cache nil
  "List (TICK BEG END) for the last computed block.
BEG..END is the region in which point keeps the same block.")

(defvar-local org-reader--dim-face nil
  "Face spec used by the dimming overlays.")

(defun org-reader--element-parent (element)
  "Return the parent of ELEMENT."
  (org-element-property :parent element))

(defun org-reader-block-bounds (&optional pos)
  "Return (VISIBLE-BEG VISIBLE-END ZONE-BEG ZONE-END) for the block at POS.
VISIBLE is the block shown bright; ZONE is the region where the answer
stays the same, used for caching."
  (save-excursion
    (goto-char (or pos (point)))
    (if (org-at-heading-p)
        (let ((b (line-beginning-position)) (e (line-end-position)))
          (list b e b (1+ e)))
      (let* ((el (org-element-at-point))
             (best el)
             (p (org-reader--element-parent el)))
        (while (and p (not (memq (org-element-type p) '(section headline org-data))))
          (when (memq (org-element-type p) org-reader-focus-container-types)
            (setq best p))
          (setq p (org-reader--element-parent p)))
        ;; Prefer the innermost container, not the outermost.
        (let ((q (org-reader--element-parent el)))
          (while (and q (not (memq (org-element-type q) '(section headline org-data))))
            (when (memq (org-element-type q) org-reader-focus-container-types)
              (setq best q q nil))
            (when q (setq q (org-reader--element-parent q)))))
        (let* ((beg (or (org-element-property :begin best) (point-min)))
               (end (or (org-element-property :end best) (point-max)))
               (zone-beg (or (org-element-property :begin el) beg))
               (zone-end (or (org-element-property :end el) end))
               (vis-end (save-excursion
                          (goto-char end)
                          (skip-chars-backward " \t\n" beg)
                          (point))))
          (if (eq (org-element-type el) 'headline)
              (let ((b (line-beginning-position)) (e (line-end-position)))
                (list b e b (1+ e)))
            (list beg (max beg vis-end) zone-beg zone-end)))))))

(defun org-reader--compute-dim-face ()
  "Return the face spec for dimmed text."
  (if (face-foreground 'org-reader-dim nil t)
      'org-reader-dim
    (let ((fg (face-foreground 'default nil t))
          (bg (face-background 'default nil t)))
      (or (and fg bg (not (string-prefix-p "unspecified" fg))
               (let ((c (org-reader--blend bg fg org-reader-dim-amount)))
                 (and c (list :foreground c))))
          'shadow))))

(defun org-reader--focus-update ()
  "Move the dimming overlays so that the block at point stands out.
Does nothing when point is still in the cached block and the buffer has
not changed, which keeps the post-command cost negligible."
  (when org-reader-focus-mode
    (let ((tick (buffer-chars-modified-tick))
          (pt (point)))
      (unless (and org-reader--focus-cache
                   (= tick (nth 0 org-reader--focus-cache))
                   (>= pt (nth 1 org-reader--focus-cache))
                   (< pt (nth 2 org-reader--focus-cache)))
        (pcase-let ((`(,beg ,end ,zb ,ze) (org-with-wide-buffer
                                           (condition-case nil
                                               (org-reader-block-bounds pt)
                                             (error (list pt pt pt (1+ pt)))))))
          (setq org-reader--focus-cache (list tick (min zb pt) (max ze (1+ pt))))
          (pcase-let ((`(,before ,after ,focus) org-reader--focus-overlays))
            (move-overlay before (point-min) beg)
            (move-overlay after end (point-max))
            (move-overlay focus beg end)))))))

(defun org-reader--focus-refresh-face ()
  "Recompute the dim colour, e.g. after a theme change."
  (setq org-reader--dim-face (org-reader--compute-dim-face))
  (dolist (ov (seq-take org-reader--focus-overlays 2))
    (overlay-put ov 'face org-reader--dim-face)))

(defun org-reader--focus-refresh-all (&rest _)
  "Refresh dimming colours in every buffer using focus mode."
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when org-reader-focus-mode (org-reader--focus-refresh-face)))))

;;;###autoload
(define-minor-mode org-reader-focus-mode
  "Dim everything except the Org block at point.
The block is the paragraph, list item, quote, table or source block that
contains point; see `org-reader-focus-container-types'."
  :lighter nil
  (mapc #'delete-overlay org-reader--focus-overlays)
  (setq org-reader--focus-overlays nil
        org-reader--focus-cache nil)
  (if org-reader-focus-mode
      (let ((before (make-overlay (point-min) (point-min) nil nil t))
            (after (make-overlay (point-max) (point-max) nil t nil))
            (focus (make-overlay (point-min) (point-min))))
        (dolist (ov (list before after focus))
          (overlay-put ov 'org-reader-focus t)
          (overlay-put ov 'evaporate nil))
        (overlay-put focus 'face 'org-reader-focus)
        (overlay-put before 'priority -50)
        (overlay-put after 'priority -50)
        (setq org-reader--focus-overlays (list before after focus))
        (org-reader--focus-refresh-face)
        (add-hook 'post-command-hook #'org-reader--focus-update nil t)
        (add-hook 'enable-theme-functions #'org-reader--focus-refresh-all)
        (org-reader--focus-update))
    (remove-hook 'post-command-hook #'org-reader--focus-update t)))

;;;; Highlights: links, quotes and overlays

(defun org-reader--link-at-point ()
  "Return a plist describing the hl link at point, or nil.
Keys: :beg :end :color :text :desc-beg :desc-end :note :note-beg :note-end."
  (let ((pos (point)) found)
    (save-excursion
      (save-match-data
        (beginning-of-line)
        (let ((limit (save-excursion (forward-paragraph) (point)))
              (start (save-excursion (backward-paragraph) (point))))
          (goto-char start)
          (while (and (not found) (re-search-forward org-reader--link-re limit t))
            (when (and (<= (match-beginning 0) pos) (< pos (match-end 0)))
              (setq found (org-reader--link-plist)))
            (when (>= (match-beginning 0) pos) (goto-char limit))))))
    found))

(defun org-reader--link-plist ()
  "Build a highlight plist from the last `org-reader--link-re' match."
  (let* ((beg (match-beginning 0)) (end (match-end 0))
         (color (match-string-no-properties 1))
         (text (match-string-no-properties 2))
         (dbeg (match-beginning 2)) (dend (match-end 2))
         note nbeg nend)
    (save-excursion
      (goto-char end)
      (when (looking-at org-reader--note-re)
        (setq note (match-string-no-properties 1)
              nbeg (match-beginning 0) nend (match-end 0))))
    (list :beg beg :end end :color (or (org-reader-resolve-color color) color)
          :text text :desc-beg dbeg :desc-end dend :note note
          :note-beg nbeg :note-end nend :source 'link)))

(defun org-reader--section-heading-re ()
  "Return a regexp matching the heading of a section of quotes."
  (concat "^\\(\\*+\\)[ \t]+"
          (regexp-opt org-reader-highlight-section-names)
          "[ \t]*\\(?::[[:alnum:]_@#%:]+:\\)?[ \t]*$"))

(defun org-reader--clean-quote (text)
  "Normalise quote TEXT taken from a section of quotes."
  (string-trim (replace-regexp-in-string "…\\'" "" (string-trim text))))

(defun org-reader--meta-lines ()
  "Read \"- Key :: value\" lines after point; return an alist."
  (let (meta)
    (save-excursion
      (forward-line 1)
      (while (looking-at "^[ \t]*-[ \t]+\\([[:alpha:]]+\\)[ \t]+::[ \t]*\\(.*\\)$")
        (push (cons (downcase (match-string-no-properties 1))
                    (string-trim (match-string-no-properties 2)))
              meta)
        (forward-line 1)
        (while (looking-at "^[ \t]\\{2,\\}[^-\n ]") (forward-line 1))))
    meta))

(defun org-reader-section-quotes ()
  "Return the quotes listed in sections of `org-reader-highlight-section-names'.
Each element is a plist (:text :color :note :scope-beg :scope-end
:section-beg :section-end)."
  (let ((case-fold-search t) result)
    (org-with-wide-buffer
     (goto-char (point-min))
     (while (re-search-forward (org-reader--section-heading-re) nil t)
       (let* ((sec-beg (line-beginning-position))
              (sec-end (save-excursion (org-end-of-subtree t t) (point)))
              (scope (save-excursion
                       (goto-char sec-beg)
                       (if (org-up-heading-safe)
                           (cons (point) (progn (org-end-of-subtree t t) (point)))
                         (cons (point-min) (point-max)))))
              (add (lambda (text color note &optional qb qe)
                     (let ((text (org-reader--clean-quote text)))
                       (unless (string-empty-p text)
                         (push (list :text text :quote-beg qb :quote-end qe
                                     :color (or (org-reader--resolve-color-loosely color)
                                                org-reader-default-color)
                                     :note (and note (not (string-empty-p note)) note)
                                     :scope-beg (car scope) :scope-end (cdr scope)
                                     :section-beg sec-beg :section-end sec-end)
                               result))))))
         (save-excursion
           (forward-line 1)
           (while (< (point) sec-end)
             (cond
              ;; Quote block (quote and subheading styles).
              ((looking-at "^[ \t]*#\\+begin_quote")
               (let ((qbeg (line-beginning-position 2)))
                 (if (re-search-forward "^[ \t]*#\\+end_quote" sec-end t)
                     (let* ((text (buffer-substring-no-properties
                                   qbeg (line-beginning-position)))
                            (meta (org-reader--meta-lines))
                            (tags (save-excursion (org-back-to-heading-or-point-min t)
                                                  (and (org-at-heading-p)
                                                       (org-get-tags nil t))))
                            (color (or (org-reader--resolve-color-loosely
                                        (cdr (assoc "color" meta)))
                                       (seq-find #'org-reader-resolve-color tags))))
                       (funcall add text color (cdr (assoc "note" meta))
                                qbeg (line-beginning-position)))
                   (goto-char sec-end))))
              ;; List style: "- text (label)" with an optional nested note.
              ((looking-at "^-[ \t]+\\(.*\\)$")
               (let ((line (match-string-no-properties 1)) color note)
                 (unless (string-match-p "\\`[[:alpha:]]+[ \t]+::" line)
                   ;; Annotation style: "- /quote/ :: note".
                   (when (string-match "\\`\\(.*?\\)[ \t]+::[ \t]+\\(.*\\)\\'" line)
                     (setq note (match-string 2 line)
                           line (match-string 1 line)))
                   (when (string-match "[ \t]+(\\([^()]+\\))\\'" line)
                     (when (org-reader--resolve-color-loosely (match-string 1 line))
                       (setq color (match-string 1 line)
                             line (substring line 0 (match-beginning 0)))))
                   (save-excursion
                     (forward-line 1)
                     (when (and (not note) (looking-at "^[ \t]+-[ \t]+\\(.*\\)$"))
                       (setq note (match-string-no-properties 1))))
                   (funcall add line color note)))))
             (forward-line 1))))))
    (nreverse result)))

(defun org-reader--quote-regexp (text)
  "Return a regexp matching TEXT across line breaks and Org markup, or nil."
  (let ((words (split-string text "[^[:alnum:]]+" t)))
    (when (and words (>= (length (apply #'concat words)) 3))
      (mapconcat #'regexp-quote words "[^[:alnum:]]+"))))

(defun org-reader--find-quote (q &optional sections)
  "Return (BEG . END) of the body text matching highlight plist Q, or nil.
Matches inside SECTIONS, a list of (BEG . END) ranges of highlights
sections, are skipped; by default only Q's own section is skipped."
  (let ((re (org-reader--quote-regexp (plist-get q :text)))
        (sections (or sections
                      (list (cons (plist-get q :section-beg) (plist-get q :section-end)))))
        (case-fold-search nil)
        found)
    (when re
      (save-excursion
        (goto-char (plist-get q :scope-beg))
        (while (and (not found) (re-search-forward re (plist-get q :scope-end) t))
          (let ((b (match-beginning 0)) (e (match-end 0)))
            (if-let* ((sec (seq-find (lambda (r) (and (< b (cdr r)) (> e (car r)))) sections)))
                (goto-char (max e (cdr sec)))
              (setq found (cons b e)))))))
    found))

(defun org-reader--clear-quote-overlays ()
  "Delete highlight overlays."
  (remove-overlays (point-min) (point-max) 'org-reader-hl t)
  (remove-overlays (point-min) (point-max) 'org-reader-section-hl t))

(defun org-reader--inside-link-p (beg end)
  "Return non-nil if BEG..END overlaps an existing hl link."
  (save-excursion
    (goto-char (max (point-min) (- beg 2000)))
    (let (hit)
      (while (and (not hit) (re-search-forward org-reader--link-re (min (point-max) (+ end 2000)) t))
        (when (and (< (match-beginning 0) end) (> (match-end 0) beg))
          (setq hit t)))
      hit)))

(defun org-reader-refresh-highlights ()
  "Repaint body text that matches quotes listed in the buffer."
  (interactive)
  (org-with-wide-buffer
   (org-reader--clear-quote-overlays)
   (when (or org-reader-match-quotes org-reader-paint-section-quotes)
     (let* ((quotes (org-reader-section-quotes))
            (sections (delete-dups
                       (mapcar (lambda (q) (cons (plist-get q :section-beg)
                                                 (plist-get q :section-end)))
                               quotes))))
       (dolist (q quotes)
         (when (and org-reader-paint-section-quotes (plist-get q :quote-beg))
           (let ((ov (make-overlay (plist-get q :quote-beg)
                                   (max (plist-get q :quote-beg) (1- (plist-get q :quote-end))))))
             (overlay-put ov 'org-reader-section-hl t)
             (overlay-put ov 'face (org-reader-color-face (plist-get q :color)))
             (overlay-put ov 'evaporate t)))
         (let ((m (and org-reader-match-quotes (org-reader--find-quote q sections))))
           (when (and m
                      (not (org-reader--inside-link-p (car m) (cdr m)))
                      (not (seq-some (lambda (ov) (overlay-get ov 'org-reader-hl))
                                     (overlays-in (car m) (cdr m)))))
             (let ((ov (make-overlay (car m) (cdr m) nil t nil)))
               (overlay-put ov 'org-reader-hl t)
               (overlay-put ov 'org-reader-color (plist-get q :color))
               (overlay-put ov 'org-reader-note (plist-get q :note))
               (overlay-put ov 'face (org-reader-color-face (plist-get q :color)))
               (overlay-put ov 'evaporate t)
               (overlay-put ov 'priority 10)
               (overlay-put ov 'help-echo
                            (concat (plist-get q :color) " highlight"
                                    (when (plist-get q :note)
                                      (concat ". Note: " (plist-get q :note)))))))))))))

(defvar-local org-reader--refresh-timer nil)

(defun org-reader--schedule-refresh (&rest _)
  "Repaint matched quotes after Emacs has been idle for a moment."
  (when (timerp org-reader--refresh-timer) (cancel-timer org-reader--refresh-timer))
  (let ((buf (current-buffer)))
    (setq org-reader--refresh-timer
          (run-with-idle-timer
           1.0 nil (lambda ()
                     (when (buffer-live-p buf)
                       (with-current-buffer buf
                         (setq org-reader--refresh-timer nil)
                         (when org-reader-mode (org-reader-refresh-highlights)))))))))

(defun org-reader-highlights ()
  "Return every highlight in the buffer, sorted by position.
Each is a plist with :beg :end :color :text :note and :source (`link' for
inline hl links, `quote' for text matched from a highlights section)."
  (let (all)
    (org-with-wide-buffer
     (goto-char (point-min))
     (while (re-search-forward org-reader--link-re nil t)
       (push (org-reader--link-plist) all))
     (dolist (ov (overlays-in (point-min) (point-max)))
       (when (overlay-get ov 'org-reader-hl)
         (push (list :beg (overlay-start ov) :end (overlay-end ov)
                     :color (overlay-get ov 'org-reader-color)
                     :text (buffer-substring-no-properties (overlay-start ov) (overlay-end ov))
                     :note (overlay-get ov 'org-reader-note)
                     :source 'quote :overlay ov)
               all))))
    (sort all (lambda (a b) (< (plist-get a :beg) (plist-get b :beg))))))

(defun org-reader--overlay-at-point ()
  "Return the matched-quote overlay at point, or nil."
  (seq-find (lambda (ov) (overlay-get ov 'org-reader-hl)) (overlays-at (point))))

(defun org-reader--materialize (ov)
  "Turn matched-quote overlay OV into an inline hl link; return its plist."
  (let ((beg (overlay-start ov)) (end (overlay-end ov))
        (color (overlay-get ov 'org-reader-color))
        (note (overlay-get ov 'org-reader-note)))
    (delete-overlay ov)
    (goto-char beg)
    (org-reader--wrap beg end color)
    (goto-char beg)
    (let ((hl (org-reader--link-at-point)))
      (when (and hl note (not (plist-get hl :note)))
        (goto-char (plist-get hl :end))
        (insert (format "[fn:: %s]" note))
        (goto-char beg)
        (setq hl (org-reader--link-at-point)))
      hl)))

(defun org-reader--highlight-at-point (&optional materialize)
  "Return the highlight plist at point.
With MATERIALIZE, a matched quote is first turned into an inline link."
  (or (org-reader--link-at-point)
      (let ((ov (org-reader--overlay-at-point)))
        (when ov
          (if materialize
              (org-reader--materialize ov)
            (list :beg (overlay-start ov) :end (overlay-end ov)
                  :color (overlay-get ov 'org-reader-color)
                  :note (overlay-get ov 'org-reader-note)
                  :source 'quote :overlay ov))))))

;;;; Editing commands

(defun org-reader--wrap (beg end color)
  "Wrap BEG..END in an hl link of COLOR.  Return the end of the link."
  (let ((text (buffer-substring-no-properties beg end)))
    (when (string-match-p "\\[\\[\\|\\]\\]" text)
      (user-error "The text contains an Org link; highlight the parts around it"))
    (when (string-match-p "\\]\\'" text)
      (user-error "A highlight cannot end with \"]\""))
    (save-excursion
      (goto-char end) (insert "]]")
      (goto-char beg) (insert "[[hl:" color "]["))
    (+ end (length "[[hl:][]]") (length color))))

(defun org-reader--trim-region (beg end)
  "Return (BEG . END) with surrounding whitespace removed."
  (save-excursion
    (goto-char beg) (skip-chars-forward " \t\n" end) (setq beg (point))
    (goto-char end) (skip-chars-backward " \t\n" beg) (setq end (point))
    (cons beg end)))

;;;###autoload
(defun org-reader-highlight-region (beg end color)
  "Highlight the text between BEG and END with COLOR.
Writes an inline [[hl:COLOR][text]] link.  A region spanning several
paragraphs gets one link per paragraph.  On an existing highlight without
a region, change its colour instead."
  (interactive
   (if (use-region-p)
       (list (region-beginning) (region-end) (org-reader-read-color))
     (list nil nil nil)))
  (if (not (and beg end))
      (call-interactively #'org-reader-change-color)
    (pcase-let ((`(,b . ,e) (org-reader--trim-region beg end)))
      (when (>= b e) (user-error "Nothing to highlight"))
      (let ((color (or (org-reader-resolve-color color) org-reader-default-color))
            (end-marker (copy-marker e))
            pieces)
        (save-excursion
          (goto-char b)
          (while (< (point) end-marker)
            (let ((pb (point))
                  (pe (if (re-search-forward "\n[ \t]*\n" end-marker t)
                          (match-beginning 0)
                        (goto-char end-marker) (point))))
              (push (org-reader--trim-region pb pe) pieces))))
        (dolist (p pieces)            ; Last piece first keeps positions valid.
          (when (< (car p) (cdr p)) (org-reader--wrap (car p) (cdr p) color)))
        (set-marker end-marker nil)
        (when (fboundp 'deactivate-mark) (deactivate-mark))
        (goto-char b)
        (org-reader--schedule-refresh)
        (message "Highlighted in %s" color)))))

;;;###autoload
(defun org-reader-change-color (color)
  "Change the colour of the highlight at point to COLOR."
  (interactive
   (progn (unless (org-reader--highlight-at-point) (user-error "No highlight at point"))
          (list (org-reader-read-color "New colour"))))
  (let ((hl (org-reader--highlight-at-point t)))
    (unless hl (user-error "No highlight at point"))
    (save-excursion
      (goto-char (plist-get hl :beg))
      (when (looking-at "\\[\\[hl:\\([^]\n]*\\)\\]")
        (replace-match color t t nil 1)))
    (message "Highlight is now %s" color)))

;;;###autoload
(defun org-reader-remove-highlight (&optional delete-note)
  "Remove the highlight at point, keeping its text.
With prefix argument DELETE-NOTE, also delete its note."
  (interactive "P")
  (let ((hl (org-reader--highlight-at-point)))
    (unless hl (user-error "No highlight at point"))
    (if (eq (plist-get hl :source) 'quote)
        (progn (delete-overlay (plist-get hl :overlay))
               (message "Unpainted; the quote stays in the Highlights section"))
      (let ((text (plist-get hl :text)))
        (when (and delete-note (plist-get hl :note-beg))
          (delete-region (plist-get hl :note-beg) (plist-get hl :note-end)))
        (goto-char (plist-get hl :beg))
        (delete-region (plist-get hl :beg) (plist-get hl :end))
        (insert text)
        (goto-char (plist-get hl :beg))
        (message "Highlight removed")))))

;;;###autoload
(defun org-reader-annotate (note)
  "Attach NOTE to the highlight at point, as an inline footnote after it.
With an active region, highlight it first.  Elsewhere, insert NOTE as an
inline footnote at point.  An existing note is offered for editing."
  (interactive
   (let* ((hl (and (not (use-region-p)) (org-reader--highlight-at-point))))
     (list (read-string (if (or hl (use-region-p)) "Note on highlight: " "Note: ")
                        (plist-get hl :note)))))
  (when (use-region-p)
    (let ((b (region-beginning)) (e (region-end)))
      (org-reader-highlight-region b e org-reader-default-color)))
  (let ((hl (org-reader--highlight-at-point t)))
    (cond
     ((and hl (plist-get hl :note-beg))
      (save-excursion
        (goto-char (plist-get hl :note-beg))
        (delete-region (plist-get hl :note-beg) (plist-get hl :note-end))
        (unless (string-empty-p note) (insert (format "[fn:: %s]" note)))))
     (hl
      (unless (string-empty-p note)
        (save-excursion (goto-char (plist-get hl :end))
                        (insert (format "[fn:: %s]" note)))))
     ((not (string-empty-p note))
      (insert (format "[fn:: %s]" note))))))

;;;###autoload
(defun org-reader-highlight-dispatch ()
  "Show the note of the highlight at point and offer actions on it."
  (interactive)
  (let ((hl (org-reader--highlight-at-point)))
    (unless hl (user-error "No highlight at point"))
    (let ((choice (read-multiple-choice
                   (format "%s highlight%s" (plist-get hl :color)
                           (if (plist-get hl :note) (format " (%s)" (plist-get hl :note)) ""))
                   '((?c "colour" "Change the colour")
                     (?n "note" "Add or edit the note")
                     (?d "delete" "Remove the highlight, keep the text")
                     (?q "quit" "Do nothing")))))
      (pcase (car choice)
        (?c (call-interactively #'org-reader-change-color))
        (?n (call-interactively #'org-reader-annotate))
        (?d (org-reader-remove-highlight))))))

;;;; Navigation and listing

(defun org-reader--goto (hl)
  "Move to highlight HL and reveal it."
  (goto-char (plist-get hl :beg))
  (when (org-invisible-p) (org-fold-show-context 'link-search))
  (when (plist-get hl :desc-beg) (goto-char (plist-get hl :desc-beg))))

;;;###autoload
(defun org-reader-next-highlight (&optional n)
  "Move to the Nth next highlight."
  (interactive "p")
  (let* ((n (or n 1))
         (pos (point))
         (hls (org-reader-highlights)))
    (if (< n 0)
        (org-reader-previous-highlight (- n))
      (let ((next (seq-drop (seq-filter (lambda (h) (> (plist-get h :beg) pos)) hls) (1- n))))
        (if next (org-reader--goto (car next)) (user-error "No more highlights"))))))

;;;###autoload
(defun org-reader-previous-highlight (&optional n)
  "Move to the Nth previous highlight."
  (interactive "p")
  (let* ((n (or n 1))
         (here (org-reader--highlight-at-point))
         (pos (if here (plist-get here :beg) (point)))
         (prev (seq-drop (reverse (seq-filter (lambda (h) (< (plist-get h :beg) pos))
                                              (org-reader-highlights)))
                         (1- n))))
    (if prev (org-reader--goto (car prev)) (user-error "No earlier highlights"))))

(defun org-reader--one-line (s n)
  "Collapse whitespace in S and truncate it to N characters."
  (let ((s (string-trim (replace-regexp-in-string "[ \t\n]+" " " (or s "")))))
    (if (> (length s) n) (concat (substring s 0 (1- n)) "…") s)))

(defun org-reader--strip-links (s)
  "Replace Org links in S with their descriptions."
  (replace-regexp-in-string
   org-link-bracket-re (lambda (m) (or (match-string 2 m) (match-string 1 m))) (or s "") t t))

;;;###autoload
(defun org-reader-jump-to-highlight ()
  "Jump to a highlight chosen with completion."
  (interactive)
  (let* ((hls (org-reader-highlights))
         (cands (mapcar (lambda (h)
                          (cons (format "%-7s %s%s"
                                        (propertize (or (plist-get h :color) "")
                                                    'face (org-reader-color-face (plist-get h :color)))
                                        (org-reader--one-line (org-reader--strip-links (plist-get h :text)) 80)
                                        (if (plist-get h :note)
                                            (propertize (concat "  — " (plist-get h :note)) 'face 'shadow)
                                          ""))
                                h))
                        hls)))
    (unless cands (user-error "No highlights in this buffer"))
    (org-reader--goto (cdr (assoc (completing-read "Highlight: " cands nil t) cands)))))

(defvar-keymap org-reader-list-mode-map
  :doc "Keymap for `org-reader-list-mode'."
  :parent special-mode-map
  "RET" #'org-reader-list-visit
  "o" #'org-reader-list-visit
  "n" #'next-line
  "p" #'previous-line)

(define-derived-mode org-reader-list-mode special-mode "Highlights"
  "Major mode listing the highlights of an Org buffer."
  (setq truncate-lines t))

(defun org-reader-list-visit ()
  "Visit the highlight on the current line."
  (interactive)
  (let ((target (get-text-property (point) 'org-reader-target)))
    (unless target (user-error "No highlight on this line"))
    (pop-to-buffer (car target))
    (goto-char (cdr target))))

;;;###autoload
(defun org-reader-list-highlights ()
  "Show every highlight of the current buffer in a separate window."
  (interactive)
  (let ((src (current-buffer))
        (hls (org-reader-highlights))
        (buf (get-buffer-create (format "*Highlights: %s*" (buffer-name)))))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (org-reader-list-mode)
        (insert (format "%d highlight%s in %s   (RET: visit, q: quit)\n\n"
                        (length hls) (if (= 1 (length hls)) "" "s") (buffer-name src)))
        (dolist (h hls)
          (let ((start (point))
                (line (with-current-buffer src
                        (line-number-at-pos (plist-get h :beg) t))))
            (insert (format "%5d " line)
                    (propertize (format " %-6s " (or (plist-get h :color) ""))
                                'face (org-reader-color-face (plist-get h :color)))
                    " "
                    (org-reader--one-line (org-reader--strip-links (plist-get h :text)) 90)
                    (if (eq (plist-get h :source) 'quote) (propertize "  [quote]" 'face 'shadow) "")
                    "\n")
            (when (plist-get h :note)
              (insert (propertize (format "               ↳ %s\n"
                                          (org-reader--one-line (plist-get h :note) 90))
                                  'face 'italic)))
            (put-text-property start (point) 'org-reader-target
                               (cons src (or (plist-get h :desc-beg) (plist-get h :beg))))))
        (goto-char (point-min))
        (forward-line 2)))
    (pop-to-buffer buf)))

;;;; Main mode

(defvar-keymap org-reader-command-map
  :doc "Org Reader commands, bound under `org-reader-keymap-prefix'."
  "r" #'org-reader-mode
  "h" #'org-reader-highlight-region
  "c" #'org-reader-change-color
  "d" #'org-reader-remove-highlight
  "a" #'org-reader-annotate
  "n" #'org-reader-next-highlight
  "p" #'org-reader-previous-highlight
  "l" #'org-reader-list-highlights
  "j" #'org-reader-jump-to-highlight
  "f" #'org-reader-focus-mode
  "w" #'org-reader-center-mode
  "g" #'org-reader-refresh-highlights
  "+" #'org-reader-wider
  "-" #'org-reader-narrower)

(defvar org-reader-mode-map
  (let ((map (make-sparse-keymap)))
    (when org-reader-keymap-prefix
      (keymap-set map org-reader-keymap-prefix org-reader-command-map))
    map)
  "Keymap for `org-reader-mode'.")

(defun org-reader-wider (&optional n)
  "Widen the reading column by N characters (default 4)."
  (interactive "p")
  (setq-local org-reader-width (+ org-reader-width (* 4 (or n 1))))
  (org-reader--update-margins)
  (message "Reading width: %d" org-reader-width))

(defun org-reader-narrower (&optional n)
  "Narrow the reading column by N characters (default 4)."
  (interactive "p")
  (setq-local org-reader-width (max 30 (- org-reader-width (* 4 (or n 1)))))
  (org-reader--update-margins)
  (message "Reading width: %d" org-reader-width))

;;;###autoload
(define-minor-mode org-reader-mode
  "Read the current Org buffer comfortably; it stays fully editable.
Turns on a reading font and line spacing, centres the text
\(`org-reader-center-mode'), dims everything but the block at point
\(`org-reader-focus-mode') and paints web highlights in their colours.

\\{org-reader-mode-map}"
  :lighter " Reader"
  :keymap org-reader-mode-map
  (cond
   (org-reader-mode
    (unless (derived-mode-p 'org-mode)
      (setq org-reader-mode nil)
      (user-error "Org Reader only works in Org buffers"))
    (org-reader--setup-display)
    (when org-reader-enable-center (org-reader-center-mode 1))
    (when org-reader-enable-focus (org-reader-focus-mode 1))
    (org-reader-refresh-highlights)
    (org-reader--show-images)
    (add-hook 'after-change-functions #'org-reader--schedule-refresh nil t))
   (t
    (remove-hook 'after-change-functions #'org-reader--schedule-refresh t)
    (when (timerp org-reader--refresh-timer) (cancel-timer org-reader--refresh-timer))
    (org-reader--clear-quote-overlays)
    (org-reader--hide-images)
    (org-reader-focus-mode -1)
    (org-reader-center-mode -1)
    (org-reader--teardown-display))))

(defun org-reader-wants-mode-p ()
  "Return non-nil if the current buffer should open in `org-reader-mode'."
  (and buffer-file-name
       (derived-mode-p 'org-mode)
       (or (seq-some (lambda (dir)
                       (file-in-directory-p buffer-file-name (expand-file-name dir)))
                     org-reader-auto-enable-directories)
           (let* ((kw (org-collect-keywords '("FILETAGS" "READER")))
                  (tags (mapcan (lambda (v) (split-string v "[: \t]+" t))
                                (cdr (assoc "FILETAGS" kw))))
                  (reader (cadr (assoc "READER" kw))))
             (or (seq-intersection tags org-reader-auto-enable-tags)
                 (and reader (not (member (downcase reader) '("nil" "off" "no"))))))
           (and org-reader-auto-enable-roam-refs
                (org-with-wide-buffer
                 (goto-char (point-min))
                 (org-entry-get nil "ROAM_REFS"))))))

;;;###autoload
(defun org-reader-maybe-enable ()
  "Turn on `org-reader-mode' if the file asks for it.
A file asks for it with a file tag in `org-reader-auto-enable-tags', a
\"#+reader: t\" keyword, by living in `org-reader-auto-enable-directories',
or (with `org-reader-auto-enable-roam-refs') a top-level ROAM_REFS.
Add this function to `org-mode-hook'."
  (when (and (not org-reader-mode) (org-reader-wants-mode-p))
    (org-reader-mode 1)))

(provide 'org-reader)
;;; org-reader.el ends here
