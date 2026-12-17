import AppKit
import SwiftUI

struct LANDiscoveryCustomSubnetPreview: View {
    var hostWindow: NSWindow? = nil

    var body: some View {
        ProFeaturePlaceholderView(
            featureName: String(localized: "lan_discovery.custom", comment: "Custom subnet scan mode"),
            featureDescription: String(
                localized: "lan_discovery.custom_preview_description",
                comment: "Description of the locked custom subnet scan mode"
            ),
            featureIcon: "network",
            hostWindow: hostWindow
        ) {
            skeleton
        }
        .accessibilityIdentifier("lan-device-custom-preview")
    }

    private var skeleton: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 9) {
                line(0.44, opacity: 0.20, height: 8)
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.primary.opacity(0.09))
                        .frame(maxWidth: .infinity)
                        .frame(height: 25)
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.primary.opacity(0.17))
                        .frame(width: 58, height: 25)
                }
            }
            .padding(12)
            .background(card)

            VStack(alignment: .leading, spacing: 9) {
                line(0.30, opacity: 0.20, height: 8)
                ForEach(0..<3, id: \.self) { index in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: 6, height: 6)
                        line(index == 0 ? 0.40 : 0.34, opacity: index == 0 ? 0.20 : 0.13, height: 6)
                    }
                }
            }
            .padding(12)
            .background(card)
        }
        .allowsHitTesting(false)
    }

    private func line(_ ratio: CGFloat, opacity: Double, height: CGFloat) -> some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.primary.opacity(opacity))
                .frame(width: geometry.size.width * ratio, height: height)
        }
        .frame(height: height)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color.primary.opacity(0.04))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
    }
}
