import SwiftUI

/// One look for every dialog opened from the iPad side panels, taken from
/// Actions: a bold title with a close button, white cards on the grey
/// background, and two text sizes only (body for anything you read or tap,
/// caption for section headings, tile captions and hints).
enum DialogMetrics {
    static let width: CGFloat = 380
    /// Brushes: a list of sets beside the brush previews.
    static let libraryWidth: CGFloat = 460
    /// Select stays open while you work on the canvas, so it is narrow.
    static let compactWidth: CGFloat = 188
    /// Popover on iPhone.
    static let phoneWidth: CGFloat = 330
    static let maxHeight: CGFloat = 740
    static let inset: CGFloat = 12
}

struct DialogHeader<Accessory: View>: View {
    let title: String
    var closeLabel: String?
    var backLabel = "Back"
    var back: (() -> Void)?
    let close: () -> Void
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 0) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.emberInk)
                        .frame(width: 36, height: 44, alignment: .leading).contentShape(Rectangle())
                }
                .accessibilityLabel(backLabel)
            }
            Text(title).font(.title2.bold()).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            accessory()
            Button(action: close) {
                Image(systemName: "xmark.circle.fill").font(.title2)
                    .foregroundStyle(Theme.mutedInk)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(closeLabel ?? "Close \(title)")
        }
        .buttonStyle(.plain)
        .padding(.leading, DialogMetrics.inset)
    }
}

extension DialogHeader where Accessory == EmptyView {
    init(title: String, closeLabel: String? = nil, backLabel: String = "Back",
         back: (() -> Void)? = nil, close: @escaping () -> Void) {
        self.init(title: title, closeLabel: closeLabel, backLabel: backLabel, back: back, close: close) { EmptyView() }
    }
}

/// Header plus cards. As tall as its content; scrolls when that does not fit.
struct SideDialog<Content: View>: View {
    let title: String
    var width: CGFloat = DialogMetrics.width
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 10) {
            DialogHeader(title: title, close: close)
            ViewThatFits(in: .vertical) {
                cards.fixedSize(horizontal: false, vertical: true)
                ScrollView { cards }
            }
        }
        .dialogText()
        .padding(.horizontal, DialogMetrics.inset).padding(.top, 10)
        .frame(width: width)
        .background(Theme.background)
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 14, content: content).padding(.bottom, 14)
    }
}

struct DialogSection: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
            .padding(.leading, DialogMetrics.inset).padding(.bottom, -6)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isHeader)
    }
}

struct DialogHint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(Theme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DialogMetrics.inset)
    }
}

/// Title and value on one line, the slider below.
struct DialogSlider: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    var label: String?

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText).monospacedDigit().foregroundStyle(Theme.mutedInk)
            }
            Group {
                if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
            }
            .accessibilityLabel(label ?? title)
        }
        .padding(.vertical, 10)
    }
}

/// Icon over a caption: the Actions sections and the Select tools.
struct DialogTile: View {
    let title: String
    let symbol: String
    var selected = false
    var tint = Theme.ink
    var height: CGFloat = 60

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3).frame(height: 22)
            Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: height)
        .foregroundStyle(selected ? Theme.onEmber : tint)
        .background(selected ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 13))
        .contentShape(Rectangle())
    }
}

extension View {
    /// The type and controls every dialog starts from.
    func dialogText() -> some View {
        buttonStyle(.plain).font(.body).foregroundStyle(Theme.ink).tint(Theme.primary)
    }

    /// The floating card a docked dialog sits on.
    func dialogCard() -> some View {
        background(Theme.background)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
    }
}
