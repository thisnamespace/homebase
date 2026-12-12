import Foundation
import Testing
@testable import InglenookCore

@Suite("Voice choice")
struct VoiceChoiceTests {
    let voices = [
        VoiceOption(id: "gb.daniel", name: "Daniel", language: "en-GB", quality: .standard),
        VoiceOption(id: "gb.serena", name: "Serena", language: "en-GB", quality: .premium),
        VoiceOption(id: "gb.arthur", name: "Arthur", language: "en-GB", quality: .enhanced),
        VoiceOption(id: "us.zoe", name: "Zoe", language: "en-US", quality: .premium),
        VoiceOption(id: "us.samantha", name: "Samantha", language: "en-US", quality: .standard),
        VoiceOption(id: "fr.thomas", name: "Thomas", language: "fr-FR", quality: .premium)
    ]

    @Test func premiumInTheUsersRegionComesFirst() {
        let ranked = VoiceRanking.ranked(voices, language: "en-GB").map(\.id)
        #expect(ranked == ["gb.serena", "gb.arthur", "us.zoe", "gb.daniel", "us.samantha"])
    }

    @Test func enhancedInTheRegionBeatsPremiumElsewhere() {
        let noSerena = voices.filter { $0.id != "gb.serena" }
        #expect(VoiceRanking.ranked(noSerena, language: "en-GB").first?.id == "gb.arthur")
    }

    @Test func anotherRegionsPremiumBeatsTheStandardVoice() {
        let onlyDaniel = voices.filter { !["gb.serena", "gb.arthur"].contains($0.id) }
        #expect(VoiceRanking.ranked(onlyDaniel, language: "en-GB").first?.id == "us.zoe")
    }

    @Test func otherLanguagesAreLeftOut() {
        #expect(!VoiceRanking.ranked(voices, language: "en_GB").contains { $0.id == "fr.thomas" })
        #expect(VoiceRanking.ranked(voices, language: "fr-FR").map(\.id) == ["fr.thomas"])
        #expect(VoiceRanking.ranked(voices, language: "de-DE").isEmpty)
    }

    @Test func personalVoiceComesFirstOnceAllowed() {
        let personal = VoiceOption(id: "me", name: "Sam's voice", language: "en-US", quality: .standard, isPersonal: true)
        #expect(VoiceRanking.ranked(voices + [personal], language: "en-GB").first?.id == "me")
    }

    @Test func theSavedVoiceWinsWhileItIsInstalled() {
        #expect(VoiceRanking.choose(saved: "us.samantha", from: voices, language: "en-GB")?.id == "us.samantha")
        #expect(VoiceRanking.choose(saved: "deleted", from: voices, language: "en-GB")?.id == "gb.serena")
        #expect(VoiceRanking.choose(saved: nil, from: voices, language: "en-GB")?.id == "gb.serena")
    }

    @Test func olderVaultsStillOpenAndTheChoiceIsKept() throws {
        let old = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1}"#.utf8))
        #expect(old.voice == .automatic)
        var vault = Vault.fresh
        vault.voice = VoiceSettings(identifier: "gb.serena", markCorner: .bottomLeading)
        let reopened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(reopened.voice.identifier == "gb.serena")
        #expect(reopened.voice.markCorner == .bottomLeading)
    }
}

@Suite("Speech pacing")
struct SpeechPacingTests {
    @Test func splitsAtSentencesAndLines() {
        let text = "Swimming is at 5.30 on Tuesday. Ella has a party, e.g. at the hall!\nAnything else?"
        let sentences = SpeechPacing.sentences(in: text)
        #expect(sentences.map(\.text) == [
            "Swimming is at 5.30 on Tuesday.",
            "Ella has a party, e.g. at the hall!",
            "Anything else?"
        ])
        #expect(sentences.map(\.pauseAfter) == [SpeechPacing.sentencePause, SpeechPacing.paragraphPause, SpeechPacing.endPause])
    }

    @Test func dropsBlankLinesAndBullets() {
        let sentences = SpeechPacing.sentences(in: "Today:\n\n- \n- Swimming\n")
        #expect(sentences.map(\.text) == ["Today:", "- Swimming"])
    }

    @Test func nothingToSay() {
        #expect(SpeechPacing.sentences(in: "  \n ").isEmpty)
    }

    @Test func loudnessMapsToTheEmber() {
        #expect(SpeechPacing.level(rms: 0) == 0)
        #expect(SpeechPacing.level(rms: 0.001) == 0)
        #expect(SpeechPacing.level(rms: 1) == 1)
        #expect(abs(SpeechPacing.level(rms: pow(10, -23.5 / 20)) - 0.5) < 0.001)
        #expect(SpeechPacing.level(rms: 0.25) > SpeechPacing.level(rms: 0.05))
    }
}

@Suite("Speaking mark placement")
struct MarkPlacementTests {
    // An iPhone-sized safe area: 393 by 759, clear of a 96pt navigation bar and 120pt of tab bar and Ask field.
    let layout = MarkLayout(width: 393, height: 759, clearTop: 96, clearBottom: 120)

    @Test func restsTwelvePointsInAndClearOfTheBars() {
        #expect(layout.centre(of: .topTrailing) == MarkPoint(x: 393 - 12 - 42, y: 96 + 12 + 54))
        #expect(layout.centre(of: .bottomLeading) == MarkPoint(x: 12 + 42, y: 759 - 120 - 12 - 54))
    }

    @Test func snapsToTheNearestCorner() {
        #expect(layout.nearestCorner(to: MarkPoint(x: 300, y: 200)) == .topTrailing)
        #expect(layout.nearestCorner(to: MarkPoint(x: 40, y: 150)) == .topLeading)
        #expect(layout.nearestCorner(to: MarkPoint(x: 100, y: 600)) == .bottomLeading)
        #expect(layout.nearestCorner(to: MarkPoint(x: 380, y: 740)) == .bottomTrailing)
        // Flung past the edge: still the nearest corner.
        #expect(layout.nearestCorner(to: MarkPoint(x: 900, y: -300)) == .topTrailing)
    }

    @Test func everyCornerSnapsToItself() {
        for corner in MarkCorner.allCases {
            #expect(layout.nearestCorner(to: layout.centre(of: corner)) == corner)
        }
    }

    @Test func aShortWindowKeepsBottomBelowTop() {
        let short = MarkLayout(width: 300, height: 200, clearTop: 96, clearBottom: 120)
        #expect(short.centre(of: .bottomLeading).y == short.centre(of: .topLeading).y)
    }

    @Test func theTabSitsOnTheEdge() {
        #expect(layout.tabCentre(of: .topTrailing) == MarkPoint(x: 393 - 13, y: layout.centre(of: .topTrailing).y))
        #expect(layout.tabCentre(of: .bottomLeading).x == 13)
    }
}
