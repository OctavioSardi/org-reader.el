# org-reader

A distraction-free **reading mode for Org files**, built as the companion to
[Org Web Clipper](https://github.com/OctavioSardi/org-web-clipper). Open a
clipped article and get a proper reading view (serif font, a centred
column, the paragraph you're reading at full brightness and the rest dimmed,
your web highlights in their real colours) while the buffer stays a normal,
editable Org file. Bold, cut, rewrite, add notes, and keep highlighting.

![Reading view with block focus and coloured highlights (gruvbox)](docs/screenshots/gruvbox.png)

No dependencies beyond Org. Needs Emacs 29.1+. MIT licensed.

## Features

- **Reading font**: variable pitch, or any family you name (Literata, EB
  Garamond, Source Serif…), with a larger height and extra line spacing.
  Code, tables, drawers, keywords and the indentation stay monospaced.
  Quotes switch to the reading font even if your theme makes them
  monospaced.
- **Reflow**: clipped articles are hard-wrapped at 80 columns, which breaks
  lines badly in a proportional font. Single newlines inside paragraphs are
  *displayed* as spaces, so text flows to the column width. The file is never
  touched. Headings, lists, tables, blocks, drawers and keywords keep their
  line breaks.
- **Centred column** using native window margins (`org-reader-center-mode`),
  so there's no olivetti or visual-fill-column dependency. The width is in
  characters of the reading font (`org-reader-width`, default 72), adjusted
  live with `+`/`-`, and it follows window resizes and splits.
- **Block focus** (`org-reader-focus-mode`): the paragraph, list item, quote,
  table or source block at point is at full brightness and everything else is
  dimmed. The dim colour is computed from your theme and recomputed when the
  theme changes. Two overlays are moved only when point leaves the current
  block, so the post-command cost is about 0.5 µs when nothing changes and
  under 0.6 ms after an edit (see [Performance](#performance)).
- **Highlights in their real colours**: the seven Org Web Clipper colours
  (yellow, orange, green, aqua, blue, purple, red) as gruvbox backgrounds, with
  separate shades for dark and light themes.
  - Inline highlights `[[hl:COLOR][text]]` (see [Highlight format](#highlight-format)).
  - Highlights that exist only as quotes in a `Highlights` section (the
    current clipper output) are found in the body text and painted there.
    Matching tolerates line breaks and Org markup between words. The quotes
    in the section are painted too.
- **Editing commands**: highlight the region with a one-key colour picker,
  change a colour, remove a highlight, attach a note, jump to the next or
  previous highlight, jump to one with completion, or list them all. A painted
  quote turns into an inline link the moment you edit it, so the file becomes
  self-contained.
- **Quiet notes**: inline notes `[fn:: …]` display as a small italic
  `✎ note` aside.
- **Auto-enable** from a file tag (`:reader:`), a `#+reader: t` keyword, a
  directory (e.g. `~/org/clips/`) or a top-level `ROAM_REFS` property.
- Restores everything on exit: fonts, spacing, margins, line numbers,
  `hl-line`, emphasis markers and display properties.

| Focus and reflow (doom-one) | Reader off (same buffer) |
|---|---|
| ![focus](docs/screenshots/focus.png) | ![off](docs/screenshots/off.png) |

| Highlights section, painted | Highlight list (`SPC m R l`) | Colour picker (`SPC m R h`) |
|---|---|---|
| ![top](docs/screenshots/top.png) | ![list](docs/screenshots/list.png) | ![picker](docs/screenshots/color-prompt.png) |

## Install

### Doom Emacs

`packages.el`:

```elisp
(package! org-reader :recipe (:host github :repo "OctavioSardi/org-reader.el"))
```

Or, for a local checkout, skip `packages.el` and use the load-path variant in
`config.el` below.

`config.el`:

```elisp
(use-package! org-reader
  ;; :load-path "~/apps/org-reader"        ; local checkout instead of packages.el
  :commands (org-reader-mode org-reader-maybe-enable org-reader-highlight-region)
  :hook (org-mode . org-reader-maybe-enable)
  :init
  (setq org-reader-font-family "Literata"          ; nil = your variable-pitch font
        org-reader-width 70
        org-reader-auto-enable-tags '("reader")
        org-reader-auto-enable-directories '("~/org/clips/"))
  (map! :after org
        :map org-mode-map
        :localleader
        (:prefix ("R" . "reader")
         "R" #'org-reader-mode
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
         "g" #'org-reader-refresh-highlights))
  (map! :after org-reader
        :map org-reader-mode-map
        :n "]H" #'org-reader-next-highlight
        :n "[H" #'org-reader-previous-highlight
        :v "H"  #'org-reader-highlight-region))
```

Run `doom sync` after changing `packages.el`.

If you use Org Web Clipper colour labels (`org-clipper-color-labels`, e.g.
green = "idea"), org-reader reads them once the clipper is loaded. To resolve
labels before that, mirror them:

```elisp
(setq org-reader-color-aliases
      '(("idea" . "green") ("question" . "purple") ("reference" . "blue")
        ("todo" . "orange") ("pink" . "purple")))
```

### Vanilla Emacs

```elisp
(use-package org-reader
  :vc (:url "https://github.com/OctavioSardi/org-reader.el")   ; or :load-path
  :hook (org-mode . org-reader-maybe-enable)
  :custom (org-reader-font-family "Literata"))
```

## Keys

| Doom (`SPC m R …`) | Plain (`C-c r …` in `org-reader-mode`) | Command |
|---|---|---|
| `R` | `r` | toggle `org-reader-mode` |
| `h` (visual: also `H`) | `h` | highlight region: pick a colour with one key (y o g a b p r) |
| `c` | `c` | change the colour of the highlight at point |
| `d` | `d` | remove the highlight and keep the text (`C-u`: also delete its note) |
| `a` | `a` | add or edit the note on a highlight (region: highlight and annotate) |
| `n` / `]H` | `n` | next highlight |
| `p` / `[H` | `p` | previous highlight |
| `l` | `l` | list highlights (RET visits) |
| `j` | `j` | jump to a highlight with completion |
| `f` | `f` | toggle block focus |
| `w` | `w` | toggle centring |
| `g` | `g` | repaint quote highlights |
|  | `+` / `-` | widen or narrow the column (`C-c r +`) |

`RET` (or a click) on a highlight opens a small menu to change its colour,
edit its note or delete it. The plain prefix is
`org-reader-keymap-prefix` (default `C-c r`, set it to nil before loading to
bind nothing).

## Highlight format

Inline highlights are an Org link type:

```org
GNU Emacs is an [[hl:green][extensible, customizable]][fn:: core idea] editor.
```

- **Colour**: the link path, one of `yellow orange green aqua blue purple
  red`. Aliases and clipper labels (`idea`, `pink`…) are accepted. Unknown
  values fall back to `org-reader-default-color`.
- **Text**: the link description. Inline markup (`*bold*`, `/italic/`,
  `=code=`) works inside it. A highlight cannot contain another link, and it
  cannot span a blank line, so a multi-paragraph selection becomes one link
  per paragraph. org-reader does that split for you.
- **Note**: an optional inline footnote `[fn:: …]` placed *directly* after the
  link.
- **Without org-reader** the text still reads naturally: Org shows the
  description as a link. On export, HTML and Markdown get
  `<mark class="org-hl org-hl-green" style="background:#b8bb26">…</mark>`,
  LaTeX gets `\colorbox{green}{…}`, and the other backends get plain text.
  The note exports as a normal footnote.

### What Org Web Clipper should emit

Org Web Clipper 0.4.0 and later does this by default (*Highlights inside the
clipped page: Org hl: links*): clips contain `[[hl:COLOR][…]][fn:: note]` in
the body, standalone article clips get `#+filetags: :reader:` so they open in
`org-reader-mode`, and colour labels are written as `- Color :: idea (green)`.
The text below is the spec it follows.

Before 0.4.0 the clipper recorded highlights only in a `Highlights` section (a quote
block with `- Color :: LABEL`, a subheading with a colour tag, or a list item
`- text (label)`). org-reader matches those quotes back into the body, which
works well but is a heuristic: it finds the first occurrence and fails if the
page text changed or the quote is truncated with `…`.

To make highlights exact, the clipper should wrap each highlighted range
**inside the converted content**:

1. In the extension, before sending the page HTML to pandoc, wrap each
   highlight's DOM range in `<mark data-hl="COLOR" data-note="NOTE">…</mark>`,
   splitting at block boundaries (one `<mark>` per paragraph or list item)
   and never nesting a `<mark>` inside an `<a>` or the other way round. When a
   range crosses a link, split it around the link.
2. In the receiver, a small pandoc Lua filter turns each
   `Span`/`RawInline` mark into the raw Org string `[[hl:COLOR][…]]`, plus
   `[fn:: NOTE]` when there is a note. Org link descriptions can't contain
   `[[` or `]]` or end in `]`, so for those rare highlights leave the body
   text unwrapped and keep the highlight quote-only.
3. Always write the **raw colour name** in the link path, never the label.
   Labels stay a display concern. In the `Highlights` section,
   `- Color :: idea (green)` is the most robust form, and org-reader
   understands `label (colour)`.
4. Keep the `Highlights` section as it is. org-reader skips painting a quote
   when the same text is already covered by an inline link, so nothing is
   painted twice.

## Configuration

`M-x customize-group RET org-reader`. The most useful options:

| Option | Default | |
|---|---|---|
| `org-reader-font-family` | nil | reading font family; nil uses `variable-pitch` |
| `org-reader-font-height` | 1.15 | relative height |
| `org-reader-line-spacing` | 0.3 | `line-spacing` while reading |
| `org-reader-width` | 72 | column width in reading-font characters |
| `org-reader-enable-center` / `-focus` | t | which parts `org-reader-mode` turns on |
| `org-reader-dim-amount` | 0.55 | how much to dim (or customise the `org-reader-dim` face) |
| `org-reader-focus-container-types` | item, quote, verse, … | elements focused as a whole |
| `org-reader-reflow` | t | display soft-wrapped paragraphs as flowing text |
| `org-reader-pretty-notes` | t | show `[fn:: …]` as `✎ …` |
| `org-reader-hide-emphasis-markers` | t | hide `*` `/` `=` markers |
| `org-reader-hide-leading-stars` | t | show only the last star of a heading |
| `org-reader-match-quotes` | t | paint body text matching `Highlights` quotes |
| `org-reader-highlight-section-names` | Highlights, Annotations | where quotes are read from |
| `org-reader-auto-enable-tags` / `-directories` / `-roam-refs` | | used by `org-reader-maybe-enable` |

Faces: `org-reader-face`, `org-reader-dim`, `org-reader-focus`,
`org-reader-note`, `org-reader-hl-line`, `org-reader-hl-{yellow,orange,green,aqua,blue,purple,red}`.

## Performance

Measured in a live Doom Emacs 30.1 session (doom-one and doom-gruvbox) on
a 730 KB, 13,800-line article with 180 highlights:

| | time |
|---|---|
| post-command focus update, point still in the same block | 0.5 µs |
| focus update after moving to a new block | 0.02 ms |
| focus update after an edit | 0.54 ms |
| turning the mode on | 7.5 ms |
| repainting quote highlights (runs 1 s after you stop typing) | 5.8 ms |
| scroll 8 lines + redisplay, reader on vs off | 5.6 vs 4.6 ms |

Nothing runs on a timer while you read, and only two overlays move, which
keeps the mode cheap over a remote display such as xpra.

## Development

```sh
make compile          # byte-compile, warnings are errors
make test             # ERT suite
make checkdoc
make lint PACKAGE_LINT_DIR=/path/to/package-lint
```

## Related

- [Org Web Clipper](https://github.com/OctavioSardi/org-web-clipper): clip pages, highlights and notes into Org.
- [docs/browser-reader-mode.md](docs/browser-reader-mode.md): design note for the matching reader view, implemented in Org Web Clipper 0.4.0.

## License

MIT © 2026 Octavio Sardi
