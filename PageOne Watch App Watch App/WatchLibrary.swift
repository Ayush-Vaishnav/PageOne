import Foundation
import Combine
import WatchConnectivity

struct WatchPDF: Identifiable, Hashable {
    var id: String { url.lastPathComponent }
    let url: URL
    var name: String { url.deletingPathExtension().lastPathComponent }
}

@MainActor
final class WatchLibrary: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchLibrary()

    @Published var pdfs: [WatchPDF] = []

    nonisolated static func folderURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("PDFs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    override init() {
        super.init()
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: WatchLibrary.folderURL(),
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        pdfs = files
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .map { WatchPDF(url: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func delete(at offsets: IndexSet) {
        offsets.map { pdfs[$0] }.forEach { try? FileManager.default.removeItem(at: $0.url) }
        reload()
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {}

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let sentName = (file.metadata?["fileName"] as? String) ?? file.fileURL.lastPathComponent
        let safeName = (sentName as NSString).lastPathComponent
        let destination = WatchLibrary.folderURL().appendingPathComponent(safeName)

        // The incoming file is temporary, so it must be moved right here.
        let fm = FileManager.default
        try? fm.removeItem(at: destination)
        try? fm.moveItem(at: file.fileURL, to: destination)

        Task { @MainActor in
            self.reload()
        }
    }
}
