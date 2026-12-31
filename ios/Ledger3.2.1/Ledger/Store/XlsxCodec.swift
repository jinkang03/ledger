import Compression
import CryptoKit
import Foundation

public enum XlsxCodecError: LocalizedError, Sendable {
    case invalidArchive(String)
    case missingWorksheet(String)
    case unsupportedCompression(UInt16)
    case decompressionFailed

    public var errorDescription: String? {
        switch self {
        case .invalidArchive(let msg): return msg
        case .missingWorksheet(let msg): return msg
        case .unsupportedCompression(let method): return "Excel 使用了不支持的 ZIP 压缩方式（\(method)）。"
        case .decompressionFailed: return "Excel 文件解压失败，文件可能已损坏。"
        }
    }
}

/// Pure Swift, zero-dependency, lossless `.xlsx` reader and writer.
/// Backward-compatible with the 3-sheet schema 1 workbook while adding an optional 4th
/// `账户与目标` sheet so account metadata and savings goals survive round-trips losslessly.
public enum XlsxCodec {
    private static let builtinDateFormatIds: Set<Int> = [14, 15, 16, 17, 18, 19, 20, 21, 22, 45, 46, 47]

    // MARK: - Public API

    public static func parse(data: Data) throws -> LedgerDocument {
        let files = try unzip(data)
        let sharedStrings = parseSharedStrings(files["xl/sharedstrings.xml"])
        let dateFlags = parseDateFlags(files["xl/styles.xml"])
        let wb = try parseWorkbook(files)

        var sheets: [(name: String, rows: [[String?]])] = []
        for entry in wb.sheets {
            let key = entry.path.lowercased()
            guard let sheetData = files[key] else { continue }
            let rows = parseWorksheet(sheetData, sharedStrings: sharedStrings, dateFlags: dateFlags, is1904: wb.is1904)
            sheets.append((name: entry.name, rows: rows))
        }

        var accounts: [Account] = []
        var incomeCategories: [String] = []
        var expenseNames: [String] = []
        var budgets: [String: Double] = [:]
        var goals: [SavingsGoal] = []

        // 1. Optional lossless metadata sheet ("账户与目标")
        if let metaSheet = findSheet(sheets, keys: ["账户与目标"]) {
            parseMetaSheet(metaSheet.rows, accounts: &accounts, goals: &goals)
        }

        // 2. Category & budget sheet ("类别")
        if let catSheet = findSheet(sheets, keys: ["类别"]) {
            for row in catSheet.rows {
                let cells = row.map { norm($0) }
                let joined = cells.joined(separator: " ")
                if joined.contains("支出类别") && joined.contains("预算") && joined.contains("收入类别") { continue }

                if row.count > 9 {
                    let bName = norm(row[8])
                    if !bName.isEmpty && bName != "总额" && bName != "支出类别(预算)" {
                        let amount = Double(norm(row[9])) ?? 0
                        budgets[bName] = amount.isFinite ? MoneyMath.round2(max(0, amount)) : 0
                    }
                }
                if let first = row.first {
                    let label = norm(first)
                    if !label.isEmpty && !label.hasPrefix("Tips") && !label.contains("类别") && !label.contains("修改") && !label.contains("记账") {
                        if !incomeCategories.contains(label) { incomeCategories.append(label) }
                    }
                }
                if row.count > 2 {
                    let eName = norm(row[2])
                    if !eName.isEmpty && !eName.contains("类别") && !expenseNames.contains(eName) {
                        expenseNames.append(eName)
                    }
                }
                if row.count > 4 {
                    let aName = norm(row[4])
                    if !aName.isEmpty && !aName.contains("账户") {
                        _ = ensureAccount(&accounts, name: aName)
                    }
                }
            }
        }

        if incomeCategories.isEmpty {
            incomeCategories = LedgerDocument.defaultIncomeCategories
        }
        var seenExp = Set<String>()
        var expenseCategories: [ExpenseCategory] = []
        for name in expenseNames where !seenExp.contains(name) {
            seenExp.insert(name)
            expenseCategories.append(ExpenseCategory(name: name, budget: budgets[name] ?? 0))
        }
        for (name, budget) in budgets where !seenExp.contains(name) {
            seenExp.insert(name)
            expenseCategories.append(ExpenseCategory(name: name, budget: budget))
        }

        // 3. Transactions sheet ("记账", "明细")
        guard let ledgerSheet = findSheet(sheets, keys: ["记账", "明细"]) else {
            throw XlsxCodecError.missingWorksheet("工作簿里没有「记账明细」表。")
        }
        guard let headIdx = findHeaderIndex(ledgerSheet.rows, mustContain: ["日期", "金额"]) else {
            throw XlsxCodecError.missingWorksheet("记账明细里找不到「日期」和「金额」表头。")
        }
        let header = ledgerSheet.rows[headIdx]
        let iDate = findColumn(header, keys: ["日期"])
        let iType = findColumn(header, keys: ["类型"])
        let iCat = findColumn(header, keys: ["类别", "分类"])
        let iAcct = findColumn(header, keys: ["账户"])
        let iAmt = findColumn(header, keys: ["金额"])
        let iNote = findColumn(header, keys: ["备注"])
        let iInc = findColumn(header, keys: ["计入"])
        let iToAcct = findColumn(header, keys: ["转入账户", "目标账户"])
        let iTxId = findColumn(header, keys: ["记录编号"])
        let iReimburse = findColumn(header, keys: ["报销状态"])
        let iRefundFor = findColumn(header, keys: ["关联原支出"])
        let iOffsetCat = findColumn(header, keys: ["冲抵分类", "冲抵支出分类"])
        let iBalOnly = findColumn(header, keys: ["仅余额", "仅影响余额"])
        let iPlanned = findColumn(header, keys: ["待确认计划"])
        let iFixedRule = findColumn(header, keys: ["固定账单"])
        let iPayKey = findColumn(header, keys: ["贷款期次"])
        let iSrcAlloc = findColumn(header, keys: ["来源分配"])
        let iAccId = findColumn(header, keys: ["账户编号"])
        let iToAccId = findColumn(header, keys: ["转入账户编号"])

        var transactions: [Transaction] = []
        for row in ledgerSheet.rows.dropFirst(headIdx + 1) {
            guard let dateCol = iDate, dateCol < row.count else { continue }
            let rawDate = norm(row[dateCol])
            guard !rawDate.isEmpty else { continue }
            guard let amtCol = iAmt, amtCol < row.count,
                  let amount = Double(norm(row[amtCol]).replacingOccurrences(of: ",", with: "")),
                  amount.isFinite, amount != 0 else { continue }

            let kindText = iType.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let type: TransactionType
            if kindText.contains("转") {
                type = .transfer
            } else if kindText.contains("收") {
                type = .income
            } else {
                type = .expense
            }

            let rawCat = iCat.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let category = rawCat.isEmpty ? (type == .transfer ? "账户转账" : "未分类") : rawCat
            let acctName = iAcct.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let acctIdHint = iAccId.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let account = ensureAccount(&accounts, name: acctName, preferredId: acctIdHint)

            var toAccountId: String? = nil
            if type == .transfer {
                let toName = iToAcct.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
                let toIdHint = iToAccId.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
                if !toIdHint.isEmpty || !toName.isEmpty {
                    toAccountId = ensureAccount(&accounts, name: toName, preferredId: toIdHint).id
                }
            }

            var include = true
            if let incCol = iInc, incCol < row.count {
                let v = norm(row[incCol]).lowercased()
                if v == "否" || v == "0" || v == "false" {
                    include = false
                }
            }
            let note = iNote.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let rawId = iTxId.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let txId = rawId.isEmpty ? "tx\(transactions.count + 1)" : rawId
            let rawReimburse = iReimburse.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let reimburseStatus: ReimburseStatus? = ReimburseStatus(rawValue: rawReimburse)
            let rawRefundFor = iRefundFor.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let rawOffsetCat = iOffsetCat.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let rawBalOnly = iBalOnly.flatMap { $0 < row.count ? norm(row[$0]).lowercased() : "" } ?? ""
            let rawPlanned = iPlanned.flatMap { $0 < row.count ? norm(row[$0]).lowercased() : "" } ?? ""
            let rawFixedRule = iFixedRule.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let rawPayKey = iPayKey.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
            let rawSrcAlloc = iSrcAlloc.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""

            var parsedTx = Transaction(
                id: txId,
                date: LedgerDate.normalize(rawDate),
                type: type,
                category: category,
                accountId: account.id,
                toAccountId: toAccountId,
                amount: abs(MoneyMath.round2(amount)),
                note: note,
                include: include,
                createdAt: nil,
                updatedAt: nil,
                reimburseStatus: reimburseStatus,
                refundForTxId: rawRefundFor.isEmpty ? nil : rawRefundFor,
                offsetExpenseCategory: rawOffsetCat.isEmpty ? nil : rawOffsetCat,
                isPendingPlanned: (rawPlanned == "是" || rawPlanned == "1" || rawPlanned == "true") ? true : nil
            )
            if rawBalOnly == "是" || rawBalOnly == "1" || rawBalOnly == "true" { parsedTx.balanceOnly = true }
            if !rawFixedRule.isEmpty { parsedTx.fixedRule = rawFixedRule }
            if !rawPayKey.isEmpty { parsedTx.paymentKey = rawPayKey }
            if !rawSrcAlloc.isEmpty { parsedTx.sourceAllocation = rawSrcAlloc }
            transactions.append(parsedTx)

            if type == .income && !incomeCategories.contains(category) {
                incomeCategories.append(category)
            } else if type == .expense && !expenseCategories.contains(where: { $0.name == category }) {
                expenseCategories.append(ExpenseCategory(name: category, budget: budgets[category] ?? 0))
            }
        }

        // 4. Allocations sheet ("资金分配", "分配")
        var allocations: [Allocation] = []
        if let flowSheet = findSheet(sheets, keys: ["资金分配", "分配"]),
           let flowHead = findHeaderIndex(flowSheet.rows, mustContain: ["金额"]) {
            let fh = flowSheet.rows[flowHead]
            let fDate = findColumn(fh, keys: ["年月日", "日期"])
            let fSrc = findColumn(fh, keys: ["来源", "收入"])
            let fFrom = findColumn(fh, keys: ["来源账户", "源账户"])
            let fTo = findColumn(fh, keys: ["去向", "分配账户"])
            let fAmt = findColumn(fh, keys: ["金额"])
            let fNote = findColumn(fh, keys: ["备注"])
            let incomeKey = findColumn(fh, keys: ["关联收入编号"])
            let draftKey = findColumn(fh, keys: ["分配草稿"])
            let shareKey = findColumn(fh, keys: ["比例万分数"])
            let restKey = findColumn(fh, keys: ["分配余款"])
            let fAllocId = findColumn(fh, keys: ["分配编号"])
            let fFromId = findColumn(fh, keys: ["来源账户编号"])
            let fToId = findColumn(fh, keys: ["去向账户编号"])

            for row in flowSheet.rows.dropFirst(flowHead + 1) {
                guard let dc = fDate, dc < row.count else { continue }
                let rawDate = norm(row[dc])
                guard !rawDate.isEmpty else { continue }
                guard let ac = fAmt, ac < row.count,
                      let amount = Double(norm(row[ac]).replacingOccurrences(of: ",", with: "")),
                      amount.isFinite, amount != 0 else { continue }

                let fromIdHint = fFromId.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
                let toIdHint = fToId.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""
                let fromAcc = ensureAccount(&accounts, name: fFrom.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? "", preferredId: fromIdHint)
                let toAcc = ensureAccount(&accounts, name: fTo.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? "", preferredId: toIdHint)
                let rawAlId = fAllocId.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? ""

                var allocation = Allocation(
                    id: rawAlId.isEmpty ? "al\(allocations.count + 1)" : rawAlId,
                    date: LedgerDate.normalize(rawDate),
                    source: fSrc.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? "",
                    fromAccountId: fromAcc.id,
                    toAccountId: toAcc.id,
                    amount: abs(MoneyMath.round2(amount)),
                    note: fNote.flatMap { $0 < row.count ? norm(row[$0]) : "" } ?? "",
                    createdAt: nil
                )
                func field(_ column: Int?) -> String {
                    guard let column, row.indices.contains(column) else { return "" }
                    return norm(row[column])
                }
                if !field(incomeKey).isEmpty { allocation.incomeID = field(incomeKey) }
                if field(draftKey) == "1" { allocation.draft = true }
                allocation.share = Int64(field(shareKey))
                if field(restKey) == "1" { allocation.takesRemaining = true }
                allocations.append(allocation)
            }
        }

        if expenseCategories.isEmpty {
            expenseCategories = LedgerDocument.defaultExpenseCategories
        }

        return LedgerDocument(
            meta: LedgerMeta(schema: 1, app: "记账", currency: "CNY", platforms: ["ios", "windows"], source: nil),
            settings: LedgerSettings(hidePing: false),
            accounts: accounts,
            incomeCategories: incomeCategories,
            expenseCategories: expenseCategories,
            goals: goals,
            transactions: transactions,
            allocations: allocations
        )
    }

