import Foundation

// Standalone checks for the routing logic. Run with local/test.sh (no Xcode needed).

var failures = 0
func check(_ condition: Bool, _ name: String) {
    if !condition {
        failures += 1
        print("FAIL: \(name)")
    }
}

// MARK: Fast path — short, clean dictations skip the cleanup model

for text in ["Check downloads.", "Yo, that is nice.", "Is this working right now?", "Did you just answer my question?"] {
    check(EnhancementFastPath.canSkipModel(text), "skips model: \(text)")
}

let needsModel: [(String, String)] = [
    ("no end punctuation", "Check downloads"),
    ("no capital", "check downloads."),
    ("filler", "Um, check the downloads."),
    ("self-correction", "Send it Friday, no wait, Thursday."),
    ("maths", "E squared plus five squared."),
    ("Greek letter", "What is epsilon again?"),
    ("spoken punctuation", "Dear Sam new paragraph see you soon."),
    ("possible list", "Buy milk, eggs, bread and butter."),
    ("repeated word", "We are so so behind."),
    ("code cue", "Rename the variable to learning rate."),
    ("too long", "This sentence is clean but it keeps going well past the limit of fourteen words in total."),
    ("empty", "   "),
]
for (why, text) in needsModel {
    check(!EnhancementFastPath.canSkipModel(text), "goes to model (\(why)): \(text)")
}

print(failures == 0 ? "All routing checks passed." : "\(failures) routing check(s) failed.")
exit(failures == 0 ? 0 : 1)
