import SwiftUI

// Sessions that something else started for you (a task sent from Faena) carry a label until you say you have looked at them.

extension AppStore {
    func setToReview(_ on: Bool, _ id: String) {
        if on { toReview.insert(id) } else { toReview.remove(id) }
        tick += 1
    }
}

/// Purple: the only one no state, place or project mark uses.
struct ReviewTag: View {
    var body: some View {
        HStack(spacing: sp(3)) {
            Image(systemName: "eye.fill").font(.system(size: fs(8)))
            Text("To review").font(.system(size: fs(9.5), weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, sp(5)).padding(.vertical, sp(1))
        .background(Capsule().fill(Color.purple))
        .lineLimit(1).fixedSize()
        .help("It was started from Faena and you haven't said you have reviewed it")
        .explains("to-review")
    }
}

/// Under the bar of the session: one click once you have looked at it.
struct ReviewBanner: View {
    @Environment(AppStore.self) private var store
    let id: String
    var body: some View {
        if store.toReview.contains(id) {
            HStack(spacing: sp(8)) {
                ReviewTag()
                Text("Look at what this session did.").font(.system(size: fs(12))).lineLimit(1)
                Spacer(minLength: 0)
                Button { store.setToReview(false, id) } label: { Label("Reviewed", systemImage: "checkmark").font(.system(size: fs(11))) }
                    .controlSize(.small).fixedSize()
                    .help("Takes the “To review” label off this session")
            }
            .padding(.horizontal, sp(14)).padding(.vertical, sp(6))
            .background(Color.purple.opacity(0.12))
            .explains("to-review")
        }
    }
}

struct ReviewItems: View {
    @Environment(AppStore.self) private var store
    let id: String
    var body: some View {
        if store.toReview.contains(id) {
            Button("Mark as Reviewed") { store.setToReview(false, id) }
        } else {
            Button("Label “To review”") { store.setToReview(true, id) }
        }
    }
}
