import SwiftUI
import UniformTypeIdentifiers

struct YearInReviewShareView: View {
    let model: YearInReviewModel
    private let card: YearInReviewShareCard

    @State private var format = YearInReviewCardFormat.portrait
    @Environment(\.colorScheme) private var colorScheme
    @State private var art: (look: Look, image: CGImage)?
    @State private var tilt = CGSize.zero
    @State private var isWorking = false
    @State private var hasCopied = false
    @State private var errorMessage: String?
    @State private var shareAnchor = YearInReviewShareAnchor()

    private struct Look: Equatable {
        let format: YearInReviewCardFormat
        let isDark: Bool
    }

    private var look: Look { Look(format: format, isDark: colorScheme == .dark) }

    init(model: YearInReviewModel) {
        self.model = model
        card = model.story.shareCard
    }

    var body: some View {
        GeometryReader { geometry in
            let available = CGSize(width: geometry.size.width - 80, height: max(260, geometry.size.height - 190))

            ZStack {
                backdrop
                VStack(spacing: 34) {
                    preview(in: available)
                        .frame(maxHeight: .infinity)
                    toolbar
                }
                .padding(.top, 44)
                .padding(.bottom, 40)

                GlassIconButton(systemImage: "chevron.left", help: "Back", tint: theme.ink, size: 40, action: { model.isSharing = false })
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(28)
            }
        }
        .foregroundStyle(theme.ink)
        .task(id: look) { await makeArt() }
        .alert("Couldn’t save your card", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }

    private var theme: YearInReviewTheme { YearInReviewTheme(colorScheme) }

    private var backdrop: some View {
        ZStack {
            theme.paper
            RadialGradient(
                colors: [Color(red: 0.42, green: 0.28, blue: 0.95).opacity(look.isDark ? 0.3 : 0.16), .clear],
                center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 780)
        }
        .contentShape(Rectangle())
    }

    private func preview(in available: CGSize) -> some View {
        let height = min(available.height, available.width / format.aspect)
        let width = height * format.aspect
        let shape = RoundedRectangle(cornerRadius: width * 0.05, style: .continuous)

        return YearInReviewCard(
            card: card, year: model.story.data.year, format: format, art: art?.look == look ? art?.image : nil, width: width,
            isDark: look.isDark
        )
        .clipShape(shape)
        .overlay { shape.strokeBorder(theme.ink.opacity(look.isDark ? 0.13 : 0.08)) }
        .shadow(color: .black.opacity(look.isDark ? 0.55 : 0.18), radius: 36, y: 22)
        .rotation3DEffect(.degrees(tilt.width * 6), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .rotation3DEffect(.degrees(-tilt.height * 6), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .onContinuousHover { phase in
            guard !model.isCalm else { return }
            withAnimation(.smooth(duration: 0.3)) {
                if case .active(let place) = phase {
                    tilt = CGSize(width: place.x / width * 2 - 1, height: place.y / height * 2 - 1)
                } else {
                    tilt = .zero
                }
            }
        }
        .onDrag { dragItem() }
        .help("Drag the card to any app")
    }

    // MARK: - Actions

    private var toolbar: some View {
        HStack(spacing: 14) {
            InsightsSegmentedControl(
                selection: $format, options: YearInReviewCardFormat.allCases.map { (value: $0, title: $0.title) }, size: .regular
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Size")

            Divider().frame(height: 24).padding(.horizontal, 4)

            Button { run(copy) } label: {
                Label(hasCopied ? "Copied" : "Copy", systemImage: hasCopied ? "checkmark" : "doc.on.doc")
                    .frame(minWidth: 78)
            }
            .glassSecondaryButton(.extraLarge)
            .keyboardShortcut("c")

            Button { run(save) } label: { Label("Save…", systemImage: "arrow.down.to.line") }
                .glassSecondaryButton(.extraLarge)
                .keyboardShortcut("s")

            Button { run(share) } label: { Label("Share…", systemImage: "square.and.arrow.up") }
                .glassPrimaryButton(.extraLarge)
                .tint(AppTheme.Dashboard.blue)
                .background(YearInReviewShareAnchorView(anchor: shareAnchor))
        }
        .disabled(isWorking)
        .fixedSize()
    }

    private func run(_ action: @escaping (Data) throws -> Void) {
        let look = look
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try action(await pngData(look)) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func copy(_ data: Data) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
        CopyFeedback.flash($hasCopied)
    }

    private func save(_ data: Data) {
        guard let window = shareAnchor.view?.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = fileName
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func share(_ data: Data) throws {
        let url = try writeFile(data)
        guard let view = shareAnchor.view else { return }
        NSSharingServicePicker(items: [url]).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    private func dragItem() -> NSItemProvider {
        let provider = NSItemProvider()
        let look = look
        provider.suggestedName = fileName
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
            Task { @MainActor in
                do { completion(try await pngData(look), nil) } catch { completion(nil, error) }
            }
            return nil
        }
        return provider
    }

    // MARK: - Pictures

    private func makeArt() async {
        let look = look
        guard let image = await draw(look), !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { art = (look, image) }
    }

    private func draw(_ look: Look) async -> CGImage? {
        if let art, art.look == look { return art.image }
        return await model.renderer.image(
            of: YearInReviewCard.frame(format: look.format, story: model.story, isDark: look.isDark),
            width: Int(look.format.size.width), height: Int(look.format.size.height))
    }

    private func pngData(_ look: Look) async throws -> Data {
        guard let art = await draw(look) else { throw CocoaError(.fileWriteUnknown) }
        let renderer = ImageRenderer(
            content: YearInReviewCard(
                card: card, year: model.story.data.year, format: look.format, art: art, width: look.format.size.width,
                isDark: look.isDark))
        renderer.scale = 1
        renderer.isOpaque = true
        guard let image = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    private var fileName: String { String(localized: "My \(String(model.story.data.year)) with VoiceInk") }

    private func writeFile(_ data: Data) throws -> URL {
        try FileManager.default.createDirectory(at: YearInReviewPresenter.exportFolder, withIntermediateDirectories: true)
        let url = YearInReviewPresenter.exportFolder.appendingPathComponent(fileName).appendingPathExtension("png")
        try data.write(to: url, options: .atomic)
        return url
    }
}

@MainActor
final class YearInReviewShareAnchor {
    weak var view: NSView?
}

private struct YearInReviewShareAnchorView: NSViewRepresentable {
    let anchor: YearInReviewShareAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
