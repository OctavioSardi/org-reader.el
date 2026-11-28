# Browser reader mode for Org Web Clipper: design note

Status: **implemented** in
[Org Web Clipper v0.4.0](https://github.com/OctavioSardi/org-web-clipper/releases/tag/v0.4.0)
(reader view, inline `[[hl:COLOR][…]][fn:: note]` marks through a pandoc Lua
filter, the `:reader:` tag, the phone UI); see its README, section *Reader
view*. This note is kept as the design record. It pairs with `org-reader.el`
on the Emacs side.

## Goal

From any article page, on desktop or phone, switch to a clean gruvbox reading
view (only the article text and its images, with no scripts, ads or
sidebars), highlight and annotate there, and clip the result into Org with
the highlights intact.

## User flow

1. Toolbar button, context menu, or keyboard shortcut (proposed
   `Alt+Shift+R`, plus `r` inside the highlighter's keyboard layer) toggles
   **Reader view** on the current tab.
2. The page is replaced by a full-viewport overlay that shows the
   Readability-extracted article: title, byline, site, estimated reading time,
   then the content.
3. Highlighting works exactly as on the original page: the same five or
   seven colours, notes and keyboard shortcuts. Highlights made on the original
   page show up in reader view and the other way round.
4. A **Clip** button (and the existing clip shortcuts) sends the reader
   view's article to the receiver, so what you see is what lands in Org.
5. `Esc` or the toggle restores the original page without a reload.

## Architecture

- **Extraction**: reuse the bundled `Readability.js`, which the clipper
  already ships for full-page clips. Run it on a `document.cloneNode(true)`
  so the live page is untouched, then pass it through the same sanitiser the
  clip path uses (drop `script`, `style`, `iframe`, `form`, event attributes
  and `javascript:` URLs).
- **Rendering**: a closed shadow root attached to a fixed, full-viewport host
  element, so page CSS can't leak in and reader CSS can't leak out. The page
  underneath gets `overflow:hidden` while the overlay is open. No new
  permissions: the overlay is built by the existing content script.
- **Theme**: gruvbox dark by default, light variant, following the
  extension's existing theme setting and `prefers-color-scheme`. Settings for
  font (serif or sans, with a system serif stack and no web-font downloads),
  size, line height and column width (`max-width` in `ch`, default 68ch),
  stored in `storage.local` and shared with the Options page.
- **Focus dimming** (optional, mirrors `org-reader-focus-mode`): an
  `IntersectionObserver` marks the paragraph nearest the reading line as
  current; other blocks get `opacity: .55`. This is cheap and needs no scroll
  handlers.
- **Highlights**: highlights are stored as text-quote selectors (exact
  text plus prefix and suffix), which the highlighter already uses for
  re-anchoring after reload. In reader view the same anchoring runs against
  the reader DOM, so highlights map both ways without separate storage. New
  highlights made in reader view are saved with the original page URL as their
  key.
- **Clip from reader view**: the clip request uses the reader DOM's HTML as
  `content`. The extension wraps each highlight range in
  `<mark data-hl="COLOR" data-note="…">` before sending, and the receiver's
  pandoc filter turns those into `[[hl:COLOR][text]][fn:: note]` (see
  "What Org Web Clipper should emit" in the org-reader README). That gives
  exact, colour-correct highlights inside the Org body, which `org-reader.el`
  then renders.
- **Images**: keep `img` with `src` resolved to absolute URLs, `srcset`
  reduced to its largest candidate, lazy-load attributes (`data-src`)
  promoted, and `loading="lazy"` added. Pandoc already emits `[[url]]` image
  links.

## Mobile (Firefox for Android)

- Firefox for Android supports any AMO-listed add-on, so this needs a
  **signed** build. Plan: submit the existing Firefox build to AMO as
  unlisted, or listed for Android, and keep `browser_specific_settings.gecko.id`
  stable. Self-signed `.xpi` files only install on Nightly or Beta with a
  custom collection.
- Android has no keyboard shortcuts and no context menu in the same way. Entry
  points are the extension's popup (from the menu ⋮ → Extensions) and a
  small floating action button injected by the content script on article-like
  pages (Readability's `isProbablyReaderable`), which can be disabled in
  Options.
- Touch: long-press selection plus a compact bottom toolbar with the colour
  swatches, Note and Clip, sized for thumbs (≥ 44 px targets), with
  `env(safe-area-inset-bottom)` padding.
- Viewport: the overlay sets its own `meta viewport` behaviour through CSS
  (`width: 100vw`, `font-size` in `rem`, honouring the system text scale). No
  horizontal scrolling. Code blocks scroll on their own.
- The receiver must be reachable from the phone. That's the VPS deploy at
  `https://DOMAIN/clip` with the clipper token. Localhost won't work on
  Android.

## Edge cases

- Pages Readability can't parse: show a toast ("No article found on this
  page") and offer the selection-only clip instead.
- Paywalled or JavaScript-rendered pages: extraction runs on the live DOM
  after rendering, so what you can see is what gets extracted.
- Highlights that don't re-anchor in reader view are listed in a small
  "Unplaced highlights" drawer, so they're never lost silently.
- Right-to-left text and CJK: set `dir` and `lang` from the source document
  on the reader root.

## Work breakdown (estimate)

1. Overlay with Readability, theme and typography settings: about 1 day.
2. Highlight re-anchoring in reader view and clipping from reader view: about 1 day.
3. `<mark>` wrapping, the pandoc Lua filter and Org `hl:` output, with tests: about 1 day.
4. Mobile entry points, touch toolbar and AMO signing: about 1 day, plus
   AMO review time.