    public static func build(document: LedgerDocument) throws -> Data {
        let accountNames = Dictionary(uniqueKeysWithValues: document.accounts.map { ($0.id, $0.name) })

        // Sheet 1: 记账明细 (first 11 columns preserve legacy Excel layout; trailing columns preserve lossless IDs & links)
        var ledgerRows: [[XlsxCellValue]] = [
            [
                .text("序号"), .text("日期"), .text("月份"), .text("类型"), .text("收支类别"),
                .text("账户"), .text("金额"), .text("备注"), .text("周"), .text("计入汇总"), .text("转入账户"),
                .text("记录编号"), .text("报销状态"), .text("关联原支出"), .text("冲抵分类"),
                .text("仅余额"), .text("待确认计划"), .text("固定账单"), .text("贷款期次"), .text("来源分配"),
                .text("账户编号"), .text("转入账户编号")
            ]
        ]
        let sortedTx = document.transactions.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.id < rhs.id
        }
        for (idx, tx) in sortedTx.enumerated() {
            let m = LedgerDate.month(of: tx.date)
            ledgerRows.append([
                .number(Double(idx + 1)),
                .text(tx.date),
                m > 0 ? .number(Double(m)) : .empty,
                .text(tx.type.title),
                .text(tx.category),
                .text(accountNames[tx.accountId] ?? ""),
                .number(tx.amount),
                .text(tx.note),
                .text(LedgerDate.excelWeekdayLabel(of: tx.date)),
                .text(tx.include ? "是" : "否"),
                .text(tx.toAccountId.flatMap { accountNames[$0] } ?? ""),
                .text(tx.id),
                .text(tx.reimburseStatus?.rawValue ?? ""),
                .text(tx.refundForTxId ?? ""),
                .text(tx.offsetExpenseCategory ?? ""),
                .text(tx.balanceOnly == true ? "是" : ""),
                .text(tx.isPendingPlanned == true ? "是" : ""),
                .text(tx.fixedRule ?? ""),
                .text(tx.paymentKey ?? ""),
                .text(tx.sourceAllocation ?? ""),
                .text(tx.accountId),
                .text(tx.toAccountId ?? "")
            ])
        }

