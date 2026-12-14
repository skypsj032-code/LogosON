import SwiftUI
import UIKit

enum Theme {
    /// Light #234BCE, dark #FFBAC4 (approved accent tokens).
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 186 / 255, blue: 196 / 255, alpha: 1)
            : UIColor(red: 35 / 255, green: 75 / 255, blue: 206 / 255, alpha: 1)
    })
    static let touch: CGFloat = 48
}

func clockText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

func speedText(_ speed: Float) -> String {
    speed == 1 ? "1×" : String(format: "%g×", Double(speed))
}

/// Placeholder card shown while a list loads, instead of status text.
struct SkeletonCard: View {
    @State private var dim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 12).aspectRatio(16 / 9, contentMode: .fit)
            RoundedRectangle(cornerRadius: 4).frame(height: 16)
            RoundedRectangle(cornerRadius: 4).frame(width: 120, height: 12)
        }
        .foregroundStyle(Color.secondary.opacity(0.18))
        .opacity(dim ? 0.45 : 1)
        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: dim)
        .onAppear { dim = true }
        .accessibilityElement()
        .accessibilityLabel("불러오는 중")
    }
}

struct Thumbnail: View {
    let url: URL?

    var body: some View {
        Color.secondary.opacity(0.15)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.22))) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Color.clear
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

struct RetryButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("다시 불러오기", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity, minHeight: Theme.touch)
        }
        .buttonStyle(.bordered)
    }
}

struct PulseDot: View {
    @State private var on = false

    var body: some View {
        Circle().fill(.red)
            .frame(width: 10, height: 10)
            .scaleEffect(on ? 1.25 : 0.85)
            .opacity(on ? 1 : 0.6)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
            .accessibilityHidden(true)
    }
}

struct FilterChip: View {
    let text: String
    let active: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(text)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 14)
        .frame(minHeight: Theme.touch)
        .foregroundStyle(active ? Theme.accent : Color.primary)
        .background(Capsule().fill(active ? Theme.accent.opacity(0.15) : Color.secondary.opacity(0.12)))
    }
}
