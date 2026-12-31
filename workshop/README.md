# The workshop

Most pieces on the shelf are written straight into their page, so `artifacts/<slug>/index.html` is the source. A few are built from something bigger. Their source lives here, one folder each, and the page on the shelf is what comes out of it.

| Piece | Written in | |
|---|---|---|
| [Meltpool](meltpool/) | Rust and WGSL | A physics sandbox. [On the shelf](https://dogum.github.io/artifact-shelf/a/meltpool/) |
| [Fortrench](fortrench/) | Fortran | An operating system with a racer, a GPT and a film. [On the shelf](https://dogum.github.io/artifact-shelf/a/fortrench/) |

## How it fits together

```
workshop/<slug>/workshop.json     how to build it, and which files the page is made from
workshop/<slug>/…                 the source, in whatever language it needs
artifacts/<slug>/index.html       the page it builds, committed like any other artifact
```

```bash
npm run workshop                  # what's here, and whether each page is up to date
npm run workshop -- <slug>        # build it and put the page on the shelf
```

The built page is committed, so building the site and deploying it still need only Node. Nobody has to install Rust or a Fortran compiler to run the shelf.

The build stamps the page with a hash of its source (`<meta name="workshop">`). `npm run check` works the hash out again and warns when somebody has changed the source without building the page, or the other way round. The piece's page on the shelf links its **Source** button here.

`workshop.json` has these fields:

| Field | |
|---|---|
| `build` | Command that makes the page, run in the piece's folder |
| `output` | The single HTML file it leaves behind |
| `sources` | Files and folders the page is made from. A change in any of them means a new build |
| `made` | What it's written in, for the label on the piece's page |
| `needs` | What has to be installed first |
| `medium` | Optional. What the label says the page runs on, when the first things the shelf finds in it aren't the ones that matter |

The rule that the generator has no dependencies still holds for the generator. In here, a piece may use what it needs, as long as one command turns it into one HTML file that runs on its own.
