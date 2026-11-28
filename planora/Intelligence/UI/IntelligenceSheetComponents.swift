#if os(macOS)
import SwiftUI

struct IntelligenceFeedback: View {
    let message: String
    var isError = false

    var body: some View {
        Label {
            Text(message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        } icon: {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isError ? Color.red : Color.orange)
                .accessibilityHidden(true)
        }
        .font(.callout)
    }
}

struct IntelligenceActivityRow: View {
    let title: String
    var cancel: (() -> Void)?

    var body: some View {
        ProgressView {
            Text(title).font(.callout)
        }
        .controlSize(.small)
        .accessibilityLabel(title)
        if let cancel {
            Button(String(localized: "Cancel"), role: .cancel, action: cancel)
        }
    }
}

struct IntelligenceSheetActions<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    leading()
                    Spacer(minLength: 12)
                    trailing()
                }
                VStack(alignment: .trailing, spacing: 10) {
                    HStack { leading(); Spacer() }
                    HStack(spacing: 12) { trailing() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }
}

struct IntelligenceModelSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            IntelligenceSettingsView(manager: .shared)
                .navigationTitle(IntelligenceSettingsView.title("Local Model", "本地模型"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "Done")) { dismiss() }
                    }
                }
        }
        .frame(minWidth: 500, idealWidth: 600, minHeight: 380, idealHeight: 480)
    }
}
#endif
