const $ = (sel, root = document) => root.querySelector(sel);
const PAL = ["#007aff", "#34c759", "#ff9f0a", "#ff375f", "#5e5ce6", "#30b0c7", "#ac8e68", "#8e8e93"];
let S = null;
let draft = null;
let shownPage = "";
let settingsTab = "expense";
let saveTimer = null;
let saveLabel = "已就绪";
const DEFAULT_APP_NAME = "记账";
const ui = Object.assign(
  { page: "home", year: new Date().getFullYear(), month: new Date().getMonth() + 1, q: "", type: "all", account: "all" },
  JSON.parse(localStorage.getItem("ledger-ui") || "{}")
);

function esc(value) {
  return String(value ?? "").replace(/[&<>"']/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[ch]));
}
function round2(n) { return Math.round((Number(n) || 0) * 100) / 100; }
function money(n) {
  const v = round2(n);
  const abs = Math.abs(v).toLocaleString("zh-CN", { maximumFractionDigits: 2 });
  return (v < 0 ? "-" : "") + "¥" + abs;
}
function today() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}
function monthOf(iso) { return Number(String(iso).slice(5, 7)); }
function yearOf(iso) { return Number(String(iso).slice(0, 4)); }
function weekday(iso) {
  const [y, m, d] = iso.split("-").map(Number);
  return "日一二三四五六"[new Date(y, m - 1, d).getDay()];
}
function niceDate(iso) { return `${Number(iso.slice(5, 7))}月${Number(iso.slice(8, 10))}日 周${weekday(iso)}`; }
function account(id) { return S.accounts.find((item) => item.id === id) || { id, name: "未知账户", bank: "", tail: "", tint: "#8e8e93" }; }
function toast(text, bad) {
  const el = $("#toast");
  el.textContent = text;
  el.className = "toast" + (bad ? " bad" : "");
  el.hidden = false;
  clearTimeout(toast._t);
  toast._t = setTimeout(() => { el.hidden = true; }, 2400);
}
function persistUi() { localStorage.setItem("ledger-ui", JSON.stringify(ui)); }
function cleanAppName(value) {
  return String(value ?? "").replace(/\s+/g, " ").trim().slice(0, 24);
}
function appName() {
  return cleanAppName(ui.appName) || DEFAULT_APP_NAME;
}
function paintAppName() {
  const name = appName();
  document.title = name;
  const node = $(".brand b");
  if (node) node.textContent = name;
}
if (Object.prototype.hasOwnProperty.call(ui, "appName")) {
  const name = cleanAppName(ui.appName);
  const next = !name || name === DEFAULT_APP_NAME ? undefined : name;
  if (next !== ui.appName) {
    if (next) ui.appName = next;
    else delete ui.appName;
    persistUi();
  }
}

function inPeriod(iso) {
  if (yearOf(iso) !== Number(ui.year)) return false;
  if (!Number(ui.month)) return true;
  return monthOf(iso) === Number(ui.month);
}
function counted(tx) { return tx.include !== false; }
function sum(list, type) { return round2(list.filter((tx) => tx.type === type).reduce((n, tx) => n + Number(tx.amount), 0)); }
function periodBundle(year, month) {
  const rows = S.transactions.filter((tx) => counted(tx) && yearOf(tx.date) === year && (!month || monthOf(tx.date) === month));
  return { income: sum(rows, "income"), expense: sum(rows, "expense"), rows };
}
function previousPeriod() {
  if (!Number(ui.month) || Number(ui.month) === 1) return null;
  return periodBundle(Number(ui.year), Number(ui.month) - 1);
}
function mom(cur, prev) {
  if (prev === null || prev === undefined) return null;
  if (!prev && !cur) return { dir: "flat", text: "持平" };
  if (!prev) return { dir: cur > 0 ? "up" : "down", text: "新增" };
  const p = ((cur - prev) / Math.abs(prev)) * 100;
  const dir = p > 0.05 ? "up" : p < -0.05 ? "down" : "flat";
  return { dir, text: (p >= 0 ? "+" : "") + p.toFixed(1) + "%" };
}
function tone(metric, dir) {
  if (!dir || dir === "flat") return "flat";
  if (metric === "expense") return dir === "down" ? "good" : "bad";
  return dir === "up" ? "good" : "bad";
}
function netWorth() {
  return round2(S.transactions.filter(counted).reduce((n, tx) => n + (tx.type === "income" ? Number(tx.amount) : -Number(tx.amount)), 0));
}
function accountBalance(id) {
  return round2(S.transactions.filter((tx) => counted(tx) && tx.accountId === id).reduce((n, tx) => n + (tx.type === "income" ? Number(tx.amount) : -Number(tx.amount)), 0));
}

function scheduleSave() {
  saveLabel = "正在保存…";
  const el = $("#saveState");
  if (el) el.textContent = saveLabel;
  clearTimeout(saveTimer);
  saveTimer = setTimeout(async () => {
    try {
      const res = await fetch("/api/state", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify(S) });
      if (!res.ok) throw new Error(await res.text());
      saveLabel = "已保存";
    } catch (err) {
      saveLabel = "保存失败";
      toast("保存失败：" + err.message, true);
    }
    const node = $("#saveState");
    if (node) node.textContent = saveLabel;
  }, 250);
}
function mutate() { render(); scheduleSave(); }

function years() {
  const set = new Set([new Date().getFullYear()]);
  S.transactions.forEach((tx) => set.add(yearOf(tx.date)));
  return [...set].filter(Boolean).sort((a, b) => b - a);
}
function cats(type) {
  return type === "income" ? S.incomeCategories.slice() : S.expenseCategories.map((item) => item.name);
}

const ICONS = {
  home: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><path d="M4 10.5 12 4l8 6.5V20a1 1 0 0 1-1 1h-5v-6H10v6H5a1 1 0 0 1-1-1z"/></svg>',
  ledger: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><path d="M8 7h12M8 12h12M8 17h12"/><path d="M4 7h.01M4 12h.01M4 17h.01"/></svg>',
  accounts: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><rect x="3" y="6" width="18" height="12" rx="2"/><path d="M3 10h18"/></svg>',
  flow: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><path d="M4 7h10M14 7l-2-2M14 7l-2 2M20 17H10M10 17l2-2M10 17l2 2"/></svg>',
  budget: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><path d="M4 19V5M4 19h16"/><path d="M8 15v-3M12 15V8M16 15v-5"/></svg>',
  goals: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3"/></svg>'
};

function sideHTML() {
  const pages = [["home", "总览"], ["ledger", "明细"], ["accounts", "账户"], ["flow", "流向"], ["budget", "预算"], ["goals", "目标"]];
  return `
    <div class="brand"><div class="mark">¥</div><div><b>${esc(appName())}</b></div></div>
    <nav class="nav">
      ${pages.map(([id, name]) => `<button class="${ui.page === id ? "active" : ""}" data-act="page" data-page="${id}">${ICONS[id]}<span>${name}</span></button>`).join("")}
    </nav>
    <div class="side-gap"></div>
    <div class="side-actions">
      <button data-act="settings"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.25"><circle cx="12" cy="12" r="3"/><path d="M12 3.5v2.2M12 18.3V20.5M3.5 12h2.2M18.3 12H20.5M6.1 6.1l1.6 1.6M16.3 16.3l1.6 1.6M17.9 6.1l-1.6 1.6M7.7 16.3l-1.6 1.6"/></svg><span>设置</span></button>
    </div>
    <div class="save-state" id="saveState">${esc(saveLabel)}</div>`;
}

function headHTML(title, sub, extra) {
  const monthButtons = [`<button class="${!Number(ui.month) ? "on" : ""}" data-act="month" data-month="0">全年</button>`]
    .concat(Array.from({ length: 12 }, (_, i) => `<button class="${Number(ui.month) === i + 1 ? "on" : ""}" data-act="month" data-month="${i + 1}">${i + 1}月</button>`))
    .join("");
  return `
    <header class="page-head">
      <div>
        <p class="kicker">个人财务</p>
        <h1>${esc(title)}</h1>
        <p class="sub">${sub}</p>
      </div>
      <div class="head-actions">
        <div class="filters">
          <select class="btn" data-change="year" aria-label="年份">${years().map((y) => `<option value="${y}" ${Number(ui.year) === y ? "selected" : ""}>${y}年</option>`).join("")}</select>
          ${extra || ""}
          <button class="btn primary" data-act="new-tx">记一笔</button>
        </div>
        <div class="months">${monthButtons}</div>
      </div>
    </header>`;
}

function deltaHTML(metric, cur, prev) {
  const info = mom(cur, prev);
  if (!info) return "";
  const cls = tone(metric, info.dir);
  const arrow = info.dir === "up" ? "▲" : info.dir === "down" ? "▼" : "·";
  return `<div class="delta ${cls}">${arrow} ${info.text}</div>`;
}

