import SwiftUI
import UIKit
import WidgetKit

private enum WidgetPalette {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let expense = adaptive(
        light: UIColor(red: 0.78, green: 0.12, blue: 0.20, alpha: 1),
        dark: UIColor(red: 1.00, green: 0.42, blue: 0.48, alpha: 1)
    )
    static let income = adaptive(
        light: UIColor(red: 0.08, green: 0.50, blue: 0.24, alpha: 1),
        dark: UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 1)
    )
    static let transfer = adaptive(
        light: UIColor(red: 0.26, green: 0.22, blue: 0.79, alpha: 1),
        dark: UIColor(red: 0.55, green: 0.58, blue: 1.00, alpha: 1)
    )
    static let budget = Color(uiColor: .systemBlue)
}

struct QuickEntry: TimelineEntry { let date: Date }
struct QuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickEntry { QuickEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

struct QuickWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("记账", systemImage: "wallet.bifold.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(WidgetPalette.budget)
                .widgetAccentable()

            if family == .systemSmall {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 6) {
                    Label("记支出", systemImage: "minus.circle.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(WidgetPalette.expense)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .widgetAccentable()
                    Text("轻点快速记一笔")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .background(WidgetPalette.expense.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                HStack(spacing: 8) {
                    shortcut("支出", "minus.circle.fill", "expense", WidgetPalette.expense)
                    shortcut("收入", "plus.circle.fill", "income", WidgetPalette.income)
                    shortcut("转账", "arrow.left.arrow.right", "transfer", WidgetPalette.transfer)
                    shortcut("预算", "chart.pie.fill", "budget", WidgetPalette.budget)
                }
            }
        }
        .widgetURL(URL(string: "jizhang://expense"))
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func shortcut(_ title: String, _ symbol: String, _ route: String, _ color: Color) -> some View {
        Link(destination: URL(string: "jizhang://" + route)!) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(color)
            .widgetAccentable()
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

@main struct QuickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Ledger.Quick", provider: QuickProvider()) { _ in QuickWidgetView() }
            .configurationDisplayName("记账快捷入口")
            .description("快速打开记账与预算")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
