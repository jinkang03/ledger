# 记账 Windows 端。
# 由 windows/打开记账.bat 启动。上一级若有 记账.xlsx 就导入，否则生成空账本。账本写到 data/ledger.json。
# ledger.json 的 schema 1 也是日后 iOS 端要读的同一份，不另做一套账。
# 账户余额 = 计入汇总的收入 − 支出。资金分配只描述流向，不重复计入余额。

from __future__ import annotations

import hashlib
import json
import os
import subprocess
import sys
import threading
import time
import traceback
import webbrowser
from datetime import date, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
from urllib.parse import unquote, urlparse

import openpyxl
from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter

def install_dir() -> Path:
    # 单文件 exe 里 __file__ 指向临时解压目录，账本必须写在 exe 旁边，否则一关就丢。
    if getattr(sys, "frozen", False):
        return Path(sys.executable).resolve().parent
    return Path(__file__).resolve().parent


def asset_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys._MEIPASS)
    return Path(__file__).resolve().parent


ROOT = install_dir()
WEB = asset_dir() / "web"
DATA = ROOT / "data"
XLSX = ROOT.parent / "记账.xlsx"
STATE = DATA / "ledger.json"
PORT_FILE = DATA / "port.txt"
LOG = DATA / "launch.log"

KNOWN_ACCOUNTS = [
    {"id": "salary", "name": "工资卡", "bank": "示例银行", "tail": "0001", "tint": "#007aff"},
    {"id": "life", "name": "生活卡", "bank": "示例银行", "tail": "0002", "tint": "#34c759"},
    {"id": "save", "name": "储蓄卡", "bank": "示例银行", "tail": "0003", "tint": "#ff9f0a"},
    {"id": "loan", "name": "月供卡", "bank": "示例银行", "tail": "0004", "tint": "#5e5ce6"},
]
DEFAULT_GOALS = [
    {"id": "g2026", "name": "今年年底", "target": 10000, "due": "2026-12-31"},
    {"id": "g2027m", "name": "明年年中", "target": 20000, "due": "2027-06-30"},
    {"id": "g2027", "name": "明年年底", "target": 30000, "due": "2027-12-31"},
]


def log(msg: str) -> None:
    DATA.mkdir(parents=True, exist_ok=True)
    with LOG.open("a", encoding="utf-8") as handle:
        handle.write(f"{datetime.now():%Y-%m-%d %H:%M:%S} {msg}\n")


def norm(value) -> str:
    if value is None:
        return ""
    return str(value).strip()


def ymd(value) -> str:
    if isinstance(value, datetime):
        return value.strftime("%Y-%m-%d")
    if isinstance(value, date):
        return value.strftime("%Y-%m-%d")
    return norm(value)[:10]


def weekday_label(iso: str) -> str:
    year, month, day = (int(part) for part in iso.split("-"))
    index = date(year, month, day).weekday()
    return "周末" if index >= 5 else "一二三四五"[index]


def stable_id(prefix: str, name: str) -> str:
    digest = hashlib.md5(name.encode("utf-8")).hexdigest()[:8]
    return prefix + digest


def find_sheet(wb, keys):
    for name in wb.sheetnames:
        if any(key in name for key in keys):
            return wb[name]
    return None


def header_index(rows, must_contain):
    # 说明行经常把「日期 / 金额」写在同一个单元格里，不能当成表头。
    # 表头至少要拆成 3 列，并且每一列只承担一个字段名。
    found = -1
    for index, row in enumerate(rows[:12]):
        cells = [norm(cell) for cell in row]
        if sum(1 for cell in cells if cell) < 3:
            continue
        if all(any(key in cell for cell in cells) for key in must_contain):
            found = index
    return found


def col_index(header, keys):
    for index, cell in enumerate(header):
        text = norm(cell)
        if any(key in text for key in keys):
            return index
    return -1


def account_by_name(accounts, name):
    name = norm(name) or "未命名账户"
    for item in accounts:
        if item["name"] == name:
            return item
    known = next((item for item in KNOWN_ACCOUNTS if item["name"] == name), None)
    item = dict(known) if known else {
        "id": stable_id("ac", name),
        "name": name,
        "bank": "",
        "tail": "",
        "tint": "#8e8e93",
    }
    accounts.append(item)
    return item


