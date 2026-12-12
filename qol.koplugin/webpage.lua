-- The page served at "/" by the QoL drop server. Plain HTML + JS, no
-- external resources, so it works on a network without internet.
return [==[<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>QoL by Vai</title>
<link rel="icon" type="image/svg+xml" href="/favicon.svg">
<style>
  :root { --bg:#f6f4ef; --card:#fff; --ink:#1d1d1b; --muted:#6b6b66; --line:#e3e0d8; --accent:#2f5d50; --bad:#a33; }
  @media (prefers-color-scheme: dark) {
    :root { --bg:#16171a; --card:#1f2024; --ink:#ececea; --muted:#9a9a95; --line:#2e3036; --accent:#7fb8a4; --bad:#e07a7a; }
  }
  * { box-sizing: border-box; }
  body { margin:0; font:16px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif; background:var(--bg); color:var(--ink); }
  main { max-width: 760px; margin: 0 auto; padding: 32px 20px 60px; }
  h1 { font-size: 26px; margin: 0 0 4px; letter-spacing: -0.01em; }
  .sub { color: var(--muted); margin: 0 0 24px; }
  .card { background: var(--card); border: 1px solid var(--line); border-radius: 12px; padding: 20px; margin-bottom: 18px; }
  input[type=text], input[type=password], input[type=search] {
    font: inherit; padding: 10px 12px; border: 1px solid var(--line); border-radius: 8px; background: var(--bg); color: var(--ink);
  }
  #pin { font-size: 28px; letter-spacing: 0.4em; width: 7.5em; text-align: center; }
  button { font: inherit; padding: 10px 16px; border-radius: 8px; border: 1px solid var(--accent); background: var(--accent); color: var(--card); cursor: pointer; }
  button.ghost { background: transparent; color: var(--ink); border-color: var(--line); }
  button.danger { background: transparent; color: var(--bad); border-color: transparent; padding: 6px 10px; }
  button:disabled { opacity: .5; cursor: default; }
  #drop { border: 2px dashed var(--line); border-radius: 12px; padding: 34px 16px; text-align: center; color: var(--muted); cursor: pointer; transition: border-color .15s, background .15s; }
  #drop.over { border-color: var(--accent); background: color-mix(in srgb, var(--accent) 8%, transparent); color: var(--ink); }
  #drop strong { color: var(--ink); }
  .row { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
  .grow { flex: 1; min-width: 0; }
  #filter { min-width: 170px; } /* on phones the checkbox wraps below instead of squashing this */
  .err { color: var(--bad); min-height: 1.4em; margin: 8px 0 0; }
  ul { list-style: none; margin: 0; padding: 0; }
  li { display: flex; align-items: center; gap: 10px; padding: 9px 0; border-top: 1px solid var(--line); }
  li:first-child { border-top: 0; }
  .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .meta { color: var(--muted); font-size: 13px; }
  .bar { height: 4px; background: var(--line); border-radius: 2px; overflow: hidden; margin-top: 4px; }
  .bar > i { display: block; height: 100%; width: 0; background: var(--accent); transition: width .2s; }
  .hidden { display: none !important; }
  .brand { display: flex; align-items: center; gap: 10px; }
  .brand .mark { flex: none; color: var(--ink); }
  .brand small { font-size: 15px; font-weight: 600; color: var(--muted); letter-spacing: .04em; text-transform: uppercase; }
  .tag { display: inline-block; min-width: 1.2em; font-weight: 700; }
  .tag.added { color: var(--accent); }
  .tag.deleted { color: var(--bad); }
  select { font: inherit; padding: 9px 10px; border: 1px solid var(--line); border-radius: 8px; background: var(--bg); color: var(--ink); }
  #shots, #walls { display: grid; grid-template-columns: repeat(auto-fill, minmax(140px, 1fr)); gap: 14px; margin-top: 12px; }
  .shot { display: flex; flex-direction: column; gap: 6px; min-width: 0; }
  .shot a.thumb { display: block; aspect-ratio: 3 / 4; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; background: var(--bg); }
  .shot img { width: 100%; height: 100%; object-fit: contain; display: block; }
  .shot .acts { display: flex; gap: 4px; align-items: center; }
  .shot .acts a { color: var(--accent); font-size: 14px; text-decoration: none; padding: 6px 10px 6px 0; }
  .shot .acts button.danger { margin-left: auto; font-size: 14px; }
  #shotMsg { min-height: 1.4em; margin: 10px 0 0; }
  a.btn { display: inline-block; text-decoration: none; background: var(--ink); color: var(--bg); padding: 9px 14px; border-radius: 8px; font-weight: 600; }
  .notice { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; margin-top: 10px; padding: 10px 12px; border: 1px solid var(--line); border-radius: 8px; }
  .notice.hidden { display: none; }
  .notice > span { flex: 1 1 200px; }
  .fsec { margin-top: 14px; }
  .fsec h3 { font-size: 13px; text-transform: uppercase; letter-spacing: .04em; color: var(--muted, #777); margin: 0 0 6px; font-weight: 600; }
  .frow { display: flex; gap: 8px; align-items: baseline; padding: 6px 0; border-top: 1px solid var(--line); min-width: 0; }
  .frow .fname { font-weight: 600; flex: 0 1 auto; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .frow .facts { margin-left: auto; display: flex; gap: 10px; align-items: baseline; flex: 0 0 auto; }
  .frow .facts a { color: var(--accent); text-decoration: none; font-size: 14px; }
  .frow .fstyles { flex: 1 1 auto; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  details.fsec summary { cursor: pointer; font-size: 13px; text-transform: uppercase; letter-spacing: .04em; color: var(--muted, #777); font-weight: 600; }
  #fontQueue li { display: flex; gap: 6px; padding: 4px 0; min-width: 0; }
  #fontQueue li .trunc { flex: 0 0 auto; max-width: 45%; }
  .tabs { display: flex; gap: 0; margin-top: 12px; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }
  .tabs button { flex: 1 1 0; border: 0; border-radius: 0; background: transparent; color: var(--ink); padding: 8px 6px; font-weight: 600; }
  .tabs button[aria-selected="true"] { background: var(--ink); color: var(--bg); }
  .tabs button[aria-selected="true"] .meta { color: var(--bg); opacity: .75; }
  .wset { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 8px 12px; margin: 12px 0 6px; }
  .wset label { display: flex; flex-direction: column; gap: 4px; font-size: 14px; color: var(--muted); }
  .wset select { width: 100%; }
  .shot .acts { flex-wrap: wrap; row-gap: 6px; }
  .shot .order { display: flex; gap: 4px; }
  #wallMsg { overflow-wrap: anywhere; }
  .shot .order button { padding: 2px 8px; font-size: 14px; }
  .modal { position: fixed; inset: 0; background: rgba(0,0,0,.55); display: flex; align-items: center; justify-content: center; padding: 12px; z-index: 10; }
  .modal.hidden { display: none; }
  .modal-box { background: var(--card); color: var(--ink); border-radius: 12px; padding: 16px; width: min(420px, 100%); max-height: 100%; overflow: auto; }
  #cropStage { display: flex; justify-content: center; background: repeating-conic-gradient(var(--line) 0% 25%, transparent 0% 50%) 50% / 16px 16px; border-radius: 8px; padding: 8px; }
  #cropCanvas { display: block; width: 100%; max-width: 300px; height: auto; border: 1px solid var(--ink); touch-action: none; cursor: grab; background: #fff; }
  #cropCanvas.gray { filter: grayscale(1); }
  .card-head { cursor: pointer; user-select: none; }
  .card-head .chev { width: 18px; height: 18px; flex: 0 0 18px; transition: transform .15s; color: var(--muted); }
  .card.collapsed .card-head .chev { transform: rotate(-90deg); }
  .card.collapsed > :not(.card-head) { display: none !important; }
  .card.collapsed > .card-head { margin-bottom: 0 !important; }
  .trunc { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  #wallQueue li { display: flex; gap: 6px; padding: 4px 0; min-width: 0; }
  #wallQueue li .trunc { flex: 0 0 auto; max-width: 45%; }
  label.check { color: var(--muted); font-size: 14px; display: flex; gap: 6px; align-items: center; }
</style>
</head>
<body>
<main>
  <h1 class="brand"><svg class="mark" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 408.000000 408.000000" width="34" height="34" aria-hidden="true">
<g transform="translate(0.000000,408.000000) scale(0.100000,-0.100000)"
fill="currentColor" stroke="none">
<path d="M1025 3689 c-433 -55 -772 -386 -850 -829 -19 -111 -19 -338 0 -460
86 -530 547 -1121 1330 -1705 153 -114 394 -279 452 -308 42 -22 144 -22 186
0 60 31 330 216 476 326 777 586 1217 1156 1306 1695 26 152 17 401 -18 534
-78 295 -269 532 -531 658 -265 127 -619 129 -901 5 -128 -57 -286 -181 -388
-304 l-37 -45 -37 45 c-247 298 -600 437 -988 388z m310 -324 c224 -58 417
-221 546 -459 22 -42 52 -85 65 -95 35 -27 125 -37 172 -19 39 14 46 25 126
163 163 282 482 464 748 425 248 -36 449 -182 558 -405 171 -351 63 -767 -326
-1255 -96 -120 -384 -405 -546 -539 -138 -114 -425 -333 -481 -366 l-30 -18 6
194 c6 206 23 318 73 469 l25 76 116 12 c308 33 517 170 643 422 84 168 120
347 120 601 0 170 0 170 -26 196 -26 26 -27 26 -133 19 -225 -13 -490 -97
-653 -207 -81 -54 -184 -160 -226 -231 -97 -164 -127 -415 -75 -623 16 -63 17
-74 3 -112 -8 -24 -17 -43 -20 -43 -16 0 -40 76 -49 156 -23 194 -98 329 -234
425 -89 62 -188 103 -314 128 -136 28 -212 28 -248 -1 l-28 -22 6 -105 c10
-197 88 -393 203 -507 94 -95 219 -148 397 -170 l49 -6 48 -101 c76 -163 85
-205 82 -397 -2 -90 -5 -166 -7 -168 -4 -4 -196 134 -320 231 -282 221 -579
502 -735 697 -325 407 -458 786 -380 1085 66 255 235 444 471 530 132 47 244
53 374 20z m1584 -903 c-22 -218 -96 -401 -208 -513 -43 -43 -91 -79 -136
-102 -70 -35 -175 -71 -183 -63 -13 13 150 237 250 343 63 67 68 75 68 117 0
79 -62 109 -145 70 -47 -22 -187 -155 -258 -244 l-60 -75 7 45 c3 25 24 82 46
127 85 174 252 285 533 357 50 13 92 23 93 22 1 0 -3 -38 -7 -84z"/>
</g>
</svg><span>QoL <small>by Vai</small></span></h1>
  <p class="sub" id="device">Send books to your reader over Wi-Fi.</p>

  <section class="card" id="login">
    <p style="margin-top:0">Enter the 4-digit PIN shown on your reader.</p>
    <form id="loginForm" class="row">
      <input id="pin" type="password" inputmode="numeric" autocomplete="one-time-code" maxlength="4" pattern="[0-9]{4}" autofocus>
      <button type="submit">Connect</button>
    </form>
    <p class="err" id="loginErr"></p>
  </section>

  <div id="app" class="hidden">
    <section class="card" data-key="send" data-open="1">
      <div class="row card-head"><strong class="grow">Send books</strong></div>
      <div id="drop">
        <strong>Drop books here</strong><br>or click to choose files
        <div class="meta" style="margin-top:6px">EPUB, PDF, CBZ, MOBI, FB2, DJVU, TXT…</div>
      </div>
      <input id="file" type="file" multiple class="hidden">
      <div class="row" style="margin-top:12px">
        <span class="meta">Save into folder:</span>
        <input id="folder" type="text" class="grow" placeholder="(top folder)">
      </div>
      <ul id="queue" style="margin-top:12px"></ul>
    </section>

    <section class="card" data-key="books" data-open="1">
      <div class="row card-head" style="margin-bottom:10px">
        <strong class="grow">On this device</strong>
        <span class="meta" id="free"></span>
      </div>
      <div class="row" style="margin-bottom:8px">
        <input id="filter" type="search" class="grow" placeholder="Filter">
        <label class="check"><input type="checkbox" id="sidecar"> also delete progress &amp; highlights</label>
      </div>
      <ul id="books"></ul>
      <p class="meta" id="empty"></p>
    </section>

    <section class="card" data-key="shots">
      <div class="row card-head">
        <strong class="grow">Screenshots</strong>
        <span class="meta" id="shotCount"></span>
        <button id="shotRefresh" class="ghost" type="button" style="padding:6px 12px">Refresh</button>
      </div>
      <div class="row" style="margin-top:10px" id="shootRow">
        <button id="shoot" type="button">Take screenshot</button>
        <select id="delay" aria-label="When">
          <option value="0">now</option>
          <option value="3">in 3 s</option>
          <option value="5">in 5 s</option>
          <option value="10">in 10 s</option>
        </select>
      </div>
      <p class="meta" id="shotMsg">Captures whatever is on the reader's screen. Close the Wi-Fi drop window first, or pick a delay.</p>
      <div id="shots"></div>
    </section>

    <section class="card hidden" id="fontCard" data-key="fonts">
      <div class="row card-head">
        <strong class="grow">Fonts</strong>
        <span class="meta" id="fontCount"></span>
      </div>
      <div class="row" style="margin-top:10px">
        <a class="btn" id="googleFonts" href="https://fonts.google.com/" target="_blank" rel="noopener noreferrer">Get fonts from Google Fonts</a>
        <button id="fontAdd" type="button" class="ghost">Add fonts or a zip</button>
      </div>
      <p class="meta" style="margin:8px 0 0">On Google Fonts: pick a font, tap <b>Get font</b>, then <b>Download all</b>. Add that zip here; it works offline too, with any .ttf, .otf or font zip you have.</p>
      <label class="check" style="margin-top:8px"><input type="checkbox" id="fontAll"> keep all weights from zips (Light, Medium, Black…), not just Regular, Italic, Bold and Bold Italic</label>
      <input id="fontFile" type="file" multiple class="hidden" accept=".ttf,.otf,.ttc,.zip,font/ttf,font/otf,application/zip">
      <ul id="fontQueue" style="margin-top:10px"></ul>
      <div class="notice hidden" id="fontRestart">
        <span class="grow">New or removed fonts show up after KOReader restarts.</span>
        <button id="fontRestartBtn" type="button">Restart KOReader</button>
      </div>
      <div id="fontLists"></div>
      <p class="meta" id="fontFolder" style="margin:12px 0 0; overflow-wrap:anywhere"></p>
    </section>

    <section class="card hidden" id="wallCard" data-key="sleep">
      <div class="row card-head">
        <strong class="grow">Sleep screen</strong>
        <span class="meta" id="wallCount"></span>
      </div>
      <div class="tabs hidden" id="wallTabs" role="tablist" aria-label="Which images">
        <button type="button" role="tab" data-set="sleep">Sleep screen <span class="meta"></span></button>
        <button type="button" role="tab" data-set="wall"><span class="wlabel">Wallpapers</span> <span class="meta"></span></button>
      </div>
      <p class="meta" id="wallMsg" style="margin:10px 0 0"></p>
      <div class="row hidden" style="margin-top:10px" id="wallSetup">
        <button id="wallMake" type="button" class="hidden">Create a sleep screen folder</button>
        <button id="wallOn" type="button" class="hidden">Show these on the sleep screen</button>
      </div>
      <div class="row hidden" style="margin-top:10px" id="wallAddRow">
        <button id="wallAdd" type="button">Add images</button>
        <span class="meta" id="wallHint"></span>
      </div>
      <div id="wallSettings" class="hidden">
        <div id="wsKo">
        <div class="wset">
          <label>Background <select id="wsBackground"><option value="black">Black</option><option value="white">White</option><option value="none">None</option></select></label>
          <label>Image <select id="wsFit"><option value="fit">Fit to screen</option><option value="stretch">Stretch to fill</option><option value="crop">Crop to fill</option></select></label>
          <label>Order <select id="wsOrder"><option value="random">Random</option><option value="order">In order, by name</option></select></label>
        </div>
        <label class="check"><input type="checkbox" id="wsRotate"> rotate images for the best fit</label>
        </div>
        <div class="row" style="margin-top:6px; flex-wrap:wrap">
          <label class="check grow" style="margin:0"><input type="checkbox" id="wsNumbered"> number new images (001, 002…)</label>
          <label id="wsPrefixRow" class="hidden" style="display:flex;align-items:center;gap:6px;font-size:14px;color:var(--muted)">prefix
            <input type="text" id="wsPrefix" maxlength="20" placeholder="none, e.g. wall_" style="width:9em" autocomplete="off" spellcheck="false"></label>
          <button type="button" class="ghost" id="wsRenumber" style="padding:6px 12px">Renumber all</button>
        </div>
        <p class="meta" id="wsHint" style="margin:6px 0 0"></p>
      </div>
      <input id="wallFile" type="file" multiple class="hidden" accept="image/png,image/jpeg,image/gif,image/webp,image/svg+xml,image/tiff,.png,.jpg,.jpeg,.gif,.webp,.svg,.tif,.tiff">
      <ul id="wallQueue" style="margin-top:10px"></ul>
      <div id="walls"></div>
    </section>

    <section class="card hidden" id="updCard" data-key="update">
      <div class="row card-head">
        <strong class="grow">QoL by Vai <span id="qolVersion"></span></strong>
        <button id="updAdd" type="button" class="ghost" style="padding:6px 12px">Install an update zip</button>
      </div>
      <p class="meta" id="updMsg" style="margin:8px 0 0">For a QoL-by-Vai zip from the releases page. The reader also checks for updates itself (QoL tab → Updates).</p>
      <input id="updFile" type="file" class="hidden" accept=".zip,application/zip">
    </section>

    <section class="card" data-key="log">
      <div class="row card-head" style="margin-bottom:6px"><strong class="grow">Recent activity</strong><span class="meta">last 30</span></div>
      <ul id="log"></ul>
      <p class="meta" id="logEmpty"></p>
    </section>
  </div>
</main>
<div id="cropper" class="modal hidden" role="dialog" aria-modal="true" aria-labelledby="cropTitle">
  <div class="modal-box">
    <div class="row"><strong class="grow" id="cropTitle">Crop for the sleep screen</strong></div>
    <p class="meta trunc" id="cropName" style="margin:4px 0 10px"></p>
    <div id="cropStage"><canvas id="cropCanvas"></canvas></div>
    <div class="row" style="margin-top:10px">
      <span class="meta">Zoom</span>
      <input type="range" id="cropZoom" min="1" max="6" step="0.01" value="1" class="grow" aria-label="Zoom">
    </div>
    <div class="row" style="margin-top:8px; flex-wrap:wrap">
      <button type="button" class="ghost" id="cropFill">Fill screen</button>
      <button type="button" class="ghost" id="cropFit">Fit whole image</button>
      <button type="button" class="ghost" id="cropRotate">Rotate</button>
    </div>
    <label class="check" style="margin-top:8px"><input type="checkbox" id="cropGray" checked> grayscale, as the e-ink screen shows it (smaller file)</label>
    <p class="meta" id="cropInfo" style="margin:6px 0 0"></p>
    <div class="row" style="margin-top:12px; flex-wrap:wrap">
      <button type="button" class="ghost" id="cropSkip">Skip</button>
      <button type="button" class="ghost" id="cropOrig">Use as is</button>
      <button type="button" id="cropOk" style="margin-left:auto">Save</button>
    </div>
  </div>
</div>
<script>
const $ = (id) => document.getElementById(id);
const H = { "X-QoL": "1" };
let books = [];

function size(n) {
  if (n == null) return "";
  const u = ["B","KB","MB","GB"]; let i = 0;
  while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
  return (i ? n.toFixed(1) : n) + " " + u[i];
}
function el(tag, attrs, ...kids) {
  const e = document.createElement(tag);
  for (const k in attrs || {}) {
    if (k === "class") e.className = attrs[k];
    else if (k.startsWith("on")) e.addEventListener(k.slice(2), attrs[k]);
    else e.setAttribute(k, attrs[k]);
  }
  for (const c of kids) e.append(c);
  return e;
}
async function api(path, opts) {
  const r = await fetch(path, Object.assign({ credentials: "same-origin" }, opts || {}));
  if (r.status === 401) { showLogin(); throw new Error("signin"); }
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(data.error || ("HTTP " + r.status));
  return data;
}
function showLogin() { $("login").classList.remove("hidden"); $("app").classList.add("hidden"); }
function showApp() { $("login").classList.add("hidden"); $("app").classList.remove("hidden"); refresh(); }

$("loginForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("loginErr").textContent = "";
  const r = await fetch("/api/login", { method: "POST", headers: Object.assign({ "Content-Type": "application/x-www-form-urlencoded" }, H), body: "pin=" + encodeURIComponent($("pin").value) });
  const data = await r.json().catch(() => ({}));
  if (r.ok) showApp(); else { $("loginErr").textContent = data.error || "Could not connect"; $("pin").select(); }
});

async function refresh() {
  try {
    const st = await api("/api/status");
    $("device").textContent = "Connected to " + st.device + ".";
    $("free").textContent = st.free != null ? size(st.free) + " free" : "";
    books = (await api("/api/books")).books;
    render();
    renderLog((await api("/api/log")).log || []);
    await refreshShots();
    await refreshWalls();
    await refreshFonts();
    if (st.qol_version) { $("qolVersion").textContent = st.qol_version; $("updCard").classList.remove("hidden"); }
  } catch (e) { if (e.message !== "signin") console.error(e); }
}
function render() {
  const q = $("filter").value.toLowerCase();
  const list = $("books"); list.textContent = "";
  const shown = books.filter(b => b.path.toLowerCase().includes(q));
  for (const b of shown) {
    const slash = b.path.lastIndexOf("/");
    const name = b.path.slice(slash + 1), dir = slash >= 0 ? b.path.slice(0, slash) : "";
    list.append(el("li", {},
      el("div", { class: "grow" },
        el("div", { class: "name", title: b.path }, name),
        el("div", { class: "meta" }, (dir ? dir + " · " : "") + size(b.size))),
      el("button", { class: "danger", onclick: () => remove(b.path, name) }, "Delete")));
  }
  $("empty").textContent = books.length ? (shown.length ? "" : "No matches.") : "No books yet.";
}
function renderLog(log) {
  const list = $("log"); list.textContent = "";
  for (const e of log) {
    const where = e.folder ? e.folder + " · " : "";
    list.append(el("li", {},
      el("span", { class: "tag " + (e.event === "added" ? "added" : "deleted") }, e.event === "added" ? "+" : "\u2212"),
      el("div", { class: "grow" },
        el("div", { class: "name", title: e.name }, e.name),
        el("div", { class: "meta" }, where + (e.size != null ? size(e.size) + " · " : "") + (e.event === "added" ? "added " : "removed ") + e.when))));
  }
  $("logEmpty").textContent = log.length ? "" : "Nothing sent or removed yet.";
}
async function refreshShots() {
  const data = await api("/api/shots");
  $("shootRow").classList.toggle("hidden", !data.can_take);
  renderShots(data.shots || []);
}
function shotLabel(s) {
  const d = new Date(s.modified * 1000);
  const when = isNaN(d) ? "" : d.toLocaleString([], { month: "short", day: "numeric", hour: "2-digit", minute: "2-digit" });
  return [el("div", {}, when), el("div", {}, size(s.size) + (s.source === "Kindle" ? " · from Kindle" : ""))];
}
function renderShots(shots) {
  const grid = $("shots"); grid.textContent = "";
  $("shotCount").textContent = shots.length ? shots.length + (shots.length === 1 ? " picture" : " pictures") : "";
  for (const s of shots) {
    const src = "/api/shot?id=" + encodeURIComponent(s.id);
    grid.append(el("div", { class: "shot" },
      el("a", { class: "thumb", href: src, target: "_blank", rel: "noopener", title: s.name },
        el("img", { src: src, alt: s.name, loading: "lazy" })),
      el("div", { class: "meta", title: s.name }, ...shotLabel(s)),
      el("div", { class: "acts" },
        el("a", { href: src + "&download=1", download: s.name }, "Download"),
        el("button", { class: "danger", type: "button", onclick: () => removeShot(s) }, "Delete"))));
  }
  if (!shots.length) grid.append(el("p", { class: "meta", style: "grid-column: 1 / -1; margin: 0" }, "No screenshots yet."));
}
function shotMsg(text, bad) { $("shotMsg").textContent = text; $("shotMsg").style.color = bad ? "var(--bad)" : ""; }
const wait = (ms) => new Promise(r => setTimeout(r, ms));
$("shoot").addEventListener("click", async () => {
  const delay = parseInt($("delay").value, 10) || 0;
  $("shoot").disabled = true;
  try {
    const r = await api("/api/shot?delay=" + delay, { method: "POST", headers: H });
    if (r.pending) {
      for (let i = delay; i > 0; i--) { shotMsg("Capturing in " + i + "…"); await wait(1000); }
      shotMsg("Capturing…"); await wait(1200);
      await refreshShots();
      shotMsg("Done. The newest one is first.");
    } else {
      await refreshShots();
      shotMsg("Saved " + r.name);
    }
  } catch (e) { if (e.message !== "signin") shotMsg(e.message, true); }
  $("shoot").disabled = false;
});
$("shotRefresh").addEventListener("click", async () => {
  $("shotRefresh").disabled = true;
  try { await refreshShots(); shotMsg("Up to date."); } catch (e) { if (e.message !== "signin") shotMsg(e.message, true); }
  $("shotRefresh").disabled = false;
});
// New screenshots taken on the reader show up by themselves while this page
// is open, and when you come back to it.
setInterval(() => { if (!document.hidden && !$("app").classList.contains("hidden")) refreshShots().catch(() => {}); }, 15000);
document.addEventListener("visibilitychange", () => { if (!document.hidden && !$("app").classList.contains("hidden")) refresh(); });
// ---- Cards fold up to their title; what you open is remembered ----
const OPEN_KEY = "qol_open_cards";
function loadOpen() { try { return JSON.parse(localStorage.getItem(OPEN_KEY) || "null"); } catch (_) { return null; } }
function saveOpen(map) { try { localStorage.setItem(OPEN_KEY, JSON.stringify(map)); } catch (_) {} }
(function setupCards() {
  const saved = loadOpen() || {};
  for (const card of document.querySelectorAll("section.card[data-key]")) {
    const key = card.dataset.key, head = card.querySelector(".card-head");
    if (!head) continue;
    const chev = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    chev.setAttribute("viewBox", "0 0 24 24"); chev.setAttribute("class", "chev"); chev.setAttribute("aria-hidden", "true");
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("d", "M6 9l6 6 6-6"); path.setAttribute("fill", "none"); path.setAttribute("stroke", "currentColor");
    path.setAttribute("stroke-width", "2"); path.setAttribute("stroke-linecap", "round"); path.setAttribute("stroke-linejoin", "round");
    chev.append(path); head.prepend(chev);
    head.setAttribute("role", "button"); head.setAttribute("tabindex", "0");
    const open = key in saved ? saved[key] : card.dataset.open === "1";
    card.classList.toggle("collapsed", !open);
    head.setAttribute("aria-expanded", String(open));
    const toggle = (e) => {
      if (e.target.closest("button, a, input, select, label")) return; // buttons in the title still work
      const nowOpen = card.classList.toggle("collapsed") === false;
      head.setAttribute("aria-expanded", String(nowOpen));
      const m = loadOpen() || {}; m[key] = nowOpen; saveOpen(m);
    };
    head.addEventListener("click", toggle);
    head.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); toggle(e); } });
  }
})();

// ---- Fonts ----
async function refreshFonts() { renderFonts(await api("/api/fonts")); }
function fontDownloadHref(f) {
  const paths = f.paths || [];
  if (paths.length === 1) return "/api/font-file?path=" + encodeURIComponent(paths[0]);
  if (paths.length > 1) return "/api/font-family?source=" + encodeURIComponent(f.source) + "&name=" + encodeURIComponent(f.name);
  return null;
}
function fontRow(f, del) {
  const row = el("div", { class: "frow" },
    el("span", { class: "fname", title: f.name }, f.name),
    el("span", { class: "meta fstyles" }, (f.styles || []).join(" · ")));
  const href = fontDownloadHref(f);
  const acts = el("span", { class: "facts" });
  if (href) acts.append(el("a", { href: href, download: "", title: (f.paths || []).length > 1 ? "Download all its files as a zip" : "Download the font file" }, "Download"));
  if (del) acts.append(el("button", { class: "danger", type: "button", onclick: del }, "Delete"));
  if (acts.childNodes.length) row.append(acts);
  return row;
}
function renderFonts(st) {
  $("fontCard").classList.toggle("hidden", !st.available);
  if (!st.available) return;
  const fams = st.families || [], pending = st.pending || [];
  $("fontCount").textContent = fams.length + (fams.length === 1 ? " family" : " families");
  $("fontRestart").classList.toggle("hidden", !(st.restart_needed || pending.some(p => !p.not_loaded)));
  $("fontFolder").textContent = st.folder ? "Fonts you add are saved in " + st.folder + "." : "";
  const box = $("fontLists"); box.textContent = "";
  const added = fams.filter(f => f.source === "added");
  const device = fams.filter(f => f.source === "device");
  const bundled = fams.filter(f => f.source === "koreader");
  const waiting = pending.filter(p => !p.not_loaded), skipped = pending.filter(p => p.not_loaded);
  if (skipped.length) {
    const sec = el("div", { class: "fsec" }, el("h3", {}, "Not loaded by KOReader"),
      el("p", { class: "meta", style: "margin:0 0 6px" }, "KOReader has restarted since these were added but didn't load them. The file may be damaged or not a font KOReader can use: try sending it again, or another file of the same font."));
    for (const p of skipped) sec.append(fontRow({ name: p.name, styles: [size(p.size)] }, () => removeFonts([p.name], p.name)));
    box.append(sec);
  }
  if (waiting.length) {
    const sec = el("div", { class: "fsec" }, el("h3", {}, "Waiting for a restart"));
    for (const p of waiting) sec.append(fontRow({ name: p.name, styles: [size(p.size)] }, () => removeFonts([p.name], p.name)));
    box.append(sec);
  }
  if (added.length) {
    const sec = el("div", { class: "fsec" }, el("h3", {}, "Added with QoL"));
    for (const f of added) sec.append(fontRow(f, () => removeFonts(f.files, f.name)));
    box.append(sec);
  }
  if (device.length) {
    const sec = el("div", { class: "fsec" }, el("h3", {}, "On the device"));
    for (const f of device) sec.append(fontRow(f));
    box.append(sec);
  }
  if (bundled.length) {
    const sec = el("details", { class: "fsec" }, el("summary", {}, "Bundled with KOReader (" + bundled.length + ")"));
    for (const f of bundled) sec.append(fontRow(f));
    box.append(sec);
  }
  if (!fams.length && !pending.length) box.append(el("p", { class: "meta" }, "No fonts found."));
}
async function removeFonts(files, label) {
  if (!confirm("Delete " + label + " from the device?")) return;
  try {
    for (const f of files) await api("/api/font?name=" + encodeURIComponent(f), { method: "DELETE", headers: H });
    await refreshFonts();
  } catch (e) { if (e.message !== "signin") alert(e.message); }
}
async function sendFonts(files) {
  for (const file of files) {
    const status = el("span", { class: "meta" }, file.name.toLowerCase().endsWith(".zip") ? "Sending and unpacking…" : "Sending…");
    $("fontQueue").append(el("li", {}, el("span", { class: "trunc" }, file.name + " "), status));
    try {
      const all = $("fontAll").checked ? "&all=1" : "";
      const r = await fetch("/api/font?name=" + encodeURIComponent(file.name) + all, { method: "PUT", headers: H, body: file, credentials: "same-origin" });
      const data = await r.json().catch(() => ({}));
      if (r.status === 401) { showLogin(); return; }
      if (r.ok) {
        const n = (data.added || []).length;
        status.textContent = n === 1 && !data.skipped ? "Added" : "Added " + n + " font" + (n === 1 ? "" : "s") + (data.skipped ? ", skipped " + data.skipped : "");
      } else { status.textContent = "Failed: " + (data.error || r.status); status.style.color = "var(--bad)"; }
    } catch (e) { status.textContent = "Failed: connection lost"; status.style.color = "var(--bad)"; }
  }
  await refreshFonts().catch(() => {});
}
$("fontAdd").addEventListener("click", () => $("fontFile").click());
$("fontFile").addEventListener("change", () => { const f = Array.from($("fontFile").files); $("fontFile").value = ""; sendFonts(f); });
$("fontCard").addEventListener("dragover", (e) => { e.preventDefault(); });
$("fontCard").addEventListener("drop", (e) => { e.preventDefault(); sendFonts(Array.from(e.dataTransfer.files)); });
$("fontRestartBtn").addEventListener("click", async () => {
  try { await api("/api/fonts/restart", { method: "POST", headers: H }); $("fontRestartBtn").textContent = "Asked on the reader"; $("fontRestartBtn").disabled = true; }
  catch (e) { if (e.message !== "signin") alert(e.message); }
});

// ---- QoL update from a zip ----
$("updAdd").addEventListener("click", () => $("updFile").click());
$("updFile").addEventListener("change", async () => {
  const file = $("updFile").files[0]; $("updFile").value = "";
  if (!file) return;
  $("updMsg").textContent = "Sending " + file.name + "…"; $("updMsg").style.color = "";
  try {
    const r = await fetch("/api/qol-update", { method: "PUT", headers: H, body: file, credentials: "same-origin" });
    const data = await r.json().catch(() => ({}));
    if (r.status === 401) { showLogin(); return; }
    if (r.ok) $("updMsg").textContent = "Installed QoL by Vai " + data.version + ". Confirm the restart on the reader.";
    else { $("updMsg").textContent = "Not installed: " + (data.error || r.status); $("updMsg").style.color = "var(--bad)"; }
  } catch (e) { $("updMsg").textContent = "Not installed: connection lost"; $("updMsg").style.color = "var(--bad)"; }
});

// ---- Sleep screen images ----
let wallSet = (() => { try { return localStorage.getItem("qol_wall_set") === "wall" ? "wall" : "sleep"; } catch (_) { return "sleep"; } })();
for (const t of document.querySelectorAll("#wallTabs [role=tab]")) {
  t.addEventListener("click", () => {
    wallSet = t.dataset.set;
    try { localStorage.setItem("qol_wall_set", wallSet); } catch (_) {}
    $("wallQueue").textContent = "";
    refreshWalls().catch(() => {});
  });
}
async function transferWall(w) {
  try {
    const st = await api("/api/wallpapers/transfer?name=" + encodeURIComponent(w.name) + "&set=" + wallSet, { method: "POST", headers: H });
    renderWalls(st);
  } catch (e) { if (e.message !== "signin") alert(e.message); }
}
async function refreshWalls() {
  renderWalls(await api("/api/wallpapers?set=" + wallSet));
}
function renderWalls(st) {
  $("wallCard").classList.toggle("hidden", !st.available);
  if (!st.available) return;
  const n = (st.images || []).length;
  const isWall = st.set === "wall";
  if (isWall && !st.wall_ui) {            // no SimpleUI/ZenOS any more: back to the sleep screen
    wallSet = "sleep"; try { localStorage.setItem("qol_wall_set", "sleep"); } catch (_) {}
    refreshWalls().catch(() => {}); return;
  }
  $("wallCount").textContent = st.configured ? n + (n === 1 ? " image" : " images") : "";
  const hasWall = (st.counts || {}).wall != null;
  $("wallTabs").classList.toggle("hidden", !hasWall);
  for (const t of document.querySelectorAll("#wallTabs [role=tab]")) {
    t.setAttribute("aria-selected", String(t.dataset.set === st.set));
    const c = (st.counts || {})[t.dataset.set];
    t.querySelector(".meta").textContent = c != null ? "(" + c + ")" : "";
    const wl = t.querySelector(".wlabel"); if (wl) wl.textContent = st.wall_ui ? st.wall_ui + " wallpapers" : "Wallpapers";
  }
  let msg;
  if (isWall) {
    const where = st.wall_ui === "ZenOS" ? "Zen Settings → Interface → Wallpaper" : "SimpleUI's Wallpaper settings";
    msg = "Wallpapers for " + st.wall_ui + ", in " + st.folder + ". They're never used as sleep screen images. Pick one on the reader in " + where + "."
      + (st.wall_types && st.wall_types.length ? " " + st.wall_ui + " takes " + st.wall_types.map(e => e.toUpperCase()).join(", ") + "." : "");
  } else if (!st.configured) {
    msg = st.missing
      ? "The sleep screen folder chosen in KOReader no longer exists (" + st.folder + "). Create a new one, or pick another folder on the reader."
      : "KOReader has no folder for sleep screen images yet. Create one here, or pick a folder on the reader under Sleep screen → Custom images.";
  } else if (!st.active) {
    msg = "These are in " + st.folder + ", but the sleep screen isn't set to show them yet.";
  } else {
    msg = "One of these is shown at random when the reader sleeps.";
  }
  if (n > st.max) msg += " KOReader only looks at " + st.max + " of them.";
  $("wallMsg").textContent = msg;
  $("wallMake").classList.toggle("hidden", st.configured || isWall);
  $("wallOn").classList.toggle("hidden", !st.configured || st.active || isWall);
  $("wallSetup").classList.toggle("hidden", st.configured && (st.active || isWall));
  $("wallAddRow").classList.toggle("hidden", !st.configured);
  const ws = st.settings || {};
  $("wallSettings").classList.toggle("hidden", !st.configured);
  $("wsKo").classList.toggle("hidden", isWall);
  if (st.configured && !isWall) {
    $("wsBackground").value = ws.background || "black";
    $("wsFit").value = ws.fit || "fit";
    $("wsOrder").value = ws.order || "random";
    $("wsRotate").checked = !!ws.rotate;
  }
  if (st.configured) {
    $("wsNumbered").checked = !!ws.numbered;
    $("wsPrefixRow").classList.toggle("hidden", !ws.numbered);
    if (document.activeElement !== $("wsPrefix")) $("wsPrefix").value = ws.prefix || "";
    $("wsHint").textContent = isWall
      ? (ws.numbered ? "Use ↑ ↓ to change their order." : "")
      : ws.order === "order"
      ? (ws.numbered ? "Shown in this order. Use ↑ ↓ to change it." : "Shown in name order. Tip: number them to choose the order.")
      : "These are KOReader's own sleep screen settings; changing them here changes them on the reader.";
    if (ws.numbered && st.next_name) $("wsHint").textContent += " Next: " + st.next_name + ".jpg";
  }
  $("wallHint").textContent = st.screen ? "You can crop each image to " + st.screen + " (your screen)" : "";
  const m = /(\d+)\D+(\d+)/.exec(st.screen || ""); if (m) wallScreen = { w: +m[1], h: +m[2] };
  const grid = $("walls"); grid.textContent = "";
  for (const w of st.images || []) {
    const src = "/api/wallpaper?name=" + encodeURIComponent(w.name) + "&set=" + wallSet;
    const thumb = el("a", { class: "thumb", href: src, target: "_blank", rel: "noopener", title: w.name });
    const img = el("img", { src: src, alt: w.name, loading: "lazy" });
    img.addEventListener("error", () => { thumb.textContent = ""; thumb.append(el("span", { class: "meta", style: "display:block;padding:10px;word-break:break-all" }, w.name)); });
    thumb.append(img);
    grid.append(el("div", { class: "shot" }, thumb,
      el("div", { class: "meta", title: w.name }, el("div", { class: "trunc" }, w.name), el("div", {}, size(w.size))),
      el("div", { class: "acts" },
        el("a", { href: src + "&download=1", download: w.name }, "Download"),
        canCrop(w.name) ? el("button", { class: "ghost", type: "button", style: "padding:4px 8px;font-size:14px", onclick: () => recropWall(w) }, "Crop") : "",
        ws.numbered ? el("span", { class: "order" },
          el("button", { class: "ghost", type: "button", title: "Earlier", "aria-label": "Move earlier", onclick: () => moveWall(w, "up") }, "↑"),
          el("button", { class: "ghost", type: "button", title: "Later", "aria-label": "Move later", onclick: () => moveWall(w, "down") }, "↓")) : "",
        el("button", { class: "ghost", type: "button", style: "padding:4px 8px;font-size:14px", title: isWall ? "Show it on the sleep screen" : "Keep it off the sleep screen", onclick: () => transferWall(w) }, isWall ? "To sleep screen" : "To wallpapers"),
        el("button", { class: "danger", type: "button", onclick: () => removeWall(w) }, "Delete"))));
  }
}
async function wallSetting(key, value) {
  try { renderWalls(await api("/api/wallpapers/setting?key=" + key + "&value=" + encodeURIComponent(value) + "&set=" + wallSet, { method: "POST", headers: H })); }
  catch (e) { if (e.message !== "signin") { alert(e.message); refreshWalls().catch(() => {}); } }
}
$("wsBackground").addEventListener("change", (e) => wallSetting("background", e.target.value));
$("wsFit").addEventListener("change", (e) => wallSetting("fit", e.target.value));
$("wsOrder").addEventListener("change", (e) => wallSetting("order", e.target.value));
$("wsRotate").addEventListener("change", (e) => wallSetting("rotate", e.target.checked ? "1" : "0"));
$("wsNumbered").addEventListener("change", (e) => wallSetting("numbered", e.target.checked ? "1" : "0"));
function savePrefix() {
  const v = $("wsPrefix").value.trim();
  if (!/^[A-Za-z0-9 _-]{0,20}$/.test(v)) { alert("A prefix can use letters, digits, spaces, _ and -, up to 20 characters."); return; }
  wallSetting("prefix", v);
}
$("wsPrefix").addEventListener("change", savePrefix);
$("wsPrefix").addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); $("wsPrefix").blur(); } });
$("wsRenumber").addEventListener("click", async () => {
  const pre = ($("wsPrefix").value || "").trim();
  if (!confirm("Rename all sleep screen images to " + pre + "001, " + pre + "002… in their current order?")) return;
  try { renderWalls(await api("/api/wallpapers/renumber?set=" + wallSet, { method: "POST", headers: H })); }
  catch (e) { if (e.message !== "signin") alert(e.message); }
});
async function moveWall(w, dir) {
  try { renderWalls(await api("/api/wallpapers/move?name=" + encodeURIComponent(w.name) + "&dir=" + dir + "&set=" + wallSet, { method: "POST", headers: H })); }
  catch (e) { if (e.message !== "signin") alert(e.message); }
}
async function wallSetup(what) {
  try { renderWalls(await api("/api/wallpapers/setup?what=" + what + "&set=" + wallSet, { method: "POST", headers: H })); }
  catch (e) { if (e.message !== "signin") alert(e.message); }
}
$("wallMake").addEventListener("click", () => wallSetup("folder"));
$("wallOn").addEventListener("click", () => wallSetup("activate"));
$("wallAdd").addEventListener("click", () => $("wallFile").click());
$("wallFile").addEventListener("change", async () => {
  const files = Array.from($("wallFile").files); $("wallFile").value = "";
  for (const file of files) {
    const status = el("span", { class: "meta" }, "Waiting…");
    $("wallQueue").append(el("li", {}, el("span", { class: "trunc" }, file.name + " "), status));
    let blob = file, name = file.name;
    if (canCrop(file.name)) {
      status.textContent = "Cropping…";
      const choice = await cropImage(URL.createObjectURL(file), file.name, true);
      if (choice.action === "skip") { status.textContent = "Skipped"; continue; }
      if (choice.action === "save") { blob = choice.blob; name = choice.name; }
    }
    status.textContent = "Sending…";
    const res = await putWall(blob, name, false);
    if (res.signin) return;
    if (res.ok) status.textContent = "Saved as " + res.data.saved;
    else { status.textContent = "Failed: " + res.error; status.style.color = "var(--bad)"; }
  }
  await refreshWalls().catch(() => {});
});
async function putWall(body, name, replace) {
  try {
    const r = await fetch("/api/wallpaper?name=" + encodeURIComponent(name) + (replace ? "&replace=1" : "") + "&set=" + wallSet, { method: "PUT", headers: H, body: body, credentials: "same-origin" });
    const data = await r.json().catch(() => ({}));
    if (r.status === 401) { showLogin(); return { signin: true }; }
    return r.ok ? { ok: true, data: data } : { ok: false, error: data.error || r.status };
  } catch (e) { return { ok: false, error: "connection lost" }; }
}
async function recropWall(w) {
  const choice = await cropImage("/api/wallpaper?name=" + encodeURIComponent(w.name) + "&set=" + wallSet, w.name, false);
  if (choice.action !== "save") return;
  const sameName = choice.name === w.name;
  const res = await putWall(choice.blob, choice.name, sameName);
  if (res.signin) return;
  if (!res.ok) { alert("Not saved: " + res.error); return; }
  if (!sameName) { try { await api("/api/wallpaper?name=" + encodeURIComponent(w.name) + "&set=" + wallSet, { method: "DELETE", headers: H }); } catch (_) {} }
  await refreshWalls().catch(() => {});
}

// ---- Cropper: a frame shaped like the reader's screen ----
let wallScreen = { w: 1072, h: 1448 };
function canCrop(name) { return /\.(jpe?g|png|gif|webp|svg)$/i.test(name); }
function cropImage(src, name, isNew) {
  return new Promise((resolve) => {
    const img = new Image();
    img.onload = () => openCropper(img, name, isNew, (r) => { if (src.startsWith("blob:")) URL.revokeObjectURL(src); resolve(r); });
    img.onerror = () => { resolve({ action: "orig" }); };
    img.src = src;
  });
}
function openCropper(img, name, isNew, done) {
  const W = wallScreen.w, H = wallScreen.h;
  const cv = $("cropCanvas"), ctx = cv.getContext("2d");
  const K = Math.min(1, 600 / W);                 // preview at most 600 px wide
  cv.width = Math.round(W * K); cv.height = Math.round(H * K);
  const st = { rot: 0, cx: W / 2, cy: H / 2, z: 1 };
  const iw = () => (st.rot % 180 ? img.naturalHeight : img.naturalWidth) || 1;
  const ih = () => (st.rot % 180 ? img.naturalWidth : img.naturalHeight) || 1;
  const fit = () => Math.min(W / iw(), H / ih());
  const fill = () => Math.max(W / iw(), H / ih());
  const zMax = () => Math.max(6, fill() / fit() * 3);
  function setZoom(z) { st.z = Math.max(1, Math.min(zMax(), z)); $("cropZoom").max = zMax(); $("cropZoom").value = st.z; draw(); }
  function paint(c, k) {
    c.save(); c.setTransform(1, 0, 0, 1, 0, 0);
    c.fillStyle = "#fff"; c.fillRect(0, 0, c.canvas.width, c.canvas.height);
    c.translate(st.cx * k, st.cy * k); c.rotate(st.rot * Math.PI / 180);
    const sc = fit() * st.z * k; c.scale(sc, sc);
    c.imageSmoothingQuality = "high";
    c.drawImage(img, -img.naturalWidth / 2, -img.naturalHeight / 2);
    c.restore();
  }
  function draw() {
    paint(ctx, K);
    cv.classList.toggle("gray", $("cropGray").checked);
    const s = fit() * st.z, shown = Math.round(Math.min(iw() * s / W, 1) * 100);
    $("cropInfo").textContent = "Saved at " + W + " × " + H + " (your screen)." + (s > 1.5 ? " Zoomed in a lot: it may look soft." : "");
  }
  // drag to move, pinch or wheel to zoom
  const pts = new Map(); let pinch0 = null;
  cv.onpointerdown = (e) => { cv.setPointerCapture(e.pointerId); pts.set(e.pointerId, { x: e.clientX, y: e.clientY }); if (pts.size === 2) { const [a, b] = [...pts.values()]; pinch0 = { d: Math.hypot(a.x - b.x, a.y - b.y), z: st.z }; } };
  cv.onpointermove = (e) => {
    if (!pts.has(e.pointerId)) return;
    const prev = pts.get(e.pointerId); pts.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (pts.size === 2 && pinch0) { const [a, b] = [...pts.values()]; setZoom(pinch0.z * Math.hypot(a.x - b.x, a.y - b.y) / (pinch0.d || 1)); return; }
    const scale = W / cv.getBoundingClientRect().width;
    st.cx += (e.clientX - prev.x) * scale; st.cy += (e.clientY - prev.y) * scale; draw();
  };
  cv.onpointerup = cv.onpointercancel = (e) => { pts.delete(e.pointerId); if (pts.size < 2) pinch0 = null; };
  cv.onwheel = (e) => { e.preventDefault(); setZoom(st.z * (e.deltaY < 0 ? 1.08 : 1 / 1.08)); };
  $("cropZoom").oninput = () => setZoom(parseFloat($("cropZoom").value));
  $("cropFill").onclick = () => { st.cx = W / 2; st.cy = H / 2; setZoom(fill() / fit()); };
  $("cropFit").onclick = () => { st.cx = W / 2; st.cy = H / 2; setZoom(1); };
  $("cropRotate").onclick = () => { st.rot = (st.rot + 90) % 360; st.cx = W / 2; st.cy = H / 2; setZoom(fill() / fit()); };
  $("cropGray").onchange = draw;
  $("cropName").textContent = name;
  $("cropOrig").classList.toggle("hidden", !isNew);
  const close = (r) => { $("cropper").classList.add("hidden"); cv.onpointerdown = cv.onpointermove = cv.onwheel = null; done(r); };
  $("cropSkip").onclick = () => close({ action: "skip" });
  $("cropOrig").onclick = () => close({ action: "orig" });
  $("cropOk").onclick = () => {
    const out = document.createElement("canvas"); out.width = W; out.height = H;
    const oc = out.getContext("2d"); paint(oc, 1);
    if ($("cropGray").checked) {
      const d = oc.getImageData(0, 0, W, H), p = d.data;
      for (let i = 0; i < p.length; i += 4) { const y = 0.299 * p[i] + 0.587 * p[i + 1] + 0.114 * p[i + 2]; p[i] = p[i + 1] = p[i + 2] = y; }
      oc.putImageData(d, 0, 0);
    }
    const photo = /\.(jpe?g|webp)$/i.test(name);
    const type = photo ? "image/jpeg" : "image/png";
    const outName = name.replace(/\.[^.]+$/, "") + (photo ? ".jpg" : ".png");
    out.toBlob((blob) => close(blob ? { action: "save", blob: blob, name: outName } : { action: "orig" }), type, 0.9);
  };
  $("cropper").classList.remove("hidden");
  st.z = fill() / fit(); setZoom(st.z); // start filled: no white bars
  $("cropOk").focus();
}

async function removeWall(w) {
  if (!confirm("Delete this sleep screen image from the device?\n\n" + w.name)) return;
  try { await api("/api/wallpaper?name=" + encodeURIComponent(w.name) + "&set=" + wallSet, { method: "DELETE", headers: H }); await refreshWalls(); }
  catch (e) { if (e.message !== "signin") alert(e.message); }
}

async function removeShot(s) {
  if (!confirm("Delete this screenshot from the device?\n\n" + s.name)) return;
  try {
    await api("/api/shot?id=" + encodeURIComponent(s.id), { method: "DELETE", headers: H });
    await refreshShots();
  } catch (e) { if (e.message !== "signin") alert(e.message); }
}
async function remove(path, name) {
  const side = $("sidecar").checked;
  if (!confirm("Delete “" + name + "”" + (side ? " and its progress & highlights" : "") + " from the device?")) return;
  try {
    await api("/api/books?path=" + encodeURIComponent(path) + (side ? "&sidecar=1" : ""), { method: "DELETE", headers: H });
    refresh();
  } catch (e) { if (e.message !== "signin") alert(e.message); }
}

function upload(file) {
  const bar = el("i"), status = el("div", { class: "meta" }, "Waiting…");
  const item = el("li", {}, el("div", { class: "grow" }, el("div", { class: "name" }, file.name), status, el("div", { class: "bar" }, bar)));
  $("queue").prepend(item);
  return () => new Promise((resolve) => {
    const xhr = new XMLHttpRequest();
    const folder = $("folder").value.trim();
    xhr.open("PUT", "/api/books?name=" + encodeURIComponent(file.name) + (folder ? "&folder=" + encodeURIComponent(folder) : ""));
    xhr.setRequestHeader("X-QoL", "1");
    xhr.upload.onprogress = (e) => { if (e.lengthComputable) { bar.style.width = (100 * e.loaded / e.total) + "%"; status.textContent = size(e.loaded) + " of " + size(e.total); } };
    xhr.onload = () => {
      let data = {}; try { data = JSON.parse(xhr.responseText); } catch (_) {}
      if (xhr.status === 201) { bar.style.width = "100%"; status.textContent = "Saved as " + data.saved; }
      else if (xhr.status === 401) { status.textContent = "Signed out"; showLogin(); }
      else { status.textContent = "Failed: " + (data.error || xhr.status); status.style.color = "var(--bad)"; }
      resolve();
    };
    xhr.onerror = () => { status.textContent = "Failed: connection lost"; status.style.color = "var(--bad)"; resolve(); };
    status.textContent = "Uploading…";
    xhr.send(file);
  });
}
async function send(files) {
  const jobs = Array.from(files).map(upload);
  for (const job of jobs) await job(); // one at a time: the reader handles one connection at a time
  refresh();
}

const drop = $("drop");
drop.addEventListener("click", () => $("file").click());
$("file").addEventListener("change", (e) => { send(e.target.files); e.target.value = ""; });
["dragenter","dragover"].forEach(t => drop.addEventListener(t, (e) => { e.preventDefault(); drop.classList.add("over"); }));
["dragleave","drop"].forEach(t => drop.addEventListener(t, (e) => { e.preventDefault(); drop.classList.remove("over"); }));
drop.addEventListener("drop", (e) => send(e.dataTransfer.files));
$("filter").addEventListener("input", render);

// Opened from the QR code? The PIN comes after "#" (never sent over the
// network). Take it, remove it from the address bar, and sign in.
const fromQR = location.hash.match(/pin=(\d{4})/);
if (fromQR) {
  history.replaceState(null, "", location.pathname + location.search);
  $("pin").value = fromQR[1];
  $("loginForm").dispatchEvent(new Event("submit", { cancelable: true }));
} else {
  // Already signed in (page reload)?
  fetch("/api/status", { credentials: "same-origin" }).then(r => { if (r.ok) showApp(); });
}
</script>
</body>
</html>
]==]