function slicesOf(rows, type) {
  const bucket = {};
  rows.filter((tx) => tx.type === type).forEach((tx) => {
    bucket[tx.category] = (bucket[tx.category] || 0) + Number(tx.amount);
  });
  return Object.entries(bucket).sort((a, b) => b[1] - a[1]);
}
function axisLabel(value) {
  const v = Math.abs(Number(value) || 0);
  if (v >= 10000) {
    const wan = v / 10000;
    return (wan >= 10 ? wan.toFixed(0) : wan.toFixed(1)) + "万";
  }
  if (v >= 1000) return (v / 1000).toFixed(1) + "千";
  return String(Math.round(v));
}
function trendChart(series) {
  const W = 720;
  const H = 220;
  const L = 46;
  const R = 8;
  const T = 14;
  const B = 28;
  const max = Math.max(1, ...series.flatMap((item) => [item.income, item.expense]));
  const n = series.length || 1;
  const iw = W - L - R;
  const ih = H - T - B;
  const x = (i) => L + (n <= 1 ? iw / 2 : (i * iw) / (n - 1));
  const y = (v) => T + ih - (v / max) * ih;
  const line = (key) => series.map((item, i) => `${i ? "L" : "M"}${x(i).toFixed(1)} ${y(item[key]).toFixed(1)}`).join(" ");
  const ticks = [1, 0.5, 0].map((t) => {
    const yy = y(max * t);
    return `<line x1="${L}" y1="${yy.toFixed(1)}" x2="${W - R}" y2="${yy.toFixed(1)}" stroke="var(--track)"></line><text x="${L - 8}" y="${(yy + 4).toFixed(1)}" text-anchor="end">${axisLabel(max * t)}</text>`;
  }).join("");
  const wash = series.map((item, i) => {
    if (Number(ui.month) !== i + 1) return "";
    const left = x(i) - iw / n / 2;
    return `<rect x="${left.toFixed(1)}" y="${T}" width="${(iw / n).toFixed(1)}" height="${ih}" fill="var(--accent)" opacity=".1"></rect>`;
  }).join("");
  const hits = series.map((item, i) => {
    const left = x(i) - iw / n / 2;
    return `<rect data-act="month" data-month="${i + 1}" x="${left.toFixed(1)}" y="${T}" width="${(iw / n).toFixed(1)}" height="${ih + 18}" fill="transparent" role="button" aria-label="${i + 1}月"></rect>`;
  }).join("");
  const dots = (key, color) => series.map((item, i) => `<circle cx="${x(i).toFixed(1)}" cy="${y(item[key]).toFixed(1)}" r="${item[key] ? 3.2 : 0}" fill="${color}"></circle>`).join("");
  const labels = series.map((item, i) => `<text x="${x(i).toFixed(1)}" y="${H - 6}" text-anchor="middle">${i + 1}</text>`).join("");
  return `<div class="legend"><span><i class="swatch in"></i>收入</span><span><i class="swatch out"></i>支出</span></div>
    <svg class="trend" viewBox="0 0 ${W} ${H}" role="img" aria-label="月度收支趋势">${ticks}${wash}
      <path d="${line("income")}" fill="none" stroke="var(--green)" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"></path>
      <path d="${line("expense")}" fill="none" stroke="var(--red)" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"></path>
      ${dots("income", "var(--green)")}${dots("expense", "var(--red)")}${labels}${hits}</svg>`;
}
function shareText(part, total) {
  const pct = part / (total || 1) * 100;
  return pct >= 1 ? `${Math.round(pct)}%` : "<1%";
}
function rankList(items) {
  if (!items.length) return `<p class="empty">这段时间没有支出。</p>`;
  const total = items.reduce((n, item) => n + item[1], 0) || 1;
  const max = items[0][1] || 1;
  return `<div class="ranks">${items.map((item, i) => {
    return `<div class="rank"><span class="rank-i">${i + 1}</span><div class="rank-body"><div class="top"><b>${esc(item[0])}</b><span class="tiny num">${money(item[1])} · ${shareText(item[1], total)}</span></div><div class="track"><i style="width:${Math.max(4, item[1] / max * 100)}%"></i></div></div></div>`;
  }).join("")}</div>`;
}
const FLOW_TONES = [
  { slug: "wagecard", key: "工资卡", fill: "#3b82f0", top: "#5b9ef5", soft: "#dbeafe", pill: "#eff6ff", ink: "#1e40af" },
  { slug: "loancard", key: "月供卡", fill: "#f59e0b", top: "#fbbf24", soft: "#fef3c7", pill: "#fffbeb", ink: "#92400e" },
  { slug: "lifecard", key: "生活卡", fill: "#f43f5e", top: "#fb7185", soft: "#fecdd3", pill: "#fff1f2", ink: "#9f1239" },
  { slug: "savecard", key: "储蓄卡", fill: "#14b8a6", top: "#2dd4bf", soft: "#ccfbf1", pill: "#f0fdfa", ink: "#0f766e" },
  { slug: "bonuspay", key: "绩效", fill: "#10b981", top: "#34d399", soft: "#d1fae5", pill: "#ecfdf5", ink: "#065f46" },
  { slug: "prize", key: "奖金", fill: "#0ea5e9", top: "#38bdf8", soft: "#e0f2fe", pill: "#f0f9ff", ink: "#075985" },
  { slug: "wage", key: "工资", fill: "#3b82f0", top: "#5b9ef5", soft: "#dbeafe", pill: "#eff6ff", ink: "#1e40af" },
  { slug: "saving", key: "储蓄", fill: "#14b8a6", top: "#2dd4bf", soft: "#ccfbf1", pill: "#f0fdfa", ink: "#0f766e" },
  { slug: "other", key: "其他", fill: "#8b5cf6", top: "#a78bfa", soft: "#ede9fe", pill: "#f5f3ff", ink: "#5b21b6" },
];
const FLOW_FALLBACK = { slug: "plain", fill: "#6b7280", top: "#9ca3af", soft: "#f3f4f6", pill: "#f3f4f6", ink: "#374151" };
function flowTone(name) {
  return FLOW_TONES.find((item) => String(name).includes(item.key)) || FLOW_FALLBACK;
}
function flowWidth(text, size) {
  let width = 0;
  for (const ch of String(text)) width += ch.charCodeAt(0) > 255 ? size : size * 0.62;
  return Math.ceil(width);
}
function flowTree() {
  const rows = S.allocations.filter((al) => inPeriod(al.date)).slice().sort((a, b) => a.date.localeCompare(b.date) || String(a.id).localeCompare(String(b.id)));
  if (!rows.length) return `<p class="empty">这段时间没有资金分配。</p>`;
  const sourceOrder = ["工资", "绩效", "奖金", "其他", "储蓄"];
  const bySource = new Map();
  rows.forEach((al) => {
    const source = al.source || "未注明";
    if (!bySource.has(source)) bySource.set(source, []);
    bySource.get(source).push(al);
  });
  const sources = [...bySource.keys()].sort((a, b) => {
    const ia = sourceOrder.indexOf(a);
    const ib = sourceOrder.indexOf(b);
    if (ia < 0 && ib < 0) return a.localeCompare(b, "zh");
    if (ia < 0) return 1;
    if (ib < 0) return -1;
    return ia - ib;
  });
  const nodeH = 62;
  const sumH = 46;
  const topH = 46;
  const gapX = 16;
  const groupGap = 32;
  const layerGap = 50;
  const pad = 16;
  const y0 = 8;
  const y1 = y0 + topH + layerGap;
  const y2 = y1 + nodeH + layerGap;
  const y3 = y2 + nodeH + layerGap;
  const groups = sources.map((source) => {
    const allocs = bySource.get(source).map((al) => {
      const destName = account(al.toAccountId).name;
      const line1 = `${destName} = ${money(al.amount)}`;
      const line2 = al.note || "未备注";
      return { al, destName, line1, line2, width: Math.max(150, flowWidth(line1, 14) + 28, flowWidth(line2, 12) + 28) };
    });
    const fromNames = [...new Set(allocs.map((item) => account(item.al.fromAccountId).name))];
    const sub = fromNames.join("、");
    const total = round2(allocs.reduce((n, item) => n + Number(item.al.amount), 0));
    const line1 = `${source} = ${money(total)}`;
    const srcW = Math.max(150, flowWidth(line1, 15) + 28, flowWidth(sub, 12) + 28);
    const leavesW = allocs.reduce((n, item) => n + item.width, 0) + gapX * Math.max(0, allocs.length - 1);
    return { source, allocs, sub, total, line1, srcW, groupW: Math.max(srcW, leavesW) };
  });
  const allocWidth = groups.reduce((n, group) => n + group.groupW, 0) + groupGap * Math.max(0, groups.length - 1);
  const destOrder = S.accounts.map((item) => item.id);
  const dests = [...new Set(rows.map((al) => al.toAccountId))].sort((a, b) => destOrder.indexOf(a) - destOrder.indexOf(b)).map((id) => {
    const name = account(id).name;
    const total = round2(rows.filter((al) => al.toAccountId === id).reduce((n, al) => n + Number(al.amount), 0));
    const label = `${name}汇总 ${money(total)}`;
    return { id, label, width: Math.max(172, flowWidth(label, 14) + 32) };
  });
  const destWidth = dests.reduce((n, item) => n + item.width, 0) + gapX * Math.max(0, dests.length - 1);
  const grand = round2(rows.reduce((n, al) => n + Number(al.amount), 0));
  const topLabel = `${Number(ui.month) ? `${ui.year}.${ui.month} 月汇总` : `${ui.year}年汇总`} ${money(grand)}`;
  const topW = Math.max(220, flowWidth(topLabel, 18) + 40);
  const svgW = Math.max(allocWidth, destWidth, topW) + pad * 2;
  const svgH = y3 + sumH + 12;
  const center = svgW / 2;
  let cursor = center - allocWidth / 2;
  groups.forEach((group) => {
    group.cx = cursor + group.groupW / 2;
    const leavesW = group.allocs.reduce((n, item) => n + item.width, 0) + gapX * Math.max(0, group.allocs.length - 1);
    let leafX = group.cx - leavesW / 2;
    group.allocs.forEach((item) => {
      item.x = leafX;
      leafX += item.width + gapX;
    });
    cursor += group.groupW + groupGap;
  });
  let destX = center - destWidth / 2;
  const destAt = new Map();
  dests.forEach((item) => {
    item.x = destX;
    destAt.set(item.id, item);
    destX += item.width + gapX;
  });
  const elbow = (x1, y1, x2, y2) => {
    const mid = (y1 + y2) / 2;
    return `M ${x1.toFixed(1)} ${y1.toFixed(1)} V ${mid.toFixed(1)} H ${x2.toFixed(1)} V ${y2.toFixed(1)}`;
  };
  const tones = FLOW_TONES.concat(FLOW_FALLBACK);
  const grads = tones.map((tone) => `<linearGradient id="ft${tone.slug}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${tone.top}"/><stop offset="100%" stop-color="${tone.fill}"/></linearGradient>`).join("");
  const topLines = groups.map((group) => `<path d="${elbow(center, y0 + topH, group.cx, y1)}" fill="none" stroke="#64748b" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"></path>`).join("");
  const sourceLines = groups.map((group) => group.allocs.map((item) => {
    const tone = flowTone(group.source);
    return `<path d="${elbow(group.cx, y1 + nodeH, item.x + item.width / 2, y2)}" fill="none" stroke="${tone.fill}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" opacity=".9"></path>`;
  }).join("")).join("");
  const destLines = groups.map((group) => group.allocs.map((item) => {
    const dest = destAt.get(item.al.toAccountId);
    const tone = flowTone(item.destName);
    const x1 = item.x + item.width / 2;
    const x2 = dest.x + dest.width / 2;
    const mid = (y2 + nodeH + y3) / 2;
    return `<path d="M ${x1.toFixed(1)} ${y2 + nodeH} C ${x1.toFixed(1)} ${mid.toFixed(1)} ${x2.toFixed(1)} ${mid.toFixed(1)} ${x2.toFixed(1)} ${y3}" fill="none" stroke="${tone.fill}" stroke-width="3.5" stroke-dasharray="8 6" stroke-linecap="round"></path>`;
  }).join("")).join("");
  const topTone = "url(#ftwage)";
  const top = `<rect x="${(center - topW / 2).toFixed(1)}" y="${y0}" width="${topW}" height="${topH}" rx="23" fill="${topTone}" filter="url(#ftshadow)"></rect><text x="${center.toFixed(1)}" y="${y0 + topH / 2}" text-anchor="middle" dominant-baseline="middle" fill="#fff" font-size="18" font-weight="700">${esc(topLabel)}</text>`;
  const sourceNodes = groups.map((group) => {
    const tone = flowTone(group.source);
    const x = group.cx - group.srcW / 2;
    return `<rect x="${x.toFixed(1)}" y="${y1}" width="${group.srcW}" height="${nodeH}" rx="14" fill="url(#ft${tone.slug})" filter="url(#ftshadow)"></rect><text x="${group.cx.toFixed(1)}" y="${y1 + 24}" text-anchor="middle" fill="#fff" font-size="15" font-weight="700">${esc(group.line1)}</text><text x="${group.cx.toFixed(1)}" y="${y1 + 46}" text-anchor="middle" fill="${tone.soft}" font-size="12">${esc(group.sub)}</text>`;
  }).join("");
  const allocNodes = groups.map((group) => group.allocs.map((item) => {
    const tone = flowTone(item.destName);
    const cx = item.x + item.width / 2;
    return `<rect x="${item.x.toFixed(1)}" y="${y2}" width="${item.width}" height="${nodeH}" rx="14" fill="url(#ft${tone.slug})" filter="url(#ftshadow)"></rect><text x="${cx.toFixed(1)}" y="${y2 + 24}" text-anchor="middle" fill="#fff" font-size="14" font-weight="700">${esc(item.line1)}</text><text x="${cx.toFixed(1)}" y="${y2 + 46}" text-anchor="middle" fill="${tone.soft}" font-size="12">${esc(item.line2)}</text>`;
  }).join("")).join("");
  const destNodes = dests.map((item) => {
    const tone = flowTone(account(item.id).name);
    return `<rect x="${item.x.toFixed(1)}" y="${y3}" width="${item.width}" height="${sumH}" rx="23" fill="${tone.pill}" stroke="${tone.fill}" stroke-width="3" filter="url(#ftshadow)"></rect><text x="${(item.x + item.width / 2).toFixed(1)}" y="${y3 + sumH / 2}" text-anchor="middle" dominant-baseline="middle" fill="${tone.ink}" font-size="14" font-weight="700">${esc(item.label)}</text>`;
  }).join("");
  return `<div class="flow-scroll"><svg class="flow-svg" viewBox="0 0 ${svgW} ${svgH}" width="${svgW}" height="${svgH}" role="img" aria-label="${esc(topLabel)}"><defs><filter id="ftshadow" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="3" stdDeviation="4" flood-color="#00000026"></feDropShadow></filter>${grads}</defs>${topLines}${sourceLines}${destLines}${top}${sourceNodes}${allocNodes}${destNodes}</svg></div>`;
}
function pageHome() {
  const cur = periodBundle(Number(ui.year), Number(ui.month));
  const prev = previousPeriod();
  const bal = round2(cur.income - cur.expense);
  const over = bal < 0;
  const rate = cur.income ? (bal / cur.income) * 100 : null;
  const title = Number(ui.month) ? `${ui.year}年${ui.month}月` : `${ui.year}年`;
  const scope = Number(ui.month) ? "当月" : "全年";
  const prevBal = prev ? round2(prev.income - prev.expense) : null;
  const months = Array.from({ length: 12 }, (_, i) => periodBundle(Number(ui.year), i + 1));
  const spent = {};
  cur.rows.filter((tx) => tx.type === "expense").forEach((tx) => { spent[tx.category] = (spent[tx.category] || 0) + Number(tx.amount); });
  const recent = cur.rows.slice().sort((a, b) => b.date.localeCompare(a.date) || b.id.localeCompare(a.id)).slice(0, 6);
  const plate = (html, span) => `<article class="bezel rise ${span}"><div class="core">${html}</div></article>`;
  const rateText = rate == null ? "暂无" : `${rate.toFixed(1)}%`;
  const rateCls = rate == null ? "" : rate < 0 ? "bad" : "good";
  const ring = rate != null && rate > 0 ? Math.max(0, Math.min(rate, 100)) : 0;
  const ringArc = ring > 0 ? `<circle cx="18" cy="18" r="15" fill="none" stroke="var(--accent)" stroke-width="3" stroke-linecap="round" stroke-dasharray="${ring} ${100 - ring}" pathLength="100" transform="rotate(-90 18 18)"></circle>` : "";
  const rateHint = rate == null ? "这段时间没有收入" : rate < 0 ? "支出超过收入" : "结余占收入的比例";
  const incomeSlices = slicesOf(cur.rows, "income");
  const expenseSlices = slicesOf(cur.rows, "expense");
  const incomeChart = incomeSlices.length ? donut(incomeSlices, ["#32c48d", "#19b6ff", "#26a56a", "#73d7b0", "#48c4e6"]) : `<p class="empty">这段时间没有收入。</p>`;
  const expenseChart = expenseSlices.length ? donut(expenseSlices, ["#19b6ff", "#32e6a4", "#ffb547", "#b388ff", "#ff7a71", "#ff80c0", "#48d2fe", "#8e8e93"]) : `<p class="empty">这段时间没有支出。</p>`;
  return `
    ${headHTML(title, `${cur.rows.length} 笔记入汇总`)}
    <section class="bento">
      ${plate(`<div class="metric-core"><p class="kicker">${over ? "超支" : "结余"}</p><div class="hero num ${over ? "bad" : "good"}">${money(Math.abs(bal))}</div>${deltaHTML("balance", bal, prevBal)}</div>`, "span-8")}
      ${plate(`<div class="stack-pair">
        <div><div class="label">收入</div><div class="value num good">${money(cur.income)}</div>${deltaHTML("income", cur.income, prev && prev.income)}</div>
        <div><div class="label">支出</div><div class="value num bad">${money(cur.expense)}</div>${deltaHTML("expense", cur.expense, prev && prev.expense)}</div>
      </div>`, "span-4")}
      ${plate(`<h2>储蓄率</h2><div class="rate-row"><svg class="ring" viewBox="0 0 36 36" aria-hidden="true"><circle cx="18" cy="18" r="15" fill="none" stroke="rgba(60,60,67,.12)" stroke-width="3"></circle>${ringArc}</svg><div><div class="value num ${rateCls}">${rateText}</div><p class="tiny">${rateHint}</p></div></div>`, "span-4")}
      ${plate(`<h2>月度收支趋势</h2>${trendChart(months)}`, "span-8")}
      ${plate(`<h2>${scope}收入构成</h2>${incomeChart}<h2 class="split-title">${scope}支出构成</h2>${expenseChart}`, "span-6")}
      ${plate(`<h2>${scope}支出排行</h2>${rankList(slicesOf(cur.rows, "expense"))}`, "span-6")}
      ${plate(`<h2>资金流向树</h2>${flowTree()}`, "span-12")}
      ${plate(`<h2>预算进度</h2>${budgetBars(spent)}`, "span-6")}
      ${plate(`<h2>最近流水</h2>${recent.length ? recent.map(txRow).join("") : `<p class="empty">还没有账。</p>`}<button class="btn ghost" data-act="page" data-page="ledger">看全部明细</button>`, "span-6")}
    </section>`;
}
function donut(slices, palette) {
  const colors = palette || PAL;
  const total = slices.reduce((n, item) => n + item[1], 0) || 1;
  let offset = 0;
  const c = 2 * Math.PI * 16;
  const arcs = slices.map((item, i) => {
    const len = item[1] / total * c;
    const node = `<circle cx="20" cy="20" r="16" fill="none" stroke="${colors[i % colors.length]}" stroke-width="6" stroke-dasharray="${len} ${c - len}" stroke-dashoffset="${-offset}"></circle>`;
    offset += len;
    return node;
  }).join("");
  return `<div class="donut-wrap"><svg class="donut" viewBox="0 0 40 40">${arcs}</svg>
    <div class="legend-list">${slices.map((item, i) => `<div><span><i class="dot" style="background:${colors[i % colors.length]}"></i>${esc(item[0])}</span><b class="num">${money(item[1])} · ${shareText(item[1], total)}</b></div>`).join("")}</div></div>`;
}
function budgetBars(spent) {
  const factor = Number(ui.month) ? 1 : 12;
  const rows = S.expenseCategories
    .map((item) => ({ name: item.name, spent: spent[item.name] || 0, budget: Number(item.budget) * factor }))
    .filter((item) => item.spent > 0 || item.budget > 0)
    .sort((a, b) => (b.budget ? b.spent / b.budget : 1) - (a.budget ? a.spent / a.budget : 1));
  if (!rows.length) return `<p class="empty">还没有预算。</p>`;
  return `<div class="budget">${rows.map((item) => {
    const pct = item.budget ? Math.round(item.spent / item.budget * 100) : 0;
    const cls = !item.budget && item.spent ? "over" : pct >= 100 ? "over" : pct >= 80 ? "mid" : "";
    const label = item.budget ? `${pct}% · ${money(item.spent)} / ${money(item.budget)}` : `${money(item.spent)} · 未设预算`;
    return `<div><div class="top"><b>${esc(item.name)}</b><span class="tiny num">${label}</span></div><div class="track ${cls}"><i style="width:${item.budget ? Math.min(pct, 100) : (item.spent ? 100 : 0)}%"></i></div></div>`;
  }).join("")}</div>`;
}
function txRow(tx) {
  const sign = tx.type === "income" ? "+" : "−";
  return `<button class="tx" data-act="edit-tx" data-id="${esc(tx.id)}">
    <span><b>${esc(tx.category)}</b>${tx.category === "平帐" ? `<i class="badge">平账</i>` : ""}${tx.include === false ? `<i class="badge">不计入</i>` : ""}<div class="note">${esc(account(tx.accountId).name)}${tx.note ? " · " + esc(tx.note) : ""}</div></span>
    <span class="amt num ${tx.type === "income" ? "in" : "out"}">${sign}${money(tx.amount)}</span>
  </button>`;
}

