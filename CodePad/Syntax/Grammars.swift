import Foundation

/// A highlighted range of text.
nonisolated struct Token: Equatable, Sendable {
    var location: Int
    var length: Int
    var type: TokenType

    var end: Int { location + length }
}

/// A grammar is an ordered list of rules compiled into a single alternation regex.
/// Scanning left-to-right with one alternation means a `//` inside a string is never
/// treated as a comment, and earlier rules win when several match at the same position.
/// Rule patterns must not contain capturing groups — use `(?:…)`.
nonisolated final class Grammar: @unchecked Sendable {
    let regex: NSRegularExpression
    let tokenTypes: [TokenType]

    init(_ rules: [(TokenType, String)]) {
        let pattern = rules.map { "(\($0.1))" }.joined(separator: "|")
        do {
            regex = try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        } catch {
            preconditionFailure("Invalid grammar pattern: \(error)")
        }
        precondition(regex.numberOfCaptureGroups == rules.count, "Grammar rules must not contain capturing groups")
        tokenTypes = rules.map(\.0)
    }

    func tokens(in string: String, range: NSRange? = nil) -> [Token] {
        let ns = string as NSString
        let scanRange = range ?? NSRange(location: 0, length: ns.length)
        var result: [Token] = []
        regex.enumerateMatches(in: string, options: [.withTransparentBounds], range: scanRange) { match, _, _ in
            guard let match, match.range.length > 0 else { return }
            for group in 1...tokenTypes.count where match.range(at: group).location != NSNotFound {
                result.append(Token(location: match.range.location, length: match.range.length, type: tokenTypes[group - 1]))
                break
            }
        }
        return result
    }
}

