# Artifact Shelf: notes for coding agents

A static gallery of single-file HTML artifacts. One Node script turns `artifacts/` into
a site in `dist/`; GitHub Pages serves it at `https://dogum.github.io/artifact-shelf/`.

## Commands

```bash
npm run dev            # build + serve at http://localhost:4173/artifact-shelf/ with live reload
HOST=0.0.0.0 npm run dev   # same, reachable from a phone on the LAN (prints the URL)
npm test               # build, then check every internal link, JSON-LD block and feed file
npm run test:browser   # same, plus open every page in headless Chromium; fails on script errors
npm run check          # lint artifacts + writeups (errors block the deploy)
npm run capture        # posters + share cards for new/changed artifacts (Playwright)
npm run capture -- --cards   # redraw share cards only (after numbers shift)
npm run add -- f.html --shelf toys   # put a new artifact on the shelf (starts as draft)
npm run build:portable # dist/ that opens from disk (file://) or any subpath
npm run workshop       # pieces built from source in workshop/, and whether their pages are up to date
npm run workshop -- meltpool   # build one and put its page on the shelf (each README says what it needs)
```

Run `npm test` before calling anything done. Run `npm run test:browser` after touching
`src/assets/shelf.js` or templates.

## Layout

```
artifacts/<slug>/index.html   the artifact, a complete single-file page (keep it as made)
artifacts/<slug>/about.md     front matter + writeup; schema and voice rules in docs/WRITEUPS.md
media/<slug>/                 poster.webp, poster-640.webp, og.jpg, capture.json (committed)
media/_site/og.jpg            the site's share card
workshop/<slug>/              source of a piece that is built rather than written as a page (Rust and so on)
pages/about.md                About page
pages/contribute.md           Contribute page (how to send an artifact); built only if present
CONTRIBUTING.md               the contributor guide; .github/ has issue forms, PR template, pr.yml
shelf.config.json             title, url/base, author, shelves, projects (other repos)
src/build.mjs                 the generator
src/lib/                      frontmatter, markdown, detect (tech sniffing), collection (loading), html,
                              backlink (the "Artifact Shelf" label on a piece opened on its own),
                              workshop (what a built piece is made from, and the stamp that ties page to source)
src/templates/                layout.mjs, pages.mjs, parts.mjs (cards, tags, header, footer)
src/assets/                   shelf.css (all styling, design tokens at the top), shelf.js, fonts
tools/                        add, check, capture, serve, smoke, workshop
skills/artifact-shelf/        the companion Claude skill ("shelve this"), shipped as a plugin
.claude-plugin/               plugin.json + marketplace.json for that plugin
```

## Rules

- **No runtime dependencies.** The generator and site use Node built-ins and hand-written
  code only. Playwright is the single dev dependency, and only `capture` and
  `test:browser` use it. Don't add a framework, bundler or markdown library.
- **The workshop is the exception, and only the workshop.** A piece that is built from something bigger
  than a page keeps its source in `workshop/<slug>/`, in whatever language and with whatever crates or
  packages it needs. Greg allowed this so that a piece like Meltpool can live here whole. The terms:
  `workshop.json` names one build command, the build leaves one HTML file that runs on its own, and that
  file is committed to `artifacts/<slug>/`, so `npm run build` and the deploy never need the piece's
  toolchain. Change the source, never the built page, then run `npm run workshop -- <slug>` and commit
  both; `npm run check` warns when they don't match. Nothing in `src/` or `tools/` may import from
  `workshop/`. See `workshop/README.md`.
- **Relative links everywhere.** Templates get a linker `L(path)` per page; never hardcode
  `/artifact-shelf/`. Absolute URLs (canonical, OG, sitemap, feed) come from `site.abs()`.
  The 404 page is the one exception and uses absolute paths on purpose.
- **A poster the capture browser can't take** (it has no WebGPU) is made by hand: put a 1280×800
  `media/<slug>/poster.webp` there, set `capture_poster: own`, and `npm run capture -- <slug>` makes the rest.
- **Artifacts are their authors' work.** Most are Greg's; contributed ones carry `author:` in
  their front matter. Don't restyle or refactor `artifacts/*/index.html`.
  Small fixes that a public page needs (a private link, a hard-coded personal location) are
  allowed; record each one under Notes in that artifact's `about.md`.
- **Status:** `published` is listed everywhere; `unlisted` is built but not listed or in the
  sitemap; `draft` is not built and its media is not shipped.
- **Not ready for the public repo:** pieces Greg isn't ready to share live in `drafts/`
  (`drafts/artifacts/<slug>`, `drafts/media/<slug>`), which git ignores. To shelve one, move both
  folders back under `artifacts/` and `media/` and set `status: published`. A `status: draft`
  folder inside `artifacts/` still gets pushed as source, so use `drafts/` for anything private.
- **Privacy:** nothing about the owner's day job, family, home location, or private
  `claude.ai/artifact/…` links goes into a published artifact, writeup or the README.
  `origins.local.json` maps slugs to their claude.ai originals and is gitignored. Keep it
  that way.
- **Contributions** come in as PRs from forks (checked by `.github/workflows/pr.yml`, never
  deployed) or as `submission` issues. CONTRIBUTING.md is the public guide and `pages/contribute.md`
  the site's Contribute page; keep both in step with the tools. When shelving a piece from an
  issue, set `author:` from the issue's Credit field and mention the issue in the PR.
  Review a contributed artifact like any other: run the privacy and `window.claude` checks,
  play it, then check the writeup against docs/WRITEUPS.md.
- **Keep the README and changelog in step.** When a piece is shelved or renamed, add or change its line in
  the README's "On the shelf" table (with "by Name" for a contributed one) and in CHANGELOG.md under
  Unreleased. Contributors only touch their own two folders, so this is ours to do.
- **Not everything here is Greg's.** Site copy shouldn't say every piece is Greg's or was made with
  Claude. `madeWith` stays off the label of a piece with another `author:`.
- **Writing voice:** plain and specific; see docs/WRITEUPS.md. No "it's not X, it's Y",
  no delve/seamless/stunning, no exclamation marks, no invented backstory.
- **Look at it.** The owner is visual. After UI changes, take screenshots (desktop
  1440×900, phone 390×844, light and dark) and show them instead of describing them.
- **Pushing deploys.** The repo is public at github.com/dogum/artifact-shelf, and every push to
  `main` rebuilds the live site. Greg is fine with commits and pushes when they make sense; run
  `npm test` and `npm run check` first.

## Design tokens

Light: plaster wall `--wall #ece6da`, ink `#1c1a16`, accent `#d1461b`, birch ledges.
Dark: `#141518` wall, walnut ledges, warm light pools behind items. Fonts: Bricolage
Grotesque (display and body, variable width/weight/opsz) and DM Mono (tags, meta).
Shelf metaphor: items stand on a ledge (`.ledge` / `.item-ledge`) with a paper `.tag`
clipped to its edge. Keep new UI inside this vocabulary (paper labels, clips, ledges).