function filteredTx() {
  const q = ui.q.trim().toLowerCase();
  return S.transactions.filter((tx) => {
    if (!inPeriod(tx.date)) return false;
    if ((ui.type === "income" || ui.type === "expense") && tx.type !== ui.type) return false;
    if (ui.type === "ping" && tx.category !== "平帐") return false;
    if (ui.type === "off" && tx.include !== false) return false;
    if (ui.account !== "all" && tx.accountId !== ui.account) return false;
    if (!q) return true;
    return `${tx.category} ${tx.note} ${account(tx.accountId).name} ${tx.amount}`.toLowerCase().includes(q);
  }).sort((a, b) => b.date.localeCompare(a.date) || b.id.localeCompare(a.id));
}
function pageLedger() {
  const rows = filteredTx();
  const groups = [];
  rows.forEach((tx) => {
    const last = groups[groups.length - 1];
    if (!last || last.date !== tx.date) groups.push({ date: tx.date, items: [tx] });
    else last.items.push(tx);
  });
  const types = [["all", "全部"], ["income", "收入"], ["expense", "支出"], ["ping", "平账"], ["off", "不计入"]];
  return `
    ${headHTML("明细", `${rows.length} 笔`, `
      <input id="q" class="search" data-input="q" placeholder="搜索类别、备注、金额" value="${esc(ui.q)}">
      <select class="btn" data-change="account" aria-label="账户"><option value="all">全部账户</option>${S.accounts.map((item) => `<option value="${esc(item.id)}" ${ui.account === item.id ? "selected" : ""}>${esc(item.name)}</option>`).join("")}</select>`)}
    <div class="seg" style="margin-bottom:14px">${types.map(([id, name]) => `<button class="${ui.type === id ? "on" : ""}" data-act="type" data-type="${id}">${name}</button>`).join("")}</div>
    ${groups.length ? groups.map((group) => `<div class="group-h">${niceDate(group.date)}</div>${group.items.map(txRow).join("")}`).join("") : `<p class="empty">没有符合条件的流水。</p>`}`;
}