def workbook_to_state(wb) -> dict:
    accounts = [dict(item) for item in KNOWN_ACCOUNTS]
    income_categories = []
    expense_names = []
    budgets = {}

    category_sheet = find_sheet(wb, ("类别",))
    if category_sheet is not None:
        for row in category_sheet.iter_rows(values_only=True):
            cells = [norm(cell) for cell in row]
            joined = " ".join(cells)
            if "支出类别" in joined and "预算" in joined and "收入类别" in joined:
                continue
            if len(row) > 9 and norm(row[8]) and norm(row[8]) not in ("总额", "支出类别(预算)"):
                try:
                    budgets[norm(row[8])] = float(row[9] or 0)
                except (TypeError, ValueError):
                    budgets[norm(row[8])] = 0
            label = norm(row[0]) if row else ""
            if label and not label.startswith("Tips") and "类别" not in label and "修改" not in label and "记账" not in label:
                income_categories.append(label)
            if len(row) > 2 and norm(row[2]) and "类别" not in norm(row[2]):
                expense_names.append(norm(row[2]))
            if len(row) > 4 and norm(row[4]) and "账户" not in norm(row[4]):
                account_by_name(accounts, norm(row[4]))

    if not income_categories:
        income_categories = ["工资", "奖金", "兼职", "投资收益", "公积金提取", "其他收入"]
    if not expense_names:
        expense_names = list(budgets) or ["生活", "养车（L）", "日常（L）", "购物（L）", "月供", "娱乐（L）", "其他（L）", "平帐"]

    seen = set()
    expense_categories = []
    for name in expense_names:
        if name in seen:
            continue
        seen.add(name)
        expense_categories.append({"name": name, "budget": float(budgets.get(name, 0))})
    for name, budget in budgets.items():
        if name not in seen:
            expense_categories.append({"name": name, "budget": float(budget)})

    ledger = find_sheet(wb, ("记账", "明细"))
    if ledger is None:
        raise ValueError("工作簿里没有「记账明细」表")
    rows = list(ledger.iter_rows(values_only=True))
    head = header_index(rows, ["日期", "金额"])
    if head < 0:
        raise ValueError("记账明细里没有日期和金额表头")
    header = rows[head]
    i_date = col_index(header, ["日期"])
    i_type = col_index(header, ["类型"])
    i_cat = col_index(header, ["类别", "分类"])
    i_acct = col_index(header, ["账户"])
    i_amt = col_index(header, ["金额"])
    i_note = col_index(header, ["备注"])
    i_inc = col_index(header, ["计入"])

    transactions = []
    seq = 0
    for row in rows[head + 1 :]:
        if i_date >= len(row) or row[i_date] in (None, ""):
            continue
        try:
            amount = float(row[i_amt] or 0)
        except (TypeError, ValueError, IndexError):
            continue
        if amount == 0:
            continue
        seq += 1
        kind = norm(row[i_type]) if i_type >= 0 else ""
        tx_type = "income" if "收" in kind else "expense"
        category = norm(row[i_cat]) if i_cat >= 0 and norm(row[i_cat]) else "未分类"
        account = account_by_name(accounts, norm(row[i_acct]) if i_acct >= 0 else "")
        include = True
        if i_inc >= 0 and norm(row[i_inc]) in ("否", "0", "false", "False"):
            include = False
        transactions.append(
            {
                "id": f"tx{seq}",
                "date": ymd(row[i_date]),
                "type": tx_type,
                "category": category,
                "accountId": account["id"],
                "amount": amount,
                "note": norm(row[i_note]) if i_note >= 0 else "",
                "include": include,
            }
        )
        if tx_type == "income" and category not in income_categories:
            income_categories.append(category)
        if tx_type == "expense" and category not in {item["name"] for item in expense_categories}:
            expense_categories.append({"name": category, "budget": float(budgets.get(category, 0))})

    allocations = []
    flow = find_sheet(wb, ("资金分配", "分配"))
    if flow is not None:
        rows = list(flow.iter_rows(values_only=True))
        head = header_index(rows, ["金额"])
        if head >= 0:
            header = rows[head]
            i_date = col_index(header, ["年月日", "日期"])
            i_src = col_index(header, ["来源", "收入"])
            i_from = col_index(header, ["来源账户", "源账户"])
            i_to = col_index(header, ["去向", "分配账户"])
            i_amt = col_index(header, ["金额"])
            i_note = col_index(header, ["备注"])
            number = 0
            for row in rows[head + 1 :]:
                if i_date < 0 or i_date >= len(row) or row[i_date] in (None, ""):
                    continue
                try:
                    amount = float(row[i_amt] or 0)
                except (TypeError, ValueError, IndexError):
                    continue
                if amount == 0:
                    continue
                number += 1
                allocations.append(
                    {
                        "id": f"al{number}",
                        "date": ymd(row[i_date]),
                        "source": norm(row[i_src]) if i_src >= 0 else "",
                        "fromAccountId": account_by_name(accounts, norm(row[i_from]) if i_from >= 0 else "")["id"],
                        "toAccountId": account_by_name(accounts, norm(row[i_to]) if i_to >= 0 else "")["id"],
                        "amount": amount,
                        "note": norm(row[i_note]) if i_note >= 0 else "",
                    }
                )

    return {
        "meta": {
            "schema": 1,
            "app": "记账",
            "currency": "CNY",
            "platforms": ["windows", "ios"],
            "source": XLSX.name,
        },
        "settings": {"hidePing": False},
        "accounts": accounts,
        "incomeCategories": income_categories,
        "expenseCategories": expense_categories,
        "goals": [dict(item) for item in DEFAULT_GOALS],
        "transactions": transactions,
        "allocations": allocations,
    }


