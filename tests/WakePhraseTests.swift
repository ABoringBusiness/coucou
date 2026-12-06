import Foundation

// MARK: - WakePhrase tests (pure functions, no concurrency)

@main
enum WakePhraseTests {

    static var failures = 0

    static func main() {
        // MARK: split — should match

        // Basic wake phrases (no command)
        checkMatch("ok apex",                WakePhrase.split("ok apex"),                cmd: "")
        checkMatch("OK APEX",                WakePhrase.split("OK APEX"),                cmd: "")
        checkMatch("okay apex",              WakePhrase.split("okay apex"),              cmd: "")
        checkMatch("hey aypex",              WakePhrase.split("hey aypex"),              cmd: "")
        checkMatch("ok a pex",               WakePhrase.split("ok a pex"),               cmd: "")
        checkMatch("hey apex",               WakePhrase.split("hey apex"),               cmd: "")
        checkMatch("Hey Apex",               WakePhrase.split("Hey Apex"),               cmd: "")
        checkMatch("HeyApex",                WakePhrase.split("HeyApex"),                cmd: "")

        // Command extracted from original text (casing/punctuation preserved)
        checkMatch("Okay, Apex, ajoute GitHub",
                   WakePhrase.split("Okay, Apex, ajoute GitHub"),               cmd: "ajoute GitHub")
        checkMatch("hey eyepex add github",
                   WakePhrase.split("hey eyepex add github"),                   cmd: "add github")
        checkMatch("hey apex ouvre figma",
                   WakePhrase.split("hey apex ouvre figma"),                    cmd: "ouvre figma")

        // Apostrophes, hyphens and accents preserved in command
        checkMatch("Hey Apex, mets l'album de Daft Punk",
                   WakePhrase.split("Hey Apex, mets l'album de Daft Punk"),     cmd: "mets l'album de Daft Punk")
        checkMatch("ok apex qu'est-ce que fait Claude ?",
                   WakePhrase.split("ok apex qu'est-ce que fait Claude ?"),     cmd: "qu'est-ce que fait Claude ?")

        // Wake anywhere in transcript (word-boundary search)
        checkMatch("euh hey apex mets de la musique",
                   WakePhrase.split("euh hey apex mets de la musique"),         cmd: "mets de la musique")
        checkMatch("la chanson dit hey apex",
                   WakePhrase.split("la chanson dit hey apex"),                 cmd: "")

        // LAST occurrence wins
        checkMatch("hey apex search ok apex play music",
                   WakePhrase.split("hey apex search ok apex play music"),      cmd: "play music")

        // Partial word-by-word delivery
        checkNoMatch("ok alone",             WakePhrase.split("ok"))
        checkMatch("hey apex partial",       WakePhrase.split("hey apex"),               cmd: "")
        checkMatch("hey apex with more",     WakePhrase.split("hey apex mets"),          cmd: "mets")

        // MARK: split — should NOT match
        checkNoMatch("standalone apex",      WakePhrase.split("apex"))
        checkNoMatch("standalone APEX",      WakePhrase.split("APEX"))
        checkNoMatch("legacy ok coucou",     WakePhrase.split("ok coucou"))
        checkNoMatch("legacy ok kuku",       WakePhrase.split("ok kuku"))
        checkNoMatch("ok google",            WakePhrase.split("ok google"))
        checkNoMatch("hey siri",             WakePhrase.split("hey siri"))
        checkNoMatch("okkkk apex",           WakePhrase.split("okkkk apex"))
        checkNoMatch("empty",                WakePhrase.split(""))

        // Summary
        if failures == 0 { print("\n\(total)/\(total) tests passed.") }
        else { print("\n\(failures) test(s) FAILED."); exit(1) }
    }

    static var total = 0

    static func checkMatch(_ label: String, _ r: WakePhrase.SplitResult, cmd: String) {
        total += 1
        if !r.matched {
            print("✗  \(label) — expected match, got no match"); failures += 1; return
        }
        if r.command != cmd {
            print("✗  \(label) — matched ✓ but command \"\(r.command)\" ≠ \"\(cmd)\""); failures += 1; return
        }
        print("✓  \(label)")
    }

    static func checkNoMatch(_ label: String, _ r: WakePhrase.SplitResult) {
        total += 1
        if r.matched { print("✗  \(label) — expected no match, got matched (cmd: \"\(r.command)\")"); failures += 1 }
        else         { print("✓  \(label)") }
    }
}
