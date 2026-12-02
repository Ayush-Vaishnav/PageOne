import SwiftUI
import Combine
import UniformTypeIdentifiers
import PDFKit

// MARK: - Model

struct ImportedPDF: Identifiable, Hashable {
    var id: String { url.lastPathComponent }
    let url: URL
    let name: String
    let pageCount: Int
    let sizeBytes: Int64
    let dateAdded: Date

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

// MARK: - Storage

@MainActor
final class PDFStore: ObservableObject {
    @Published var pdfs: [ImportedPDF] = []
    @Published var errorMessage: String?

    private let folder: URL
    private let fm = FileManager.default

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = docs.appendingPathComponent("PDFs", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let keys: [URLResourceKey] = [.fileSizeKey, .creationDateKey]
        let files = (try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )) ?? []

        pdfs = files
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return ImportedPDF(
                    url: url,
                    name: url.deletingPathExtension().lastPathComponent,
                    pageCount: PDFDocument(url: url)?.pageCount ?? 0,
                    sizeBytes: Int64(values?.fileSize ?? 0),
                    dateAdded: values?.creationDate ?? Date()
                )
            }
            .sorted { $0.dateAdded > $1.dateAdded }
    }

    func importPDF(from sourceURL: URL) {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        guard PDFDocument(url: sourceURL) != nil else {
            errorMessage = "That file isn't a readable PDF."
            return
        }

        let destination = uniqueDestination(for: sourceURL.lastPathComponent)
        do {
            try fm.copyItem(at: sourceURL, to: destination)
            reload()
        } catch {
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    func delete(_ pdf: ImportedPDF) {
        try? fm.removeItem(at: pdf.url)
        reload()
    }

    func delete(at offsets: IndexSet) {
        let targets = offsets.map { pdfs[$0] }
        targets.forEach { try? fm.removeItem(at: $0.url) }
        reload()
    }

    private func uniqueDestination(for fileName: String) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        var candidate = folder.appendingPathComponent(fileName)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(counter).pdf")
            counter += 1
        }
        return candidate
    }
}

// MARK: - PDF Reader (iPhone)

struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

struct PDFReaderView: View {
    let pdf: ImportedPDF

    var body: some View {
        PDFKitView(url: pdf.url)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(pdf.name)
            .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - UI

struct ContentView: View {
    @StateObject private var store = PDFStore()
    @ObservedObject private var sync = PhoneSync.shared
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            Group {
                if store.pdfs.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("PageOne")
            .navigationDestination(for: ImportedPDF.self) { pdf in
                PDFReaderView(pdf: pdf)
            }
            .toolbar {
                if !store.pdfs.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showImporter = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                urls.forEach { store.importPDF(from: $0) }
            case .failure(let error):
                store.errorMessage = error.localizedDescription
            }
        }
        .alert("Oops", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No PDFs yet")
                .font(.title2.bold())
            Text("Import a PDF and it will be ready for your Apple Watch.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showImporter = true
            } label: {
                Label("Import PDF", systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var list: some View {
        List {
            ForEach(store.pdfs) { pdf in
                NavigationLink(value: pdf) {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text.fill")
                            .font(.title2)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pdf.name)
                                .font(.headline)
                                .lineLimit(1)
                            Text("\(pdf.pageCount) pages · \(pdf.sizeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        sync.send(pdf)
                    } label: {
                        Label("Send to Watch", systemImage: "applewatch")
                    }
                    .tint(.blue)
                }
                .contextMenu {
                    Button {
                        sync.send(pdf)
                    } label: {
                        Label("Send to Watch", systemImage: "applewatch")
                    }
                    Button(role: .destructive) {
                        store.delete(pdf)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            .onDelete { offsets in
                store.delete(at: offsets)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !sync.statusText.isEmpty {
                Text(sync.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(.bar)
            }
        }
    }
}

#Preview {
    ContentView()
}
