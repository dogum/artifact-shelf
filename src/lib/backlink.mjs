// The "↖ Artifact Shelf" label that a piece gets when it is opened on its own.
//
// It sits at the bottom left. Many pieces keep their buttons there, above all on a phone, so the
// label measures the controls and words on the screen and moves up the left edge to the first spot
// that is clear of them. If no spot is clear, it covers words before it covers a control.
// The function runs in the visitor's browser: it is written into each page as text.

function label(back, tip, name) {
  try { if (window.top !== window.self) return; } catch { return; }
  const GAP = 5, HOME = 12;

  function mount() {
    const host = document.createElement('div');
    host.style.cssText = `position:fixed;left:12px;bottom:${HOME}px;z-index:2147483647`;
    const root = host.attachShadow({ mode: 'open' });
    root.innerHTML = '<style>:host{all:initial}div{display:flex;align-items:center;gap:2px;font:500 12px/1 ui-monospace,SFMono-Regular,Menlo,monospace;background:#FBF8F2;color:#1C1A16;border:1px solid rgba(0,0,0,.16);border-radius:999px;box-shadow:0 2px 12px rgba(0,0,0,.18);opacity:.9}a{color:inherit;text-decoration:none;padding:8px 6px 8px 11px}a b{color:#D4471C;font-weight:600}button{all:unset;cursor:pointer;color:#857D6F;padding:8px 10px 8px 4px}</style><div><a><b>&#8598;</b> </a><button aria-label="Hide">&#215;</button></div>';
    const link = root.querySelector('a');
    link.href = back; link.title = tip; link.append(name);
    root.querySelector('button').onclick = () => host.remove();
    document.body.appendChild(host);

    const seen = (e) => !e.checkVisibility || e.checkVisibility({ opacityProperty: true, visibilityProperty: true });
    const pinned = (e) => { for (; e && e !== document.body; e = e.parentElement) if (/fixed|sticky/.test(getComputedStyle(e).position)) return true; return false; };

    // Boxes of everything on screen in the label's column: controls first, then lines of text.
    function boxes(right) {
      // On a page that scrolls, only what stays put can be stuck under the label.
      const scrolls = document.documentElement.scrollHeight > innerHeight + 40;
      const keep = (e, r) => r.width && r.height && r.left < right && r.right > 0 && r.bottom > 0 && r.top < innerHeight && seen(e) && (!scrolls || pinned(e));
      const controls = [], words = [];
      for (const e of document.querySelectorAll('button,a[href],input,select,textarea,label,summary,[role=button],[role=tab],[role=slider]')) {
        const r = e.getBoundingClientRect();
        if (keep(e, r)) controls.push(r);
      }
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), range = document.createRange();
      while (walk.nextNode()) {
        const t = walk.currentNode, e = t.parentElement;
        if (!t.data.trim() || /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(e.tagName)) continue;
        range.selectNodeContents(t);
        for (const r of range.getClientRects()) if (keep(e, r)) words.push(r);
      }
      return [controls, words];
    }

    let at = HOME;
    function place() {
      if (!host.isConnected) return;
      const me = host.getBoundingClientRect();
      const [controls, words] = boxes(me.right + GAP);
      const hits = (list, b) => {
        const top = innerHeight - b - me.height - GAP, bottom = innerHeight - b + GAP;
        return list.some((r) => r.top < bottom && r.bottom > top);
      };
      const clear = (b) => !hits(controls, b) && !hits(words, b);
      let spot = null, spare = null;
      for (let b = HOME; b < innerHeight * 0.75; b += 4) {
        if (clear(b)) { spot = b; break; }
        if (spare === null && !hits(controls, b)) spare = b;
      }
      // Stay put when a hint grows or shrinks by a line; come back down when a panel closes.
      if (clear(at) && spot > at - 60) return;
      if (spot === null) spot = hits(controls, at) ? spare : at;
      if (spot !== null) { at = spot; host.style.bottom = `${at}px`; }
    }

    for (const ms of [0, 600, 2500, 6000]) setTimeout(place, ms);
    addEventListener('resize', place);
    addEventListener('click', () => setTimeout(place, 400), true);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount); else mount();
}

export function backlinkScript({ href, title, site }) {
  const args = [href, `${title} on ${site}`, site].map((s) => JSON.stringify(s).replace(/</g, '\\u003c')).join(',');
  return `<script>/* Artifact Shelf: a small way back when opened on its own */(${label})(${args});</script>`;
}
