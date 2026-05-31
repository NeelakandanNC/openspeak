import Testing
@testable import Sat

@Suite("PromptBuilder")
struct PromptBuilderTests {

    @Test func promptContainsContract() {
        let p = PromptBuilder.transcribeTranslatePrompt()
        #expect(p.contains("source_lang"))
        #expect(p.contains("transcript"))
        #expect(p.contains("english"))
        #expect(p.lowercased().contains("english"))
    }

    @Test func targetLanguageIsHonored() {
        let p = PromptBuilder.transcribeTranslatePrompt(targetLanguage: "Korean")
        #expect(p.contains("Korean"))
    }
}
