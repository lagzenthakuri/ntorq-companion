import Foundation

/// Nepali (Devanagari) road names to Latin letters, because the dashboard shows only A–Z.
///
/// Uses the system's transliteration, after marking each word's final consonant as having
/// no vowel (Nepali drops it in speech): "दरबार मार्ग" → "Darabar Marg", not "Darabara Marga".
public enum Latinize {

    public static func name(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { (0x0900...0x097F).contains($0.value) }) else { return text }
        let marked = text.split(separator: " ").map { word -> String in
            var u = Array(word.unicodeScalars)
            if let last = u.last, isConsonant(last) || (last.value == 0x093C && u.count > 1 && isConsonant(u[u.count - 2])) {
                u.append("\u{094D}")      // virama: no inherent vowel
            }
            var view = String.UnicodeScalarView()
            view.append(contentsOf: u)
            return String(view)
        }.joined(separator: " ")
        let latin = marked.applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false) ?? text
        return latin.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static func isConsonant(_ s: Unicode.Scalar) -> Bool {
        (0x0915...0x0939).contains(s.value) || (0x0958...0x095F).contains(s.value)
    }
}
