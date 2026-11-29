import Foundation

nonisolated enum LocalAIModelCatalog {
    // Keep the existing storage slot so a verified upgrade replaces v5 atomically.
    private static let miniCPM5Slot = "planora-mini-minicpm5-v5"
    static let miniCPM5 = hybrid(revision: 10,
        weightsHash: "224e0fc2e1012fd81fbbb44fdbc3548dce5393a4f4a48dc8796aa3aee71bef4c")
    static let previousMiniCPM5 = hybrid(revision: 7,
        weightsHash: "a34dc468ccfd2c92b678fc9322ca9247d7cfbb2435fb9e63820aec1389ac8850")
    static let models = [miniCPM5]

    static func isPinnedMiniCPM5(_ manifest: LocalAIModelManifest) -> Bool {
        manifest.containsSameArtifact(as: miniCPM5) || manifest.containsSameArtifact(as: previousMiniCPM5)
    }

    private static func hybrid(revision: Int, weightsHash: String) -> LocalAIModelManifest {
        let distribution = URL(string: "https://github.com/zhangchengzezcz/planora/releases/download/mini-minicpm5-v\(revision)-hybrid/")!
        return LocalAIModelManifest(
        id: miniCPM5Slot, displayName: "Planora Mini (MiniCPM5 v\(revision))",
        version: "\(revision).0-6bit-body-4bit-emb", parameterCount: "1B", quantization: "6-bit / 4-bit",
        minimumMemoryGB: 8, recommendedMemoryGB: 8, capabilities: AIModelCapabilities(),
        files: [
            ("README.md", 81, "748c964f9b7e5f2c3770ce013bbc0153be7c54311d9692c343b6188eefe77ac6"),
            ("chat_template.jinja", 9_062, "7451a05cf1e28a79d97d7c0bc951028c0b1915119bf9046acd06a0e3d931f47c"),
            ("config.json", 37_200, "e4797713bbb25468225f9f565ce78c138915cb7f013715e1eefa052159dc4d74"),
            ("generation_config.json", 213, "92afd6424501426eddcf7e1542f013d19e5987544977b4ee7bd26359bd5fd2ab"),
            ("model.safetensors", 777_895_935, weightsHash),
            ("model.safetensors.index.json", 39_380, "52c2d13493a1410f4bdec4e9ac2a3d31862779435b22424f7467cb0849fc3a4a"),
            ("tokenizer.json", 9_894_271, "3e065a558a034185fe299917b398685c1facd0169a9eea1e629eb30c171fed81"),
            ("tokenizer_config.json", 494, "695cf2451621cc671bdd0e5e3007ca1bd6e381da7895413e6b02077f988f8a54")
        ].map { (path, size, sha256) in
            LocalAIModelFile(path: path, downloadURL: distribution.appendingPathComponent(path), size: Int64(size), sha256: sha256,
                downloadPartSize: path == "model.safetensors" ? 32 * 1_024 * 1_024 : nil)
        }, license: "Apache-2.0", sourceURL: URL(string: "https://huggingface.co/openbmb/MiniCPM5-1B")!)
    }
}
