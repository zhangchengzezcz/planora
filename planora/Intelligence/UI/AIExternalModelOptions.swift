import SwiftUI

struct AIExternalModelOptions: View {
    let profile: AIExternalAPIProfile
    @Binding var modelName: String
    @Binding var thinking: AIExternalThinking
    @Binding var contextWindow: Int?
    private let t = AILocalized.text

    var body: some View {
        if !profile.preset.suggestedModels.isEmpty {
            Picker(t("Model Preset", "模型预设"), selection: modelSelection) {
                ForEach(profile.preset.suggestedModels, id: \.self) { id in
                    Text(profile.preset.modelTitle(id)).tag(id)
                }
                Text(t("Custom Model ID", "自定义模型 ID")).tag("")
            }
        }
        if profile.supportsThinking {
            Picker(t("Thinking", "思考"), selection: $thinking) {
                ForEach(AIExternalThinking.allCases) { effort in
                    Text(effort.title).tag(effort)
                }
            }
        }
        Picker(t("Context Window", "上下文窗口"), selection: $contextWindow) {
            Text(t("Automatic", "自动")).tag(nil as Int?)
            ForEach(contextChoices, id: \.self) { size in
                Text(size, format: .number).tag(Optional(size))
            }
        }
        LabeledContent(t("Context Tokens", "上下文 Token"), value: profile.knownContextWindow.formatted())
    }

    private var modelSelection: Binding<String> {
        Binding {
            let id = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
            if id.isEmpty { return "" }
            return profile.preset.suggestedModels.contains(id) ? id : ""
        } set: {
            modelName = $0
        }
    }

    private var contextChoices: [Int] {
        var choices = [2_048, 4_096, 8_192, 16_384, 32_768, 65_536, 128_000, 262_144, 1_048_576]
        if let contextWindow, !choices.contains(contextWindow) { choices.append(contextWindow) }
        return choices.sorted()
    }
}
