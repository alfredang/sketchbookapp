import SwiftUI

/// Where a share goes: the system share sheet, or straight into Instagram.
enum ShareDestination { case sheet, instagram }

struct ShareJob: Identifiable {
    let id = UUID()
    let document: SketchDocument
    let format: ShareFormat
    let destination: ShareDestination
}

/// Top-bar Share menu (Procreate: Actions → Share / Video). Self-contained:
/// owns its export sheet so the editor body stays small.
struct ShareMenuButton: View {
    @ObservedObject var vm: EditorViewModel
    @State private var job: ShareJob?
    @State private var showSheetBuilder = false

    var body: some View {
        Menu {
            Section("Social") {
                Button { start(.png, .instagram) } label: {
                    Label("Post Image to Instagram", systemImage: "camera")
                }
                Button { start(.timelapse30, .instagram) } label: {
                    Label("Post Time-lapse to Instagram", systemImage: "play.rectangle")
                }
            }
            Section("Share Image") {
                ForEach([ShareFormat.png, .jpeg, .pdf]) { f in
                    Button { start(f, .sheet) } label: { Label(f.title, systemImage: f.systemImage) }
                }
            }
            Button {
                vm.commitPendingShape()
                vm.commitSelection()
                showSheetBuilder = true
            } label: { Label("Contact Sheet", systemImage: "rectangle.grid.3x1") }
            Section("Share Video") {
                ForEach([ShareFormat.timelapse30, .timelapseFull]) { f in
                    Button { start(f, .sheet) } label: { Label(f.title, systemImage: f.systemImage) }
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .help("Share")
        .accessibilityLabel("Share")
        .accessibilityIdentifier("shareMenu")
        .sheet(isPresented: $showSheetBuilder) { ContactSheetBuilder(document: vm.document) }
        .sheet(item: $job) { job in
            ShareFlowSheet(job: job)
        }
    }

    private func start(_ format: ShareFormat, _ destination: ShareDestination) {
        vm.commitPendingShape()
        vm.commitSelection()
        vm.save()
        job = ShareJob(document: vm.document, format: format, destination: destination)
    }
}

/// Builds the file (with progress for videos), then hands it to Instagram or
/// shows the share sheet in place.
struct ShareFlowSheet: View {
    let job: ShareJob
    @Environment(\.dismiss) private var dismiss
    @State private var progress: Double = 0
    @State private var file: URL?
    @State private var failed = false
    @State private var note: String?

    var body: some View {
        Group {
            if let file {
                VStack(spacing: 0) {
                    if let note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(Theme.mutedInk)
                            .padding(12)
                    }
                    ActivityShareSheet(items: [file]) { dismiss() }
                }
            } else if failed {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                    Text(job.format.isVideo ? "There's nothing to replay on this page yet."
                                            : "The file couldn't be created.")
                        .multilineTextAlignment(.center)
                    Button("Close") { dismiss() }.buttonStyle(.borderedProminent)
                }
                .padding(30)
            } else {
                VStack(spacing: 16) {
                    ProgressView(value: job.format.isVideo ? progress : nil)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 280)
                    Text(job.format.isVideo ? "Making your time-lapse… \(Int(progress * 100))%"
                                            : "Preparing \(job.format.title)…")
                        .font(.subheadline.monospacedDigit())
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                .padding(30)
                .accessibilityIdentifier("shareProgress")
            }
        }
        .presentationDetents(file == nil ? [.height(220)] : [.medium, .large])
        .task { await run() }
    }

    private func run() async {
        let doc = job.document
        var url: URL?
        switch job.format {
        case .png: url = ShareExporter.imageFile(doc, jpeg: false)
        case .jpeg: url = ShareExporter.imageFile(doc, jpeg: true)
        case .pdf: url = ShareExporter.pdfFile(doc)
        case .timelapse30, .timelapseFull:
            url = await ShareExporter.timelapseFile(doc, maxSeconds: job.format == .timelapse30 ? 30 : nil) { p in
                progress = p
            }
        }
        guard !Task.isCancelled else { return }
        guard let url else { failed = true; return }
        if job.destination == .instagram {
            if await ShareExporter.shareToInstagram(url, isVideo: job.format.isVideo) {
                dismiss()
                return
            }
            note = ShareExporter.instagramInstalled
                ? "Allow Photos access to post straight to Instagram, or pick an app below."
                : "Instagram isn't installed. Pick an app below, or install Instagram."
        }
        file = url
    }
}
