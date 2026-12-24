enum LayoutOverlay {
    static let enableScript = """
    (function() {
      if (!document.getElementById('__porthole_outlines__')) {
        const style = document.createElement('style');
        style.id = '__porthole_outlines__';
        style.textContent = '*, *::before, *::after { outline: 1px solid rgba(255, 69, 58, 0.55) !important; outline-offset: -1px !important; }';
        (document.head || document.documentElement).appendChild(style);
      }

      if (window.__portholeSpacing) return;

      const SKIP = new Set(['HTML', 'HEAD', 'SCRIPT', 'STYLE', 'META', 'LINK', 'TITLE', 'NOSCRIPT', 'BR']);
      let canvas = null;
      let shiftHeld = false;
      let rafId = 0;

      const px = (v) => {
        const n = parseFloat(v);
        return Number.isFinite(n) && n > 0 ? n : 0;
      };

      const ensureCanvas = () => {
        if (canvas && canvas.isConnected) return canvas;
        canvas = document.createElement('canvas');
        canvas.id = '__porthole_spacing__';
        Object.assign(canvas.style, {
          position: 'fixed',
          inset: '0',
          width: '100vw',
          height: '100vh',
          pointerEvents: 'none',
          zIndex: '2147483647',
          outline: 'none'
        });
        (document.body || document.documentElement).appendChild(canvas);
        return canvas;
      };

      const hideCanvas = () => {
        if (rafId) {
          cancelAnimationFrame(rafId);
          rafId = 0;
        }
        if (canvas) {
          canvas.remove();
          canvas = null;
        }
      };

      const draw = () => {
        rafId = 0;
        if (!shiftHeld) return;

        const vw = window.innerWidth;
        const vh = window.innerHeight;
        const dpr = window.devicePixelRatio || 1;
        const c = ensureCanvas();
        const tw = Math.round(vw * dpr);
        const th = Math.round(vh * dpr);
        if (c.width !== tw || c.height !== th) {
          c.width = tw;
          c.height = th;
        }

        const ctx = c.getContext('2d');
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, vw, vh);

        const els = document.querySelectorAll('*');
        for (let i = 0; i < els.length; i++) {
          const el = els[i];
          if (el === c || SKIP.has(el.tagName)) continue;

          const r = el.getBoundingClientRect();
          if ((r.width === 0 && r.height === 0) || r.bottom < 0 || r.top > vh || r.right < 0 || r.left > vw) {
            continue;
          }

          const cs = getComputedStyle(el);
          if (cs.display === 'none' || cs.visibility === 'hidden') continue;

          const mt = px(cs.marginTop);
          const mr = px(cs.marginRight);
          const mb = px(cs.marginBottom);
          const ml = px(cs.marginLeft);

          if (mt || mr || mb || ml) {
            ctx.fillStyle = 'rgba(255, 159, 10, 0.22)';
            if (mt) ctx.fillRect(r.left, r.top - mt, r.width, mt);
            if (mb) ctx.fillRect(r.left, r.bottom, r.width, mb);
            if (ml) ctx.fillRect(r.left - ml, r.top, ml, r.height);
            if (mr) ctx.fillRect(r.right, r.top, mr, r.height);
          }

          const pt = px(cs.paddingTop);
          const pr = px(cs.paddingRight);
          const pb = px(cs.paddingBottom);
          const pl = px(cs.paddingLeft);

          if (pt || pr || pb || pl) {
            const bt = px(cs.borderTopWidth);
            const br = px(cs.borderRightWidth);
            const bb = px(cs.borderBottomWidth);
            const bl = px(cs.borderLeftWidth);
            const il = r.left + bl;
            const it = r.top + bt;
            const iw = Math.max(0, r.width - bl - br);
            const ih = Math.max(0, r.height - bt - bb);
            const midH = Math.max(0, ih - pt - pb);

            ctx.fillStyle = 'rgba(48, 209, 88, 0.24)';
            if (pt) ctx.fillRect(il, it, iw, pt);
            if (pb) ctx.fillRect(il, it + ih - pb, iw, pb);
            if (pl && midH > 0) ctx.fillRect(il, it + pt, pl, midH);
            if (pr && midH > 0) ctx.fillRect(il + iw - pr, it + pt, pr, midH);
          }

          if (cs.display === 'flex' || cs.display === 'inline-flex' || cs.display === 'grid' || cs.display === 'inline-grid') {
            const rg = px(cs.rowGap);
            const cg = px(cs.columnGap);
            if ((rg || cg) && el.children.length > 1) {
              const kids = [];
              for (let j = 0; j < el.children.length; j++) {
                const kid = el.children[j];
                const kcs = getComputedStyle(kid);
                if (kcs.display === 'none' || kcs.position === 'absolute' || kcs.position === 'fixed') continue;
                const kr = kid.getBoundingClientRect();
                if (kr.width === 0 && kr.height === 0) continue;
                kids.push(kr);
              }

              ctx.fillStyle = 'rgba(191, 90, 242, 0.34)';
              for (let a = 0; a < kids.length; a++) {
                const ra = kids[a];
                for (let b = 0; b < kids.length; b++) {
                  if (a === b) continue;
                  const rb = kids[b];

                  if (cg) {
                    const dx = rb.left - ra.right;
                    if (dx >= cg - 1.5 && dx <= cg + 1.5) {
                      const top = Math.max(ra.top, rb.top);
                      const bot = Math.min(ra.bottom, rb.bottom);
                      if (bot - top > 1) {
                        ctx.fillRect(ra.right, top, dx, bot - top);
                      }
                    }
                  }

                  if (rg) {
                    const dy = rb.top - ra.bottom;
                    if (dy >= rg - 1.5 && dy <= rg + 1.5) {
                      const left = Math.max(ra.left, rb.left);
                      const right = Math.min(ra.right, rb.right);
                      if (right - left > 1) {
                        ctx.fillRect(left, ra.bottom, right - left, dy);
                      }
                    }
                  }
                }
              }
            }
          }
        }

        const items = [
          ['rgba(255, 159, 10, 0.85)', 'Margin'],
          ['rgba(48, 209, 88, 0.85)', 'Padding'],
          ['rgba(191, 90, 242, 0.85)', 'Gap']
        ];
        const pillW = 206;
        const pillH = 26;
        const px0 = vw - pillW - 14;
        const py0 = vh - pillH - 14;
        ctx.fillStyle = 'rgba(20, 22, 26, 0.84)';
        ctx.beginPath();
        ctx.roundRect(px0, py0, pillW, pillH, 13);
        ctx.fill();
        ctx.font = '600 11px -apple-system, BlinkMacSystemFont, sans-serif';
        ctx.textBaseline = 'middle';
        let lx = px0 + 12;
        for (const [color, label] of items) {
          ctx.fillStyle = color;
          ctx.beginPath();
          ctx.arc(lx + 4, py0 + pillH / 2, 4, 0, Math.PI * 2);
          ctx.fill();
          ctx.fillStyle = 'rgba(255, 255, 255, 0.92)';
          ctx.fillText(label, lx + 12, py0 + pillH / 2 + 0.5);
          lx += ctx.measureText(label).width + 24;
        }
      };

      const schedule = () => {
        if (!shiftHeld || rafId) return;
        rafId = requestAnimationFrame(draw);
      };

      const onKeyDown = (e) => {
        if (e.key === 'Shift' && !shiftHeld) {
          shiftHeld = true;
          schedule();
        }
      };
      const onKeyUp = (e) => {
        if (e.key === 'Shift' && shiftHeld) {
          shiftHeld = false;
          hideCanvas();
        }
      };
      const onBlur = () => {
        if (shiftHeld) {
          shiftHeld = false;
          hideCanvas();
        }
      };

      window.addEventListener('keydown', onKeyDown, true);
      window.addEventListener('keyup', onKeyUp, true);
      window.addEventListener('blur', onBlur);
      window.addEventListener('scroll', schedule, true);
      window.addEventListener('resize', schedule);

      window.__portholeSpacing = {
        destroy() {
          shiftHeld = false;
          hideCanvas();
          window.removeEventListener('keydown', onKeyDown, true);
          window.removeEventListener('keyup', onKeyUp, true);
          window.removeEventListener('blur', onBlur);
          window.removeEventListener('scroll', schedule, true);
          window.removeEventListener('resize', schedule);
        }
      };
    })();
    """

    static let disableScript = """
    (function() {
      document.getElementById('__porthole_outlines__')?.remove();
      if (window.__portholeSpacing) {
        window.__portholeSpacing.destroy();
        delete window.__portholeSpacing;
      }
    })();
    """
}
