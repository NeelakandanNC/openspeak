import Foundation

/// The Swift mirror of `_build_prompt` in `moss_sidecar.py`. The prompt
/// lives in two places — Python is the runtime authority, Swift owns
/// the value displayed in `LivePromptView` so the user sees exactly what
/// MOSS is being asked.
public enum PromptBuilder {

    public static func transcribeTranslatePrompt(targetLanguage: String = "English") -> String {
        """
        Listen carefully to the audio. First, transcribe exactly what the \
        speaker said in the ORIGINAL language. Then translate the \
        transcription into clear, grammatically correct, properly spelled \
        \(targetLanguage). Preserve meaning, tone, named entities, and \
        numbers. Respond with a single JSON object on one line with exactly \
        these keys: "source_lang" (BCP-47 code or "auto"), "transcript" \
        (string in the original language), "english" (string in \
        \(targetLanguage)). Do not wrap the JSON in code fences. Do not add \
        commentary outside the JSON.
        """
    }
}