nonisolated enum Grammars {
    static func grammar(for language: Language) -> Grammar? {
        switch language {
        case .plainText: nil
        case .swift: swift
        case .javascript, .typescript: javascript
        case .python: python
        case .json: json
        case .html, .xml: markup
        case .css: css
        case .c, .cpp, .objectiveC: cFamily
        case .java, .kotlin: java
        case .go: go
        case .rust: rust
        case .shell: shell
        case .yaml: yaml
        case .markdown: markdown
        }
    }

    // MARK: Shared fragments

    static let lineCommentSlash = #"//.*$"#
    static let blockComment = #"/\*[\s\S]*?(?:\*/|\z)"#
    static let hashComment = #"(?:^|(?<=\s))#.*$"#
    static let doubleQuoted = #""(?:[^"\\\n]|\\.)*(?:"|$)"#
    static let singleQuoted = #"'(?:[^'\\\n]|\\.)*(?:'|$)"#
    static let charLiteral = #"'(?:[^'\\\n]|\\.)'"#
    static let number = #"\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)[a-zA-Z]*\b"#
    static let capitalizedType = #"\b[A-Z][A-Za-z0-9_]*\b"#
    static let functionCall = #"\b[a-zA-Z_][A-Za-z0-9_]*(?=\s*\()"#

    static func words(_ list: String) -> String {
        let alternatives = list.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
        return #"\b(?:"# + alternatives.joined(separator: "|") + #")\b"#
    }

    static func cLike(
        strings: [String],
        control: String,
        keywords: String,
        types: String = "",
        extra: [(TokenType, String)] = []
    ) -> Grammar {
        var rules: [(TokenType, String)] = [(.comment, lineCommentSlash), (.comment, blockComment)]
        rules += strings.map { (.string, $0) }
        rules += extra
        rules.append((.number, number))
        rules.append((.control, words(control)))
        rules.append((.keyword, words(keywords)))
        if !types.isEmpty { rules.append((.type, words(types))) }
        rules.append((.type, capitalizedType))
        rules.append((.function, functionCall))
        return Grammar(rules)
    }

    // MARK: Languages

    static let swift = cLike(
        strings: [#""""[\s\S]*?(?:"""|\z)"#, doubleQuoted],
        control: "if else guard switch case default for while repeat do return break continue fallthrough throw throws rethrows try catch defer in where await",
        keywords: "func let var class struct enum protocol extension import init deinit subscript typealias associatedtype static public private fileprivate internal open final override mutating nonmutating lazy weak unowned inout some any self Self super nil true false is as get set willSet didSet async actor nonisolated isolated convenience required indirect operator precedencegroup macro consuming borrowing package",
        types: "Int Int8 Int16 Int32 Int64 UInt UInt8 UInt16 UInt32 UInt64 Double Float Bool String Character Void Any AnyObject",
        extra: [(.attribute, #"@[A-Za-z_][A-Za-z0-9_]*"#), (.keyword, #"#[a-zA-Z]+\b"#)]
    )

    static let javascript = cLike(
        strings: [#"`(?:[^`\\]|\\[\s\S])*(?:`|\z)"#, doubleQuoted, singleQuoted],
        control: "if else switch case default for while do return break continue throw try catch finally await yield of in",
        keywords: "var let const function class extends new delete typeof instanceof void this super import export from as async static get set null undefined true false interface type enum implements namespace declare abstract readonly private public protected keyof infer is satisfies",
        types: "string number boolean any unknown never object symbol bigint Array Promise Map Set Record",
        extra: [(.attribute, #"@[A-Za-z_][A-Za-z0-9_]*"#)]
    )

    static let python = Grammar([
        (.comment, #"#.*$"#),
        (.string, #"\b[rRbBuUfF]{0,2}(?:"""[\s\S]*?(?:"""|\z)|'''[\s\S]*?(?:'''|\z))"#),
        (.string, #"\b[rRbBuUfF]{1,2}(?:"(?:[^"\\\n]|\\.)*(?:"|$)|'(?:[^'\\\n]|\\.)*(?:'|$))"#),
        (.string, #""""[\s\S]*?(?:"""|\z)|'''[\s\S]*?(?:'''|\z)"#),
        (.string, doubleQuoted),
        (.string, singleQuoted),
        (.attribute, #"@[A-Za-z_][A-Za-z0-9_.]*"#),
        (.number, number),
        (.control, words("if elif else for while try except finally with return yield break continue pass raise in not and or is await match case")),
        (.keyword, words("def class lambda import from as global nonlocal del assert async None True False self cls")),
        (.type, words("int float str bool list dict set tuple bytes object type")),
        (.type, capitalizedType),
        (.function, functionCall),
    ])

    static let json = Grammar([
        (.comment, lineCommentSlash),
        (.comment, blockComment),
        (.variable, #""(?:[^"\\\n]|\\.)*"(?=\s*:)"#),
        (.string, doubleQuoted),
        (.number, #"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#),
        (.keyword, words("true false null")),
    ])

    static let markup = Grammar([
        (.comment, #"<!--[\s\S]*?(?:-->|\z)"#),
        (.string, #"<!\[CDATA\[[\s\S]*?(?:\]\]>|\z)"#),
        (.keyword, #"<![A-Za-z][^>]*>?"#),
        (.keyword, #"<\?[\s\S]*?(?:\?>|\z)"#),
        (.tag, #"(?<=<)/?[A-Za-z][\w:.-]*"#),
        (.attribute, #"\b[A-Za-z_:@][\w:.-]*(?=\s*=)"#),
        (.string, #""[^"]*"|'[^']*'"#),
        (.markup, #"&#?[A-Za-z0-9]+;"#),
    ])

    static let css = Grammar([
        (.comment, blockComment),
        (.comment, lineCommentSlash),
        (.string, doubleQuoted),
        (.string, singleQuoted),
        (.control, #"@[\w-]+"#),
        (.variable, #"--[\w-]+|\$[\w-]+"#),
        (.number, #"#[0-9a-fA-F]{3,8}\b"#),
        (.number, #"-?\b\d+(?:\.\d+)?(?:px|em|rem|vh|vw|%|s|ms|deg|fr|pt|ch)?\b"#),
        (.variable, #"\b[a-zA-Z-]+(?=\s*:[^:{};]*;)"#),
        (.tag, #"\.[A-Za-z_][\w-]*|#[A-Za-z_][\w-]*"#),
        (.keyword, words("important inherit initial unset none auto")),
        (.function, #"\b[a-zA-Z-]+(?=\()"#),
    ])

    static let cFamily = cLike(
        strings: [doubleQuoted, charLiteral, #"@"(?:[^"\\\n]|\\.)*(?:"|$)"#],
        control: "if else switch case default for while do return break continue goto try catch throw",
        keywords: "auto const constexpr static extern volatile register inline struct union enum typedef sizeof class public private protected virtual override final namespace using template typename new delete this nullptr NULL true false friend operator explicit mutable noexcept decltype static_cast dynamic_cast reinterpret_cast const_cast YES NO nil self super id",
        types: "void int char short long float double signed unsigned bool size_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t BOOL",
        extra: [(.control, #"^\s*#\s*[a-zA-Z]+"#), (.keyword, #"@[A-Za-z]+"#)]
    )

    static let java = cLike(
        strings: [#""""[\s\S]*?(?:"""|\z)"#, doubleQuoted, charLiteral],
        control: "if else switch case default for while do return break continue throw throws try catch finally when",
        keywords: "class interface enum extends implements new this super import package public private protected static final abstract synchronized volatile transient native strictfp instanceof null true false var val fun object companion data sealed open override lateinit internal suspend inline is as in out by init record yield",
        types: "void int long short byte char float double boolean Unit Int Long Boolean String Any",
        extra: [(.attribute, #"@[A-Za-z_][A-Za-z0-9_.]*"#)]
    )

    static let go = cLike(
        strings: [#"`[^`]*(?:`|\z)"#, doubleQuoted, charLiteral],
        control: "if else switch case default for range return break continue goto fallthrough select defer go",
        keywords: "package import func var const type struct interface map chan nil true false iota",
        types: "int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 uintptr float32 float64 complex64 complex128 string bool byte rune error any"
    )

    static let rust = cLike(
        strings: [##"\bb?r#*"[\s\S]*?(?:"#*|\z)"##, doubleQuoted, charLiteral],
        control: "if else match for while loop return break continue in await",
        keywords: "fn let mut const static struct enum trait impl type mod use pub crate self Self super where as ref move unsafe extern dyn async true false",
        types: "i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str String Vec Option Result Box",
        extra: [(.attribute, #"#!?\[[^\]\n]*\]"#), (.function, #"\b[a-z_][a-z0-9_]*!"#), (.variable, #"'[a-z_]\w*\b"#)]
    )

    static let shell = Grammar([
        (.comment, hashComment),
        (.string, doubleQuoted),
        (.string, #"'[^']*(?:'|\z)"#),
        (.variable, #"\$\{[^}\n]*\}?|\$[A-Za-z_][A-Za-z0-9_]*|\$[0-9@#?*$!-]"#),
        (.number, #"\b\d+\b"#),
        (.control, words("if then else elif fi for while until do done case esac in return break continue exit select")),
        (.keyword, words("function local export readonly declare unset source alias true false")),
        (.function, #"^\s*[A-Za-z_][\w-]*(?=\s*\(\))"#),
    ])

    static let yaml = Grammar([
        (.comment, hashComment),
        (.keyword, #"^(?:---|\.\.\.)\s*$"#),
        (.tag, #"^[ \t]*(?:- +)*[^\s#:'"\-][^#:\n]*?(?=:(?:[ \t]|$))"#),
        (.string, doubleQuoted),
        (.string, #"'(?:[^'\n]|'')*(?:'|$)"#),
        (.variable, #"[&*][A-Za-z0-9_-]+"#),
        (.number, #"(?<=[\s:\-\[,])-?\d+(?:\.\d+)?(?=\s*(?:$|[,\]#]))"#),
        (.keyword, words("true false null yes no on off True False Null")),
    ])

    static let markdown = Grammar([
        (.string, #"^[ \t]*```[\s\S]*?(?:^[ \t]*```[ \t]*$|\z)"#),
        (.heading, #"^#{1,6}[ \t].*$"#),
        (.comment, #"^[ \t]*>.*$"#),
        (.comment, #"<!--[\s\S]*?(?:-->|\z)"#),
        (.string, #"`[^`\n]+`"#),
        (.keyword, #"\*\*[^*\n]+\*\*|__[^_\n]+__"#),
        (.control, #"(?<![*\w])\*[^*\n]+\*(?!\*)|(?<![_\w])_[^_\n]+_(?!_)"#),
        (.function, #"!?\[[^\]\n]*\]\([^)\n]*\)"#),
        (.number, #"^[ \t]*(?:[-*+]|\d+[.)])(?=[ \t])"#),
        (.keyword, #"^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*$"#),
    ])
}