function pageAccounts() {
  const cards = S.accounts.map((item) => {
    const rows = S.transactions.filter((tx) => counted(tx) && tx.accountId === item.id && inPeriod(tx.date));
    const flowIn = S.allocations.filter((al) => al.toAccountId === item.id && inPeriod(al.date)).reduce((n, al) => n + Number(al.amount), 0);
    return `<article class="acct" style="--tint:${esc(item.tint)}">
      <div class="bank">${esc(item.bank || "账户")}${item.tail ? " · 尾号 " + esc(item.tail) : ""}</div>
      <div class="bal num">${money(accountBalance(item.id))}</div>
      <div style="font-weight:650;margin-bottom:8px">${esc(item.name)}</div>
      <div class="meta">本期收入 ${money(sum(rows, "income"))} · 支出 ${money(sum(rows, "expense"))}</div>
      <div class="meta">本期分配流入 ${money(flowIn)}，不重复计入余额</div>
    </article>`;
  }).join("");
  return `${headHTML("账户", `全部计入汇总后的净值 ${money(netWorth())}`, `<button class="btn" data-act="new-account">新账户</button>`)}
    <p class="tiny" style="margin:-8px 0 14px">余额按全部历史流水轧差，平账算在里面。资金分配只说明钱打算去哪。</p>
    <section class="acct-grid">${cards}</section>`;
}

function pageFlow() {
  const rows = S.allocations.filter((al) => inPeriod(al.date)).sort((a, b) => b.date.localeCompare(a.date));
  const byFrom = new Map();
  rows.forEach((al) => {
    if (!byFrom.has(al.fromAccountId)) byFrom.set(al.fromAccountId, []);
    byFrom.get(al.fromAccountId).push(al);
  });
  const body = rows.length ? [...byFrom.entries()].map(([id, list]) => `
    <h2 style="margin:16px 0 8px">${esc(account(id).name)}</h2>
    ${list.map((al) => `<button class="flow-row" data-act="edit-al" data-id="${esc(al.id)}">
      <span><b>${esc(al.source || "分配")} → ${esc(account(al.toAccountId).name)}</b><div class="note">${esc(al.date)}${al.note ? " · " + esc(al.note) : ""}</div></span>
      <span class="amt num">${money(al.amount)}</span>
    </button>`).join("")}`).join("") : `<p class="empty">这段时间没有分配。分配不改变账户余额。</p>`;
  return `${headHTML("资金流向", `${rows.length} 笔分配`, `<button class="btn" data-act="new-al">记一笔分配</button>`)}<article class="card">${body}</article>`;
}

