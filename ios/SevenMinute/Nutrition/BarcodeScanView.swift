import SwiftUI
import VisionKit

/// Scans a food barcode with the camera and looks it up in Open Food Facts.
/// Falls back to typing the number where the camera scanner isn't available (such as the Simulator).
struct BarcodeScanView: View {
    let onFound: (FoodItem) -> Void
    let onPhoto: () -> Void
    let onManual: () -> Void

    @State private var code = ""
    @State private var looking = false
    @State private var notFound: String?
    @State private var scannedOnce = false

    private var scannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        VStack(spacing: 0) {
            if scannerAvailable && notFound == nil {
                ZStack {
                    BarcodeScanner { value in
                        guard !scannedOnce else { return }
                        scannedOnce = true
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        Task { await lookup(value) }
                    }
                    .ignoresSafeArea(edges: .bottom)
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(.white.opacity(0.9), lineWidth: 3)
                        .frame(width: 280, height: 150)
                    VStack {
                        Spacer()
                        Text(looking ? "Looking up \(code)…" : "Point the camera at a barcode")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 40)
                    }
                }
            } else {
                manualEntry
            }
        }
        .navigationTitle("Scan barcode")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var manualEntry: some View {
        Form {
            if let notFound {
                Section {
                    Label(notFound, systemImage: "exclamationmark.magnifyingglass")
                    Button("Photograph the nutrition label instead", systemImage: "camera") { onPhoto() }
                    Button("Enter calories manually", systemImage: "bolt") { onManual() }
                    if scannerAvailable {
                        Button("Scan again", systemImage: "barcode.viewfinder") {
                            self.notFound = nil; scannedOnce = false
                        }
                    }
                }
            }
            Section {
                TextField("Barcode number", text: $code).keyboardType(.numberPad)
                Button {
                    Task { await lookup(code) }
                } label: {
                    if looking { ProgressView() } else { Text("Look up") }
                }
                .disabled(code.count < 6 || looking)
            } header: {
                Text("Enter barcode")
            } footer: {
                if !scannerAvailable {
                    Text("The camera scanner isn't available on this device. Type the digits under the barcode instead.")
                }
            }
        }
    }

    private func lookup(_ value: String) async {
        code = value
        looking = true
        defer { looking = false }
        do {
            var item = try await OpenFoodFacts.product(barcode: value)
            item.source = .barcode
            onFound(item)
            scannedOnce = false
        } catch {
            notFound = "Barcode \(value) wasn't found in Open Food Facts."
        }
    }
}

private struct BarcodeScanner: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .itf14])],
            qualityLevel: .balanced, recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                if case .barcode(let b) = item, let value = b.payloadStringValue {
                    onScan(value)
                    return
                }
            }
        }
    }
}
