import Foundation

nonisolated enum OpenAIRealtime {
    static func setup(instructions: String, tools: [[String: Any]]) -> [String: Any] {
        let format: [String: Any] = ["type": "audio/pcm", "rate": 24000]
        let session: [String: Any] = [
            "type": "realtime",
            "instructions": instructions,
            "output_modalities": ["audio"],
            "audio": [
                "input": [
                    "format": format,
                    "turn_detection": ["type": "semantic_vad"],
                    "transcription": ["model": "gpt-4o-mini-transcribe"]
                ],
                "output": ["format": format, "voice": "marin"]
            ],
            "tools": tools.map { $0.merging(["type": "function"]) { _, value in value } }
        ]
        return ["type": "session.update", "session": session]
    }

    static func userMessage(content: [String: String]) -> [String: Any] {
        let item: [String: Any] = ["type": "message", "role": "user", "content": [content]]
        return ["type": "conversation.item.create", "item": item]
    }

    static func toolResult(callID: String, response: [String: Any]) throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: response)
        return ["type": "conversation.item.create", "item": [
            "type": "function_call_output", "call_id": callID,
            "output": String(decoding: data, as: UTF8.self)
        ]]
    }

    static func events(for json: [String: Any]) -> [LiveVoiceEvent] {
        switch json["type"] as? String {
        case "session.updated":
            return [.setupComplete]
        case "input_audio_buffer.speech_started":
            return [.speechStarted]
        case "input_audio_buffer.speech_stopped":
            return [.speechEnded]
        case "conversation.item.input_audio_transcription.delta":
            guard let text = json["delta"] as? String else { return [] }
            return [.inputTranscript(text)]
        case "response.output_audio.delta":
            guard let encodedAudio = json["delta"] as? String,
                  let audio = Data(base64Encoded: encodedAudio) else { return [] }
            return [.audioChunk(audio)]
        case "response.done":
            guard let response = json["response"] as? [String: Any] else { return [] }
            if response["status"] as? String == "cancelled" { return [.interrupted] }
            guard response["status"] as? String == "completed" else {
                return [.error(VoiceFailure("OpenAI couldn’t complete this request. Check your account and try again."))]
            }
            // Only dispatch completed calls. Argument deltas may belong to a cancelled response.
            let calls = (response["output"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "function_call" }
            guard !calls.isEmpty else { return [.turnComplete] }
            guard calls.count == 1, let call = calls.first,
                  let callID = call["call_id"] as? String, !callID.isEmpty,
                  let name = call["name"] as? String,
                  let arguments = call["arguments"] as? String,
                  let parsed = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] else {
                return [.error(VoiceFailure("Ask for one action at a time."))]
            }
            return [.toolCall(id: callID, name: name, args: parsed)]
        case "error":
            let code = (json["error"] as? [String: Any])?["code"] as? String ?? "request failed"
            return [.error(VoiceFailure("OpenAI — \(code). Check your API key and model access."))]
        default:
            return []
        }
    }
}
