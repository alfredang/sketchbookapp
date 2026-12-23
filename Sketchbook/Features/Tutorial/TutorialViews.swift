import SwiftUI

/// The current step's shapes as a dashed guide over the canvas (display
/// space; the caller applies the canvas zoom and offset).
struct TutorialGuideView: View {
    let step: TutorialStep
    let size: CGSize

    var body: some View {
        let line = max(Tutorial.frame(in: size).width * 0.006, 1.5)
        ZStack {
            ForEach(Array(step.shapes.enumerated()), id: \.offset) { _, shape in
                let path = Path(Tutorial.path(shape, in: size))
                if let hex = shape.fillHex {
                    path.fill(Color(hex: hex).opacity(shape.fullCanvas ? 0.10 : 0.16))
                }
                if !shape.fullCanvas {
                    path.stroke(Theme.primary.opacity(0.75),
                                style: StrokeStyle(lineWidth: line, lineCap: .round, dash: [line * 3, line * 3]))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The step card shown over the editor: what to draw, the colours and tools
/// for it, and Back / Next. Collapses to a small pill.
struct TutorialCard: View {
    @ObservedObject var vm: EditorViewModel
    @AppStorage("tutorialCardCollapsed") private var collapsed = false
    @State private var confirmEnd = false
    @State private var showReference = false

    var body: some View {
        if let tutorial = vm.tutorial, let step = vm.tutorialStep {
            let index = vm.tutorialStepIndex
            Group {
                if collapsed {
                    pill(tutorial, index: index)
                } else {
                    card(tutorial, step: step, index: index)
                }
            }
            .confirmationDialog("End the tutorial?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End Tutorial", role: .destructive) { vm.endTutorial(finished: false) }
                Button("Keep Going", role: .cancel) {}
            } message: {
                Text("Your drawing stays as it is.")
            }
        }
    }

    private func pill(_ tutorial: Tutorial, index: Int) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.2)) { collapsed = false } } label: {
            HStack(spacing: 6) {
                Image(systemName: "graduationcap.fill")
                Text("Step \(index + 1) / \(tutorial.steps.count)").font(.footnote.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundStyle(Theme.onEmber)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.primary, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .accessibilityIdentifier("tutorialPill")
        .accessibilityLabel("Show tutorial step")
    }

    private func card(_ tutorial: Tutorial, step: TutorialStep, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Button { showReference.toggle() } label: {
                    Image(uiImage: tutorial.image(throughStep: index, size: CGSize(width: 168, height: 168)))
                        .resizable()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "plus.magnifyingglass").font(.caption)
                                .padding(3).background(.regularMaterial, in: Circle())
                        }
                }
                .accessibilityLabel("View finished panda")
                .popover(isPresented: $showReference) {
                    Image(uiImage: tutorial.image(throughStep: tutorial.steps.count - 1,
                                                  size: CGSize(width: 960, height: 960)))
                        .resizable().scaledToFit().frame(width: 300, height: 300)
                        .accessibilityLabel(tutorial.title)
                        .presentationCompactAdaptation(.popover)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Step \(index + 1) of \(tutorial.steps.count)")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                    Text(step.title).font(.headline).foregroundStyle(Theme.ink)
                        .accessibilityIdentifier("tutorialStepTitle")
                }
                Spacer(minLength: 0)
                Button { withAnimation(.easeInOut(duration: 0.2)) { collapsed = true } } label: {
                    Image(systemName: "chevron.up").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Hide tutorial step")
                Button { confirmEnd = true } label: {
                    Image(systemName: "xmark").frame(width: 30, height: 30)
                }
                .accessibilityLabel("End tutorial")
            }
            .foregroundStyle(Theme.mutedInk)

            Text(step.text)
                .font(.subheadline).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                ForEach(step.colors, id: \.self) { hex in
                    let selected = UIColor(vm.color).hexString.uppercased() == hex.uppercased()
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().stroke(Theme.mutedInk.opacity(0.35), lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().stroke(Theme.primary, lineWidth: selected ? 2.5 : 0))
                        .swatchTap("Use colour \(hex)") { vm.color = Color(hex: hex) }
                }
                Spacer(minLength: 4)
                toolChip("Brush", icon: "paintbrush.pointed.fill", on: vm.toolMode == .draw) {
                    vm.useTutorialTool(.brush)
                }
                toolChip("Fill", icon: "drop.fill", on: vm.toolMode == .fill) {
                    vm.useTutorialTool(.fill)
                }
            }

            HStack(spacing: 8) {
                Button { vm.goToTutorialStep(index - 1) } label: {
                    Label("Back", systemImage: "chevron.left").font(.subheadline.weight(.semibold))
                }
                .disabled(index == 0)
                .accessibilityIdentifier("tutorialBack")
                Spacer()
                Button { vm.toggleTutorialGuide() } label: {
                    Image(systemName: vm.document.tutorial?.showsGuide == false ? "eye.slash" : "eye")
                        .frame(width: 34, height: 30)
                }
                .accessibilityLabel(vm.document.tutorial?.showsGuide == false ? "Show guide" : "Hide guide")
                Spacer()
                if index == tutorial.steps.count - 1 {
                    Button { vm.endTutorial(finished: true) } label: {
                        Label("Finish", systemImage: "checkmark").font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.onEmber)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Theme.primary, in: Capsule())
                    }
                    .accessibilityIdentifier("tutorialFinish")
                } else {
                    Button { vm.goToTutorialStep(index + 1) } label: {
                        HStack(spacing: 4) {
                            Text("Next")
                            Image(systemName: "chevron.right")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onEmber)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Theme.primary, in: Capsule())
                    }
                    .accessibilityIdentifier("tutorialNext")
                }
            }
            .tint(Theme.primary)
        }
        .padding(12)
        .frame(width: 320)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private func toolChip(_ title: String, icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? Theme.onEmber : Theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(on ? Theme.primary : Theme.mutedInk.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Use \(title)")
    }
}

struct TutorialsView: View {
    @EnvironmentObject private var store: DocumentStore
    @State private var openSketch: SketchDocument?

    private func onStart(_ tutorial: Tutorial) {
        let size = UIDevice.current.userInterfaceIdiom == .pad
            ? CanvasPresets.workspace.size(landscape: true) : SketchDocument.defaultSize
        var doc = SketchDocument(title: tutorial.title, size: size)
        doc.tutorial = TutorialProgress(id: tutorial.id)
        openSketch = store.save(doc)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(Tutorial.all) { tutorial in
                        Button { onStart(tutorial) } label: {
                            HStack(spacing: 14) {
                                Image(uiImage: tutorial.image(throughStep: tutorial.steps.count - 1,
                                                              size: CGSize(width: 360, height: 360)))
                                    .resizable()
                                    .frame(width: 120, height: 120)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tutorial.title).font(.title3.bold()).foregroundStyle(Theme.ink)
                                    Text(tutorial.subtitle).font(.subheadline).foregroundStyle(Theme.mutedInk)
                                    Label("Start drawing", systemImage: "play.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.emberInk)
                                        .padding(.top, 6)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tutorial-\(tutorial.id)")
                    }
                }
                .frame(maxWidth: 720)
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Tutorials")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $openSketch) { doc in
                EditorView(document: doc).environmentObject(store)
            }
        }
    }
}
