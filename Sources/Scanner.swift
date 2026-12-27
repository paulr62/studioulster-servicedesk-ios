import UIKit
import SwiftUI
import VisionKit
import CoreNFC

/// Live camera barcode / QR scanner (VisionKit). Calls back once with the first code it reads.
struct BarcodeScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    @MainActor static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode()], qualityLevel: .balanced,
                                           recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
                                           isPinchToZoomEnabled: true, isGuidanceEnabled: true, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var done = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            handle(addedItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            handle([item])
        }

        private func handle(_ items: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                if case .barcode(let b) = item, let value = b.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onCode(value)
                    return
                }
            }
        }
    }
}

/// Full-screen scanner sheet.
struct ScannerSheet: View {
    let title: String
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if BarcodeScannerView.isAvailable {
                    BarcodeScannerView { code in
                        dismiss()
                        onCode(code)
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView("Camera Unavailable", systemImage: "camera.badge.ellipsis",
                                           description: Text("Allow camera access for Service Desk in Settings, or type the code instead."))
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

enum NFCError: LocalizedError {
    case unavailable, cancelled, notWritable, tooSmall, failed(String)
    var errorDescription: String? {
        switch self {
        case .unavailable: return "This iPhone can't read NFC tags."
        case .cancelled: return "Cancelled."
        case .notWritable: return "This tag is locked and can't be written."
        case .tooSmall: return "This tag is too small. Use NTAG215 or NTAG216 stickers."
        case .failed(let m): return m
        }
    }
}

/// Reads and writes NFC tags. A tag we've written holds a link to the asset (…?asset=AST-…);
/// a blank or foreign tag is identified by its serial number (UID) instead.
final class NFCManager: NSObject, NFCTagReaderSessionDelegate {
    static let shared = NFCManager()
    static var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    private enum Mode {
        case read((Result<String, Error>) -> Void)
        case write(String, (Result<String, Error>) -> Void)
    }
    private var session: NFCTagReaderSession?
    private var mode: Mode?
    private var finished = false

    /// Calls back with the tag's link/text, or "NFC:<uid>" for a tag with no data.
    func read(_ completion: @escaping (Result<String, Error>) -> Void) {
        begin(.read(completion), message: "Hold the top of your iPhone near the tag.")
    }

    /// Writes a link to the tag. Calls back with the tag's "NFC:<uid>" identifier.
    func write(url: String, _ completion: @escaping (Result<String, Error>) -> Void) {
        begin(.write(url, completion), message: "Hold the top of your iPhone near the tag to write it.")
    }

    private func begin(_ mode: Mode, message: String) {
        guard Self.isAvailable, let s = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: nil) else {
            complete(mode, .failure(NFCError.unavailable))
            return
        }
        self.mode = mode
        finished = false
        session = s
        s.alertMessage = message
        s.begin()
    }

    private func complete(_ mode: Mode, _ result: Result<String, Error>) {
        DispatchQueue.main.async {
            switch mode {
            case .read(let c): c(result)
            case .write(_, let c): c(result)
            }
        }
    }

    private func finish(_ result: Result<String, Error>, session: NFCTagReaderSession, message: String? = nil) {
        guard !finished, let mode else { return }
        finished = true
        if case .failure(let e) = result { session.invalidate(errorMessage: message ?? e.localizedDescription) }
        else {
            session.alertMessage = message ?? "Done"
            session.invalidate()
        }
        complete(mode, result)
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        guard !finished, let mode else { return }
        finished = true
        let code = (error as? NFCReaderError)?.code
        let result: Error = code == .readerSessionInvalidationErrorUserCanceled || code == .readerSessionInvalidationErrorSessionTimeout
            ? NFCError.cancelled : NFCError.failed(error.localizedDescription)
        complete(mode, .failure(result))
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        if tags.count > 1 {
            session.alertMessage = "More than one tag found. Hold just one tag near your iPhone."
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { session.restartPolling() }
            return
        }
        guard let tag = tags.first, let unwrapped = Self.unwrap(tag) else {
            finish(.failure(NFCError.failed("This kind of tag isn't supported.")), session: session)
            return
        }
        let (ndef, uid) = unwrapped
        let uidCode = "NFC:" + uid.map { String(format: "%02X", $0) }.joined()
        session.connect(to: tag) { [weak self] error in
            guard let self else { return }
            if let error {
                self.finish(.failure(NFCError.failed("Couldn't connect to the tag. Try again.")), session: session,
                            message: "Couldn't connect: \(error.localizedDescription)")
                return
            }
            ndef.queryNDEFStatus { status, capacity, error in
                switch self.mode {
                case .read?:
                    guard error == nil, status != .notSupported else {
                        self.finish(.success(uidCode), session: session, message: "Tag read")
                        return
                    }
                    ndef.readNDEF { message, _ in
                        let text = message?.records.lazy.compactMap(Self.payloadText).first
                        self.finish(.success(text ?? uidCode), session: session, message: "Tag read")
                    }
                case .write(let url, _)?:
                    if let error {
                        self.finish(.failure(NFCError.failed(error.localizedDescription)), session: session)
                        return
                    }
                    guard status == .readWrite else {
                        self.finish(.failure(status == .readOnly ? NFCError.notWritable : NFCError.failed("This tag can't hold data.")),
                                    session: session)
                        return
                    }
                    guard let record = NFCNDEFPayload.wellKnownTypeURIPayload(string: url) else {
                        self.finish(.failure(NFCError.failed("Invalid link.")), session: session)
                        return
                    }
                    let message = NFCNDEFMessage(records: [record])
                    guard message.length <= capacity else {
                        self.finish(.failure(NFCError.tooSmall), session: session)
                        return
                    }
                    ndef.writeNDEF(message) { error in
                        if let error {
                            self.finish(.failure(NFCError.failed("Writing failed: \(error.localizedDescription)")), session: session)
                        } else {
                            self.finish(.success(uidCode), session: session, message: "Tag written")
                        }
                    }
                case .none:
                    session.invalidate()
                }
            }
        }
    }

    private static func unwrap(_ tag: NFCTag) -> (NFCNDEFTag, Data)? {
        switch tag {
        case .miFare(let t): return (t, t.identifier)
        case .iso7816(let t): return (t, t.identifier)
        case .iso15693(let t): return (t, t.identifier)
        case .feliCa(let t): return (t, t.currentIDm)
        @unknown default: return nil
        }
    }

    private static func payloadText(_ record: NFCNDEFPayload) -> String? {
        if let url = record.wellKnownTypeURIPayload() { return url.absoluteString }
        let (text, _) = record.wellKnownTypeTextPayload()
        if let text, !text.isEmpty { return text }
        return nil
    }
}

/// async wrappers
extension NFCManager {
    @MainActor func read() async throws -> String {
        try await withCheckedThrowingContinuation { c in read { c.resume(with: $0) } }
    }
    @MainActor func write(url: String) async throws -> String {
        try await withCheckedThrowingContinuation { c in write(url: url) { c.resume(with: $0) } }
    }
}
