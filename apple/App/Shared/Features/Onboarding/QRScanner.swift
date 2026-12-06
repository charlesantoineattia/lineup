#if os(iOS)
    import HubDesign
    import SwiftUI
    import UIKit
    import VisionKit

    /// The camera reading the pairing QR code shown on the Mac (DESIGN §9.1). Each code read is
    /// handed over once; nothing is sent before the confirmation screen. It takes the height the
    /// step leaves (DESIGN §19.4). When the camera is refused or goes away, it says so and offers
    /// Réglages and the paste field instead of a black square.
    struct QRScanner: View {
        let onCode: (String) -> Void
        let paste: () -> Void

        @State private var isUnavailable = !(DataScannerViewController.isSupported && DataScannerViewController.isAvailable)
        @Environment(\.openURL) private var openURL

        var body: some View {
            Group {
                if isUnavailable {
                    unavailable
                } else {
                    ZStack {
                        ScannerView(onCode: onCode) { isUnavailable = true }
                        ViewfinderFrame()
                            .padding(Spacing.xxxl)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottom) {
                        Text(OnboardingCopy.string("onboarding.pair.scan.hint"))
                            .font(.hub.footnote.weight(.semibold))
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, Spacing.s)
                            .background(.regularMaterial, in: .capsule)
                            .padding(.bottom, Spacing.l)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical) { height, _ in max(280, height * 0.6) }
            .clipShape(.rect(cornerRadius: Radius.hero, style: .continuous))
        }

        private var unavailable: some View {
            VStack(spacing: Spacing.l) {
                Image(systemName: "camera.metering.unknown")
                    .font(.largeTitle)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(OnboardingCopy.string("onboarding.pair.camera_unavailable"))
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: Spacing.s) {
                    Button(OnboardingCopy.string("onboarding.pair.open_settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(Color.hub.tint)
                    OnboardingSecondaryButton(title: OnboardingCopy.string("onboarding.pair.paste"), action: paste)
                }
            }
            .padding(Spacing.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.hubSecondaryGroupedBackground)
        }
    }

    /// Four rounded corners around the reading area.
    private struct ViewfinderFrame: View {
        var body: some View {
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                let arm = side * 0.18
                Path { path in
                    for corner in 0..<4 {
                        let x: CGFloat = corner % 2 == 0 ? 0 : side
                        let y: CGFloat = corner < 2 ? 0 : side
                        let dx: CGFloat = corner % 2 == 0 ? arm : -arm
                        let dy: CGFloat = corner < 2 ? arm : -arm
                        path.move(to: CGPoint(x: x + dx, y: y))
                        path.addLine(to: CGPoint(x: x, y: y))
                        path.addLine(to: CGPoint(x: x, y: y + dy))
                    }
                }
                .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: side, height: side)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                .shadow(color: .black.opacity(0.3), radius: 4)
            }
            .accessibilityHidden(true)
        }
    }

    private struct ScannerView: UIViewControllerRepresentable {
        let onCode: (String) -> Void
        let onUnavailable: () -> Void

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.barcode(symbologies: [.qr])],
                qualityLevel: .balanced,
                recognizesMultipleItems: false,
                isHighFrameRateTrackingEnabled: false,
                isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            do {
                try scanner.startScanning()
            } catch {
                let coordinator = context.coordinator
                Task { @MainActor in coordinator.onUnavailable() }
            }
            return scanner
        }

        func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
            context.coordinator.onCode = onCode
            context.coordinator.onUnavailable = onUnavailable
        }

        static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
            controller.stopScanning()
        }

        func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode, onUnavailable: onUnavailable) }

        @MainActor
        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            var onCode: (String) -> Void
            var onUnavailable: () -> Void
            private var lastCode: String?

            init(onCode: @escaping (String) -> Void, onUnavailable: @escaping () -> Void) {
                self.onCode = onCode
                self.onUnavailable = onUnavailable
            }

            func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
                for item in addedItems {
                    guard case .barcode(let barcode) = item, let payload = barcode.payloadStringValue, payload != lastCode else { continue }
                    lastCode = payload
                    onCode(payload)
                    return
                }
            }

            func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
                onUnavailable()
            }
        }
    }
#endif
