"use strict";
// Devtools hub: the project's web tools (backlog viewer, unit catalog) as tabs with embedded pages.

const $ = (sel) => document.querySelector(sel);
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
const api = async (path, body) => {
  const res = await fetch(path, body === undefined ? {} : { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  const data = await res.json();
  if (!res.ok) throw new Error(data.error || res.status);
  return data;
};

let services = [];
let tab = "";

const toolUrl = (s) => location.protocol + "//" + location.hostname + ":" + s.port + "/";

function stateText(s) {
  if (s.up) return s.managed ? "running · started by the hub" : "running · started elsewhere";
  return s.exit_code !== undefined ? "stopped (exit " + s.exit_code + ")" : "not running";
}

function renderNav() {
  $("#tabs").innerHTML = services.map((s, i) =>
    '<a class="tab' + (s.id === tab ? " active" : "") + '" data-tab="' + s.id + '" href="#' + s.id + '" title="' + esc(s.description) + '">' +
      '<span class="dot' + (s.up ? " up" : "") + '"></span>' + esc(s.label) + "<kbd>" + (i + 1) + "</kbd></a>"
  ).join("");
  const s = services.find((x) => x.id === tab);
  if (!s) { $("#status").innerHTML = ""; return; }
  const actions = s.up
    ? '<a class="btn ghost sm" href="' + toolUrl(s) + '" target="_blank" rel="noopener">↗ New tab</a>' +
      (s.managed ? '<button class="btn ghost sm" data-service="' + s.id + '" data-action="restart">↻ Restart</button>' +
        '<button class="btn ghost sm" data-service="' + s.id + '" data-action="stop">■ Stop</button>' : "")
    : '<button class="btn sm" data-service="' + s.id + '" data-action="start">▶ Start</button>';
  $("#status").innerHTML = '<span class="state">' + stateText(s) + '</span><span class="port">:' + s.port + '</span><span class="actions">' + actions + "</span>";
}

function frameFor(service) {
  let box = document.getElementById("frame-" + service.id);
  if (!box) {
    box = document.createElement("div");
    box.id = "frame-" + service.id;
    box.className = "frame";
    box.hidden = true;
    $("#frames").appendChild(box);
  }
  const hasFrame = box.querySelector("iframe");
  if (service.up && !hasFrame) {
    box.innerHTML = '<iframe src="' + toolUrl(service) + '" title="' + esc(service.label) + '"></iframe>';
  } else if (!service.up && (hasFrame || !box.innerHTML)) {
    box.innerHTML = '<div class="down"><div class="eyebrow">Port ' + service.port + '</div><h1>' + esc(service.label) + " is not running</h1><p>" + esc(service.description) +
      '</p><p><button type="button" class="btn primary" data-service="' + service.id + '" data-action="start">▶ Start ' + esc(service.label) +
      '</button></p><div class="eyebrow">Last log lines</div><pre class="log-tail">…</pre></div>';
    api("/api/services/" + service.id + "/log").then((d) => {
      const pre = box.querySelector(".log-tail");
      if (pre) pre.textContent = d.log || "(no log yet)";
    }).catch(() => {});
  }
  return box;
}

function showTab(name) {
  tab = services.some((s) => s.id === name) ? name : (services[0] || {}).id || "";
  history.replaceState(null, "", "#" + tab);
  services.forEach((s) => { frameFor(s).hidden = s.id !== tab; });
  renderNav();
}

async function loadServices() {
  try {
    services = await api("/api/services");
  } catch (err) {
    services = services.map((s) => Object.assign({}, s, { up: false }));
  }
  services.forEach((s) => frameFor(s));
  renderNav();
}

function toast(text, color) {
  const el = document.createElement("div");
  el.className = "toast";
  el.style.setProperty("--c", color || "var(--text-2)");
  el.textContent = text;
  el.addEventListener("click", () => el.remove());
  $("#toasts").appendChild(el);
  setTimeout(() => el.remove(), 7000);
}

document.addEventListener("click", async (ev) => {
  const tabLink = ev.target.closest("[data-tab]");
  if (tabLink) { ev.preventDefault(); showTab(tabLink.dataset.tab); return; }
  const action = ev.target.closest("[data-action]");
  if (action) {
    action.disabled = true;
    try { await api("/api/services/" + action.dataset.service + "/" + action.dataset.action, {}); } catch (err) { toast(err.message, "var(--bad)"); }
    const box = document.getElementById("frame-" + action.dataset.service);
    if (box && action.dataset.action === "restart") box.innerHTML = "";
    await loadServices();
    showTab(tab);
  }
});

document.addEventListener("keydown", (ev) => {
  if (ev.target.closest("input, select, textarea") || ev.ctrlKey || ev.metaKey || ev.altKey) return;
  const index = Number(ev.key) - 1;
  if (index >= 0 && index < services.length) showTab(services[index].id);
});

(async () => {
  await loadServices();
  showTab(location.hash.slice(1));
  setInterval(loadServices, 3000);
})();
