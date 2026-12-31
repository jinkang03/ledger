# 记账（Ledger）

<p align="center">
  <strong>隐私优先、完全离线、多端原生互通的个人记账软件</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Version-v3.2.4-007aff?style=flat-square" alt="Version v3.2.4" />
  <img src="https://img.shields.io/badge/iOS-26%2B%20SwiftUI-111111?style=flat-square&logo=apple" alt="iOS 26+" />
  <img src="https://img.shields.io/badge/macOS-15%2B%20Universal%20(x64%20%2B%20arm64)-111111?style=flat-square&logo=apple" alt="macOS Universal" />
  <img src="https://img.shields.io/badge/Windows-x64%20Standalone-0078d4?style=flat-square&logo=windows" alt="Windows" />
  <img src="https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-f05138?style=flat-square&logo=swift" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Data-100%25%20Local%20JSON%20%2F%20Excel-16a34a?style=flat-square" alt="Local First" />
</p>

**记账** 是一套专为个人自用打造、零云端依赖、无订阅无广告的多端记账应用：

- **iOS 端** & **macOS 端** 采用纯原生 **Swift 6 + SwiftUI + Swift Charts** 打造，原生支持 iOS 26 / macOS 26 **Liquid Glass** 质感与向下兼容 macOS 15（同时提供 Intel x64 与 Apple Silicon M 芯片原生编译）。
- **Windows 端** 提供轻量独立免安装桌面版。
- **三端数据 100% 互通**：统一采用透明、人类可读的 `ledger.json (schema 1)` 格式与**无损 `.xlsx` Excel 双向导入导出**，并内置 **Bonjour 零配置局域网 Wi-Fi 双向同步**。
- **零个人数据打包**：源码与全部发行版安装包均不包含任何预设个人账本，首次打开为空白账本，按需从 JSON / Excel 导入或新建账户即可开始使用。

---

## v3.2.4 更新

iOS 和 macOS 同步资金流向树、横排分配卡、按账户汇总和来源展开。iOS 发布基础版，三套 Xcode 工程及 Watch 源码均保留。Windows 下载仍使用 v2.4。详见 [iOS 使用与构建说明](ios/Ledger3.2.1/README.md) 和 [Mac 使用与构建说明](macos/README.md)。

## 下载各端发行版（iOS / macOS v3.2.4）

