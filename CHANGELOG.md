# Changelog

## 0.1.0 (unreleased)

- `org-reader-mode`: reading font, line spacing, reflow of hard-wrapped
  paragraphs, quiet inline notes, hidden emphasis markers and leading stars.
- `org-reader-center-mode`: centred column with native margins.
- `org-reader-focus-mode`: dim everything but the Org block at point.
- `hl:` link type for inline coloured highlights, with HTML, Markdown and LaTeX export.
- Quote matching for Org Web Clipper `Highlights` sections (quote,
  subheading and list styles, colour labels).
- Commands to highlight, recolour, remove, annotate, navigate and list highlights.
- Inline images while reading (`org-reader-inline-images`, capped at
  `org-reader-image-max-width` pixels), so the local images Org Web Clipper
  0.7 saves (`file:` and `attachment:` links) show in place; turned off again
  with the mode.
- `org-reader-maybe-enable` for auto-enabling by tag, keyword, directory or ROAM_REFS.
