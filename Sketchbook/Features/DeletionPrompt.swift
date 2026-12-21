import SwiftUI

/// Keep the pending action on the panel so closing a menu doesn't dismiss the alert.
struct DeletionPrompt {
    let title: String
    let message: String
    let button: String
    let perform: () -> Void

    init(_ title: String, message: String = "This cannot be undone.",
         button: String = "Delete", perform: @escaping () -> Void) {
        self.title = title
        self.message = message
        self.button = button
        self.perform = perform
    }
}

extension View {
    func confirmDeletion(_ prompt: Binding<DeletionPrompt?>) -> some View {
        alert(prompt.wrappedValue?.title ?? "", isPresented: Binding(
            get: { prompt.wrappedValue != nil },
            set: { if !$0 { prompt.wrappedValue = nil } }
        ), presenting: prompt.wrappedValue) { request in
            Button(request.button, role: .destructive) { request.perform() }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
    }
}
