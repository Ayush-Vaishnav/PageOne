import SwiftUI
import WatchKit
import CoreGraphics

// MARK: - Vector PDF via Canvas - FIXED rotation

struct VectorPDFCanvas: View {
    var url: URL
    var page: Int
    var zoom: CGFloat
    var offset: CGSize

    var body: some View {
        Canvas { context, size in
            guard let doc = CGPDFDocument(url as CFURL),
                  let pdfPage = doc.page(at: page) else { return }

            let box = pdfPage.getBoxRect(.cropBox)
            let rotation = pdfPage.rotationAngle
            let pdfSize: CGSize = (rotation == 90 || rotation == 270)
                ? CGSize(width: box.height, height: box.width)
                : box.size
            guard pdfSize.width > 0, pdfSize.height > 0 else { return }

            // Same fit you loved: 0.97 / 0.84
            let availW = size.width * 0.97
            let availH = size.height * 0.84
            let s = min(availW / pdfSize.width, availH / pdfSize.height)
            let drawW = pdfSize.width * s * zoom
            let drawH = pdfSize.height * s * zoom

            let drawRect = CGRect(
                x: (size.width - drawW) / 2 + offset.width,
                y: (size.height - drawH) / 2 + offset.height,
                width: drawW,
                height: drawH
            )

            context.withCGContext { ctx in
                ctx.saveGState()
                ctx.clip(to: CGRect(origin: .zero, size: size))

                ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
                ctx.fill(CGRect(origin: .zero, size: size))

                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(drawRect)

                // FIX: Flip Canvas (top-left) to CoreGraphics (bottom-left)
                // Without this, page comes out sideways like in your photo
                ctx.translateBy(x: 0, y: size.height)
                ctx.scaleBy(x: 1, y: -1)

                // Re-calculate rect in flipped coords
                let flippedRect = CGRect(
                    x: drawRect.minX,
                    y: size.height - drawRect.maxY,
                    width: drawRect.width,
                    height: drawRect.height
                )

                ctx.interpolationQuality = .high
                ctx.setShouldAntialias(true)
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldSmoothFonts(true)
                ctx.setAllowsFontSmoothing(true)
                ctx.setAllowsFontSubpixelPositioning(true)
                ctx.setAllowsFontSubpixelQuantization(true)

                ctx.concatenate(pdfPage.getDrawingTransform(.cropBox, rect: flippedRect, rotate: 0, preserveAspectRatio: true))
                ctx.drawPDFPage(pdfPage)
                ctx.restoreGState()
            }
        }
    }
}

// MARK: - Reader - YOUR layout, unchanged

struct WatchPDFReaderView: View {
    let pdf: WatchPDF

    @Environment(\.dismiss) private var dismiss

    @State private var page = 1
    @State private var pageCount = 0
    @State private var zoom: CGFloat = 1
    @State private var showPageList = false
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize = .zero
    @State private var viewport: CGSize = .zero
    @State private var showControls = true
    @State private var failed = false

    private let minZoom: CGFloat = 1
    private let maxZoom: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                if !failed && pageCount > 0 {
                    VectorPDFCanvas(url: pdf.url, page: page, zoom: zoom, offset: offset)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else if failed {
                    Text("Couldn't open").font(.caption2).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }

                if showControls {
                    VStack(spacing: 0) {
                        topBar
                        Spacer()
                        bottomBar
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)

                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            controlButton(systemName: "plus") { setZoom(zoom + 0.5) }
                            controlButton(systemName: "list.bullet", isPrimary: true) { showPageList = true }
                            controlButton(systemName: "minus") { setZoom(zoom - 0.5) }
                        }
                        .padding(.trailing, 4)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onAppear { viewport = geo.size }
            .onChange(of: geo.size) { _, ns in viewport = ns }
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
            }
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        if zoom > 1.01 {
                            offset = CGSize(width: dragStart.width + v.translation.width,
                                            height: dragStart.height + v.translation.height)
                            offset = clampOffset(offset, viewport: geo.size)
                        }
                    }
                    .onEnded { v in
                        if zoom > 1.01 {
                            dragStart = offset
                        } else {
                            if v.translation.width < -50 { go(to: page + 1) }
                            else if v.translation.width > 50 { go(to: page - 1) }
                        }
                    }
            )
        }
        .ignoresSafeArea()
        .focusable()
        .digitalCrownRotation($zoom, from: minZoom, through: maxZoom, by: 0.25, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: zoom) { _, _ in
            offset = clampOffset(offset, viewport: viewport)
            dragStart = offset
            if zoom <= 1.01 { offset = .zero; dragStart = .zero }
        }
        .sheet(isPresented: $showPageList) { pageListSheet }
        .task { await loadInfo() }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            Spacer()
            if pageCount > 0 {
                Text("\(page) / \(pageCount)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 0.5))
            }
            Spacer()
            Text(timeString)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 30, alignment: .trailing)
        }
    }

    private var bottomBar: some View {
        HStack {
            controlButton(systemName: "chevron.left", disabled: page <= 1) { go(to: page - 1) }
            Spacer()
            controlButton(systemName: "chevron.right", disabled: page >= pageCount) { go(to: page + 1) }
        }
    }

    private func controlButton(systemName: String, disabled: Bool = false, isPrimary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: isPrimary ? 15 : 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(isPrimary ? Color.blue.opacity(0.85) : Color.black.opacity(0.55)))
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.3 : 1)
    }

    private func clampOffset(_ p: CGSize, viewport: CGSize) -> CGSize {
        let s = min((viewport.width * 0.97) / 595, (viewport.height * 0.84) / 842)
        let dw = 595 * s * zoom, dh = 842 * s * zoom
        let mx = max(0, (dw - viewport.width) / 2 + 20)
        let my = max(0, (dh - viewport.height) / 2 + 20)
        return CGSize(width: min(max(p.width, -mx), mx), height: min(max(p.height, -my), my))
    }

    private func setZoom(_ new: CGFloat) {
        zoom = max(minZoom, min(maxZoom, new))
        if zoom <= 1.01 { offset = .zero; dragStart = .zero }
    }

    private func go(to newPage: Int) {
        guard pageCount > 0 else { return }
        let clamped = min(max(newPage, 1), pageCount)
        guard clamped != page else { return }
        page = clamped
        zoom = 1; offset = .zero; dragStart = .zero
        UserDefaults.standard.set(clamped, forKey: "lastPage-" + pdf.id)
    }

    private var timeString: String {
        let f = DateFormatter(); f.dateFormat = "h:mm"; return f.string(from: Date())
    }

    private var pageListSheet: some View {
        NavigationStack {
            List {
                if pageCount > 0 {
                    ForEach(1...pageCount, id: \.self) { n in
                        Button {
                            go(to: n); showPageList = false
                        } label: {
                            HStack {
                                Text("Page \(n)").foregroundStyle(.white)
                                Spacer()
                                if n == page { Image(systemName: "checkmark").foregroundStyle(.blue) }
                            }
                        }
                        .listRowBackground(n == page ? Color.white.opacity(0.12) : Color.clear)
                    }
                }
            }
            .navigationTitle("Go to Page")
        }
    }

    private func loadInfo() async {
        let count = await Task.detached(priority: .userInitiated) {
            CGPDFDocument(pdf.url as CFURL)?.numberOfPages ?? 0
        }.value
        let saved = UserDefaults.standard.integer(forKey: "lastPage-" + pdf.id)
        pageCount = count
        page = min(max(saved, 1), max(count, 1))
        if count == 0 { failed = true }
    }
}