function pageBudget() {
  const cur = periodBundle(Number(ui.year), Number(ui.month));
  const spent = {};
  cur.rows.filter((tx) => tx.type === "expense").forEach((tx) => { spent[tx.category] = (spent[tx.category] || 0) + Number(tx.amount); });
  const scope = Number(ui.month) ? "本月" : "全年";
  return `${headHTML("预算", `${scope}进度。分类和月预算在设置里改，全年按 12 个月相乘。`, `<button class="btn" data-act="settings">设置</button>`)}
    <article class="card">${budgetBars(spent)}</article>`;
}

function pageGoals() {
  const worth = netWorth();
  const cards = S.goals.map((goal) => {
    const pct = goal.target ? Math.max(0, worth / Number(goal.target) * 100) : 0;
    const shown = Math.min(pct, 100);
    return `<article class="card goal">
      <svg class="ring" viewBox="0 0 36 36">
        <circle cx="18" cy="18" r="15" fill="none" stroke="rgba(60,60,67,.12)" stroke-width="3"></circle>
        <circle cx="18" cy="18" r="15" fill="none" stroke="#007aff" stroke-width="3" stroke-linecap="round" stroke-dasharray="${shown} ${100 - shown}" pathLength="100" transform="rotate(-90 18 18)"></circle>
      </svg>
      <div>
        <input value="${esc(goal.name)}" data-change="goal-name" data-id="${esc(goal.id)}" aria-label="目标名称">
        <div class="row2" style="margin-top:8px">
          <input class="num" type="number" min="0" step="100" value="${Number(goal.target)}" data-change="goal-target" data-id="${esc(goal.id)}" aria-label="目标金额">
          <input type="date" value="${esc(goal.due || "")}" data-change="goal-due" data-id="${esc(goal.id)}" aria-label="目标日期">
        </div>
        <p class="tiny">已达 ${money(worth)} · ${pct.toFixed(1)}% · 还差 ${money(Math.max(0, goal.target - worth))}</p>
      </div>
    </article>`;
  }).join("");
  return `${headHTML("储蓄目标", `按全部计入汇总的净值 ${money(worth)} 衡量，和 Excel 全年结余同一口径。`, `<button class="btn" data-act="add-goal">新目标</button>`)}
    <section class="goal-grid">${cards}</section>
    <p class="tiny" style="margin-top:16px">Windows 现在用这份账。iOS 以后读同一个 ledger.json（schema 1），不再另做一套分类和余额规则。</p>`;
}

function render() {
  if (!S) return;
  persistUi();
  const focus = document.activeElement;
  const focusId = focus && focus.id;
  const pos = focus && focus.selectionStart;
  const pages = { home: pageHome, ledger: pageLedger, accounts: pageAccounts, flow: pageFlow, budget: pageBudget, goals: pageGoals };
  const view = $("#view");
  const pageChanged = shownPage !== ui.page;
  shownPage = ui.page;
  $("#side").innerHTML = sideHTML();
  paintAppName();
  view.innerHTML = (pages[ui.page] || pageHome)();
  if (pageChanged) {
    view.classList.remove("enter");
    void view.offsetWidth;
    view.classList.add("enter");
    clearTimeout(render._enter);
    render._enter = setTimeout(() => view.classList.remove("enter"), 720);
  }
  paintDock();
  if (focusId) {
    const el = document.getElementById(focusId);
    if (el) {
      el.focus();
      if (pos != null && el.setSelectionRange) {
        try { el.setSelectionRange(pos, pos); } catch (err) { /* date and number inputs */ }
      }
    }
  }
}

