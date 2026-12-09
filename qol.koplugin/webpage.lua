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
  #shots { display: grid; grid-template-columns: repeat(auto-fill, minmax(140px, 1fr)); gap: 14px; margin-top: 12px; }
  .shot { display: flex; flex-direction: column; gap: 6px; min-width: 0; }
  .shot a.thumb { display: block; aspect-ratio: 3 / 4; border: 1px solid var(--line); border-radius: 8px; overflow: hidden; background: var(--bg); }
  .shot img { width: 100%; height: 100%; object-fit: contain; display: block; }
  .shot .acts { display: flex; gap: 4px; align-items: center; }
  .shot .acts a { color: var(--accent); font-size: 14px; text-decoration: none; padding: 6px 10px 6px 0; }
  .shot .acts button.danger { margin-left: auto; font-size: 14px; }
  #shotMsg { min-height: 1.4em; margin: 10px 0 0; }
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
    <section class="card">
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

    <section class="card">
      <div class="row" style="margin-bottom:10px">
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

    <section class="card">
      <div class="row">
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

    <section class="card">
      <div class="row" style="margin-bottom:6px"><strong class="grow">Recent activity</strong><span class="meta">last 30</span></div>
      <ul id="log"></ul>
      <p class="meta" id="logEmpty"></p>
    </section>
  </div>
</main>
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