        // Sheet 2: 资金分配
        var flowRows: [[XlsxCellValue]] = [
            [.text("年月日"), .text("收入来源"), .text("来源账户"), .text("分配去向"), .text("分配金额(元)"), .text("备注"), .text("分配编号"), .text("来源账户编号"), .text("去向账户编号"), .text("关联收入编号"), .text("分配草稿"), .text("比例万分数"), .text("分配余款")]
        ]
        let sortedAlloc = document.allocations.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.id < rhs.id
        }
        for al in sortedAlloc {
            flowRows.append([
                .text(al.date),
                .text(al.source),
                .text(accountNames[al.fromAccountId] ?? ""),
                .text(accountNames[al.toAccountId] ?? ""),
                .number(al.amount),
                .text(al.note),
                .text(al.id),
                .text(al.fromAccountId),
                .text(al.toAccountId),
                .text(al.incomeID ?? ""),
                .text(al.draft == true ? "1" : ""),
                .text(al.share.map { String($0) } ?? ""),
                .text(al.takesRemaining == true ? "1" : "")
            ])
        }

        // Sheet 3: 类别设置
        var catRows: [[XlsxCellValue]] = [
            [.text("收入类别"), .empty, .text("支出类别"), .empty, .text("账户类别"), .empty, .empty, .empty, .text("支出类别(预算)"), .text("预算金额(元/月)")]
        ]
        let height = max(document.incomeCategories.count, document.expenseCategories.count, document.accounts.count, 1)
        for i in 0..<height {
            let inc: XlsxCellValue = i < document.incomeCategories.count ? .text(document.incomeCategories[i]) : .empty
            let exp: ExpenseCategory? = i < document.expenseCategories.count ? document.expenseCategories[i] : nil
            let acc: Account? = i < document.accounts.count ? document.accounts[i] : nil
            catRows.append([
                inc, .empty,
                exp.map { .text($0.name) } ?? .empty, .empty,
                acc.map { .text($0.name) } ?? .empty, .empty, .empty, .empty,
                exp.map { .text($0.name) } ?? .empty,
                exp.map { .number($0.budget) } ?? .empty
            ])
        }

        // Sheet 4: 账户与目标 (Lossless extended metadata)
        var metaRows: [[XlsxCellValue]] = [
            [.text("记录类型"), .text("ID"), .text("名称"), .text("银行/截止日"), .text("尾号/关联账户ID"), .text("颜色"), .text("期初余额/目标金额"), .text("账户类型"), .text("已归档"), .text("专用储蓄"), .text("月计划（分）")]
        ]
        for acc in document.accounts {
            metaRows.append([
                .text("ACCOUNT"),
                .text(acc.id),
                .text(acc.name),
                .text(acc.bank),
                .text(acc.tail),
                .text(acc.tint),
                .number(acc.effectiveInitialBalance),
                .text(acc.effectiveKind.rawValue),
                .text(acc.isArchived ? "1" : "0"),
                .text(acc.savingsOnly == true ? "1" : ""),
                .empty
            ])
        }
        for goal in document.goals {
            metaRows.append([
                .text("GOAL"),
                .text(goal.id),
                .text(goal.name),
                .text(goal.due),
                .text(goal.accountId ?? ""),
                .empty,
                .number(goal.target),
                .empty,
                .empty,
                .text(goal.savingsAccountsOnly == true ? "1" : ""),
                .text(goal.monthlyCents.map { String($0) } ?? "")
            ])
        }

        let stylesXml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
        <fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>
        <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
        <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
        <cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>
        </styleSheet>
        """

        let contentTypesXml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        <Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        <Override PartName="/xl/worksheets/sheet3.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        <Override PartName="/xl/worksheets/sheet4.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
        </Types>
        """

        let rootRelsXml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """

        let workbookXml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <sheets>
        <sheet name="记账明细" sheetId="1" r:id="rId1"/>
        <sheet name="资金分配" sheetId="2" r:id="rId2"/>
        <sheet name="类别设置" sheetId="3" r:id="rId3"/>
        <sheet name="账户与目标" sheetId="4" r:id="rId4"/>
        </sheets>
        </workbook>
        """

        let wbRelsXml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
        <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet3.xml"/>
        <Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet4.xml"/>
        <Relationship Id="rId5" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        </Relationships>
        """

        let entries: [(String, Data)] = [
            ("[Content_Types].xml", Data(contentTypesXml.utf8)),
            ("_rels/.rels", Data(rootRelsXml.utf8)),
            ("xl/workbook.xml", Data(workbookXml.utf8)),
            ("xl/_rels/workbook.xml.rels", Data(wbRelsXml.utf8)),
            ("xl/styles.xml", Data(stylesXml.utf8)),
            ("xl/worksheets/sheet1.xml", Data(buildSheetXml(ledgerRows).utf8)),
            ("xl/worksheets/sheet2.xml", Data(buildSheetXml(flowRows).utf8)),
            ("xl/worksheets/sheet3.xml", Data(buildSheetXml(catRows).utf8)),
            ("xl/worksheets/sheet4.xml", Data(buildSheetXml(metaRows).utf8))
        ]
        return buildZip(entries)
    }

    // MARK: - Helpers for Metadata Sheet & Account Resolution

    private static func parseMetaSheet(_ rows: [[String?]], accounts: inout [Account], goals: inout [SavingsGoal]) {
        for row in rows.dropFirst() {
            guard !row.isEmpty else { continue }
            let recordType = norm(row[0])
            if recordType == "ACCOUNT", row.count >= 3 {
                let id = norm(row[1])
                let name = norm(row[2])
                guard !name.isEmpty else { continue }
                let bank = row.count > 3 ? norm(row[3]) : ""
                let tail = row.count > 4 ? norm(row[4]) : ""
                let tint = row.count > 5 && !norm(row[5]).isEmpty ? norm(row[5]) : "#007aff"
                let initBal = row.count > 6 ? Double(norm(row[6])) : nil
                let kind = row.count > 7 ? AccountKind(rawValue: norm(row[7])) : nil
                let archived = row.count > 8 ? (norm(row[8]) == "1" || norm(row[8]).lowercased() == "true") : false
                var acc = Account(
                    id: id.isEmpty ? stableId(prefix: "ac", name: name) : id,
                    name: name,
                    bank: bank,
                    tail: tail,
                    tint: tint,
                    initialBalance: (initBal ?? 0) != 0 ? initBal : nil,
                    kind: kind,
                    archived: archived ? true : nil
                )
                if row.count > 9 && norm(row[9]) == "1" { acc.savingsOnly = true }
                if !accounts.contains(where: { $0.id == acc.id }) {
                    accounts.append(acc)
                }
            } else if recordType == "GOAL", row.count >= 7 {
                let id = norm(row[1])
                let name = norm(row[2])
                let due = norm(row[3])
                let accId = norm(row[4])
                let target = Double(norm(row[6])) ?? 0
                guard !name.isEmpty else { continue }
                var goal = SavingsGoal(
                    id: id.isEmpty ? stableId(prefix: "g", name: name) : id,
                    name: name,
                    target: target,
                    due: due,
                    accountId: accId.isEmpty ? nil : accId
                )
                if row.count > 9 && norm(row[9]) == "1" { goal.savingsAccountsOnly = true }
                if row.count > 10 { goal.monthlyCents = Int64(norm(row[10])) }
                goals.append(goal)
            }
        }
    }

    private static let fallbackAccountTints = [
        "#007aff", "#34c759", "#ff9f0a", "#5e5ce6", "#ff375f", "#30b0c7", "#af52de", "#ac8e68"
    ]

    private static func ensureAccount(_ accounts: inout [Account], name: String, preferredId: String = "") -> Account {
        if !preferredId.isEmpty, let byId = accounts.first(where: { $0.id == preferredId }) {
            return byId
        }
        let label = name.isEmpty ? "未命名账户" : name
        if preferredId.isEmpty, let found = accounts.first(where: { $0.name == label }) {
            return found
        }
        let tint = fallbackAccountTints[accounts.count % fallbackAccountTints.count]
        let newId = preferredId.isEmpty ? stableId(prefix: "ac", name: label) : preferredId
        let item = Account(id: newId, name: label, bank: "", tail: "", tint: tint)
        accounts.append(item)
        return item
    }

    private static func stableId(prefix: String, name: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(name.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return prefix + String(hex.prefix(8))
    }

    private static func norm(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func findSheet(_ sheets: [(name: String, rows: [[String?]])], keys: [String]) -> (name: String, rows: [[String?]])? {
        sheets.first { sheet in keys.contains { sheet.name.contains($0) } }
    }

    private static func findHeaderIndex(_ rows: [[String?]], mustContain: [String]) -> Int? {
        for (idx, row) in rows.prefix(15).enumerated() {
            let cells = row.map { norm($0) }
            if cells.filter({ !$0.isEmpty }).count < 3 { continue }
            if mustContain.allSatisfy({ key in cells.contains(where: { $0.contains(key) }) }) {
                return idx
            }
        }
        return nil
    }

    private static func findColumn(_ header: [String?], keys: [String]) -> Int? {
        for (idx, cell) in header.enumerated() {
            let text = norm(cell)
            if keys.contains(where: { text.contains($0) }) {
                return idx
            }
        }
        return nil
    }

    // MARK: - XML Building

    private enum XlsxCellValue {
        case empty
        case number(Double)
        case text(String)
    }

    private static func buildSheetXml(_ rows: [[XlsxCellValue]]) -> String {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
        xml += "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
        for (rIdx, row) in rows.enumerated() {
            xml += "<row r=\"\(rIdx + 1)\">"
            for (cIdx, val) in row.enumerated() {
                let ref = columnName(cIdx) + "\(rIdx + 1)"
                switch val {
                case .empty:
                    break
                case .number(let n):
                    if n.isFinite {
                        xml += "<c r=\"\(ref)\"><v>\(n)</v></c>"
                    }
                case .text(let s):
                    if !s.isEmpty {
                        xml += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t>\(escapeXml(s))</t></is></c>"
                    }
                }
            }
            xml += "</row>"
        }
        xml += "</sheetData></worksheet>"
        return xml
    }

    private static func escapeXml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func columnName(_ index: Int) -> String {
        var n = index + 1
        var result = ""
        while n > 0 {
            let rem = (n - 1) % 26
            result = String(UnicodeScalar(65 + rem)!) + result
            n = (n - 1) / 26
        }
        return result
    }

    private static func columnIndex(_ ref: String) -> Int {
        var n = 0
        for ch in ref {
            guard ch >= "A" && ch <= "Z" else { break }
            n = n * 26 + Int(ch.asciiValue! - 64)
        }
        return max(0, n - 1)
    }

    private static func excelSerialToISO(_ serial: Double, is1904: Bool) -> String {
        let whole = Int(floor(serial))
        // 1900 epoch starts at 1899-12-30 (accounting for Lotus 1-2-3 1900 leap-year bug); 1904 epoch starts 1904-01-01.
        let baseComponents = is1904
            ? DateComponents(timeZone: TimeZone(secondsFromGMT: 0), year: 1904, month: 1, day: 1)
            : DateComponents(timeZone: TimeZone(secondsFromGMT: 0), year: 1899, month: 12, day: 30)
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let base = utcCal.date(from: baseComponents),
              let target = utcCal.date(byAdding: .day, value: whole, to: base) else {
            return ""
        }
        return LedgerDate.isoString(from: target, calendar: utcCal)
    }

    // MARK: - Foundation XMLParser Delegates

    private static func parseSharedStrings(_ data: Data?) -> [String] {
        guard let data else { return [] }
        let delegate = SharedStringsXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.strings
    }

    private static func parseDateFlags(_ data: Data?) -> [Bool] {
        guard let data else { return [] }
        let delegate = StylesXMLParser(builtinDates: builtinDateFormatIds)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.dateFlags
    }

    private static func parseWorkbook(_ files: [String: Data]) throws -> (is1904: Bool, sheets: [(name: String, path: String)]) {
        guard let wbData = files["xl/workbook.xml"],
              let relsData = files["xl/_rels/workbook.xml.rels"] else {
            throw XlsxCodecError.invalidArchive("Excel 缺少 workbook.xml 结构。")
        }
        let relsDelegate = RelsXMLParser()
        let relsParser = XMLParser(data: relsData)
        relsParser.delegate = relsDelegate
        relsParser.parse()

        let wbDelegate = WorkbookXMLParser()
        let wbParser = XMLParser(data: wbData)
        wbParser.delegate = wbDelegate
        wbParser.parse()

        let resolved: [(name: String, path: String)] = wbDelegate.sheets.compactMap { sheet in
            guard let target = relsDelegate.targets[sheet.rId] else { return nil }
            return (sheet.name, normalizeZipPath(target, baseDir: "xl"))
        }
        return (wbDelegate.is1904, resolved)
    }

    private static func parseWorksheet(_ data: Data, sharedStrings: [String], dateFlags: [Bool], is1904: Bool) -> [[String?]] {
        let delegate = WorksheetXMLParser(sharedStrings: sharedStrings, dateFlags: dateFlags, is1904: is1904)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.rows
    }

    private static func normalizeZipPath(_ raw: String, baseDir: String) -> String {
        let cleaned = raw.replacingOccurrences(of: "\\", with: "/")
        let combined: String
        if cleaned.hasPrefix("/") {
            combined = String(cleaned.dropFirst())
        } else if cleaned.lowercased().hasPrefix("\(baseDir.lowercased())/") {
            combined = cleaned
        } else {
            combined = "\(baseDir)/\(cleaned)"
        }
        var parts: [String] = []
        for comp in combined.split(separator: "/") {
            if comp == "." || comp.isEmpty { continue }
            if comp == ".." {
                if !parts.isEmpty { parts.removeLast() }
            } else {
                parts.append(String(comp))
            }
        }
        return parts.joined(separator: "/")
    }

    // MARK: - Pure Swift ZIP Reader & Deflate Writer

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }

    private static func deflateRaw(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let dstCapacity = max(64, input.count + 128)
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: dstCapacity)
        defer { dstBuffer.deallocate() }
        let written = input.withUnsafeBytes { raw -> Int in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(dstBuffer, dstCapacity, base, input.count, nil, COMPRESSION_ZLIB)
        }
        guard written > 0 else { return nil }
        return Data(bytes: dstBuffer, count: written)
    }

    private static let maxZipEntries = 256
    private static let maxEntryBytes = 32 * 1024 * 1024
    private static let maxTotalUncompressedBytes = 64 * 1024 * 1024

    private static func inflateRaw(_ input: Data, expectedSize: Int) throws -> Data {
        guard !input.isEmpty else { return Data() }
        let safeExpected = max(0, min(expectedSize, maxEntryBytes))
        let maxCapacity = maxEntryBytes + 1
        var capacity = min(max(safeExpected + 1, min(input.count * 4, maxCapacity), 4096), maxCapacity)
        for _ in 0..<8 {
            let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
            defer { dstBuffer.deallocate() }
            let decoded = input.withUnsafeBytes { raw -> Int in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstBuffer, capacity, base, input.count, nil, COMPRESSION_ZLIB)
            }
            if decoded > 0 && decoded < capacity {
                return Data(bytes: dstBuffer, count: decoded)
            }
            if capacity >= maxCapacity {
                throw XlsxCodecError.decompressionFailed
            }
            capacity = min(capacity * 4, maxCapacity)
        }
        throw XlsxCodecError.decompressionFailed
    }

    private static func buildZip(_ entries: [(String, Data)]) -> Data {
        var out = Data()
        var centralDir = Data()

        for (name, rawData) in entries {
            let nameBytes = Data(name.utf8)
            let crc = crc32(rawData)
            let compressed = deflateRaw(rawData)
            let useDeflate = compressed != nil && (compressed!.count < rawData.count)
            let payload = useDeflate ? compressed! : rawData
            let method: UInt16 = useDeflate ? 8 : 0
            let localOffset = UInt32(out.count)

            // Local file header (flag bit 11 = UTF-8 filename)
            out.appendLE(UInt32(0x0403_4B50))
            out.appendLE(UInt16(20))
            out.appendLE(UInt16(0x0800))
            out.appendLE(method)
            out.appendLE(UInt16(0))
            out.appendLE(UInt16(0))
            out.appendLE(crc)
            out.appendLE(UInt32(payload.count))
            out.appendLE(UInt32(rawData.count))
            out.appendLE(UInt16(nameBytes.count))
            out.appendLE(UInt16(0))
            out.append(nameBytes)
            out.append(payload)

            // Central directory header
            centralDir.appendLE(UInt32(0x0201_4B50))
            centralDir.appendLE(UInt16(20))
            centralDir.appendLE(UInt16(20))
            centralDir.appendLE(UInt16(0x0800))
            centralDir.appendLE(method)
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(crc)
            centralDir.appendLE(UInt32(payload.count))
            centralDir.appendLE(UInt32(rawData.count))
            centralDir.appendLE(UInt16(nameBytes.count))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt32(0))
            centralDir.appendLE(localOffset)
            centralDir.append(nameBytes)
        }

        let cdOffset = UInt32(out.count)
        out.append(centralDir)

        // EOCD
        out.appendLE(UInt32(0x0605_4B50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt32(centralDir.count))
        out.appendLE(cdOffset)
        out.appendLE(UInt16(0))
        return out
    }

    private static func unzip(_ data: Data) throws -> [String: Data] {
        guard data.count >= 22 else {
            throw XlsxCodecError.invalidArchive("这不是有效的 Excel（.xlsx）文件。")
        }
        let minPos = max(0, data.count - 22 - 65535)
        var eocd = -1
        for i in stride(from: data.count - 22, through: minPos, by: -1) {
            if data.readUInt32LE(at: i) == 0x0605_4B50 {
                eocd = i
                break
            }
        }
        guard eocd >= 0 else {
            throw XlsxCodecError.invalidArchive("这不是有效的 Excel（.xlsx）文件。")
        }

        let count = Int(data.readUInt16LE(at: eocd + 10))
        guard count <= maxZipEntries else {
            throw XlsxCodecError.invalidArchive("Excel 内部条目过多，已拒绝解析。")
        }
        var cursor = Int(data.readUInt32LE(at: eocd + 16))
        var files: [String: Data] = [:]
        var totalUncompressedBytes = 0

        for _ in 0..<count {
            guard cursor + 46 <= data.count, data.readUInt32LE(at: cursor) == 0x0201_4B50 else {
                throw XlsxCodecError.invalidArchive("Excel 内部目录已损坏。")
            }
            let method = data.readUInt16LE(at: cursor + 10)
            let compSize = Int(data.readUInt32LE(at: cursor + 20))
            let uncompSize = Int(data.readUInt32LE(at: cursor + 24))
            let nameLen = Int(data.readUInt16LE(at: cursor + 28))
            let extraLen = Int(data.readUInt16LE(at: cursor + 30))
            let commentLen = Int(data.readUInt16LE(at: cursor + 32))
            let localOffset = Int(data.readUInt32LE(at: cursor + 42))

            guard cursor + 46 + nameLen <= data.count else {
                throw XlsxCodecError.invalidArchive("Excel 目录越界。")
            }
            let nameData = data.subdata(in: (cursor + 46)..<(cursor + 46 + nameLen))
            let name = (String(data: nameData, encoding: .utf8) ?? "").replacingOccurrences(of: "\\", with: "/")
            cursor += 46 + nameLen + extraLen + commentLen

            guard localOffset >= 0, compSize >= 0, localOffset + 30 <= data.count else { continue }
            let localNameLen = Int(data.readUInt16LE(at: localOffset + 26))
            let localExtraLen = Int(data.readUInt16LE(at: localOffset + 28))
            let start = localOffset + 30 + localNameLen + localExtraLen
            guard start >= 0, start + compSize <= data.count else { continue }
            let slice = data.subdata(in: start..<(start + compSize))

            let content: Data
            if method == 0 {
                guard slice.count <= maxEntryBytes else {
                    throw XlsxCodecError.invalidArchive("Excel 单表体积超出安全上限。")
                }
                content = slice
            } else if method == 8 {
                content = try inflateRaw(slice, expectedSize: uncompSize)
            } else {
                throw XlsxCodecError.unsupportedCompression(method)
            }
            totalUncompressedBytes += content.count
            guard totalUncompressedBytes <= maxTotalUncompressedBytes else {
                throw XlsxCodecError.invalidArchive("Excel 解压总大小超出安全上限。")
            }
            files[name.lowercased()] = content
        }
        return files
    }
}

// MARK: - Private XMLParser Delegates

private final class SharedStringsXMLParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var inSi = false
    private var inPhonetic = false
    private var inT = false
    private var currentSi = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        let local = stripPrefix(elementName)
        if local == "si" { inSi = true; currentSi = "" }
        else if local == "rPh" { inPhonetic = true }
        else if local == "t" && inSi && !inPhonetic { inT = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inT { currentSi += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = stripPrefix(elementName)
        if local == "t" { inT = false }
        else if local == "rPh" { inPhonetic = false }
        else if local == "si" {
            inSi = false
            strings.append(currentSi)
        }
    }
}

private final class StylesXMLParser: NSObject, XMLParserDelegate {
    let builtinDates: Set<Int>
    var dateFlags: [Bool] = []
    private var customFormats: [Int: String] = [:]
    private var inCellXfs = false

    init(builtinDates: Set<Int>) {
        self.builtinDates = builtinDates
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        let local = stripPrefix(elementName)
        if local == "numFmt",
           let idStr = attributeDict["numFmtId"], let id = Int(idStr),
           let code = attributeDict["formatCode"] {
            customFormats[id] = code
        } else if local == "cellXfs" {
            inCellXfs = true
        } else if local == "xf" && inCellXfs {
            let id = Int(attributeDict["numFmtId"] ?? "0") ?? 0
            let rawCode = customFormats[id] ?? ""
            let cleaned = rawCode
                .replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\\."#, with: "", options: .regularExpression)
                .lowercased()
            let isDate = builtinDates.contains(id) || (cleaned.contains("y") && (cleaned.contains("m") || cleaned.contains("d")))
            dateFlags.append(isDate)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if stripPrefix(elementName) == "cellXfs" {
            inCellXfs = false
        }
    }
}

private final class RelsXMLParser: NSObject, XMLParserDelegate {
    var targets: [String: String] = [:]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        if stripPrefix(elementName) == "Relationship",
           let id = attributeDict["Id"],
           let target = attributeDict["Target"] {
            targets[id] = target
        }
    }
}

private final class WorkbookXMLParser: NSObject, XMLParserDelegate {
    var is1904 = false
    var sheets: [(name: String, rId: String)] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        let local = stripPrefix(elementName)
        if local == "workbookPr" {
            if let v = attributeDict["date1904"], v == "1" || v.lowercased() == "true" {
                is1904 = true
            }
        } else if local == "sheet",
                  let name = attributeDict["name"],
                  let rId = attributeDict["r:id"] ?? attributeDict["id"] {
            sheets.append((name, rId))
        }
    }
}

private final class WorksheetXMLParser: NSObject, XMLParserDelegate {
    let sharedStrings: [String]
    let dateFlags: [Bool]
    let is1904: Bool
    var rows: [[String?]] = []

    private var currentRow: [Int: String?] = [:]
    private var maxCol = -1
    private var cellCol = 0
    private var cellType = "n"
    private var cellStyle = 0
    private var inV = false
    private var inInlineT = false
    private var inIs = false
    private var buffer = ""

    init(sharedStrings: [String], dateFlags: [Bool], is1904: Bool) {
        self.sharedStrings = sharedStrings
        self.dateFlags = dateFlags
        self.is1904 = is1904
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        let local = stripPrefix(elementName)
        switch local {
        case "row":
            currentRow = [:]
            maxCol = -1
        case "c":
            if let ref = attributeDict["r"] {
                cellCol = columnIndex(ref)
            } else {
                cellCol = maxCol + 1
            }
            maxCol = max(maxCol, cellCol)
            cellType = attributeDict["t"] ?? "n"
            cellStyle = Int(attributeDict["s"] ?? "0") ?? 0
            buffer = ""
        case "v":
            inV = true
            buffer = ""
        case "is":
            inIs = true
            buffer = ""
        case "t":
            if inIs { inInlineT = true }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inV || inInlineT {
            buffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = stripPrefix(elementName)
        switch local {
        case "t":
            inInlineT = false
        case "v":
            inV = false
            if cellType == "s", let idx = Int(buffer.trimmingCharacters(in: .whitespacesAndNewlines)), sharedStrings.indices.contains(idx) {
                currentRow[cellCol] = sharedStrings[idx]
            } else if cellType == "str" || cellType == "b" {
                currentRow[cellCol] = buffer
            } else if let num = Double(buffer.trimmingCharacters(in: .whitespacesAndNewlines)) {
                let isDate = dateFlags.indices.contains(cellStyle) && dateFlags[cellStyle]
                if isDate {
                    currentRow[cellCol] = excelSerialToISO(num, is1904: is1904)
                } else {
                    currentRow[cellCol] = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else {
                currentRow[cellCol] = buffer
            }
        case "is":
            inIs = false
            if cellType == "inlineStr" {
                currentRow[cellCol] = buffer
            }
        case "row":
            if maxCol >= 0 {
                var line = Array<String?>(repeating: nil, count: maxCol + 1)
                for (col, val) in currentRow {
                    line[col] = val
                }
                rows.append(line)
            }
        default:
            break
        }
    }

    private func columnIndex(_ ref: String) -> Int {
        var n = 0
        for ch in ref {
            guard ch >= "A" && ch <= "Z" else { break }
            n = n * 26 + Int(ch.asciiValue! - 64)
        }
        return max(0, n - 1)
    }

    private func excelSerialToISO(_ serial: Double, is1904: Bool) -> String {
        let whole = Int(floor(serial))
        let baseComponents = is1904
            ? DateComponents(timeZone: TimeZone(secondsFromGMT: 0), year: 1904, month: 1, day: 1)
            : DateComponents(timeZone: TimeZone(secondsFromGMT: 0), year: 1899, month: 12, day: 30)
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let base = utcCal.date(from: baseComponents),
              let target = utcCal.date(byAdding: .day, value: whole, to: base) else {
            return ""
        }
        return LedgerDate.isoString(from: target, calendar: utcCal)
    }
}

private func stripPrefix(_ name: String) -> String {
    if let colon = name.lastIndex(of: ":") {
        return String(name[name.index(after: colon)...])
    }
    return name
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
