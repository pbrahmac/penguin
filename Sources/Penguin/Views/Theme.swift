import SwiftUI

enum PenguinTheme {
    static let accent = Color(red: 0.08, green: 0.45, blue: 0.52)
    static let accentDeep = Color(red: 0.05, green: 0.27, blue: 0.36)
    static let accentWarm = Color(red: 0.95, green: 0.62, blue: 0.24)
    static let danger = Color(red: 0.78, green: 0.22, blue: 0.20)
    static let warning = Color(red: 0.86, green: 0.52, blue: 0.10)
    static let success = Color(red: 0.15, green: 0.55, blue: 0.36)

    static let cardRadius: CGFloat = 14

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension View {
    /// A quiet card that reads correctly in light and dark appearance and under
    /// Reduce Transparency (it does not rely on a material).
    func penguinCard(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: PenguinTheme.cardRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: PenguinTheme.cardRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

struct PenguinLogo: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(PenguinTheme.accentGradient)
            Image(systemName: "bird.fill")
                .font(.system(size: size * 0.55, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StatusDot: View {
    var color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }
}

struct SectionHeader: View {
    let title: String
    var value: String?

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            if let value {
                Text(value)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ProgressTrack: View {
    var fraction: Double?

    var body: some View {
        if let fraction {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(PenguinTheme.accentGradient)
                        .frame(width: max(6, geometry.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 7)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
        } else {
            ProgressView()
                .progressViewStyle(.linear)
                .tint(PenguinTheme.accent)
                .controlSize(.small)
                .accessibilityLabel("Progress unavailable")
        }
    }
}

struct ThumbnailView: View {
    var urlString: String?
    var width: CGFloat = 92
    var height: CGFloat = 62

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString) {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        placeholder
                    case .empty:
                        placeholder.overlay(ProgressView().controlSize(.small))
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [PenguinTheme.accent.opacity(0.30), PenguinTheme.accentDeep.opacity(0.55)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "bird.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}

struct IconBadge: View {
    let symbol: String
    var tint: Color = PenguinTheme.accent

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 24, height: 24)
            .background(Circle().fill(tint.opacity(0.12)))
            .accessibilityHidden(true)
    }
}
