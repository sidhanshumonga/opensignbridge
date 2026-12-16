import Foundation
import Testing
@testable import OSBCore

@Suite struct SentenceTests {
    let open = SignedWord(gloss: "OPEN", meaning: "open")
    let calc = SignedWord(gloss: "CALCULATOR", meaning: "calculator")

    @Test func literalReadingUsesMeaningsAndFallsBackToGloss() {
        #expect(GlossText.literal([open, calc]) == "Open calculator.")
        #expect(GlossText.literal([SignedWord(gloss: "SCROLL-DOWN", meaning: "")]) == "Scroll down.")
        #expect(GlossText.literal([SignedWord(gloss: "WHAT", meaning: "what?")]) == "What.")
        #expect(GlossText.literal([]) == "")
    }

    @Test func appendBuildsOneSentenceAndKeepsItsID() {
        let gate = ConfirmationGate()
        let a = gate.append(open, now: 0)
        let b = gate.append(calc, now: 1)
        #expect(a.id == b.id)
        #expect(b.label == "OPEN CALCULATOR")
        #expect(b.text == "Open calculator.")
        #expect(gate.confirm()?.text == "Open calculator.")
        #expect(gate.pending == nil)
    }

    @Test func deleteLastRemovesOneSignAndEmptiesToNothing() {
        let gate = ConfirmationGate()
        gate.append(open, now: 0)
        gate.append(calc, now: 1)
        #expect(gate.deleteLast(now: 2)?.text == "Open.")
        #expect(gate.deleteLast(now: 3) == nil)
        #expect(gate.pending == nil)
    }

    @Test func autoSendCountdownRestartsWithEachSign() {
        let gate = ConfirmationGate(policy: .autoSend(delay: 3))
        gate.append(open, now: 0)
        let p = gate.append(calc, now: 2)
        #expect(p.deadline == 5)
        #expect(gate.tick(now: 4) == nil)
        #expect(gate.tick(now: 5)?.text == "Open calculator.")
    }

    @Test func staleRewriteIsDropped() {
        let gate = ConfirmationGate()
        let p = gate.append(open, now: 0)
        let signsAtRequest = p.signs
        gate.append(calc, now: 1) // signer kept going while the rewrite was running
        #expect(gate.revise(id: p.id, signs: signsAtRequest, text: "Open it.") == nil)
        #expect(gate.pending?.text == "Open calculator.")

        let current = gate.pending!
        let revised = gate.revise(id: current.id, signs: current.signs, text: "Open the Calculator app.")
        #expect(revised?.text == "Open the Calculator app.")
        #expect(revised?.rewritten == true)
        // Adding a sign after a rewrite goes back to the literal reading until rewritten again.
        #expect(gate.append(open, now: 2).rewritten == false)
    }

    @Test func rewriteCheckRejectsChatter() {
        let signs = [open, calc]
        #expect(GlossRewriteCheck.accept("Open the Calculator app", for: signs) == "Open the Calculator app.")
        #expect(GlossRewriteCheck.accept("\"Open Calculator.\"", for: signs) == "Open Calculator.")
        #expect(GlossRewriteCheck.accept("Sure!\nOpen Calculator.", for: signs) == nil)
        #expect(GlossRewriteCheck.accept("I'm sorry, I can't help with that.", for: signs) == nil)
        #expect(GlossRewriteCheck.accept(String(repeating: "Open calculator and then ", count: 10), for: signs) == nil)
        #expect(GlossRewriteCheck.accept("   ", for: signs) == nil)
    }

    @Test func adoptingAPackKeepsExistingSamples() {
        var v = Vocabulary.starter
        v.entries[0].samples = [SignSample(frames: [])]
        let added = v.adopt(.asl)
        #expect(v.language == "ase")
        #expect(added > 30)
        #expect(v.entries[0].samples.count == 1)
        #expect(Set(v.entries.map(\.label)).count == v.entries.count) // no duplicate labels
        #expect(v.adopt(.asl) == 0)
    }

    @Test func aslPackIsWellFormed() {
        let pack = SignLanguagePack.asl
        let labels = pack.entries.map(\.label)
        #expect(Set(labels).count == labels.count)
        #expect(labels.contains(VocabularyEntry.deleteLastLabel))
        for e in pack.entries where !e.isControl {
            #expect(!e.prompt.isEmpty, "\(e.label) has no meaning")
            #expect(e.label == e.label.uppercased())
        }
        #expect(pack.lookup("OPEN")?.absoluteString == "https://www.signingsavvy.com/search/open")
    }

    @Test func oldReplaySettingsWithoutComposeStillDecode() throws {
        let json = #"{"mode":"presence","policy":{"confirm":{}},"zone":{"minY":0.2,"maxY":1}}"#
        let s = try JSONDecoder().decode(ReplaySettings.self, from: Data(json.utf8))
        #expect(s.compose == nil)
    }
}