function chip(list, selected, act) {
  return `<div class="chips">${list.map((item) => {
    const id = typeof item === "string" ? item : item.id;
    const name = typeof item === "string" ? item : item.name;
    return `<button type="button" class="chip ${selected === id ? "on" : ""}" data-act="${act}" data-value="${esc(id)}">${esc(name)}</button>`;
  }).join("")}</div>`;
}
function openSheet(html, extraClass) {
  const bd = $("#backdrop");
  bd.innerHTML = `<div class="sheet ${extraClass || ""}" role="dialog" aria-modal="true">${html}</div>`;
  bd.hidden = false;
}
function categoryNames(type) {
  return type === "income" ? S.incomeCategories.slice() : S.expenseCategories.map((item) => item.name);
}
const WALL_SWATCHES = ["#8ebfff", "#7ec8c3", "#9ee0c8", "#f3c6a5", "#f0b4c4", "#c7b4ef", "#f2d48a", "#a9c4a2", "#8aa0b8", "#e7a08a", "#b7d4f0", "#d5c4b0"];
const WALL_VARS = ["--wall", "--wall-dark", "--orb-a", "--orb-b", "--orb-c", "--orb-a-dark", "--orb-b-dark", "--orb-c-dark", "--wall-image"];
function normalizeHex(value) {
  const raw = String(value || "").trim().toLowerCase();
  if (/^#[0-9a-f]{3}$/.test(raw)) return "#" + [...raw.slice(1)].map((ch) => ch + ch).join("");
  return /^#[0-9a-f]{6}$/.test(raw) ? raw : "";
}
function hslHex(h, s, l) {
  h = ((h % 360) + 360) % 360;
  s = Math.max(0, Math.min(1, s));
  l = Math.max(0, Math.min(1, l));
  const a = s * Math.min(l, 1 - l);
  const f = (n) => {
    const k = (n + h / 30) % 12;
    const c = l - a * Math.max(Math.min(k - 3, 9 - k, 1), -1);
    return Math.round(c * 255).toString(16).padStart(2, "0");
  };
  return "#" + f(0) + f(8) + f(4);
}
function wallTones(hex) {
  const n = parseInt(hex.slice(1), 16);
  const r = ((n >> 16) & 255) / 255;
  const g = ((n >> 8) & 255) / 255;
  const b = (n & 255) / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  let h = 0;
  let s = 0;
  if (d) {
    s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
    h *= 60;
  }
  const sat = Math.max(0.28, Math.min(0.62, s || 0.42));
  return {
    wall: hslHex(h, sat * 0.45, 0.86),
    wallDark: hslHex(h, Math.min(0.46, sat), 0.13),
    a: hslHex(h, sat, 0.74),
    b: hslHex(h + 36, sat * 0.85, 0.76),
    c: hslHex(h - 28, sat * 0.9, 0.78),
    aDark: hslHex(h, sat, 0.32),
    bDark: hslHex(h + 36, sat * 0.8, 0.28),
    cDark: hslHex(h - 28, sat * 0.85, 0.34)
  };
}
function storedWall() {
  try { return localStorage.getItem("ledger-bg-image") || ""; } catch (err) { return ""; }
}
function applyWall() {
  const root = document.documentElement;
  WALL_VARS.forEach((name) => root.style.removeProperty(name));
  document.body.classList.remove("has-photo");
  let mode = ui.wall || "";
  if (mode === "image") {
    const data = storedWall();
    if (!data.startsWith("data:image/")) {
      ui.wall = "";
      persistUi();
      return;
    }
    root.style.setProperty("--wall-image", `url("${data}")`);
    document.body.classList.add("has-photo");
    return;
  }
  const hex = normalizeHex(mode);
  if (mode && !hex) { ui.wall = ""; persistUi(); return; }
  if (!hex) return;
  ui.wall = hex;
  const tone = wallTones(hex);
  root.style.setProperty("--wall", tone.wall);
  root.style.setProperty("--wall-dark", tone.wallDark);
  root.style.setProperty("--orb-a", tone.a);
  root.style.setProperty("--orb-b", tone.b);
  root.style.setProperty("--orb-c", tone.c);
  root.style.setProperty("--orb-a-dark", tone.aDark);
  root.style.setProperty("--orb-b-dark", tone.bDark);
  root.style.setProperty("--orb-c-dark", tone.cDark);
}
function paintWallSelection() {
  const mode = ui.wall || "";
  const custom = normalizeHex(mode);
  document.querySelectorAll(".palette .swatch").forEach((el) => {
    if (el.classList.contains("swatch-pick")) el.classList.toggle("on", !!custom && !WALL_SWATCHES.includes(custom));
    else if (el.dataset.act === "wall-default") el.classList.toggle("on", !mode);
    else el.classList.toggle("on", el.dataset.value === mode);
  });
}
function chooseWall(value) {
  ui.wall = value;
  persistUi();
  applyWall();
  paintWallSelection();
}
function wallHTML() {
  const mode = ui.wall || "";
  const custom = normalizeHex(mode);
  const pick = custom || "#8ebfff";
  const hasImage = storedWall().startsWith("data:image/");
  const swatches = WALL_SWATCHES.map((hex) => `<button type="button" class="swatch ${mode === hex ? "on" : ""}" style="background:${hex}" data-act="wall-color" data-value="${hex}" aria-label="背景 ${hex}"></button>`).join("");
  const imageBtn = mode === "image"
    ? `<button class="btn" data-act="wall-clear">去掉图片</button>`
    : (hasImage ? `<button class="btn" data-act="wall-use">用已导入的图片</button>` : "");
  return `<h3>背景</h3>
    <p class="tiny">色盘决定壁纸颜色，也可以导入自己的图片。图片只留在这台设备上，不进账本。</p>
    <div class="palette">
      <button type="button" class="swatch swatch-default ${mode ? "" : "on"}" data-act="wall-default" aria-label="默认背景"></button>
      ${swatches}
      <label class="swatch swatch-pick ${custom && !WALL_SWATCHES.includes(custom) ? "on" : ""}">
        <input id="wallPick" type="color" value="${pick}" data-input="wall-color" data-change="wall-color" aria-label="色盘">
      </label>
    </div>
    <div class="set-actions">
      <button class="btn" data-act="wall-image">导入图片</button>
      ${imageBtn}
    </div>
    ${mode === "image" ? `<div class="wall-preview" role="img" aria-label="当前背景"></div>` : ""}`;
}
function fitWall(file) {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const img = new Image();
    img.onload = () => {
      const max = 1600;
      const scale = Math.min(1, max / Math.max(img.naturalWidth || 1, img.naturalHeight || 1));
      const canvas = document.createElement("canvas");
      canvas.width = Math.max(1, Math.round((img.naturalWidth || 1) * scale));
      canvas.height = Math.max(1, Math.round((img.naturalHeight || 1) * scale));
      canvas.getContext("2d").drawImage(img, 0, 0, canvas.width, canvas.height);
      URL.revokeObjectURL(url);
      let quality = 0.82;
      let data = canvas.toDataURL("image/jpeg", quality);
      while (data.length > 1400000 && quality > 0.5) {
        quality = Math.round((quality - 0.1) * 10) / 10;
        data = canvas.toDataURL("image/jpeg", quality);
      }
      resolve(data);
    };
    img.onerror = () => { URL.revokeObjectURL(url); reject(new Error("这张图打不开")); };
    img.src = url;
  });
}
async function useWallFile(file) {
  if (!file) return;
  if (!/^image\//.test(file.type) && !/\.(png|jpe?g|webp|gif|bmp|heic|heif)$/i.test(file.name)) return toast("请选一张图片", true);
  if (file.size > 20 * 1024 * 1024) return toast("图片请小于 20MB", true);
  let data;
  try { data = await fitWall(file); }
  catch (err) { return toast(err.message || "这张图打不开", true); }
  try { localStorage.setItem("ledger-bg-image", data); }
  catch (err) { return toast("这张图太大，换一张小一点的", true); }
  chooseWall("image");
  if (!$("#backdrop").hidden) showSettings();
  toast("已换上这张图片");
}
function showSettings() {
  const tab = settingsTab === "income" ? "income" : "expense";
  settingsTab = tab;
  const rows = tab === "income"
    ? S.incomeCategories.map((name, index) => `<div class="editor income"><input value="${esc(name)}" data-change="inc-name" data-index="${index}" aria-label="收入类别"><button class="btn" data-act="del-inc" data-index="${index}" aria-label="删除${esc(name)}">×</button></div>`).join("")
    : S.expenseCategories.map((item, index) => `<div class="editor"><input value="${esc(item.name)}" data-change="exp-name" data-index="${index}" aria-label="支出类别"><input class="num" type="number" min="0" step="1" value="${Number(item.budget)}" data-change="budget" data-index="${index}" aria-label="${esc(item.name)}的月预算"><button class="btn" data-act="del-exp" data-index="${index}" aria-label="删除${esc(item.name)}">×</button></div>`).join("");
  openSheet(`
    <h2>设置</h2>
    <label class="field">
      <span>名称</span>
      <input id="appName" maxlength="24" value="${esc(appName())}" data-input="app-name" data-change="app-name" aria-label="名称" autocomplete="off" spellcheck="false">
    </label>
    <p class="tiny">显示在左上角和窗口标题。只留在这台设备上，不进账本。</p>
    ${wallHTML()}
    <h3>分类</h3>
    <p class="tiny">记账、预算和底栏共用这份分类。改名会一起改已有流水${tab === "income" ? "，也会改同名的分配来源" : ""}。${tab === "expense" ? "右边是每月预算，单位元。" : ""}</p>
    <div class="seg" style="margin:10px 0">
      <button class="${tab === "expense" ? "on" : ""}" data-act="set-tab" data-value="expense">支出</button>
      <button class="${tab === "income" ? "on" : ""}" data-act="set-tab" data-value="income">收入</button>
    </div>
    ${rows || `<p class="empty">还没有分类。</p>`}
    <button class="btn" data-act="${tab === "income" ? "add-inc" : "add-exp"}">加一个分类</button>
    <h3>导入导出</h3>
    <div class="set-actions">
      <button class="btn" data-act="export-xlsx">导出 Excel</button>
      <button class="btn" data-act="export-json">导出 JSON 备份</button>
      <button class="btn" data-act="import-xlsx">从 Excel 覆盖导入</button>
      <button class="btn" data-act="import-json">从 JSON 恢复</button>
    </div>
    <div class="sheet-actions"><span></span><button class="btn primary" data-act="close">完成</button></div>`, "wide");
}
function addCategory(type) {
  settingsTab = type;
  if (type === "income") S.incomeCategories.push("新收入");
  else S.expenseCategories.push({ name: "新支出", budget: 0 });
  scheduleSave();
  render();
  showSettings();
  const inputs = document.querySelectorAll(type === "income" ? "[data-change='inc-name']" : "[data-change='exp-name']");
  const last = inputs[inputs.length - 1];
  if (last) { last.focus(); last.select(); }
}
function removeCategory(type, index) {
  const name = categoryNames(type)[index];
  if (name == null) return;
  const used = S.transactions.filter((tx) => tx.type === type && tx.category === name).length;
  if (used && !confirm(`「${name}」还有 ${used} 笔流水。删除分类后，这些旧账仍保留原来的名字。`)) return;
  if (type === "income") S.incomeCategories.splice(index, 1);
  else S.expenseCategories.splice(index, 1);
  if (ui.qCat === name) ui.qCat = "";
  settingsTab = type;
  scheduleSave();
  render();
  showSettings();
}
function renameCategory(type, index, raw) {
  const names = categoryNames(type);
  if (names[index] == null) return;
  const prev = names[index];
  const name = String(raw || "").trim() || "未命名";
  if (name === prev) return;
  if (names.some((item, i) => i !== index && item === name)) {
    toast("已经有这个分类", true);
    showSettings();
    return;
  }
  if (type === "income") S.incomeCategories[index] = name;
  else S.expenseCategories[index].name = name;
  S.transactions.forEach((tx) => { if (tx.type === type && tx.category === prev) tx.category = name; });
  if (type === "income") S.allocations.forEach((al) => { if (al.source === prev) al.source = name; });
  if (ui.qCat === prev) ui.qCat = name;
  scheduleSave();
  render();
  showSettings();
}
function closeSheet() {
  $("#backdrop").hidden = true;
  $("#backdrop").innerHTML = "";
  draft = null;
}
function readTxDraft() {
  if (!$("#fAmount") || !draft || draft.kind !== "tx") return;
  draft.amount = $("#fAmount").value;
  draft.date = $("#fDate").value;
  draft.note = $("#fNote").value;
  draft.include = $("#fInc").checked;
}
function showTx(existing) {
  draft = existing ? { ...existing, amount: String(existing.amount), kind: "tx" } : {
    kind: "tx", id: null, date: today(), type: "expense", category: "", accountId: S.accounts[0]?.id || "", amount: "", note: "", include: true
  };
  paintTx();
}
function paintTx() {
  readTxDraft();
  const list = cats(draft.type);
  if (draft.category && !list.includes(draft.category)) list.unshift(draft.category);
  openSheet(`
    <h2>${draft.id ? "编辑流水" : "记一笔"}</h2>
    <div class="seg" style="margin-bottom:14px">
      <button class="${draft.type === "expense" ? "on" : ""}" data-act="draft-type" data-value="expense">支出</button>
      <button class="${draft.type === "income" ? "on" : ""}" data-act="draft-type" data-value="income">收入</button>
    </div>
    <label class="field"><span>金额</span><input id="fAmount" class="amount-input num" inputmode="decimal" value="${esc(draft.amount)}" placeholder="0"></label>
    <label class="field"><span>日期</span><input id="fDate" type="date" value="${esc(draft.date)}"></label>
    <div class="field"><span>类别</span>${chip(list, draft.category, "draft-cat")}</div>
    <div class="field"><span>账户</span>${chip(S.accounts, draft.accountId, "draft-acc")}</div>
    <label class="field"><span>备注</span><input id="fNote" value="${esc(draft.note)}" placeholder="可空"></label>
    <label class="check"><input id="fInc" type="checkbox" ${draft.include !== false ? "checked" : ""}>计入收支汇总</label>
    <div class="sheet-actions">
      <div>${draft.id ? `<button class="btn danger" data-act="del-tx" data-id="${esc(draft.id)}">删除</button>` : ""}</div>
      <div><button class="btn" data-act="close">取消</button> <button class="btn primary" data-act="save-tx">保存</button></div>
    </div>`);
  $("#fAmount")?.focus();
}
function readAl() {
  if (!draft || draft.kind !== "al" || !$("#fAmount")) return;
  draft.amount = $("#fAmount").value;
  draft.date = $("#fDate").value;
  draft.note = $("#fNote").value;
}
function showAl(existing) {
  if (existing && existing.kind === "al" && $("#fAmount")) readAl();
  else draft = existing ? { ...existing, amount: String(existing.amount), kind: "al" } : {
    kind: "al", id: null, date: today(), source: "工资", fromAccountId: "salary", toAccountId: "life", amount: "", note: ""
  };
  const sources = [...new Set(["工资", "绩效", "奖金", "其他", "储蓄", ...S.incomeCategories, ...S.allocations.map((item) => item.source)].filter(Boolean))];
  openSheet(`
    <h2>${draft.id ? "编辑分配" : "记一笔分配"}</h2>
    <p class="tiny">这只记录收入打算流去哪，不会再改账户余额。</p>
    <label class="field"><span>金额</span><input id="fAmount" class="amount-input num" inputmode="decimal" value="${esc(draft.amount)}"></label>
    <label class="field"><span>日期</span><input id="fDate" type="date" value="${esc(draft.date)}"></label>
    <div class="field"><span>来源</span>${chip(sources, draft.source, "draft-src")}</div>
    <div class="field"><span>从</span>${chip(S.accounts, draft.fromAccountId, "draft-from")}</div>
    <div class="field"><span>到</span>${chip(S.accounts, draft.toAccountId, "draft-to")}</div>
    <label class="field"><span>备注</span><input id="fNote" value="${esc(draft.note || "")}"></label>
    <div class="sheet-actions">
      <div>${draft.id ? `<button class="btn danger" data-act="del-al" data-id="${esc(draft.id)}">删除</button>` : ""}</div>
      <div><button class="btn" data-act="close">取消</button> <button class="btn primary" data-act="save-al">保存</button></div>
    </div>`);
}
function quickType() { return ui.qType === "income" ? "income" : "expense"; }
function quickAccount() {
  return S.accounts.some((item) => item.id === ui.qAccount) ? ui.qAccount : (S.accounts[0]?.id || "");
}
function paintDock() {
  const dock = $("#dock");
  if (!dock) return;
  dock.hidden = false;
  dock.querySelectorAll("[data-act='q-type']").forEach((button) => button.classList.toggle("on", button.dataset.value === quickType()));
  const type = quickType();
  const freq = {};
  S.transactions.forEach((tx) => { if (tx.type === type) freq[tx.category] = (freq[tx.category] || 0) + 1; });
  const list = cats(type).sort((a, b) => (a === ui.qCat ? -1 : b === ui.qCat ? 1 : (freq[b] || 0) - (freq[a] || 0)));
  $("#qCats").innerHTML = list.map((name) => `<button type="button" class="chip ${ui.qCat === name ? "on" : ""}" data-act="q-cat" data-value="${esc(name)}">${esc(name)}</button>`).join("");
  const acc = account(quickAccount());
  $("#qAccount").textContent = acc.name || "账户";
}
function quickDate() {
  const el = $("#qDate");
  if (!el) return today();
  const raw = el.value;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(raw)) {
    el.focus();
    toast("先选日期", true);
    return "";
  }
  return raw;
}
function commitQuick(category) {
  const amount = parseAmount($("#qAmount").value);
  const cat = category || ui.qCat;
  if (amount == null) { $("#qAmount").focus(); return toast("先填金额", true); }
  if (!cat) return toast("点一个类别", true);
  const accountId = quickAccount();
  if (!accountId) return toast("先加一个账户", true);
  const date = quickDate();
  if (!date) return;
  const type = quickType();
  S.transactions.push({ id: "tx" + Date.now().toString(36), date, type, category: cat, accountId, amount, note: "", include: true });
  ui.qCat = cat;
  ui.qType = type;
  ui.qAccount = accountId;
  if (yearOf(date) !== Number(ui.year)) ui.year = yearOf(date);
  if (Number(ui.month) && monthOf(date) !== Number(ui.month)) ui.month = monthOf(date);
  $("#qAmount").value = "";
  mutate();
  const when = date === today() ? "" : ` · ${Number(date.slice(5, 7))}月${Number(date.slice(8, 10))}日`;
  toast("已记下 " + money(amount) + when);
  $("#qAmount").focus();
}
function parseAmount(raw) {
  const n = Number(String(raw).replace(/,/g, "").trim());
  if (!Number.isFinite(n) || n <= 0) return null;
  return round2(n);
}
async function flush() {
  clearTimeout(saveTimer);
  const res = await fetch("/api/state", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify(S) });
  if (!res.ok) throw new Error(await res.text());
  saveLabel = "已保存";
}
function download(filename, blob) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = filename;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

