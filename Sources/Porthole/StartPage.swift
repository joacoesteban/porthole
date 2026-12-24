import Foundation
import WebKit

enum StartPage {
    static let url = URL(string: "porthole://start")!

    static let html = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <title>Porthole</title>
    <style>
      @property --ambient-1 { syntax: "<color>"; inherits: true; initial-value: #3aa0e8; }
      @property --ambient-2 { syntax: "<color>"; inherits: true; initial-value: #2fbf9b; }
      @property --ambient-3 { syntax: "<color>"; inherits: true; initial-value: #f0a13a; }
      :root {
        color-scheme: light dark;
        --text: #0e1419;
        --muted: rgb(14 20 25 / .64);
        --base: #e4eaef;
        --ambient-l: 80%;
        --ambient-c: .13;
        --ambient-a: .85;
        --fill: linear-gradient(145deg, rgb(255 255 255 / .55), rgb(255 255 255 / .12) 42%, rgb(255 255 255 / .34));
        --veil: linear-gradient(118deg, rgb(255 255 255 / .55), transparent 34%), linear-gradient(rgb(255 255 255 / .1), rgb(255 255 255 / .42) 66%);
        --rim: linear-gradient(140deg, #fff, rgb(255 255 255 / .35) 28%, rgb(255 255 255 / .12) 52%, rgb(255 255 255 / .45) 74%, #fff);
        --edge: rgb(20 40 60 / .3);
        --lens: rgb(255 255 255 / .7);
        --drop: rgb(20 40 60 / .42);
        --spark: rgb(255 255 255 / .95);
        --smoke: linear-gradient(160deg, rgb(20 34 50 / .8), rgb(8 14 22 / .94));
        --round: ui-rounded, "SF Pro Rounded", -apple-system, sans-serif;
        --mono: ui-monospace, "SF Mono", Menlo, monospace;
        --spring: cubic-bezier(.3, 1.5, .5, 1);
        transition: --ambient-1 1.2s, --ambient-2 1.2s, --ambient-3 1.2s;
      }
      @media (prefers-color-scheme: dark) {
        :root {
          --text: #fff;
          --muted: rgb(255 255 255 / .68);
          --base: #0a0e12;
          --ambient-l: 45%;
          --ambient-c: .12;
          --ambient-a: .75;
          --fill: linear-gradient(145deg, rgb(255 255 255 / .2), rgb(255 255 255 / .06) 45%, rgb(255 255 255 / .12));
          --veil: linear-gradient(118deg, rgb(255 255 255 / .2), transparent 34%), linear-gradient(rgb(0 0 0 / .05), rgb(0 0 0 / .4) 66%);
          --rim: linear-gradient(140deg, rgb(255 255 255 / .85), rgb(255 255 255 / .2) 28%, rgb(255 255 255 / .06) 52%, rgb(255 255 255 / .2) 74%, rgb(255 255 255 / .6));
          --edge: rgb(0 0 0 / .4);
          --lens: rgb(255 255 255 / .2);
          --drop: rgb(0 0 0 / .6);
          --smoke: linear-gradient(160deg, rgb(255 255 255 / .07), rgb(0 0 0 / .3)), rgb(0 0 0 / .45);
        }
      }

      * { box-sizing: border-box; }
      [hidden] { display: none !important; }
      body {
        margin: 0;
        color: var(--text);
        background: var(--base);
        font: 14px/20px -apple-system, BlinkMacSystemFont, sans-serif;
        -webkit-font-smoothing: antialiased;
        cursor: default;
        user-select: none;
      }
      body::before {
        content: "";
        position: fixed;
        inset: 0;
        z-index: -1;
        background:
          radial-gradient(58vw 62vh at 8% 4%, oklch(from var(--ambient-1) var(--ambient-l) var(--ambient-c) h / var(--ambient-a)), transparent),
          radial-gradient(52vw 70vh at 98% 30%, oklch(from var(--ambient-2) var(--ambient-l) var(--ambient-c) h / var(--ambient-a)), transparent),
          radial-gradient(64vw 56vh at 38% 106%, oklch(from var(--ambient-3) var(--ambient-l) var(--ambient-c) h / var(--ambient-a)), transparent);
      }
      main { max-width: 1240px; margin: 0 auto; padding: 28px 36px 56px; }
      button, input { font: inherit; color: inherit; border: 0; background: none; }
      svg { display: block; fill: none; stroke: currentColor; stroke-width: 2.25; stroke-linecap: round; stroke-linejoin: round; }

      .glass {
        position: relative;
        background: var(--fill);
        box-shadow:
          inset 0 0 14px -2px var(--lens),
          inset 0 -8px 16px -10px var(--lens),
          0 0 0 .5px var(--edge),
          0 2px 5px -1px var(--drop),
          0 22px 36px -20px var(--drop);
      }
      .glass::after {
        content: "";
        position: absolute;
        inset: 0;
        z-index: 3;
        padding: 1.5px;
        border-radius: inherit;
        pointer-events: none;
        background: radial-gradient(150px at var(--light-x, 50%) var(--light-y, -200px), var(--spark), transparent), var(--rim);
        -webkit-mask: linear-gradient(#000 0 0) content-box exclude, linear-gradient(#000 0 0);
        mask: linear-gradient(#000 0 0) content-box exclude, linear-gradient(#000 0 0);
      }

      form { position: sticky; top: 36px; z-index: 5; display: flex; gap: 10px; margin: 12px 0 28px; }
      form .glass { border-radius: 28px; -webkit-backdrop-filter: blur(16px) saturate(1.9); backdrop-filter: blur(16px) saturate(1.9); }
      .field { flex: 1; min-width: 0; transition: box-shadow .2s; }
      input { display: block; width: 100%; height: 56px; padding: 0 26px; font: 600 20px/56px var(--round); outline: 0; user-select: text; }
      input::placeholder { color: var(--muted); opacity: 1; }
      form button { flex: none; display: grid; place-items: center; width: 56px; height: 56px; transition: transform .35s var(--spring); }
      form button:hover { transform: scale(1.06); }
      form button:active { transform: scale(.92); }
      form button:focus-visible { outline: 3px solid var(--text); outline-offset: 3px; }
      form svg { width: 20px; height: 20px; }
      form #open {
        color: #fff;
        background: linear-gradient(145deg, rgb(95 185 255 / .95), rgb(0 110 240 / .85) 55%, rgb(60 160 255 / .92));
        animation: pop .35s var(--spring);
      }
      .busy #refresh svg { animation: spin 1s linear infinite; }

      #grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(310px, 1fr)); gap: 24px 22px; }
      .card {
        min-width: 0;
        padding: 10px 10px 18px;
        border-radius: 36px;
        color: inherit;
        text-decoration: none;
        cursor: pointer;
        transition: opacity .2s, transform .45s var(--spring);
        animation: rise .5s var(--spring) backwards;
        -webkit-user-drag: none;
      }
      .card:hover, .card.target { transform: translateY(-6px) scale(1.012); }
      .card:active { transform: scale(.98); }
      .card:focus-visible { outline: 3px solid var(--text); outline-offset: 4px; }
      .card.gone { opacity: 0; transform: scale(.94); }

      .aura { position: absolute; inset: 0; overflow: hidden; border-radius: inherit; }
      /* Blurred at a quarter of the size and scaled up, which costs a sixteenth of the layer memory. */
      .aura::before {
        content: "";
        position: absolute;
        inset: 37.5%;
        background: var(--shot) top / cover;
        filter: blur(7px) saturate(2.2);
        transform: scale(5);
        transform-origin: 50% 50%;
        opacity: .6;
      }
      .aura::after { content: ""; position: absolute; inset: 0; background: var(--veil); }

      .preview {
        position: relative;
        aspect-ratio: 16 / 10;
        overflow: hidden;
        border-radius: 26px;
        background: var(--smoke);
        box-shadow: 0 0 0 .5px var(--edge), 0 8px 18px -8px var(--drop);
      }
      .preview::after {
        content: "";
        position: absolute;
        inset: 0;
        z-index: 2;
        border-radius: inherit;
        background: radial-gradient(260px at var(--light-x, 50%) var(--light-y, -400px), rgb(255 255 255 / .2), transparent);
        box-shadow: inset 0 1.5px 1px -.5px rgb(255 255 255 / .75), inset 0 -1px 1px -.5px rgb(255 255 255 / .4), inset 0 0 0 .5px rgb(255 255 255 / .3);
      }
      .shot { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: top; animation: focus .6s ease-out; }
      .ghost { position: absolute; inset: 0; display: grid; place-content: center; color: rgb(255 255 255 / .8); font-weight: 600; }
      .loading .ghost { background: linear-gradient(105deg, transparent 35%, rgb(255 255 255 / .22) 50%, transparent 65%) 100% 0 / 300% 100%; animation: sweep 1.5s ease-in-out infinite; }

      .response { position: absolute; inset: 0; padding: 18px 20px; font: 12px/19px var(--mono); color: #fff; }
      .response div { display: flex; justify-content: space-between; gap: 12px; margin-bottom: 10px; }
      .response strong { font-weight: 700; color: #7ff0a4; white-space: nowrap; }
      .error .response strong { color: #ffc66b; }
      .response span { opacity: .65; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
      .response pre { height: calc(100% - 29px); margin: 0; overflow: hidden; font: inherit; white-space: pre-wrap; overflow-wrap: anywhere; -webkit-mask: linear-gradient(#000 55%, transparent); }

      .info { position: relative; padding: 13px 12px 0; }
      .port { font: 750 38px/42px var(--round); font-variant-numeric: tabular-nums; letter-spacing: -.02em; }
      .icon { position: absolute; top: 17px; right: 12px; width: 34px; height: 34px; }
      .icon img { display: block; width: 100%; height: 100%; object-fit: contain; border-radius: 9px; animation: pop .4s var(--spring); }
      .title { font-size: 15px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
      .meta { display: flex; gap: 5px; font-size: 13px; font-weight: 500; color: var(--muted); white-space: nowrap; }
      .process { overflow: hidden; text-overflow: ellipsis; }
      .meta span + span:not(:empty)::before { content: "· "; }

      #notice { padding: 0 26px; font: 600 17px/26px var(--round); color: var(--muted); }

      @keyframes spin { to { transform: rotate(1turn); } }
      @keyframes rise { from { opacity: 0; transform: translateY(22px) scale(.95); } }
      @keyframes pop { from { opacity: 0; transform: scale(.4); } }
      @keyframes focus { from { opacity: 0; filter: blur(16px); transform: scale(1.08); } }
      @keyframes sweep { to { background-position: 0 0; } }
      @media (prefers-reduced-motion: reduce) {
        *, ::before { animation-duration: .01ms !important; animation-iteration-count: 1 !important; transition: none !important; }
      }
      @media (prefers-reduced-transparency: reduce) {
        .glass, form .glass { background: var(--base); -webkit-backdrop-filter: none; backdrop-filter: none; }
        .aura { display: none; }
      }
    </style>
    </head>
    <body>
    <main class="busy">
      <form>
        <div class="field glass"><input type="text" aria-label="Filter servers or open an address" placeholder="Port, name or URL" autofocus autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"></div>
        <button id="open" class="glass" type="submit" title="Open" aria-label="Open" hidden>
          <svg viewBox="0 0 20 20"><path d="M4 10h12M11 5l5 5-5 5"/></svg>
        </button>
        <button id="refresh" class="glass" type="button" title="Refresh" aria-label="Refresh">
          <svg viewBox="0 0 20 20"><path d="M16.5 10a6.5 6.5 0 1 1-1.9-4.6L16.5 7.2M16.5 3v4.2h-4.2"/></svg>
        </button>
      </form>
      <div id="grid"></div>
      <div id="notice" role="status" hidden></div>
    </main>

    <template id="card">
      <a class="card glass loading">
        <div class="aura"></div>
        <div class="preview"><div class="ghost"></div></div>
        <div class="info">
          <div class="port"></div>
          <div class="icon"></div>
          <div class="title"></div>
          <div class="meta"><span class="process"></span><span class="scheme"></span><span class="status"></span></div>
        </div>
      </a>
    </template>

    <script>
      const post = (name, body) => {
        if (window.webkit?.messageHandlers?.[name]) {
          window.webkit.messageHandlers[name].postMessage(body);
          return;
        }
        fetch(`porthole://start/action/${name}`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ value: body })
        }).catch(() => {});
      };

      const element = (tag, className, text = '') =>
        Object.assign(document.createElement(tag), { className, textContent: text });

      const formatted = (body) => {
        try {
          return JSON.stringify(JSON.parse(body), null, 2);
        } catch {
          return body;
        }
      };

      class Card {
        tint = '';
        #find = (selector) => this.root.querySelector(selector);

        constructor(server) {
          this.root = document.getElementById('card').content.firstElementChild.cloneNode(true);
          this.port = server.port;
          this.update(server);
        }

        update({ port, scheme, title, process, status, response }) {
          this.process = process;
          this.root.href = `${scheme}://localhost:${port}`;
          this.root.classList.toggle('error', status >= 400);
          this.root.classList.remove('gone');
          this.#find('.port').textContent = port;
          this.#find('.process').textContent = process;
          this.#find('.scheme').textContent = scheme;
          this.#find('.status').textContent = [status].filter((code) => code !== 200).join();
          this.#setTitle(title || this.title);
          if (response) this.#showResponse(status, response);
        }

        #setTitle(title) {
          this.title = title;
          this.#find('.title').textContent = title || `localhost:${this.port}`;
          this.root.setAttribute('aria-label', `${title || 'Untitled'}, port ${this.port}, ${this.process}`);
        }

        #present(node) {
          this.root.classList.remove('loading');
          const previous = [...this.root.querySelectorAll('.shot, .response')];
          this.#find('.preview').append(node);
          setTimeout(() => previous.forEach((old) => old.remove()), 500);
        }

        #presentShot(image) {
          this.root.style.setProperty('--shot', `url("${image.src}")`);
          this.#present(image);
        }

        #showResponse(status, { reason, type, body }) {
          const node = element('div', 'response');
          const head = element('div', '');
          head.append(element('strong', '', `${status} ${reason}`), element('span', '', type));
          node.append(head, element('pre', '', formatted(body)));
          this.root.querySelectorAll('.response').forEach((old) => old.remove());
          this.#present(node);
        }

        async showPreview({ url, icon, title, tint }) {
          this.tint = tint;
          if (title) this.#setTitle(title);
          if (icon) this.#showIcon(icon);
          if (this.#find('.shot')?.src === url) return;
          const image = Object.assign(new Image(), { className: 'shot', alt: '', draggable: false, src: url });
          await image.decode().then(() => this.#presentShot(image), () => this.showUnavailable('No preview'));
        }

        showUnavailable(reason) {
          this.root.style.removeProperty('--shot');
          this.root.classList.remove('loading');
          this.root.querySelectorAll('.shot, .response').forEach((old) => old.remove());
          this.#find('.ghost').textContent = reason;
        }

        #showIcon(src) {
          const image = Object.assign(new Image(), { alt: '', draggable: false });
          image.onload = () => this.#find('.icon').replaceChildren(image);
          image.src = src;
        }

        matches(query) {
          return `${this.port} ${this.title} ${this.process}`.toLowerCase().includes(query);
        }

        remove() {
          this.root.classList.add('gone');
          setTimeout(() => this.root.classList.contains('gone') && this.root.remove(), 200);
        }
      }

      class StartPage {
        #cards = new Map();
        #seen = new Set();
        #scanning = true;
        #capturing = 0;
        #main = document.querySelector('main');
        #input = document.querySelector('input');
        #grid = document.getElementById('grid');
        #notice = document.getElementById('notice');

        constructor() {
          document.querySelector('form').addEventListener('submit', (event) => {
            event.preventDefault();
            this.#open(this.#input.value.trim());
          });
          this.#input.addEventListener('input', () => this.#render());
          document.getElementById('refresh').addEventListener('click', () => this.scan(true));
          document.addEventListener('keydown', (event) => this.#navigate(event));
          document.addEventListener('pointermove', (event) => this.#light(event));
          matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => this.scan(false));
        }

        #light({ target, clientX, clientY }) {
          const glass = target.closest('.glass');
          if (!glass) return;
          const { left, top } = glass.getBoundingClientRect();
          glass.style.setProperty('--light-x', `${clientX - left}px`);
          glass.style.setProperty('--light-y', `${clientY - top}px`);
        }

        #illuminate() {
          const tints = new Set(this.#sorted().map(({ tint }) => tint).filter(Boolean));
          [...tints].slice(0, 3).forEach((tint, index) => {
            document.documentElement.style.setProperty(`--ambient-${index + 1}`, tint);
          });
        }

        scan(force) {
          this.#seen.clear();
          this.#scanning = true;
          this.#capturing = 0;
          this.#render();
          post('scan', force);
        }

        server(server) {
          this.#seen.add(server.port);
          this.#capturing += Number(!server.response);
          const known = this.#cards.get(server.port);
          if (known) {
            known.update(server);
          } else {
            const card = new Card(server);
            const next = this.#sorted().find(({ port }) => port > server.port);
            this.#cards.set(server.port, card);
            this.#grid.insertBefore(card.root, next?.root ?? null);
          }
          this.#render();
        }

        cached({ port, ...preview }) {
          this.#cards.get(port)?.showPreview(preview);
        }

        preview({ port, ...preview }) {
          this.#capturing -= 1;
          this.#cards.get(port)?.showPreview(preview);
          this.#render();
        }

        unavailable({ port, reason }) {
          this.#capturing -= 1;
          this.#cards.get(port)?.showUnavailable(reason);
          this.#render();
        }

        finish() {
          this.#scanning = false;
          this.#sorted().filter(({ port }) => !this.#seen.has(port)).forEach((card) => {
            this.#cards.delete(card.port);
            card.remove();
          });
          this.#render();
        }

        #sorted() {
          return [...this.#cards.values()].sort((a, b) => a.port - b.port);
        }

        #visible() {
          return this.#sorted().filter(({ root }) => !root.hidden);
        }

        #open(value) {
          if (!value) return;
          const exact = this.#cards.get(Number(value));
          const isAddress = /[.:/]|^\d+$|^localhost$/i.test(value);
          const [first] = this.#visible();
          if (exact) return post('navigate', exact.root.href);
          if (!isAddress && first) return post('navigate', first.root.href);
          post('navigate', value);
        }

        #navigate(event) {
          if (event.metaKey || event.ctrlKey || event.altKey || event.isComposing) return;
          if (event.key === 'Escape') {
            this.#input.value = '';
            this.#input.focus();
            this.#render();
            return;
          }
          const cards = this.#visible().map(({ root }) => root);
          const index = cards.indexOf(document.activeElement);
          const columns = getComputedStyle(this.#grid).gridTemplateColumns.split(' ').length;
          if (index < 0) {
            if (event.key !== 'ArrowDown' || document.activeElement !== this.#input) return;
            event.preventDefault();
            cards[0]?.focus();
            return;
          }
          const step = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -columns, ArrowDown: columns }[event.key];
          if (!step) return;
          event.preventDefault();
          if (event.key === 'ArrowUp' && index < columns) return this.#input.focus();
          cards[index + step]?.focus();
        }

        #render() {
          const query = this.#input.value.trim().toLowerCase();
          this.#cards.forEach((card) => { card.root.hidden = !card.matches(query); });
          const visible = this.#visible();
          this.#cards.forEach((card) => card.root.classList.toggle('target', Boolean(query) && card === visible[0]));
          this.#main.classList.toggle('busy', this.#scanning || this.#capturing > 0);
          document.getElementById('open').hidden = !query;
          this.#illuminate();
          this.#notice.hidden = visible.length > 0;
          this.#notice.textContent = this.#message(query);
        }

        #message(query) {
          if (query && this.#cards.size > 0) return 'Nothing running by that name. Press Return to open it as an address.';
          if (this.#scanning) return 'Looking for local servers…';
          return 'Nothing is running. Start a dev server, then refresh.';
        }
      }

      window.startPage = new StartPage();
      addEventListener('pageshow', () => {
        const [entry] = performance.getEntriesByType('navigation');
        startPage.scan(entry?.type === 'reload');
      });
    </script>
    </body>
    </html>
    """#
}

final class StartPageSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let url = urlSchemeTask.request.url ?? StartPage.url
        guard url.path.hasPrefix("/preview/") else {
            respond(to: urlSchemeTask, url: url, mimeType: "text/html", data: Data(StartPage.html.utf8))
            return
        }
        guard let jpeg = PreviewRenderer.shared.jpeg(id: url.lastPathComponent) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        respond(to: urlSchemeTask, url: url, mimeType: "image/jpeg", data: jpeg)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func respond(to task: WKURLSchemeTask, url: URL, mimeType: String, data: Data) {
        task.didReceive(URLResponse(
            url: url,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: "utf-8"
        ))
        task.didReceive(data)
        task.didFinish()
    }
}