def import_path(path: Path) -> dict:
    wb = openpyxl.load_workbook(path, data_only=True)
    try:
        return workbook_to_state(wb)
    finally:
        wb.close()


def blank_state() -> dict:
    expense = ["生活", "养车（L）", "日常（L）", "购物（L）", "月供", "娱乐（L）", "其他（L）", "平帐"]
    return {
        "meta": {
            "schema": 1,
            "app": "记账",
            "currency": "CNY",
            "platforms": ["windows", "ios"],
            "source": "",
        },
        "settings": {"hidePing": False},
        "accounts": [dict(item) for item in KNOWN_ACCOUNTS],
        "incomeCategories": ["工资", "奖金", "兼职", "投资收益", "公积金提取", "其他收入"],
        "expenseCategories": [{"name": name, "budget": 0} for name in expense],
        "goals": [dict(item) for item in DEFAULT_GOALS],
        "transactions": [],
        "allocations": [],
    }


def load_state() -> dict:
    if STATE.exists():
        return json.loads(STATE.read_text(encoding="utf-8"))
    state = import_path(XLSX) if XLSX.exists() else blank_state()
    save_state(state)
    return state


def save_state(state: dict) -> None:
    DATA.mkdir(parents=True, exist_ok=True)
    STATE.write_text(json.dumps(state, ensure_ascii=False, indent=2), encoding="utf-8")


def build_xlsx(state: dict) -> bytes:
    wb = Workbook()
    ledger = wb.active
    ledger.title = "记账明细"
    ledger.append(["序号", "日期", "月份", "类型", "收支类别", "账户", "金额", "备注", "周", "计入汇总"])
    names = {item["id"]: item["name"] for item in state.get("accounts", [])}
    rows = sorted(state.get("transactions", []), key=lambda item: (item.get("date", ""), item.get("id", "")))
    for index, tx in enumerate(rows, 1):
        iso = tx.get("date") or ""
        month = int(iso[5:7]) if len(iso) >= 7 else ""
        ledger.append(
            [
                index,
                iso,
                month,
                "收入" if tx.get("type") == "income" else "支出",
                tx.get("category") or "",
                names.get(tx.get("accountId"), ""),
                tx.get("amount") or 0,
                tx.get("note") or "",
                weekday_label(iso) if len(iso) == 10 else "",
                "是" if tx.get("include", True) else "否",
            ]
        )

    flow = wb.create_sheet("资金分配")
    flow.append(["年月日", "收入来源", "来源账户", "分配去向", "分配金额(元)", "备注"])
    for item in sorted(state.get("allocations", []), key=lambda row: (row.get("date", ""), row.get("id", ""))):
        flow.append(
            [
                item.get("date") or "",
                item.get("source") or "",
                names.get(item.get("fromAccountId"), ""),
                names.get(item.get("toAccountId"), ""),
                item.get("amount") or 0,
                item.get("note") or "",
            ]
        )

    categories = wb.create_sheet("类别设置")
    categories.append(["收入类别", None, "支出类别", None, "账户类别", None, None, None, "支出类别(预算)", "预算金额(元/月)"])
    incomes = state.get("incomeCategories") or []
    expenses = state.get("expenseCategories") or []
    accounts = state.get("accounts") or []
    for index in range(max(len(incomes), len(expenses), len(accounts), 1)):
        expense = expenses[index] if index < len(expenses) else None
        categories.append(
            [
                incomes[index] if index < len(incomes) else None,
                None,
                expense["name"] if expense else None,
                None,
                accounts[index]["name"] if index < len(accounts) else None,
                None,
                None,
                None,
                expense["name"] if expense else None,
                expense["budget"] if expense else None,
            ]
        )

    fill = PatternFill("solid", fgColor="E8EEF6")
    font = Font(bold=True, color="1D1D1F")
    for sheet in (ledger, flow, categories):
        for cell in sheet[1]:
            cell.fill = fill
            cell.font = font
            cell.alignment = Alignment(vertical="center")
        for column in range(1, sheet.max_column + 1):
            sheet.column_dimensions[get_column_letter(column)].width = 16
        sheet.auto_filter.ref = sheet.dimensions
        sheet.freeze_panes = "A2"
    ledger.column_dimensions["H"].width = 24

    buffer = BytesIO()
    wb.save(buffer)
    return buffer.getvalue()


