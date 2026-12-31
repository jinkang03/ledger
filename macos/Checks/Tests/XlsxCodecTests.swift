import Compression
import XCTest
@testable import LedgerMac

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

    func testRejectsMaliciousZipBombAndExcessiveEntries() throws {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "卡", initialBalance: 100)]
        doc.transactions = [Transaction(id: "t1", date: "2026-05-01", type: .expense, category: "餐饮", accountId: "a", amount: 10)]
        let validXlsx = try XlsxCodec.build(document: doc)

        // Locate EOCD signature 0x06054B50 from the end
        func findEOCD(_ data: Data) -> Int? {
            guard data.count >= 22 else { return nil }
            for i in stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1) {
                if data[i] == 0x50 && data[i + 1] == 0x4B && data[i + 2] == 0x05 && data[i + 3] == 0x06 {
                    return i
                }
            }
            return nil
        }

        let eocd = try XCTUnwrap(findEOCD(validXlsx))

        // 1. Tamper first central directory entry's uncompSize to 0xFFFF_FFFF (~4GB):
        //    inflateRaw clamps allocation to 32 MB instead of crashing/OOMing on a 4GB allocation.
        var fake4GB = validXlsx
        let cdOffset = Int(UInt32(fake4GB[eocd + 16]) | (UInt32(fake4GB[eocd + 17]) << 8)
            | (UInt32(fake4GB[eocd + 18]) << 16) | (UInt32(fake4GB[eocd + 19]) << 24))
        XCTAssertEqual(fake4GB[cdOffset], 0x50)
        XCTAssertEqual(fake4GB[cdOffset + 1], 0x4B)
        fake4GB[cdOffset + 24] = 0xFF
        fake4GB[cdOffset + 25] = 0xFF
        fake4GB[cdOffset + 26] = 0xFF
        fake4GB[cdOffset + 27] = 0xFF
        let parsedWithFakeHeader = try XlsxCodec.parse(data: fake4GB)
        XCTAssertEqual(parsedWithFakeHeader.transactions.count, 1)

        // 2. Real DEFLATE zip bomb: ~33 MB of zeroes compresses to ~34 KB and MUST be rejected (> 32 MB cap)
        let rawBombSize = 33 * 1024 * 1024
        let rawBomb = Data(count: rawBombSize)
        let compCapacity = 512 * 1024
        let compBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: compCapacity)
        defer { compBuf.deallocate() }
        let compLen = rawBomb.withUnsafeBytes { raw -> Int in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(compBuf, compCapacity, base, rawBombSize, nil, COMPRESSION_ZLIB)
        }
        XCTAssertGreaterThan(compLen, 0)
        XCTAssertLessThan(compLen, compCapacity)
        let compPayload = Data(bytes: compBuf, count: compLen)
        let nameBytes = Data("bomb.xml".utf8)
        func appendLE16(_ d: inout Data, _ v: UInt16) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func appendLE32(_ d: inout Data, _ v: UInt32) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        var zipBomb = Data()
        appendLE32(&zipBomb, 0x0403_4B50); appendLE16(&zipBomb, 20); appendLE16(&zipBomb, 0); appendLE16(&zipBomb, 8)
        appendLE16(&zipBomb, 0); appendLE16(&zipBomb, 0); appendLE32(&zipBomb, 0)
        appendLE32(&zipBomb, UInt32(compPayload.count)); appendLE32(&zipBomb, UInt32(rawBombSize))
        appendLE16(&zipBomb, UInt16(nameBytes.count)); appendLE16(&zipBomb, 0)
        zipBomb.append(nameBytes); zipBomb.append(compPayload)
        let bombCDOffset = UInt32(zipBomb.count)
        var bombCD = Data()
        appendLE32(&bombCD, 0x0201_4B50); appendLE16(&bombCD, 20); appendLE16(&bombCD, 20); appendLE16(&bombCD, 0); appendLE16(&bombCD, 8)
        appendLE16(&bombCD, 0); appendLE16(&bombCD, 0); appendLE32(&bombCD, 0)
        appendLE32(&bombCD, UInt32(compPayload.count)); appendLE32(&bombCD, UInt32(rawBombSize))
        appendLE16(&bombCD, UInt16(nameBytes.count)); appendLE16(&bombCD, 0); appendLE16(&bombCD, 0)
        appendLE16(&bombCD, 0); appendLE16(&bombCD, 0); appendLE32(&bombCD, 0); appendLE32(&bombCD, 0)
        bombCD.append(nameBytes)
        zipBomb.append(bombCD)
        appendLE32(&zipBomb, 0x0605_4B50); appendLE16(&zipBomb, 0); appendLE16(&zipBomb, 0)
        appendLE16(&zipBomb, 1); appendLE16(&zipBomb, 1)
        appendLE32(&zipBomb, UInt32(bombCD.count)); appendLE32(&zipBomb, bombCDOffset); appendLE16(&zipBomb, 0)
        XCTAssertThrowsError(try XlsxCodec.parse(data: zipBomb)) { error in
            XCTAssertTrue(error is XlsxCodecError)
        }

        // 3. Tamper EOCD entry count (offset + 10) to 257 (> 256 limit)
        var tooManyData = validXlsx
        tooManyData[eocd + 10] = 0x01
        tooManyData[eocd + 11] = 0x01 // 0x0101 = 257
        XCTAssertThrowsError(try XlsxCodec.parse(data: tooManyData)) { error in
            XCTAssertTrue(error is XlsxCodecError)
        }
    }
}
