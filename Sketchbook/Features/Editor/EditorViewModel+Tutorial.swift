import SwiftUI

/// Step-by-step drawing tutorials (see `Models/Tutorial.swift`). Progress
/// lives in the document but is never an undo step.
extension EditorViewModel {

    var tutorial: Tutorial? { document.tutorial.flatMap { Tutorial.named($0.id) } }

    var tutorialStepIndex: Int {
        guard let t = tutorial, let p = document.tutorial else { return 0 }
        return min(max(p.step, 0), t.steps.count - 1)
    }

    var tutorialStep: TutorialStep? { tutorial?.steps[tutorialStepIndex] }

    /// Move to a step and get its first colour and tool ready.
    func goToTutorialStep(_ index: Int) {
        guard let t = tutorial, t.steps.indices.contains(index) else { return }
        document.tutorial?.step = index
        prepareTutorialStep()
        scheduleAutosave()
    }

    /// Select the step's first colour and its tool.
    func prepareTutorialStep() {
        guard let step = tutorialStep else { return }
        if let hex = step.colors.first { color = Color(hex: hex) }
        useTutorialTool(step.tool)
    }

    func useTutorialTool(_ tool: TutorialTool) {
        let mode: ToolMode = tool == .fill ? .fill : .draw
        if toolMode != mode { toolMode = mode }
    }

    func toggleTutorialGuide() {
        document.tutorial?.showsGuide.toggle()
        scheduleAutosave()
    }

    /// Leave the tutorial; the drawing stays as it is.
    func endTutorial(finished: Bool) {
        guard document.tutorial != nil else { return }
        document.tutorial = nil
        if toolMode == .fill { toolMode = .draw }
        scheduleAutosave()
        if finished { showToast("Well done! Your panda is finished 🐼") }
    }
}
