import Foundation
struct TextChunker {
    static func split(_ text: String, maxLen: Int = 400) -> [String] {
        let regex = try! NSRegularExpression(pattern: "[。！？!?\\n]+")
        let ns = text as NSString
        var last = 0, parts: [String] = []
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let r = NSRange(location: last, length: m.range.location + m.range.length - last)
            parts.append(ns.substring(with: r)); last = m.range.location + m.range.length
        }
        if last < ns.length { parts.append(ns.substring(from: last)) }
        var out: [String] = []; var buf = ""
        for p in parts.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).filter({ !$0.isEmpty }) {
            if (buf + p).count <= maxLen { buf += (buf.isEmpty ? "" : " ") + p }
            else { if !buf.isEmpty { out.append(buf); buf = "" }
                   if p.count <= maxLen { out.append(p) }
                   else { var s = p
                          while !s.isEmpty {
                             let end = s.index(s.startIndex, offsetBy: min(maxLen, s.count))
                             out.append(String(s[..<end])); s.removeFirst(min(maxLen, s.count))
                          }
                   }
            }
        }
        if !buf.isEmpty { out.append(buf) }
        return out
    }
}