前往 [**Releases 页面**](https://github.com/jinkang03/ledger/releases/latest) 直接下载对应平台成品：

| 平台 | 发行版文件 | 适用设备与系统 | 安装说明 |
| :--- | :--- | :--- | :--- |
| **iOS** | `Ledger-3.2.4-15-base-unsigned.ipa` | iPhone / iPad（iOS 26 / 27，arm64） | 未签名 Release IPA，使用 Xcode / LCSign / AltStore / SideStore / Sideloadly / 巨魔等工具自签名安装 |
| **macOS 通用版** | `Ledger-3.2.4-macOS-Universal.dmg` | Intel & Apple Silicon 通用（macOS 15+） | 推荐：打开 DMG 拖入「应用程序」即可 |
| **macOS Intel** | `Ledger-3.2.4-macOS-Intel-x64.dmg` | Intel x64 Mac（macOS 15+） | 体积更小的 Intel 单架构版 |
| **macOS M 芯片** | `Ledger-3.2.4-macOS-AppleSilicon-arm64.dmg` | Apple Silicon M1–M4 Mac（macOS 15+） | 体积更小的 ARM64 单架构版 |
| **Windows** | [Ledger-2.4-Windows-x64.exe](https://github.com/jinkang03/ledger/releases/tag/v2.4) | Windows 10 / 11（64 位） | 单文件绿色免安装，双击即用，账本自动保存在同目录 `data/ledger.json` |

> **macOS 首次打开提示「无法验证开发者 / 已损坏」怎么办？**  
> 本项目为免费自用开源软件，macOS 成品采用 Ad-hoc 本地签名（未购买付费 Apple Developer 证书）。将 `记账.app` 拖入 `/Applications` 后，在终端执行一次以下命令移除下载隔离标记即可正常打开：
> ```bash
> xattr -cr /Applications/记账.app
> ```

---

## 核心功能亮点

### 1. 极速记账与精确财务引擎
- **整数分（Cents）防漂移计算**：全程基于 `Int64` 分单位核算，彻底杜绝浮点精度误差。
- **内置算式计算器键盘**：记账面板直接支持 `48+15.5` 等实时表达式计算、常用分类智能频次置顶、高频备注一键填充、快捷模板与固定周期账单提醒。
- **严谨余额逻辑**：账户真实余额 = 期初余额 + 历史所有计入收支 + 转账净变动；支持在统计报表中一键隐藏「平账」而不影响真实卡内余额。

### 2. 报销与退款闭环（v2.3）
- **待报销全流程**：支出支持一键标为「待报销」，明细页常驻跨月「全账本待报销」提醒条，防止遗漏往月垫付款；支持一键「报销入账」（支持部分到账、任意收款卡与日期）。
- **退款自动冲抵原支出分类**：支持对任意支出发起「关联退款」或把收入设为「冲抵支出」——真实增加收款账户余额，同时在月度收支、饼图与预算中自动扣减对应支出分类，**绝不虚增收入**。

### 3. 明细多维排序与多选批量管理（v2.3）
- **4 维排序**：支持按 `时间最新`、`时间最早`、`金额最大`、`金额最小` 自由切换（按金额排序自动切换为扁平排行并附带日期角标）。
- **多选批量编辑**：双端支持进入批量管理模式，实时汇总所选笔数与总额，一键 **批量改分类、批量改账户、批量改计入状态、批量标为/取消待报销、批量删除**，全部支持一键 **「撤销」**。

### 4. Apple Wallet 质感资产卡、信用卡管理与往月资金分配
- **全彩银行卡视图**：支持为每张卡自定义识别色、银行名、尾号与期初余额，卡片直观展示当期收/支/转入/转出。
- **信用卡额度与还款日提醒（v2.3）**：信用账户支持设置信用额度、每月账单日与每月还款日，卡片实时展示 **已用额度进度条、可用额度与距还款日倒计时**（距还款日 ≤ 3 天且有待还金额时高亮警示）。
- **资金流向与往月补记**：记录工资/绩效/奖金的去向分配，支持随时切回任意往月/往年补记分配（日期自动定位到当前查看月份）。
- **储蓄目标**：支持绑定单张储蓄卡或追踪全账本总净资产进度环。

### 5. 独立月度总预算 & 交互图表总览
- **独立月度总预算（v2.3）**：支持直接设定一个「月度总预算」大盘子（无需强迫给每个小分类拆预算），自动计算当月剩余预算与 **剩余天数日均可用额度**，随时可切换回「按各分类预算自动汇总」。
- **丰富可视化图表**：Hero 情绪光感结余主卡 + 储蓄率仪表盘、年度收支趋势图（折线 / 并列双柱一键切换 + 拖拽看数）、可点击高亮联动中心数字的收支环形图、近 12 个月净资产成长面积曲线。
- **总览板块自由排序与显隐（v2.2）**：6 大总览板块支持拖拽排序与单独开关隐藏（iOS/macOS 通用，Mac 宽屏自动智能拼合 Bento 网格）。

### 6. 五套主题系统 + 磨砂自定义背景（v2.2）
内置 5 套精心调校的主题与独立「跟随系统 / 始终浅色 / 始终深色」切换：
- **主题 A · 清透默认**：经典柔和 MeshGradient 极光渐变与玻璃倒角高光边框。
- **主题 B · 磨砂透视背景**：支持从手机相册 / Mac 访达任选自定义照片（自动压缩本地缓存）或 4 套内置风景渐变，搭配 **背景模糊度、背景柔化遮罩、卡片磨砂遮罩** 三枚实时滑块与预览窗，透出壁纸氛围的同时保证每一笔数字清晰可读。
- **主题 C · 极简纯白 / OLED 纯黑**：零背景干扰，高对比度且省电。
- **主题 D · 暖调手账纸感**：护眼暖米白 / 深胡桃棕与暖陶土强调色。
- **主题 E · 午夜流光金融**：深邃靛青流光与冰蓝高光边框。

### 7. 局域网无缝同步、时光机备份与系统集成
- **Bonjour 零配置 Wi-Fi 同步**：iPhone 开启局域网同步后，同一 Wi-Fi 下 Mac 端 0.5 秒自动发现设备，输入 4 位临时配对码即可拉取/推送；智能合并内置 **Last-Write-Wins 时间戳裁决与删除墓碑**，避免旧数据覆盖新编辑或已删流水复生。
- **无损 Excel & 时光机快照**：原生读写 `.xlsx`（无第三方依赖），每日首次改动及导入/清空前自动留存本地 JSON 快照（保留最近 20 份，一键回滚）。
- **隐私锁与极速快捷入口（v2.4 升级）**：
  - 支持 Face ID / Touch ID / 系统密码锁屏（支持息屏自动重锁与 macOS `⌘L` 手动锁屏）与金额隐私眼模式。
  - **iOS 完整交互快捷指令 + 原生可视化卡片回执**：内置 6 项快捷指令（`打开记一笔`、`记支出`、`记收入`、`记转账`、`模板记账`、`查本月结余`），运行「记支出 / 记收入 / 记转账」时依次弹窗选择 **金额 → 带图标的真实分类 → 带余额的真实账户**，完成后展示原生 SwiftUI 回执卡片（含剩余预算与日均额度）；可直接放进系统「快捷指令」桌面小组件、操作按钮或背面轻点，无需额外 `.appex` 插件或 App Group 权限，100% 兼容任意自签名证书。
  - **桌面长按图标菜单 & `jizhang://` URL Scheme**：长按桌面图标直达「记支出 / 记收入 / 记转账 / 待报销」，支持 `jizhang://add?type=expense` 等自动化直达链接。

---

## 仓库目录结构

```text
.
├── ios/                        # 纯原生 iOS 26+ SwiftUI 工程（Swift 6，零警告）
│   └── Ledger3.2.1/             # 3.2.4 源码、三套 Xcode 工程、测试及 MacBuild.sh
├── macos/                      # 纯原生 macOS 15+ SwiftUI 工程（Intel x64 + Apple Silicon arm64）
│   ├── LedgerMac/              # 与 iOS 同源 Core 引擎 + 桌面端专属三栏/Bento/快捷键 UI
│   └── 打包mac版.sh             # 一键编译 Intel x64 / arm64 / Universal 3 份 DMG 与 .app
├── windows/                    # Windows 端本地桌面应用（Python + 本地 WebView/浏览器）
│   ├── launch.py               # 本地服务与 schema 1 JSON / Excel 读写引擎
│   ├── web/                    # 前端静态资源
│   ├── requirements.txt        # 依赖清单（openpyxl）
│   └── 打开记账.bat             # Windows 启动脚本
└── .github/workflows/          # GitHub Actions（自动构建 Windows x64 单文件 exe 并附加至 Release）
```

---

## 从源码构建

### iOS 端（需要 macOS + Xcode 26+）
1. 用 Xcode 打开 `ios/Ledger3.2.1/记账.xcodeproj`，在 **Signing & Capabilities** 中选择你的 Apple ID（免费个人账号即可自签名安装到自己的 iPhone）。
2. 连接 iPhone 后直接点击 **Run**，或在终端打包 IPA：
   ```bash
   cd ios/Ledger3.2.1
   FLAVOR=base bash MacBuild.sh unsigned
   ```
   成品将输出到 `ios/Ledger3.2.1/build/`。

### macOS 端（需要 macOS + Xcode Command Line Tools）
一行命令同时编译 **Intel x64**、**Apple Silicon arm64** 与 **Universal 通用版** 3 份 `.dmg` 及可直接双击运行的 `记账.app`：
```bash
cd macos
bash 打包mac版.sh
```
成品将输出到 `macos/dist/`。

### Windows 端（需要 Python 3.13）
```powershell
pip install -r windows/requirements.txt
# 直接运行
.\windows\打开记账.bat

# 或自行打包单文件 exe
cd windows
python -m PyInstaller --noconfirm --clean --onefile --windowed --name 记账 --distpath dist --workpath build\pyi --icon web\icon.ico --add-data "web;web" --hidden-import openpyxl --exclude-module tkinter launch.py
```

---

## 数据存储与隐私说明

- **完全离线**：除你主动开启局域网 Wi-Fi 同步外，软件不发起任何网络请求，不接入任何统计或第三方 SDK。
- **本地存储路径**：
  - **iOS**：应用沙盒 `Documents/ledger.json` 与 `Documents/backups/`
  - **macOS**：`~/Library/Application Support/记账/ledger.json` 与 `backups/`
  - **Windows**：程序同级目录 `data/ledger.json`
- **兼容性**：v2.3 新增的报销/退款、信用卡额度/账单日、独立月度总预算均为 `schema 1` 下的向后兼容可选字段，可无缝导入旧版或 Windows 端生成的 JSON 与 Excel 文件。
