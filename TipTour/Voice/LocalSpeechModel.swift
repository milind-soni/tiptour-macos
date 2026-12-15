import CryptoKit
import Foundation

nonisolated struct LocalSpeechModel: Identifiable, Hashable {
    let id: String
    let name: String
    let filename: String
    let repository: String
    let revision: String
    let byteCount: Int64
    let sha256: String

    static let bundled = Self(
        id: "whisper_tiny", name: "Whisper Tiny", filename: "whisper-tiny-Q8_0.gguf",
        repository: "handy-computer/whisper-tiny-gguf", revision: "1bd61cda36bbd22c88fc5a33842498a6e1d30f45",
        byteCount: 45_981_088, sha256: "325b9c7997cd1eff81ef709d55766565e71be696130cc3a3d444713798706834"
    )

    static let catalog = [
        bundled,
        Self(
            id: "parakeet_v3", name: "Parakeet v3", filename: "parakeet-tdt-0.6b-v3-Q8_0.gguf",
            repository: "handy-computer/parakeet-tdt-0.6b-v3-gguf", revision: "85ac09ea12fc4b1112fa76810059364bc6adc9de",
            byteCount: 739_508_576, sha256: "5859f77944efcd8eafa23a6350731960b2b55b2203df51f319665c807d802cc7"
        ),
        Self(
            id: "whisper_large_v3_turbo", name: "Whisper Large v3 Turbo", filename: "whisper-large-v3-turbo-Q8_0.gguf",
            repository: "handy-computer/whisper-large-v3-turbo-gguf", revision: "d222c9f621c1128299248f2ded4d8a1820519780",
            byteCount: 886_381_824, sha256: "d5e65f2b0828802ae2c231673d31982cebe3a778c95d9494a9f3efee6bd17448"
        ),
        Self(
            id: "parakeet_unified_en", name: "Parakeet Unified English", filename: "parakeet-unified-en-0.6b-Q8_0.gguf",
            repository: "handy-computer/parakeet-unified-en-0.6b-gguf", revision: "7e948f21b7bdbac698d3318db9d350f1096f3b6c",
            byteCount: 731_357_568, sha256: "4b50b6dd862bf6e346929aaf4f5eaacec003bfa3f56462d6c874b41ef2f38795"
        ),
        Self(
            id: "parakeet_v2", name: "Parakeet v2", filename: "parakeet-tdt-0.6b-v2-Q8_0.gguf",
            repository: "handy-computer/parakeet-tdt-0.6b-v2-gguf", revision: "07cee0616125a08ef619729bb47f40ef747e4bc4",
            byteCount: 729_574_912, sha256: "f0d0e99cebb6d3b83f1f7069b82b5d3c2e39a54545b0da039cb4bafd9c4e5caa"
        ),
        Self(
            id: "orukeet", name: "Orukeet", filename: "orukeet-Q8_0.gguf",
            repository: "handy-computer/orukeet-gguf", revision: "c5511a3850fce1cbbfa5d94ef815966e1d99275f",
            byteCount: 739_508_704, sha256: "68cd64b2a6c3c747f0a9f109884ed75b277c266c0fb8e5888c5a9f4d824fb9f7"
        ),
        Self(
            id: "fluid_speech_pro", name: "Fluid Speech Pro", filename: "fluid-speech-pro-Q8_0.gguf",
            repository: "TalkMate/fluid-speech-pro-gguf", revision: "d59dc79f7e04715c5b0ba07f01106f71ebea97dc",
            byteCount: 741_819_456, sha256: "c3848e98e1c54add4ff425e183b1f8cdb2a54ba6d576d08b07a07855634d693c"
        ),
        Self(
            id: "qwen3_asr06_b", name: "Qwen3-ASR 0.6B", filename: "Qwen3-ASR-0.6B-Q8_0.gguf",
            repository: "handy-computer/Qwen3-ASR-0.6B-gguf", revision: "e4e16599b900eb0cb36e524514756bb92eb092b7",
            byteCount: 850_423_456, sha256: "f081b2d5e23bd669d92cc331d722a8a0681943b8e6f34b48996fd5c319b5acd8"
        ),
        Self(
            id: "qwencleo_asr_1_7b", name: "QwenCleo-ASR 1.7B", filename: "QwenCleo-ASR-1.7B-Q8_0.gguf",
            repository: "reomar15/QwenCleo-ASR-transcribe-cpp-GGUF", revision: "08c66976a0496e1e3f1a88965eea123631e634fa",
            byteCount: 2_185_030_816, sha256: "43bae9d5d7a26684b4a0faf1abc6e872b5825cc9147dbb7200da9ff4c5d12f87"
        ),
        Self(
            id: "ivrit_whisper_large_v3_turbo", name: "ivrit.ai Whisper large-v3-turbo", filename: "ivrit-whisper-large-v3-turbo-Q8_0.gguf",
            repository: "adolan/ivrit-whisper-large-v3-turbo-gguf", revision: "a12befaff80add995ac6a8fe10cbb7f38438c7b5",
            byteCount: 886_381_536, sha256: "23756afa3d3c52cd3cb55e259c8373373eba6d19c3858a67531ba2772b7f272f"
        ),
        Self(
            id: "sense_voice_small", name: "SenseVoice Small", filename: "SenseVoiceSmall-Q8_0.gguf",
            repository: "handy-computer/SenseVoiceSmall-gguf", revision: "4a08b8e900b38a977e32eb08d5d0697d6e72ba04",
            byteCount: 252_684_608, sha256: "6c759ee4c9748c9b3f7a5a60ca74f0f7e685fb9d45d1378fce7cfd62f59adf29"
        ),
        Self(
            id: "cohere_transcribe", name: "Cohere Transcribe", filename: "cohere-transcribe-03-2026-Q8_0.gguf",
            repository: "handy-computer/cohere-transcribe-03-2026-gguf", revision: "dfa4adebb64f3076b7b6b90b721275cc069cb421",
            byteCount: 2_410_655_232, sha256: "931916663432fd895423a4291a8400221802b288967ca2d435fc5e3141c9e71e"
        ),
        Self(
            id: "underdog_bark_3_pro", name: "Underdog Bark 3.0 Pro", filename: "underdog-bark-3.0-pro-Q8_0.gguf",
            repository: "joshthomasdev/underdog-bark-3.0-pro-gguf", revision: "5c10586263806666c0a8b4905a3346a7c679803e",
            byteCount: 739_508_480, sha256: "472d151cc1546bd30629c4c25df3a8e555e8990845843ddafe76800c640e9865"
        ),
        Self(
            id: "underdog_bark_3_clean", name: "Underdog Bark 3.0 Clean", filename: "underdog-bark-3.0-clean-Q8_0.gguf",
            repository: "joshthomasdev/underdog-bark-3.0-clean-gguf", revision: "868701fd53d62c59d759ed1d79e095118f3fa7b9",
            byteCount: 739_508_480, sha256: "42ec2f70a3d14842e322391baf5186b2829f271cc7e396aed25580135ae46fae"
        ),
        Self(
            id: "parakeet_ultra", name: "Parakeet Ultra", filename: "parakeet-ultra-Q8_0.gguf",
            repository: "handy-computer/parakeet-ultra-gguf", revision: "a1539be1b849ea7463b88343e5277b373d0c4ea9",
            byteCount: 740_363_168, sha256: "007a59761e9258779f189df396b50d12b83bb5b79e66df4b955c230d2f2a0a59"
        ),
        Self(
            id: "nemotron_3_5_asr", name: "Nemotron 3.5 ASR", filename: "nemotron-3.5-asr-streaming-0.6b-Q8_0.gguf",
            repository: "handy-computer/nemotron-3.5-asr-streaming-0.6b-gguf", revision: "53ce288f69326b415aeef030cfcb02a08a8096dd",
            byteCount: 751_094_240, sha256: "b94545b313b3223fda7b2857a52681da813935c2127643d1e9ff0c23d988089c"
        ),
        Self(
            id: "gigaam_v3", name: "GigaAM v3", filename: "gigaam-v3-e2e-rnnt-Q8_0.gguf",
            repository: "handy-computer/gigaam-v3-e2e-rnnt-gguf", revision: "3efd5b39882ceadca5570a8fb9fa1a2c801d6d6d",
            byteCount: 273_724_832, sha256: "78d63b47723b7f8d78c6113a6ef983b5a86e2a86f6c273e1f5cb6967b1c4467a"
        ),
        Self(
            id: "nb_whisper_medium", name: "NB-Whisper Medium", filename: "ggml-model-q5_0.bin",
            repository: "NbAiLab/nb-whisper-medium", revision: "0ed074d5985bd56ca4140159a9dbffbc3fb5117e",
            byteCount: 539_212_484, sha256: "18733de634af639a43b0f8c5f5a2ea0920de4c5b32a5570ec130981581c0e5e7"
        ),
        Self(
            id: "kb_whisper_medium", name: "KB-Whisper Medium", filename: "ggml-model-q5_0.bin",
            repository: "KBLab/kb-whisper-medium", revision: "0abe10b9d7f75d0902656e5c06c5c4d549604dc5",
            byteCount: 539_212_484, sha256: "7f8762e0ade9e0073674c0d5acae942a0b1ea98add9baa008ee89c94eaba43d0"
        ),
        Self(
            id: "granite_speech_5", name: "Granite Speech 5.0", filename: "granite-speech-5.0-470m-turboctc-multilingual-Q8_0.gguf",
            repository: "17slever17/granite-speech-5.0-470m-turboctc-multilingual-GGUF", revision: "62f64d9d5ad35989b06caf199cafe7155944a22b",
            byteCount: 505_663_136, sha256: "f3efdc05b85b3a764bb5bb7022e69f61cafcecc11605c881c6396a6ed07ec91b"
        ),
    ]

    var languageHint: String {
        switch id {
        case "nb_whisper_medium": "no"
        case "kb_whisper_medium": "sv"
        case "ivrit_whisper_large_v3_turbo": "he"
        case "qwencleo_asr_1_7b": "ar"
        default: ""
        }
    }

    var isBundled: Bool { id == Self.bundled.id }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file) }
    var sourceURL: URL { URL(string: "https://huggingface.co/\(repository)")! }
    var downloadURL: URL { sourceURL.appending(path: "resolve/\(revision)/\(filename)") }

    var fileURL: URL {
        if isBundled {
            return (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: filename)
        }
        return URL.applicationSupportDirectory.appending(path: "TipTour/SpeechModels")
            .appending(path: id).appendingPathExtension(downloadURL.pathExtension)
    }

    var isInstalled: Bool { hasExpectedSize(at: fileURL) }

    private func hasExpectedSize(at location: URL) -> Bool {
        let values = try? location.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        return values?.isRegularFile == true && values?.fileSize == Int(byteCount)
    }

    func verify(at location: URL) throws {
        let invalidDownload = VoiceFailure("The speech model didn’t pass verification. Download it again.")
        guard hasExpectedSize(at: location) else { throw invalidDownload }
        let file = try FileHandle(forReadingFrom: location)
        defer { try? file.close() }
        var hash = SHA256()
        while let chunk = try file.read(upToCount: 2 * 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == sha256 else { throw invalidDownload }
    }
}
