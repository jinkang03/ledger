/* schema 1 Excel 读写。和 windows/launch.py 的 workbook_to_state、build_xlsx 对齐。 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  root.ledgerXlsx = api;
})(typeof globalThis !== "undefined" ? globalThis : this, function () {
  const KNOWN_ACCOUNTS = [
    { id: "salary", name: "工资卡", bank: "示例银行", tail: "0001", tint: "#007aff" },
    { id: "life", name: "生活卡", bank: "示例银行", tail: "0002", tint: "#34c759" },
    { id: "save", name: "储蓄卡", bank: "示例银行", tail: "0003", tint: "#ff9f0a" },
    { id: "loan", name: "月供卡", bank: "示例银行", tail: "0004", tint: "#5e5ce6" }
  ];
  const DEFAULT_GOALS = [
    { id: "g2026", name: "今年年底", target: 10000, due: "2026-12-31" },
    { id: "g2027m", name: "明年年中", target: 20000, due: "2027-06-30" },
    { id: "g2027", name: "明年年底", target: 30000, due: "2027-12-31" }
  ];
  const BUILTIN_DATES = new Set([14, 15, 16, 17, 18, 19, 20, 21, 22, 45, 46, 47]);

  function norm(value) {
    if (value == null) return "";
    return String(value).trim();
  }

  function md5hex(text) {
    const bytes = new TextEncoder().encode(text);
    const n = bytes.length;
    const bitLen = n * 8;
    const withPad = n + 1;
    const zero = (64 - ((withPad + 8) % 64)) % 64;
    const total = withPad + zero + 8;
    const buf = new Uint8Array(total);
    buf.set(bytes);
    buf[n] = 0x80;
    const view = new DataView(buf.buffer);
    view.setUint32(total - 8, bitLen >>> 0, true);
    view.setUint32(total - 4, Math.floor(bitLen / 0x100000000), true);
    let a = 0x67452301, b = 0xefcdab89, c = 0x98badcfe, d = 0x10325476;
    const f = [(x, y, z) => (x & y) | (~x & z), (x, y, z) => (x & z) | (y & ~z), (x, y, z) => x ^ y ^ z, (x, y, z) => y ^ (x | ~z)];
    const s = [
      [7, 12, 17, 22],
      [5, 9, 14, 20],
      [4, 11, 16, 23],
      [6, 10, 15, 21]
    ];
    const k = new Uint32Array(64);
    for (let i = 0; i < 64; i++) k[i] = Math.floor(Math.abs(Math.sin(i + 1)) * 0x100000000);
    for (let off = 0; off < total; off += 64) {
      const w = new Uint32Array(16);
      for (let i = 0; i < 16; i++) w[i] = view.getUint32(off + i * 4, true);
      let aa = a, bb = b, cc = c, dd = d;
      for (let i = 0; i < 64; i++) {
        const g = i < 16 ? i : i < 32 ? (5 * i + 1) % 16 : i < 48 ? (3 * i + 5) % 16 : (7 * i) % 16;
        const round = i < 16 ? 0 : i < 32 ? 1 : i < 48 ? 2 : 3;
        const t = (aa + f[round](bb, cc, dd) + k[i] + w[g]) >>> 0;
        const rot = s[round][i % 4];
        const next = (bb + ((t << rot) | (t >>> (32 - rot)))) >>> 0;
        aa = dd;
        dd = cc;
        cc = bb;
        bb = next;
      }
      a = (a + aa) >>> 0;
      b = (b + bb) >>> 0;
      c = (c + cc) >>> 0;
      d = (d + dd) >>> 0;
    }
    const out = new DataView(new ArrayBuffer(16));
    out.setUint32(0, a, true);
    out.setUint32(4, b, true);
    out.setUint32(8, c, true);
    out.setUint32(12, d, true);
    return [...new Uint8Array(out.buffer)].map((v) => v.toString(16).padStart(2, "0")).join("");
  }

  function stableId(prefix, name) {
    return prefix + md5hex(name).slice(0, 8);
  }

  function decodeXml(value) {
    return value
      .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
      .replace(/&#(\d+);/g, (_, num) => String.fromCodePoint(Number(num)))
      .replace(/&lt;/g, "<")
      .replace(/&gt;/g, ">")
      .replace(/&quot;/g, '"')
      .replace(/&apos;/g, "'")
      .replace(/&amp;/g, "&");
  }

  function escapeXml(value) {
    return String(value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function attr(blob, name) {
    const match = new RegExp(name + '="([^"]*)"').exec(blob);
    return match ? decodeXml(match[1]) : "";
  }

  function colIndex(ref) {
    let n = 0;
    for (const ch of ref) {
      if (ch < "A" || ch > "Z") break;
      n = n * 26 + (ch.charCodeAt(0) - 64);
    }
    return n - 1;
  }

  function colName(index) {
    let n = index + 1;
    let name = "";
    while (n > 0) {
      const rem = (n - 1) % 26;
      name = String.fromCharCode(65 + rem) + name;
      n = Math.floor((n - 1) / 26);
    }
    return name;
  }

  function excelToISO(serial) {
    const whole = Math.floor(Number(serial));
    const date = new Date(Date.UTC(1899, 11, 30) + whole * 86400000);
    const y = date.getUTCFullYear();
    const m = String(date.getUTCMonth() + 1).padStart(2, "0");
    const d = String(date.getUTCDate()).padStart(2, "0");
    return `${y}-${m}-${d}`;
  }

  function weekdayLabel(iso) {
    const [y, m, d] = iso.split("-").map(Number);
    const index = (new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7;
    return index >= 5 ? "周末" : "一二三四五"[index];
  }

  function crc32(bytes) {
    let c = ~0;
    for (let i = 0; i < bytes.length; i++) {
      c ^= bytes[i];
      for (let bit = 0; bit < 8; bit++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1));
    }
    return ~c >>> 0;
  }

  function concat(parts) {
    const size = parts.reduce((n, part) => n + part.length, 0);
    const out = new Uint8Array(size);
    let offset = 0;
    parts.forEach((part) => {
      out.set(part, offset);
      offset += part.length;
    });
    return out;
  }

  function u16(n) {
    const b = new Uint8Array(2);
    new DataView(b.buffer).setUint16(0, n, true);
    return b;
  }
  function u32(n) {
    const b = new Uint8Array(4);
    new DataView(b.buffer).setUint32(0, n >>> 0, true);
    return b;
  }

  function zipStore(files) {
    const encoder = new TextEncoder();
    const locals = [];
    const centrals = [];
    let offset = 0;
    files.forEach((file) => {
      const name = encoder.encode(file.name);
      const data = file.data;
      const crc = crc32(data);
      const local = concat([
        u32(0x04034b50), u16(20), u16(0), u16(0), u16(0), u16(0),
        u32(crc), u32(data.length), u32(data.length), u16(name.length), u16(0),
        name, data
      ]);
      const central = concat([
        u32(0x02014b50), u16(20), u16(20), u16(0), u16(0), u16(0), u16(0),
        u32(crc), u32(data.length), u32(data.length), u16(name.length), u16(0), u16(0),
        u16(0), u16(0), u32(0), u32(offset),
        name
      ]);
      locals.push(local);
      centrals.push(central);
      offset += local.length;
    });
    const centralDir = concat(centrals);
    const eocd = concat([
      u32(0x06054b50), u16(0), u16(0), u16(files.length), u16(files.length),
      u32(centralDir.length), u32(offset), u16(0)
    ]);
    return concat([...locals, centralDir, eocd]);
  }

  async function inflateRaw(bytes) {
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
    return new Uint8Array(await new Response(stream).arrayBuffer());
  }

  async function unzip(buffer) {
    const bytes = buffer instanceof Uint8Array ? buffer : new Uint8Array(buffer);
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    let eocd = -1;
    const min = Math.max(0, bytes.length - 22 - 65535);
    for (let i = bytes.length - 22; i >= min; i--) {
      if (view.getUint32(i, true) === 0x06054b50) { eocd = i; break; }
    }
    if (eocd < 0) throw new Error("这不是 Excel 文件");
    const count = view.getUint16(eocd + 10, true);
    let cursor = view.getUint32(eocd + 16, true);
    const files = new Map();
    for (let n = 0; n < count; n++) {
      if (view.getUint32(cursor, true) !== 0x02014b50) throw new Error("Excel 目录损坏");
      const method = view.getUint16(cursor + 10, true);
      const compSize = view.getUint32(cursor + 20, true);
      const nameLen = view.getUint16(cursor + 28, true);
      const extraLen = view.getUint16(cursor + 30, true);
      const commentLen = view.getUint16(cursor + 32, true);
      const localOffset = view.getUint32(cursor + 42, true);
      const name = new TextDecoder().decode(bytes.subarray(cursor + 46, cursor + 46 + nameLen));
      cursor += 46 + nameLen + extraLen + commentLen;
      const localName = view.getUint16(localOffset + 26, true);
      const localExtra = view.getUint16(localOffset + 28, true);
      const start = localOffset + 30 + localName + localExtra;
      const compressed = bytes.subarray(start, start + compSize);
      let raw = compressed;
      if (method === 8) raw = await inflateRaw(compressed);
      else if (method !== 0) throw new Error("Excel 用了不支持的压缩");
      files.set(name.replace(/\\/g, "/"), raw);
    }
    return files;
  }

  function xmlText(bytes) {
    return new TextDecoder("utf-8").decode(bytes).replace(/^\uFEFF/, "");
  }

  function sharedStrings(bytes) {
    if (!bytes) return [];
    const text = xmlText(bytes);
    const items = [];
    for (const match of text.matchAll(/<si\b[^>]*>([\s\S]*?)<\/si>/g)) {
      const body = match[1].replace(/<rPh\b[\s\S]*?<\/rPh>/g, "").replace(/<phoneticPr\b[^>]*\/>/g, "");
      items.push([...body.matchAll(/<t\b[^>]*>([\s\S]*?)<\/t>/g)].map((part) => decodeXml(part[1])).join(""));
    }
    return items;
  }

  function dateFlags(bytes) {
    const flags = [];
    if (!bytes) return flags;
    const text = xmlText(bytes);
    const custom = new Map();
    for (const match of text.matchAll(/<numFmt\b[^>]*\/?>/g)) {
      const id = attr(match[0], "numFmtId");
      const code = attr(match[0], "formatCode");
      if (id) custom.set(Number(id), code);
    }
    const block = /<cellXfs\b[^>]*>([\s\S]*?)<\/cellXfs>/.exec(text);
    if (!block) return flags;
    for (const match of block[1].matchAll(/<xf\b[^>]*\/?>/g)) {
      const id = Number(attr(match[0], "numFmtId") || 0);
      const code = (custom.get(id) || "").replace(/\[[^\]]*\]/g, "").replace(/\\./g, "").toLowerCase();
      flags.push(BUILTIN_DATES.has(id) || (code.includes("y") && (code.includes("m") || code.includes("d"))));
    }
    return flags;
  }

  function sheetRows(bytes, strings, dates) {
    const text = xmlText(bytes);
    const rows = [];
    for (const row of text.matchAll(/<row\b[^>]*>([\s\S]*?)<\/row>/g)) {
      const cells = [];
      const pattern = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
      for (const cell of row[1].matchAll(pattern)) {
        const meta = cell[1];
        const body = cell[2] || "";
        const ref = attr(meta, "r");
        const index = ref ? colIndex(ref) : cells.length;
        const kind = attr(meta, "t") || "n";
        const style = Number(attr(meta, "s") || 0);
        let value = null;
        const rawValue = /<v>([\s\S]*?)<\/v>/.exec(body);
        const inline = /<is>([\s\S]*?)<\/is>/.exec(body);
        if (kind === "s" && rawValue) value = strings[Number(decodeXml(rawValue[1]))] ?? "";
        else if (kind === "inlineStr" && inline) {
          value = [...inline[1].matchAll(/<t\b[^>]*>([\s\S]*?)<\/t>/g)].map((part) => decodeXml(part[1])).join("");
        } else if (rawValue) {
          const raw = decodeXml(rawValue[1]);
          if (kind === "str" || kind === "b") value = raw;
          else if ((dates[style] || false) && /^-?\d+(\.\d+)?$/.test(raw)) value = excelToISO(raw);
          else if (kind === "n" && /^-?\d+(\.\d+)?$/.test(raw)) value = Number(raw);
          else value = raw;
        }
        cells[index] = value;
      }
      const width = cells.length;
      const line = [];
      for (let i = 0; i < width; i++) line.push(cells[i] === undefined ? null : cells[i]);
      rows.push(line);
    }
    return rows;
  }

  function workbookSheets(files) {
    const book = xmlText(files.get("xl/workbook.xml"));
    const rels = xmlText(files.get("xl/_rels/workbook.xml.rels"));
    const targets = new Map();
    for (const match of rels.matchAll(/<Relationship\b[^>]*\/>/g)) {
      const id = attr(match[0], "Id");
      let target = attr(match[0], "Target");
      if (target.startsWith("/")) target = target.slice(1);
      else if (!target.startsWith("xl/")) target = "xl/" + target;
      targets.set(id, target);
    }
    const sheets = [];
    for (const match of book.matchAll(/<sheet\b[^>]*\/>/g)) {
      const name = attr(match[0], "name");
      const id = attr(match[0], "r:id") || attr(match[0], "id");
      sheets.push({ name, rows: null, path: targets.get(id) });
    }
    return sheets;
  }

  function findSheet(sheets, keys) {
    return sheets.find((sheet) => keys.some((key) => sheet.name.includes(key))) || null;
  }

  function headerIndex(rows, mustContain) {
    let found = -1;
    rows.slice(0, 12).forEach((row, index) => {
      const cells = row.map(norm);
      if (cells.filter(Boolean).length < 3) return;
      if (mustContain.every((key) => cells.some((cell) => cell.includes(key)))) found = index;
    });
    return found;
  }

  function columnIndex(header, keys) {
    for (let index = 0; index < header.length; index++) {
      const text = norm(header[index]);
      if (keys.some((key) => text.includes(key))) return index;
    }
    return -1;
  }

  function accountByName(accounts, name) {
    const label = norm(name) || "未命名账户";
    const found = accounts.find((item) => item.name === label);
    if (found) return found;
    const known = KNOWN_ACCOUNTS.find((item) => item.name === label);
    const item = known ? { ...known } : { id: stableId("ac", label), name: label, bank: "", tail: "", tint: "#8e8e93" };
    accounts.push(item);
    return item;
  }

  function blankState() {
    return {
      meta: { schema: 1, app: "记账", currency: "CNY", platforms: ["windows", "ios"], source: "记账.xlsx" },
      settings: { hidePing: false },
      accounts: KNOWN_ACCOUNTS.map((item) => ({ ...item })),
      incomeCategories: ["工资", "奖金", "兼职", "投资收益", "公积金提取", "其他收入"],
      expenseCategories: ["生活", "养车（L）", "日常（L）", "购物（L）", "月供", "娱乐（L）", "其他（L）", "平帐"].map((name) => ({ name, budget: 0 })),
      goals: DEFAULT_GOALS.map((item) => ({ ...item })),
      transactions: [],
      allocations: []
    };
  }

  async function parse(buffer) {
    const files = await unzip(buffer);
    const strings = sharedStrings(files.get("xl/sharedStrings.xml"));
    const dates = dateFlags(files.get("xl/styles.xml"));
    const sheets = workbookSheets(files).map((sheet) => ({
      name: sheet.name,
      rows: sheetRows(files.get(sheet.path), strings, dates)
    }));
    const accounts = KNOWN_ACCOUNTS.map((item) => ({ ...item }));
    const incomeCategories = [];
    const expenseNames = [];
    const budgets = new Map();
    const categorySheet = findSheet(sheets, ["类别"]);
    if (categorySheet) {
      categorySheet.rows.forEach((row) => {
        const cells = row.map(norm);
        const joined = cells.join(" ");
        if (joined.includes("支出类别") && joined.includes("预算") && joined.includes("收入类别")) return;
        if (row.length > 9 && norm(row[8]) && norm(row[8]) !== "总额" && norm(row[8]) !== "支出类别(预算)") {
          const amount = Number(row[9] || 0);
          budgets.set(norm(row[8]), Number.isFinite(amount) ? amount : 0);
        }
        const label = row.length ? norm(row[0]) : "";
        if (label && !label.startsWith("Tips") && !label.includes("类别") && !label.includes("修改") && !label.includes("记账")) {
          incomeCategories.push(label);
        }
        if (row.length > 2 && norm(row[2]) && !norm(row[2]).includes("类别")) expenseNames.push(norm(row[2]));
        if (row.length > 4 && norm(row[4]) && !norm(row[4]).includes("账户")) accountByName(accounts, norm(row[4]));
      });
    }
    if (!incomeCategories.length) incomeCategories.push("工资", "奖金", "兼职", "投资收益", "公积金提取", "其他收入");
    if (!expenseNames.length) {
      const fallback = budgets.size ? [...budgets.keys()] : ["生活", "养车（L）", "日常（L）", "购物（L）", "月供", "娱乐（L）", "其他（L）", "平帐"];
      expenseNames.push(...fallback);
    }
    const seen = new Set();
    const expenseCategories = [];
    expenseNames.forEach((name) => {
      if (seen.has(name)) return;
      seen.add(name);
      expenseCategories.push({ name, budget: Number(budgets.get(name) || 0) });
    });
    budgets.forEach((budget, name) => {
      if (!seen.has(name)) expenseCategories.push({ name, budget: Number(budget) });
    });

    const ledger = findSheet(sheets, ["记账", "明细"]);
    if (!ledger) throw new Error("工作簿里没有「记账明细」表");
    const head = headerIndex(ledger.rows, ["日期", "金额"]);
    if (head < 0) throw new Error("记账明细里没有日期和金额表头");
    const header = ledger.rows[head];
    const iDate = columnIndex(header, ["日期"]);
    const iType = columnIndex(header, ["类型"]);
    const iCat = columnIndex(header, ["类别", "分类"]);
    const iAcct = columnIndex(header, ["账户"]);
    const iAmt = columnIndex(header, ["金额"]);
    const iNote = columnIndex(header, ["备注"]);
    const iInc = columnIndex(header, ["计入"]);
    const transactions = [];
    ledger.rows.slice(head + 1).forEach((row) => {
      if (iDate >= row.length || row[iDate] == null || row[iDate] === "") return;
      const amount = Number(row[iAmt] || 0);
      if (!Number.isFinite(amount) || amount === 0) return;
      const kind = iType >= 0 ? norm(row[iType]) : "";
      const type = kind.includes("收") ? "income" : "expense";
      const category = iCat >= 0 && norm(row[iCat]) ? norm(row[iCat]) : "未分类";
      const account = accountByName(accounts, iAcct >= 0 ? norm(row[iAcct]) : "");
      let include = true;
      if (iInc >= 0 && ["否", "0", "false", "False"].includes(norm(row[iInc]))) include = false;
      transactions.push({
        id: "tx" + (transactions.length + 1),
        date: norm(row[iDate]).slice(0, 10),
        type,
        category,
        accountId: account.id,
        amount,
        note: iNote >= 0 ? norm(row[iNote]) : "",
        include
      });
      if (type === "income" && !incomeCategories.includes(category)) incomeCategories.push(category);
      if (type === "expense" && !expenseCategories.some((item) => item.name === category)) {
        expenseCategories.push({ name: category, budget: Number(budgets.get(category) || 0) });
      }
    });

    const allocations = [];
    const flow = findSheet(sheets, ["资金分配", "分配"]);
    if (flow) {
      const flowHead = headerIndex(flow.rows, ["金额"]);
      if (flowHead >= 0) {
        const flowHeader = flow.rows[flowHead];
        const fDate = columnIndex(flowHeader, ["年月日", "日期"]);
        const fSrc = columnIndex(flowHeader, ["来源", "收入"]);
        const fFrom = columnIndex(flowHeader, ["来源账户", "源账户"]);
        const fTo = columnIndex(flowHeader, ["去向", "分配账户"]);
        const fAmt = columnIndex(flowHeader, ["金额"]);
        const fNote = columnIndex(flowHeader, ["备注"]);
        flow.rows.slice(flowHead + 1).forEach((row) => {
          if (fDate < 0 || fDate >= row.length || row[fDate] == null || row[fDate] === "") return;
          const amount = Number(row[fAmt] || 0);
          if (!Number.isFinite(amount) || amount === 0) return;
          allocations.push({
            id: "al" + (allocations.length + 1),
            date: norm(row[fDate]).slice(0, 10),
            source: fSrc >= 0 ? norm(row[fSrc]) : "",
            fromAccountId: accountByName(accounts, fFrom >= 0 ? norm(row[fFrom]) : "").id,
            toAccountId: accountByName(accounts, fTo >= 0 ? norm(row[fTo]) : "").id,
            amount,
            note: fNote >= 0 ? norm(row[fNote]) : ""
          });
        });
      }
    }

    return {
      meta: { schema: 1, app: "记账", currency: "CNY", platforms: ["windows", "ios"], source: "记账.xlsx" },
      settings: { hidePing: false },
      accounts,
      incomeCategories,
      expenseCategories,
      goals: DEFAULT_GOALS.map((item) => ({ ...item })),
      transactions,
      allocations
    };
  }

  function cellXml(ref, value) {
    if (value == null || value === "") return "";
    if (typeof value === "number" && Number.isFinite(value)) return `<c r="${ref}"><v>${value}</v></c>`;
    return `<c r="${ref}" t="inlineStr"><is><t>${escapeXml(value)}</t></is></c>`;
  }

  function sheetXml(rows) {
    const body = rows.map((row, rowIndex) => {
      const cells = row.map((value, column) => cellXml(colName(column) + (rowIndex + 1), value)).join("");
      return `<row r="${rowIndex + 1}">${cells}</row>`;
    }).join("");
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` +
      `<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>${body}</sheetData></worksheet>`;
  }

  function build(state) {
    const names = new Map((state.accounts || []).map((item) => [item.id, item.name]));
    const ledger = [["序号", "日期", "月份", "类型", "收支类别", "账户", "金额", "备注", "周", "计入汇总"]];
    const txs = [...(state.transactions || [])].sort((a, b) => (a.date || "").localeCompare(b.date || "") || (a.id || "").localeCompare(b.id || ""));
    txs.forEach((tx, index) => {
      const iso = tx.date || "";
      const month = iso.length >= 7 ? Number(iso.slice(5, 7)) : "";
      ledger.push([
        index + 1,
        iso,
        month,
        tx.type === "income" ? "收入" : "支出",
        tx.category || "",
        names.get(tx.accountId) || "",
        Number(tx.amount) || 0,
        tx.note || "",
        iso.length === 10 ? weekdayLabel(iso) : "",
        tx.include === false ? "否" : "是"
      ]);
    });
    const flow = [["年月日", "收入来源", "来源账户", "分配去向", "分配金额(元)", "备注"]];
    [...(state.allocations || [])].sort((a, b) => (a.date || "").localeCompare(b.date || "") || (a.id || "").localeCompare(b.id || "")).forEach((item) => {
      flow.push([
        item.date || "",
        item.source || "",
        names.get(item.fromAccountId) || "",
        names.get(item.toAccountId) || "",
        Number(item.amount) || 0,
        item.note || ""
      ]);
    });
    const incomes = state.incomeCategories || [];
    const expenses = state.expenseCategories || [];
    const accounts = state.accounts || [];
    const categories = [["收入类别", null, "支出类别", null, "账户类别", null, null, null, "支出类别(预算)", "预算金额(元/月)"]];
    const height = Math.max(incomes.length, expenses.length, accounts.length, 1);
    for (let index = 0; index < height; index++) {
      const expense = expenses[index];
      categories.push([
        incomes[index] || null,
        null,
        expense ? expense.name : null,
        null,
        accounts[index] ? accounts[index].name : null,
        null,
        null,
        null,
        expense ? expense.name : null,
        expense ? Number(expense.budget) || 0 : null
      ]);
    }
    const encoder = new TextEncoder();
    const styles = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` +
      `<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">` +
      `<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>` +
      `<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>` +
      `<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>` +
      `<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>` +
      `<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>` +
      `</styleSheet>`;
    const files = [
      ["[Content_Types].xml", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` +
        `<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">` +
        `<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>` +
        `<Default Extension="xml" ContentType="application/xml"/>` +
        `<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>` +
        `<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>` +
        `<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>` +
        `<Override PartName="/xl/worksheets/sheet3.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>` +
        `<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>` +
        `</Types>`],
      ["_rels/.rels", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` +
        `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">` +
        `<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>` +
        `</Relationships>`],
      ["xl/workbook.xml", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` +
        `<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">` +
        `<sheets>` +
        `<sheet name="记账明细" sheetId="1" r:id="rId1"/>` +
        `<sheet name="资金分配" sheetId="2" r:id="rId2"/>` +
        `<sheet name="类别设置" sheetId="3" r:id="rId3"/>` +
        `</sheets></workbook>`],
      ["xl/_rels/workbook.xml.rels", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` +
        `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">` +
        `<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>` +
        `<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>` +
        `<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet3.xml"/>` +
        `<Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>` +
        `</Relationships>`],
      ["xl/styles.xml", styles],
      ["xl/worksheets/sheet1.xml", sheetXml(ledger)],
      ["xl/worksheets/sheet2.xml", sheetXml(flow)],
      ["xl/worksheets/sheet3.xml", sheetXml(categories)]
    ];
    return zipStore(files.map(([name, text]) => ({ name, data: encoder.encode(text) }))).buffer;
  }

  return { parse, build, blankState, md5hex };
});