def totals(state: dict):
    income = expense = 0.0
    for tx in state["transactions"]:
        if not tx.get("include", True):
            continue
        if tx["type"] == "income":
            income += tx["amount"]
        else:
            expense += tx["amount"]
    return round(income, 2), round(expense, 2), round(income - expense, 2)


class Server(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        return

    def _send(self, raw: bytes, status: int, content_type: str, extra=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        for key, value in extra or []:
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(raw)

    def _json(self, payload, status=200):
        self._send(json.dumps(payload, ensure_ascii=False).encode("utf-8"), status, "application/json; charset=utf-8")

    def _text(self, text, status=400):
        self._send(text.encode("utf-8"), status, "text/plain; charset=utf-8")

    def _body(self) -> bytes:
        length = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(length) if length else b""

    def do_GET(self):
        path = unquote(urlparse(self.path).path)
        try:
            if path == "/api/health":
                return self._json({"ok": True, "frozen": bool(getattr(sys, "frozen", False))})
            if path == "/api/state":
                return self._json(load_state())
            if path == "/api/export.xlsx":
                raw = build_xlsx(load_state())
                return self._send(
                    raw,
                    200,
                    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                )
            self._file(path)
        except Exception as exc:
            log(traceback.format_exc())
            self._text(str(exc), 500)

    def do_PUT(self):
        try:
            if urlparse(self.path).path != "/api/state":
                return self._text("not found", 404)
            state = json.loads(self._body().decode("utf-8"))
            if not isinstance(state, dict) or "transactions" not in state:
                return self._text("账本格式不对", 400)
            save_state(state)
            self._json({"ok": True})
        except Exception as exc:
            log(traceback.format_exc())
            self._text(str(exc), 500)

    def do_POST(self):
        path = urlparse(self.path).path
        try:
            if path == "/api/import":
                if not XLSX.exists():
                    return self._text(f"找不到 {XLSX.name}", 404)
                state = import_path(XLSX)
                save_state(state)
                return self._json(state)
            if path == "/api/import-xlsx":
                wb = openpyxl.load_workbook(BytesIO(self._body()), data_only=True)
                try:
                    state = workbook_to_state(wb)
                finally:
                    wb.close()
                save_state(state)
                return self._json(state)
            self._text("not found", 404)
        except Exception as exc:
            log(traceback.format_exc())
            self._text(str(exc), 500)

    def _file(self, path: str):
        rel = path.lstrip("/") or "index.html"
        full = (WEB / rel).resolve()
        if not str(full).startswith(str(WEB.resolve())) or not full.is_file():
            self._text("not found", 404)
            return
        kind = {
            ".html": "text/html; charset=utf-8",
            ".css": "text/css; charset=utf-8",
            ".js": "text/javascript; charset=utf-8",
            ".json": "application/json; charset=utf-8",
            ".svg": "image/svg+xml",
            ".png": "image/png",
            ".ico": "image/x-icon",
        }.get(full.suffix, "application/octet-stream")
        self._send(full.read_bytes(), 200, kind)


def browser_exe():
    candidates = [
        Path(r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"),
        Path(r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"),
        Path(r"C:\Program Files\Google\Chrome\Application\chrome.exe"),
    ]
    for path in candidates:
        if path.exists():
            return path
    return None


# Edge 必须脱离 PyInstaller 的作业对象。它和记账进程绑在同一个作业里时，
# 浏览器一次崩溃会把整个记账程序一起关掉。
CREATE_NEW_PROCESS_GROUP = 0x00000200
CREATE_NO_WINDOW = 0x08000000
CREATE_BREAKAWAY_FROM_JOB = 0x01000000


def spawn_browser(cmd):
    flags = CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW | CREATE_BREAKAWAY_FROM_JOB
    try:
        return subprocess.Popen(
            cmd,
            creationflags=flags,
            close_fds=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError as exc:
        log(f"browser breakaway failed: {exc}")
        return subprocess.Popen(
            cmd,
            creationflags=CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW,
            close_fds=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )


def launch_detached(exe: Path, url: str, profile: Path):
    # 由 WMI 服务拉起浏览器。新进程不在记账进程的作业里，
    # 窗口崩溃或被关掉时，记账服务还会留着，下次打开能把窗口叫回来。
    profile.mkdir(parents=True, exist_ok=True)
    command = (
        f'"{exe}" --app={url} --window-size=1360,900 '
        f'--user-data-dir="{profile}" --no-first-run --disable-features=Translate'
    )
    completed = subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-Command",
            "Invoke-CimMethod -ClassName Win32_Process -MethodName Create "
            "-Arguments @{CommandLine=$env:LEDGER_BROWSER} | Select-Object -ExpandProperty ReturnValue",
        ],
        env={**os.environ, "LEDGER_BROWSER": command},
        creationflags=CREATE_NO_WINDOW,
        capture_output=True,
        text=True,
        timeout=20,
        check=False,
    )
    lines = [line.strip() for line in completed.stdout.splitlines() if line.strip()]
    if completed.returncode != 0 or not lines or lines[-1] != "0":
        detail = (completed.stdout + completed.stderr).strip()
        raise OSError(detail or f"window launch failed ({completed.returncode})")


def open_window(port: int, watch: bool = False, attempt: int = 0):
    url = f"http://127.0.0.1:{port}"
    exe = browser_exe()
    if exe is None:
        webbrowser.open(url)
        return
    profile = DATA / "browser-profile"
    try:
        launch_detached(exe, url, profile)
        log(f"window requested {url}")
        return
    except Exception:
        log(traceback.format_exc())
    proc = spawn_browser(
        [
            str(exe),
            f"--app={url}",
            "--window-size=1360,900",
            f"--user-data-dir={profile}",
            "--no-first-run",
            "--disable-features=Translate",
        ]
    )
    if not watch:
        return

    def watch_browser():
        code = proc.wait()
        log(f"window exit code={code}")
        if code in (0, None) or attempt >= 2:
            return
        log("window crashed, reopening")
        time.sleep(0.6)
        open_window(port, True, attempt + 1)

    threading.Thread(target=watch_browser, daemon=True).start()


def ping(port: int) -> bool:
    import urllib.request

    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/health", timeout=0.4) as res:
            return res.status == 200
    except Exception:
        return False


def serve():
    DATA.mkdir(parents=True, exist_ok=True)
    if not STATE.exists() and XLSX.exists():
        save_state(import_path(XLSX))
    httpd = None
    port = 8765
    for candidate in range(8765, 8780):
        if ping(candidate):
            PORT_FILE.write_text(str(candidate), encoding="utf-8")
            open_window(candidate)
            log(f"already running on {candidate}")
            return
        try:
            httpd = Server(("127.0.0.1", candidate), Handler)
            port = candidate
            break
        except OSError:
            continue
    if httpd is None:
        raise RuntimeError("8765-8779 端口都占用了")
    httpd.socket.set_inheritable(False)
    PORT_FILE.write_text(str(port), encoding="utf-8")
    log(f"listening {port} pid={os.getpid()}")
    threading.Timer(0.35, lambda: open_window(port, True)).start()
    while True:
        try:
            httpd.serve_forever(poll_interval=0.5)
            break
        except Exception:
            log(traceback.format_exc())
            time.sleep(0.4)


def check():
    if XLSX.exists():
        state = import_path(XLSX)
    elif STATE.exists():
        state = json.loads(STATE.read_text(encoding="utf-8"))
    else:
        state = blank_state()
    income, expense, balance = totals(state)
    excluded = [item["id"] for item in state["transactions"] if not item["include"]]
    print(
        f"tx={len(state['transactions'])} alloc={len(state['allocations'])} "
        f"inc={income} exp={expense} bal={balance} excluded={excluded}"
    )
    print("budgets", [(item["name"], item["budget"]) for item in state["expenseCategories"]])


if __name__ == "__main__":
    import multiprocessing

    multiprocessing.freeze_support()
    try:
        if "--check" in sys.argv:
            check()
        else:
            serve()
    except Exception:
        log(traceback.format_exc())
        try:
            import ctypes

            ctypes.windll.user32.MessageBoxW(0, traceback.format_exc()[-900:], "记账", 0x10)
        except Exception:
            pass
        sys.exit(1)
