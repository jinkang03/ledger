import SwiftUI

struct MacPlanningView: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let accent = state.accentColor(for: colorScheme)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let plan = state.planResult {
                        MacCard(padding: 20) { PaydayOverview(plan: plan) }
                    } else if let message = state.planError {
                        Label(message, systemImage: "exclamationmark.triangle")
                    }
                    Text("计划与对账").font(.title3.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 14) {
                        tile("发薪与预留", "calendar.badge.clock", "发薪日、日常账户、阶段上限和预算提醒", accent: accent) { PlanSettings() }
                        tile("按我的习惯记账", "wand.and.stars", "按每月一次、多次或不固定收入设置周期", accent: accent) { MoneyGuide() }
                        tile("账单日程", "calendar", "核对固定收支和贷款还款", accent: accent) { BillAgendaList() }
                        tile("贷款计划", "percent", "查看本金、利息与提前还款", accent: accent) { LoanList() }
                        tile("账户对账", "checkmark.seal", "用银行实际余额检查差额", accent: accent) { ReconcileAccounts() }
                        tile("收支报告", "chart.bar", "按所选期间查看收支明细与分类", accent: accent) { FinanceReport() }
                        tile("加密备份", "lock.doc", "导出加密的账本副本或恢复已有副本", accent: accent) { SecureArchiveView() }
                        tile("流水回收站", "trash", "查找和恢复已删除的记录", accent: accent) { TrashView() }
                    }
                }
                .frame(maxWidth: 1240)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
        }
    }
    private func tile<V: View>(_ title: String, _ icon: String, _ explanation: String, accent: Color, @ViewBuilder destination: () -> V) -> some View {
        NavigationLink(destination: destination()) {
            MacCard(padding: 18) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(accent.opacity(colorScheme == .dark ? 0.18 : 0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.headline)
                        Text(explanation).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }.frame(minHeight: 54).contentShape(Rectangle())
            }
            .macHoverHighlight(cornerRadius: 16)
        }.buttonStyle(.plain)
    }
}