function onClick(event) {
  const node = event.target.closest("[data-act]");
  if (!node) {
    if (event.target.id === "backdrop") closeSheet();
    return;
  }
  const act = node.dataset.act;
  const id = node.dataset.id;
  if (act === "q-type") { ui.qType = node.dataset.value; ui.qCat = ""; persistUi(); paintDock(); $("#qAmount").focus(); return; }
  if (act === "q-account") {
    const ids = S.accounts.map((item) => item.id);
    if (!ids.length) return;
    ui.qAccount = ids[(ids.indexOf(quickAccount()) + 1) % ids.length];
    persistUi();
    paintDock();
    return;
  }
  if (act === "q-cat") {
    ui.qCat = node.dataset.value;
    if (parseAmount($("#qAmount").value) == null) { persistUi(); paintDock(); $("#qAmount").focus(); return; }
    return commitQuick(node.dataset.value);
  }
  if (act === "page") { ui.page = node.dataset.page; closeSheet(); render(); return; }
  if (act === "month") { ui.month = Number(node.dataset.month); render(); return; }
  if (act === "type") { ui.type = node.dataset.type; render(); return; }
  if (act === "new-tx") return showTx(null);
  if (act === "edit-tx") return showTx(S.transactions.find((tx) => tx.id === id));
  if (act === "new-al") return showAl(null);
  if (act === "edit-al") return showAl(S.allocations.find((al) => al.id === id));
  if (act === "close") return closeSheet();
  if (act === "draft-type") { readTxDraft(); draft.type = node.dataset.value; draft.category = ""; paintTx(); return; }
  if (act === "draft-cat") { readTxDraft(); draft.category = node.dataset.value; paintTx(); return; }
  if (act === "draft-acc") { readTxDraft(); draft.accountId = node.dataset.value; paintTx(); return; }
  if (act === "draft-src") { draft.source = node.dataset.value; showAl(draft); return; }
  if (act === "draft-from") { draft.fromAccountId = node.dataset.value; showAl(draft); return; }
  if (act === "draft-to") { draft.toAccountId = node.dataset.value; showAl(draft); return; }
  if (act === "save-tx") return saveTx();
  if (act === "save-al") return saveAl();
  if (act === "del-tx") return removeTx(id, node);
  if (act === "del-al") return removeAl(id, node);
  if (act === "settings") return showSettings();
  if (act === "set-tab") { settingsTab = node.dataset.value; showSettings(); return; }
  if (act === "add-inc") return addCategory("income");
  if (act === "add-exp") return addCategory("expense");
  if (act === "del-inc") return removeCategory("income", Number(node.dataset.index));
  if (act === "del-exp") return removeCategory("expense", Number(node.dataset.index));
  if (act === "add-goal") { S.goals.push({ id: "g" + Date.now().toString(36), name: "新目标", target: 10000, due: today() }); mutate(); return; }
  if (act === "new-account") return openAccountSheet();
  if (act === "save-account") return saveAccount();
  if (act === "export-json") { download("记账备份.json", new Blob([JSON.stringify(S, null, 2)], { type: "application/json" })); return; }
  if (act === "export-xlsx") return exportXlsx();
  if (act === "import-xlsx") { $("#pickXlsx").click(); return; }
  if (act === "import-json") { $("#pickJson").click(); return; }
  if (act === "wall-default") { chooseWall(""); showSettings(); return; }
  if (act === "wall-color") { chooseWall(node.dataset.value); showSettings(); return; }
  if (act === "wall-image") { $("#pickWall").click(); return; }
  if (act === "wall-use") { chooseWall("image"); showSettings(); return; }
  if (act === "wall-clear") {
    try { localStorage.removeItem("ledger-bg-image"); } catch (err) { /* keep the color wallpaper */ }
    chooseWall("");
    showSettings();
  }
}
function saveTx() {
  readTxDraft();
  const amount = parseAmount(draft.amount);
  if (amount == null) return toast("金额要大于 0", true);
  if (!draft.date) return toast("请选日期", true);
  if (!draft.category) return toast("请选类别", true);
  if (!draft.accountId) return toast("请选账户", true);
  const row = { id: draft.id || ("tx" + Date.now().toString(36)), date: draft.date, type: draft.type, category: draft.category, accountId: draft.accountId, amount, note: draft.note.trim(), include: draft.include !== false };
  if (draft.type === "income" && !S.incomeCategories.includes(row.category)) S.incomeCategories.push(row.category);
  if (draft.type === "expense" && !S.expenseCategories.some((item) => item.name === row.category)) S.expenseCategories.push({ name: row.category, budget: 0 });
  const index = S.transactions.findIndex((tx) => tx.id === row.id);
  if (index >= 0) S.transactions[index] = row;
  else S.transactions.push(row);
  closeSheet();
  mutate();
}
function saveAl() {
  readAl();
  const amount = parseAmount(draft.amount);
  if (amount == null) return toast("金额要大于 0", true);
  if (!draft.date || !draft.fromAccountId || !draft.toAccountId) return toast("日期和账户都要填", true);
  const row = { id: draft.id || ("al" + Date.now().toString(36)), date: draft.date, source: draft.source || "", fromAccountId: draft.fromAccountId, toAccountId: draft.toAccountId, amount, note: (draft.note || "").trim() };
  const index = S.allocations.findIndex((al) => al.id === row.id);
  if (index >= 0) S.allocations[index] = row;
  else S.allocations.push(row);
  closeSheet();
  mutate();
}
function removeTx(id, node) {
  if (node.dataset.sure !== "1") { node.dataset.sure = "1"; node.textContent = "确认删除"; return; }
  S.transactions = S.transactions.filter((tx) => tx.id !== id);
  closeSheet();
  mutate();
}
function removeAl(id, node) {
  if (node.dataset.sure !== "1") { node.dataset.sure = "1"; node.textContent = "确认删除"; return; }
  S.allocations = S.allocations.filter((al) => al.id !== id);
  closeSheet();
  mutate();
}
function openAccountSheet() {
  openSheet(`<h2>新账户</h2>
    <label class="field"><span>名称</span><input id="aName" placeholder="例如 信用卡"></label>
    <div class="row2"><label class="field"><span>银行</span><input id="aBank"></label><label class="field"><span>尾号</span><input id="aTail"></label></div>
    <div class="sheet-actions"><span></span><div><button class="btn" data-act="close">取消</button> <button class="btn primary" data-act="save-account">保存</button></div></div>`);
  $("#aName").focus();
}
function saveAccount() {
  const name = $("#aName").value.trim();
  if (!name) return toast("请填写名称", true);
  S.accounts.push({ id: "ac" + Date.now().toString(36), name, bank: $("#aBank").value.trim(), tail: $("#aTail").value.trim(), tint: "#8e8e93" });
  closeSheet();
  mutate();
}
async function exportXlsx() {
  try {
    await flush();
    download("记账导出.xlsx", new Blob([ledgerXlsx.build(S)], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }));
  } catch (err) { toast(err.message, true); }
}
window.ledgerPullInbox = async function () {
  try {
    const res = await fetch("/api/inbox");
    if (res.status === 204) return;
    const name = decodeURIComponent(res.headers.get("X-Filename") || "");
    const bytes = await res.arrayBuffer();
    if (/\.json$/i.test(name)) {
      const data = JSON.parse(new TextDecoder().decode(bytes));
      if (!data.transactions) throw new Error("这不是账本备份");
      S = data;
    } else {
      S = await ledgerXlsx.parse(bytes);
    }
    closeSheet();
    mutate();
    toast("已导入");
  } catch (err) { toast(err.message, true); }
};
function onChange(event) {
  const node = event.target.closest("[data-change]");
  if (!node) return;
  const key = node.dataset.change;
  if (key === "app-name") {
    const name = cleanAppName(node.value);
    if (!name || name === DEFAULT_APP_NAME) delete ui.appName;
    else ui.appName = name;
    persistUi();
    node.value = appName();
    paintAppName();
    return;
  }
  if (key === "wall-color") {
    const hex = normalizeHex(node.value);
    if (!hex) return;
    chooseWall(hex);
    if ($(".wall-preview")) showSettings();
    return;
  }
  if (key === "year") { ui.year = Number(node.value); render(); return; }
  if (key === "account") { ui.account = node.value; render(); return; }
  if (key === "budget") { S.expenseCategories[node.dataset.index].budget = Number(node.value) || 0; scheduleSave(); render(); return; }
  if (key === "exp-name") return renameCategory("expense", Number(node.dataset.index), node.value);
  if (key === "inc-name") return renameCategory("income", Number(node.dataset.index), node.value);
  const goal = S.goals.find((item) => item.id === node.dataset.id);
  if (!goal) return;
  if (key === "goal-name") goal.name = node.value.trim() || "目标";
  if (key === "goal-target") goal.target = Number(node.value) || 0;
  if (key === "goal-due") goal.due = node.value;
  scheduleSave();
  if (key === "goal-target") render();
}
function onInput(event) {
  const node = event.target.closest("[data-input]");
  if (!node) return;
  if (node.dataset.input === "app-name") {
    const name = cleanAppName(node.value);
    if (!name || name === DEFAULT_APP_NAME) delete ui.appName;
    else ui.appName = name;
    persistUi();
    paintAppName();
    return;
  }
  if (node.dataset.input === "wall-color") {
    const hex = normalizeHex(node.value);
    if (hex) chooseWall(hex);
    return;
  }
  if (node.dataset.input === "q") { ui.q = node.value; render(); }
}

