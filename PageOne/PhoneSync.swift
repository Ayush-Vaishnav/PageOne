import Foundation
import Combine
import WatchConnectivity

@MainActor
final class PhoneSync: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneSync()

    @Published var statusText = ""

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func send(_ pdf: ImportedPDF) {
        let session = WCSession.default
        guard session.activationState == .activated else {
            statusText = "Watch connection not ready. Try again in a moment."
            return
        }
        // FIX: Don't check isWatchAppInstalled here.
        // It's false until watch app activates once, even if transfer works.
        // transferFile queues even if watch is in background.
        session.transferFile(
            pdf.url,
            metadata: ["name": pdf.name, "fileName": pdf.url.lastPathComponent]
        )
        statusText = "Sending \(pdf.name)…"
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        // Optional: log it
        // print("iPhone activation:", activationState.rawValue, error ?? "")
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession,
                             didFinish fileTransfer: WCSessionFileTransfer,
                             error: Error?) {
        let name = (fileTransfer.file.metadata?["name"] as? String) ?? "PDF"
        Task { @MainActor in
            if let error {
                self.statusText = "Failed to send \(name): \(error.localizedDescription)"
            } else {
                self.statusText = "Sent \(name) to Watch ✓"
            }
        }
    }

    // ADDED: This is how you know watch actually got it
    nonisolated func session(_ session: WCSession,
                             didReceiveApplicationContext applicationContext: [String : Any]) {}
}
