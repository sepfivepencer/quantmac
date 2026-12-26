import SwiftUI

enum Theme {
    static let bg = Color(red: 0.055, green: 0.067, blue: 0.086)
    static let sidebar = Color(red: 0.078, green: 0.094, blue: 0.118)
    static let card = Color(red: 0.102, green: 0.122, blue: 0.153)
    static let cardStroke = Color.white.opacity(0.06)
    static let text = Color(red: 0.93, green: 0.94, blue: 0.96)
    static let muted = Color(red: 0.62, green: 0.66, blue: 0.72)
    static let accent = Color(red: 0.31, green: 0.78, blue: 0.62)
    static let gold = Color(red: 0.86, green: 0.72, blue: 0.42)
    static let danger = Color(red: 0.93, green: 0.42, blue: 0.42)
    static let positive = Color(red: 0.38, green: 0.82, blue: 0.58)
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.card)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func quantCard() -> some View {
        modifier(CardBackground())
    }
}

struct MetricTile: View {
    let title: String
    let english: String
    let value: String
    var tone: Color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.muted)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(tone)
                .monospacedDigit()
            Text(english)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundStyle(Theme.muted.opacity(0.8))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quantCard()
    }
}

struct SectionHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        }
    }
}

func signedColor(_ value: Double?) -> Color {
    guard let value else { return Theme.text }
    if value > 0 { return Theme.positive }
    if value < 0 { return Theme.danger }
    return Theme.text
}

// Use the property wrapper on SDKs where the optional State macro needs full Xcode.
typealias ViewState<Value> = SwiftUI.State<Value>
