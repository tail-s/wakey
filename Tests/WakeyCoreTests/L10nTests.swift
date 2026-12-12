import Foundation
import Testing
@testable import WakeyCore

@Suite struct L10nTests {
    @Test(arguments: AppLanguage.allCases)
    func everyKeyIsTranslated(language: AppLanguage) {
        let table = L10n.table(for: language)
        let missing = L10nKey.allCases.filter { (table[$0] ?? "").isEmpty }
        #expect(missing.isEmpty, "Missing \(language.rawValue): \(missing.map(\.rawValue))")
    }

    @Test(arguments: AppLanguage.allCases)
    func formatPlaceholdersMatchEnglish(language: AppLanguage) {
        func placeholders(_ text: String) -> [String] {
            let pattern = try! NSRegularExpression(pattern: "%(?:@|d)")
            let range = NSRange(text.startIndex..., in: text)
            return pattern.matches(in: text, range: range).map { String(text[Range($0.range, in: text)!]) }
        }
        for key in L10nKey.allCases {
            #expect(
                placeholders(L10n.string(key, language)) == placeholders(L10n.string(key, .english)),
                "Placeholder mismatch for \(key.rawValue) in \(language.rawValue)"
            )
        }
    }

    @Test func firstLaunchFollowsTheMacsLanguage() {
        #expect(AppLanguage.preferred(from: ["ko-KR", "en-US"]) == .korean)
        #expect(AppLanguage.preferred(from: ["ja-JP"]) == .japanese)
        #expect(AppLanguage.preferred(from: ["ja"]) == .japanese)
        #expect(AppLanguage.preferred(from: ["en-GB", "ko-KR"]) == .english)
        // The first language Wakey speaks, even when it isn't the first one listed.
        #expect(AppLanguage.preferred(from: ["fr-FR", "ja-JP", "en-US"]) == .japanese)
        #expect(AppLanguage.preferred(from: ["zh-Hans-CN"]) == .english)
        #expect(AppLanguage.preferred(from: ["fr-FR"]) == .english)
        #expect(AppLanguage.preferred(from: []) == .english)
    }

    @Test func formatsNumbersAndNames() {
        #expect(L10n.format(.keepOnBatteryFormat, .english, 20) == "Keep on battery (down to 20%)")
        #expect(L10n.format(.heroWorkingFormat, .korean, "Claude") == "Claude 작업 중")
        #expect(L10n.format(.timerLeftFormat, .japanese, "1時間59分") == "残り1時間59分")
        #expect(L10n.format(.timerHeaderFormat, .japanese, "自動でオフ", "残り1時間59分") == "自動でオフ・残り1時間59分")
        #expect(L10n.format(.heroGraceFormat, .english, 3) == "No activity · holding 3 more min")
    }
}
