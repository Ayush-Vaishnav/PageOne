import SwiftUI

struct ContentView: View {
    // Touching the library here starts the Watch connection as soon as the app launches.
    @ObservedObject private var library = WatchLibrary.shared

    var body: some View {
        // No intro. Directly open My PDFs.
        PDFLibraryView()
    }
}

struct PDFLibraryView: View {
    @ObservedObject private var library = WatchLibrary.shared

    var body: some View {
        NavigationStack {
            Group {
                if library.pdfs.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(library.pdfs) { pdf in
                            NavigationLink {
                                WatchPDFReaderView(pdf: pdf)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "doc.text.fill")
                                        .foregroundStyle(.tint)
                                    Text(pdf.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .lineLimit(2)
                                }
                            }
                        }
                        .onDelete { offsets in
                            library.delete(at: offsets)
                        }
                    }
                }
            }
            .navigationTitle("My PDFs")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)

            Text("No PDFs Yet")
                .font(.headline)

            Text("Import PDFs from your iPhone.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
