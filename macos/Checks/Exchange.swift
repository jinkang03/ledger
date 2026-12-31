import Foundation

// Built twice, once from each application's own source tree. Only synthetic data is used.
@main enum Exchange {
    static func main() async throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath:args[1])
        let mode = args[2]
        let store = LedgerStore(baseDirectory:root)
        func read(_ prefix:String) async throws -> LedgerDocument {
            let raw = try Data(contentsOf:root.appendingPathComponent(prefix+".json"))
            let doc = try await store.decodeDocument(from:raw)
            let excel = try XlsxCodec.parse(data:Data(contentsOf:root.appendingPathComponent(prefix+".xlsx")))
            // JSON is the complete book. Excel is a table of ledger, account and
            // allocation fields. The workbook sorts by date and ID and has no
            // receipt blobs, exchange notes, revision timestamps or deleted IDs.
            let original = try JSONDecoder().decode(LedgerDocument.self,from:raw)
            precondition(original == doc,"JSON decoding lost data")
            try LedgerStore.validate(excel)
            precondition(excel.transactions.count == doc.transactions.count)
            precondition(excel.allocations.count == doc.allocations.count)
            precondition(excel.accounts.count == doc.accounts.count)
            precondition(excel.expenseCategories == doc.expenseCategories)
            precondition(excel.incomeCategories == doc.incomeCategories)
            precondition(excel.goals.first?.monthlyCents == 200000)
            precondition(excel.goals.first?.name == doc.goals.first?.name)
            precondition(excel.goals.first?.target == doc.goals.first?.target)
            precondition(excel.transactions.allSatisfy { $0.receipt == nil && $0.foreignInfo == nil })
            precondition(doc.settings.monthlyTotalBudget == 5300)
            precondition(doc.categoryStyles["交通"]?.icon == "bus")
            for account in doc.accounts {
                let other = excel.accounts.first { $0.id == account.id }!
                precondition(account.name == other.name && account.effectiveKind == other.effectiveKind)
                precondition(account.initialBalance == other.initialBalance)
                let amount = LedgerCalculator.accountBalance(for:account.id,in:doc)
                precondition(amount == LedgerCalculator.accountBalance(for:account.id,in:excel))
            }
            for row in doc.transactions {
                let saved = excel.transactions.first { $0.id == row.id }!
                precondition(saved.date == row.date && saved.category == row.category && saved.amount == row.amount)
                precondition(saved.type == row.type && saved.note == row.note && saved.include == row.include)
                precondition(saved.accountId == row.accountId && saved.toAccountId == row.toAccountId)
                precondition(saved.sourceAllocation == row.sourceAllocation)
            }
            for row in doc.allocations {
                let saved = excel.allocations.first { $0.id == row.id }!
                precondition(saved.date == row.date && saved.amount == row.amount && saved.note == row.note)
                precondition(saved.incomeID == row.incomeID && saved.source == row.source)
                precondition(saved.fromAccountId == row.fromAccountId && saved.toAccountId == row.toAccountId)
                precondition((saved.draft ?? false) == (row.draft ?? false))
                precondition(saved.share == row.share && saved.takesRemaining == row.takesRemaining)
            }
            precondition(doc.splits(for:"tx-salary").count == 3)
            precondition(doc.allocations.filter { $0.draft == true }.count == 1)
            precondition(doc.transactions.first(where:{$0.id=="tx-daily"})?.receipt == "dGVzdC1yZWNlaXB0")
            precondition(doc.transactions.first(where:{$0.id=="tx-bus"})?.foreignInfo == "USD 3.20")
            precondition(doc.goals.first?.monthlyCents == 200000)
            precondition(doc.deletedIds["tx-deleted"] != nil)
            return doc
        }
        func write(_ value: LedgerDocument, _ prefix:String) async throws {
            let data = try await store.encodeDocument(value)
            try data.write(to:root.appendingPathComponent(prefix+".json"))
            try XlsxCodec.build(document:value).write(to:root.appendingPathComponent(prefix+".xlsx"))
        }
        if mode == "send" {
            var doc = try await store.decodeDocument(from:Data(contentsOf:URL(fileURLWithPath:"Checks/mac23.json")))
            let salary = doc.transactions.first { $0.id == "tx-salary" }!
            let rows = zip(["salary","daily","saving"],[5000.0,3000,2000]).map {
                Allocation(date:salary.date,source:"工资",fromAccountId:salary.accountId,toAccountId:$0.0,amount:$0.1,note:"分配")
            }
            precondition(doc.replaceSplit(income:salary,previous:[],rows:rows,draft:false,today:"2026-12-31") == nil)
            let bonus = Transaction(id:"tx-bonus",date:"2026-12-19",type:.income,category:"奖金",accountId:"salary",amount:100)
            doc.transactions.append(bonus)
            let draft = Allocation(date:bonus.date,source:"奖金",fromAccountId:"salary",toAccountId:"saving",amount:40,note:"未完成")
            precondition(doc.replaceSplit(income:bonus,previous:[],rows:[draft],draft:true,today:"2026-12-31") == nil)
            doc.transactions[doc.transactions.firstIndex(where:{$0.id=="tx-daily"})!].receipt = "dGVzdC1yZWNlaXB0"
            doc.transactions[doc.transactions.firstIndex(where:{$0.id=="tx-bus"})!].foreignInfo = "USD 3.20"
            doc.goals = [SavingsGoal(name:"备用金",target:50000,due:"2027-12-01")]
            doc.goals[0].monthlyCents = 200000
            try await write(doc,"from-ios")
        } else if mode == "reply" {
            var doc = try await read("from-ios")
            let allocation = doc.splits(for:"tx-salary").first { $0.toAccountId == "daily" }!
            var transfer = Transaction(id:"tx-mac",date:"2026-12-20",type:.transfer,category:"账户转账",accountId:"salary",toAccountId:"daily",amount:3000)
            transfer.sourceAllocation = allocation.id
            doc.transactions.append(transfer)
            try await store.save(doc,autoDailySnapshot:false)
            let loaded = try await store.load()
            precondition(loaded == doc)
            try await write(loaded,"from-mac")
        } else {
            let response = try await read("from-mac")
            let tx = response.transactions.first { $0.id == "tx-mac" }!
            precondition(response.splits(for:"tx-salary").contains { $0.id == tx.sourceAllocation })
            let initial = try await read("from-ios")
            let merged = LedgerStore.merge(incoming:response,into:initial)
            let repeated = LedgerStore.merge(incoming:response,into:merged)
            precondition(repeated.transactions.count == 5 && repeated.allocations.count == 4)
            precondition(LedgerCalculator.netWorth(in:initial) == LedgerCalculator.netWorth(in:repeated))
        }
        print("PASS",mode)
    }
}