$("#pickWall").addEventListener("change", async (event) => {
  const file = event.target.files[0];
  event.target.value = "";
  await useWallFile(file);
});
$("#pickJson").addEventListener("change", async (event) => {
  const file = event.target.files[0];
  event.target.value = "";
  if (!file) return;
  if (!confirm("用这个 JSON 覆盖当前账本？")) return;
  try {
    const data = JSON.parse(await file.text());
    if (!data.transactions) throw new Error("这不是账本备份");
    S = data;
    mutate();
    toast("已从 JSON 恢复");
  } catch (err) { toast(err.message, true); }
});
$("#pickXlsx").addEventListener("change", async (event) => {
  const file = event.target.files[0];
  event.target.value = "";
  if (!file) return;
  if (!confirm("用这份 Excel 覆盖当前账本？应用里还没导出的修改会丢掉。")) return;
  try {
    S = await ledgerXlsx.parse(await file.arrayBuffer());
    closeSheet();
    render();
    toast("已从 Excel 导入");
  } catch (err) { toast(err.message, true); }
});
const glassSel = ".side, .core, .card, .acct, .sheet";
if (!matchMedia("(prefers-reduced-motion: reduce)").matches && !matchMedia("(prefers-reduced-transparency: reduce)").matches) {
  let sheenFrame = 0;
  let sheenEvent = null;
  document.addEventListener("pointermove", (event) => {
    sheenEvent = event;
    if (sheenFrame) return;
    sheenFrame = requestAnimationFrame(() => {
      sheenFrame = 0;
      const target = sheenEvent.target;
      const el = target && target.closest ? target.closest(glassSel) : null;
      if (!el) return;
      const box = el.getBoundingClientRect();
      el.style.setProperty("--sx", ((sheenEvent.clientX - box.left) / (box.width || 1) * 100).toFixed(1) + "%");
      el.style.setProperty("--sy", ((sheenEvent.clientY - box.top) / (box.height || 1) * 100).toFixed(1) + "%");
    });
  }, { passive: true });
}
if (window.visualViewport) {
  const liftDock = () => {
    const dock = $(".dock");
    if (!dock) return;
    const overlap = Math.max(0, window.innerHeight - visualViewport.height - visualViewport.offsetTop);
    dock.style.bottom = overlap ? overlap + 12 + "px" : "";
  };
  visualViewport.addEventListener("resize", liftDock);
  visualViewport.addEventListener("scroll", liftDock);
}
document.body.addEventListener("click", onClick);
document.body.addEventListener("change", onChange);
document.body.addEventListener("input", onInput);
$("#dock").addEventListener("submit", (event) => { event.preventDefault(); commitQuick(); });
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") closeSheet();
  const tag = document.activeElement?.tagName;
  if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") return;
  if (!$("#backdrop").hidden) return;
  if (event.key === "n" || event.key === "N") { event.preventDefault(); showTx(null); return; }
  if (/^[0-9.]$/.test(event.key) && !event.ctrlKey && !event.metaKey && !event.altKey) {
    event.preventDefault();
    const el = $("#qAmount");
    el.focus();
    el.value += event.key;
  }
});

applyWall();
paintAppName();
if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.saveFile) {
  $(".dock-date")?.remove();
} else {
  document.body.classList.add("has-qdate");
  const qDate = $("#qDate");
  if (qDate) qDate.value = today();
}

async function boot() {
  try {
    const res = await fetch("/api/state");
    if (!res.ok) throw new Error(await res.text());
    S = await res.json();
    S.settings = S.settings || { hidePing: false };
    S.goals = S.goals || [];
    S.allocations = S.allocations || [];
    render();
  } catch (err) {
    $("#view").innerHTML = `<p class="empty">没有连上本地账本。<br>${esc(err.message)}</p>`;
  }
}
boot();
