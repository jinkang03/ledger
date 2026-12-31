import XCTest
@testable import Ledger

final class XlsxCodecTests: XCTestCase {

    func testLosslessXlsxRoundTripPreservesAccountsGoalsTransfersAndSpecialChars() throws {
        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "ac-salary", name: "工资卡", bank: "招商银行", tail: "8888", tint: "#007aff", initialBalance: 2500.5, kind: .debit),
            Account(id: "ac-credit", name: "信用卡", bank: "中信银行", tail: "1024", tint: "#ff375f", initialBalance: -300, kind: .credit)
        ]
        doc.expenseCategories = [
            ExpenseCategory(name: "餐饮", budget: 1500),
            ExpenseCategory(name: "交通", budget: 400)
        ]
        doc.goals = [
            SavingsGoal(id: "g-house", name: "首付基金", target: 100000, due: "2028-12-31", accountId: "ac-salary")
        ]
        doc.transactions = [
            Transaction(id: "tx1", date: "2026-05-01", type: .income, category: "工资", accountId: "ac-salary", amount: 8000, note: "5月工资 & 绩效 <测试>"),
            Transaction(id: "tx2", date: "2026-05-02", type: .expense, category: "餐饮", accountId: "ac-credit", amount: 68.5, note: "牛肉面", include: false),
            Transaction(id: "tx3", date: "2026-05-03", type: .transfer, category: "信用卡还款", accountId: "ac-salary", toAccountId: "ac-credit", amount: 300, note: "自动还款")
        ]
        doc.allocations = [
            Allocation(id: "al1", date: "2026-05-01", source: "工资", fromAccountId: "ac-salary", toAccountId: "ac-credit", amount: 300, note: "留作还款")
        ]

        let xlsxData = try XlsxCodec.build(document: doc)
        XCTAssertGreaterThan(xlsxData.count, 500)

        let parsed = try XlsxCodec.parse(data: xlsxData)
        XCTAssertEqual(parsed.accounts.count, 2)
        let salary = parsed.accounts.first(where: { $0.name == "工资卡" })
        XCTAssertEqual(salary?.bank, "招商银行")
        XCTAssertEqual(salary?.tail, "8888")
        XCTAssertEqual(salary?.initialBalance, 2500.5)
        XCTAssertEqual(salary?.tint, "#007aff")

        let credit = parsed.accounts.first(where: { $0.name == "信用卡" })
        XCTAssertEqual(credit?.effectiveKind, .credit)
        XCTAssertEqual(credit?.initialBalance, -300)

        XCTAssertEqual(parsed.goals.count, 1)
        XCTAssertEqual(parsed.goals.first?.name, "首付基金")
        XCTAssertEqual(parsed.goals.first?.target, 100000)
        XCTAssertEqual(parsed.goals.first?.accountId, "ac-salary")

        XCTAssertEqual(parsed.transactions.count, 3)
        XCTAssertEqual(parsed.transactions[0].note, "5月工资 & 绩效 <测试>")
        XCTAssertEqual(parsed.transactions[1].include, false)
        XCTAssertEqual(parsed.transactions[2].type, .transfer)
        XCTAssertEqual(parsed.transactions[2].toAccountId, "ac-credit")

        XCTAssertEqual(parsed.allocations.count, 1)
        XCTAssertEqual(parsed.allocations[0].amount, 300)
    }

    func testRejectsZipBombHeaderAndExcessiveEntriesWithoutOOM() {
        func appendLE16(_ d: inout Data, _ v: UInt16) {
            var le = v.littleEndian
            Swift.withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }
        func appendLE32(_ d: inout Data, _ v: UInt32) {
            var le = v.littleEndian
            Swift.withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }
        func makeSyntheticZip(entries: [(name: String, method: UInt16, payload: Data, declaredUncompSize: UInt32)]) -> Data {
            var out = Data()
            var cd = Data()
            for entry in entries {
                let nameBytes = Data(entry.name.utf8)
                let localOffset = UInt32(out.count)
                appendLE32(&out, 0x0403_4B50)
                appendLE16(&out, 20)
                appendLE16(&out, 0x0800)
                appendLE16(&out, entry.method)
                appendLE16(&out, 0)
                appendLE16(&out, 0)
                appendLE32(&out, 0)
                appendLE32(&out, UInt32(entry.payload.count))
                appendLE32(&out, entry.declaredUncompSize)
                appendLE16(&out, UInt16(nameBytes.count))
                appendLE16(&out, 0)
                out.append(nameBytes)
                out.append(entry.payload)

                appendLE32(&cd, 0x0201_4B50)
                appendLE16(&cd, 20)
                appendLE16(&cd, 20)
                appendLE16(&cd, 0x0800)
                appendLE16(&cd, entry.method)
                appendLE16(&cd, 0)
                appendLE16(&cd, 0)
                appendLE32(&cd, 0)
                appendLE32(&cd, UInt32(entry.payload.count))
                appendLE32(&cd, entry.declaredUncompSize)
                appendLE16(&cd, UInt16(nameBytes.count))
                appendLE16(&cd, 0)
                appendLE16(&cd, 0)
                appendLE16(&cd, 0)
                appendLE16(&cd, 0)
                appendLE32(&cd, 0)
                appendLE32(&cd, localOffset)
                cd.append(nameBytes)
            }
            let cdOffset = UInt32(out.count)
            out.append(cd)
            appendLE32(&out, 0x0605_4B50)
            appendLE16(&out, 0)
            appendLE16(&out, 0)
            appendLE16(&out, UInt16(entries.count))
            appendLE16(&out, UInt16(entries.count))
            appendLE32(&out, UInt32(cd.count))
            appendLE32(&out, cdOffset)
            appendLE16(&out, 0)
            return out
        }

        // 1. Crafted 4GB uncompSize header with deflate payload must reject cleanly without OOM
        let bogus4GBZip = makeSyntheticZip(entries: [
            (name: "xl/workbook.xml", method: 8, payload: Data([0x01, 0x02, 0x03, 0x04]), declaredUncompSize: UInt32.max)
        ])
        XCTAssertThrowsError(try XlsxCodec.parse(data: bogus4GBZip))

        // 2. Archive with >256 entries must be rejected cleanly before decompression
        let manyEntries = (0..<260).map { i in
            (name: "xl/e\(i).xml", method: UInt16(0), payload: Data("x".utf8), declaredUncompSize: UInt32(1))
        }
        let tooManyEntriesZip = makeSyntheticZip(entries: manyEntries)
        XCTAssertThrowsError(try XlsxCodec.parse(data: tooManyEntriesZip))
    }
}
