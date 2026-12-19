import AppKit
import Testing
@testable import LLMDesigner

@Suite("HTML und Markdown formatieren")
struct MarkupFormatterTests {
    private static let page = """
    <!DOCTYPE html><html lang="de"><head><meta charset="utf-8"><title>Seite</title><style>body{margin:0;color:#333}a:hover{color:red}@media (max-width:600px){body{margin:1rem}}</style></head>
    <body><h1>Titel</h1><p>Ein <b>fetter</b> Text, <a href="#x">Link</a>.</p><ul><li>Eins</li><li>Zwei<ul><li>Innen</li></ul></li></ul><img src="a.png"><script>
    function f(a) {
    if (a) {
    return `x
      y`;
    }
    }
    </script></body></html>
    """

    @Test func htmlPage() {
        #expect(HTMLFormatter.format(Self.page) == """
        <!DOCTYPE html>
        <html lang="de">
          <head>
            <meta charset="utf-8">
            <title>Seite</title>
            <style>
              body {
                margin: 0;
                color: #333
              }
              a:hover {
                color: red
              }
              @media (max-width:600px) {
                body {
                  margin: 1rem
                }
              }
            </style>
          </head>
          <body>
            <h1>Titel</h1>
            <p>Ein <b>fetter</b> Text, <a href="#x">Link</a>.</p>
            <ul>
              <li>Eins</li>
              <li>
                Zwei
                <ul>
                  <li>Innen</li>
                </ul>
              </li>
            </ul>
            <img src="a.png">
            <script>
              function f(a) {
                if (a) {
                  return `x
          y`;
                }
              }
            </script>
          </body>
        </html>
        """)
    }

    /// White space between elements of the text shows in the browser: none is added, none is lost.
    @Test func htmlKeepsTheGapsOfText() {
        #expect(HTMLFormatter.format("<div><b>a</b><i>b</i> <u>c</u>, d</div>") == "<div><b>a</b><i>b</i> <u>c</u>, d</div>")
        #expect(HTMLFormatter.format("<p>Größe:<select><option>1</option></select></p>") == "<p>Größe:<select><option>1</option></select></p>")
        #expect(HTMLFormatter.format("<p>a&nbsp;b\u{A0}c</p>") == "<p>a&nbsp;b\u{A0}c</p>")
    }

    @Test func htmlLeavesPreAndTextareaAlone() {
        let code = "<div><pre>\n a\n   b  \n</pre><textarea>  x\n y</textarea></div>"
        let result = HTMLFormatter.format(code)
        #expect(result.contains("<pre>\n a\n   b  \n</pre>"))
        #expect(result.contains("<textarea>  x\n y</textarea>"))
    }

    @Test func htmlForgivesMissingAndSurplusEndTags() {
        #expect(HTMLFormatter.format("<ul><li>a<li>b</ul></div>") == "<ul>\n  <li>a\n  <li>b\n</ul>\n</div>")
        for broken in ["<div", "<div class=\"a", "a < b && c > d", "<!-- offen", "<script>if (a < b) {", "<style>a{", "</", "<>", ""] {
            #expect(CodeFormatter.withoutSpace(HTMLFormatter.format(broken)) == CodeFormatter.withoutSpace(broken))
        }
    }

    @Test func htmlAttributesOverSeveralLines() {
        #expect(HTMLFormatter.format("<input\n   type=\"text\"\n  name=\"a b\"\n>") == "<input type=\"text\" name=\"a b\">")
    }

    @Test func formattingTwiceChangesNothing() {
        let once = HTMLFormatter.format(Self.page)
        #expect(HTMLFormatter.format(once) == once)
        let markdown = MarkdownFormatter.format(Self.messyMarkdown)
        #expect(MarkdownFormatter.format(markdown) == markdown)
    }

    private static let messyMarkdown = """
    #   Titel ##
    Text mit Umbruch\u{20}\u{20}
    und Ende   
    * eins
        * innen
          weiter
    * zwei



    1. a
      - b
    | Name | Wert |
    |---|--:|
    | Äpfel | 3 |
    ```python
    def f():
      return 1
    ```
    Schluss
    """

    @Test func markdownBlocks() {
        #expect(MarkdownFormatter.format(Self.messyMarkdown) == """
        # Titel ##

        Text mit Umbruch\u{20}\u{20}
        und Ende

        * eins
          * innen
            weiter
        * zwei

        1. a
           - b

        | Name  | Wert |
        | ----- | ---: |
        | Äpfel |    3 |

        ```python
        def f():
            return 1
        ```

        Schluss
        """)
    }

    @Test func markdownTable() {
        let lines = MarkdownFormatter.format("|Name|Wert|\n|:--|--:|\n|Äpfel|3|").components(separatedBy: "\n")
        #expect(lines == ["| Name  | Wert |", "| :---- | ---: |", "| Äpfel |    3 |"])
        // An escaped pipe belongs to its cell.
        #expect(MarkdownFormatter.format("|a \\| b|c|\n|-|-|") == "| a \\| b | c   |\n| ------ | --- |")
    }

    @Test func markdownKeepsWhatItsSpacesMean() {
        for code in ["---\ntitle:   x\n---\n\nText", "Absatz\n\n    code   mit\n      Einzug", "$$\n  a  =  b\n$$", "<div>\n   <b>x</b>\n</div>",
                     "- a\n\n      code\n        tiefer", "- a\n\n---\n\nb", "Titel\n===\n\nText", "````md\n```\n  x\n```\n````"] {
            #expect(MarkdownFormatter.format(code) == code)
        }
        #expect(MarkdownFormatter.format("- a\n---").hasSuffix("\n---"))
    }

    @Test func pythonMovesContinuationsAlong() {
        #expect(CodeFormatter.python("def f():\n  x = g(\n    1,\n  )\n  if a and \\\n     b:\n    return x")
            == "def f():\n    x = g(\n      1,\n    )\n    if a and \\\n       b:\n        return x")
        let session = ">>> for i in x:\n...   print(i)\n  a  b"
        #expect(CodeFormatter.python(session) == session)
    }

    @Test func readableLeavesSQLAlone() {
        #expect(CodeFormatter.readable("select a from t", language: .sql) == "select a from t")
        #expect(CodeFormatter.readable("if a:\n  b", language: .python) == "if a:\n    b")
    }
}

@Suite("HTML und Markdown einfärben")
struct MarkupHighlighterTests {
    private func tokens(_ code: String, _ language: CodeLanguage) -> [(text: String, kind: CodeTokenKind)] {
        CodeHighlighter.tokens(in: code, language: language).map { ((code as NSString).substring(with: $0.range), $0.kind) }
    }

    private func kind(_ text: String, in list: [(text: String, kind: CodeTokenKind)]) -> CodeTokenKind? { list.first { $0.text == text }?.kind }

    @Test func htmlWithStyleAndScript() {
        let list = tokens("""
        <!DOCTYPE html><!-- Hinweis --><a class="x" href='y' disabled>Tom &amp; du</a>
        <style>.karte { color: #fff; width: calc(1px) }</style>
        <script>const a = /"/.test(b); // Ende
        let s = `x ${f("}")} y`; return 1</script><p>
        """, .html)
        #expect(kind("<!DOCTYPE html>", in: list) == .decorator)
        #expect(kind("<!-- Hinweis -->", in: list) == .comment)
        #expect(kind("a", in: list) == .type)
        #expect(kind("class", in: list) == .constant)
        #expect(kind("\"x\"", in: list) == .string)
        #expect(kind("&amp;", in: list) == .constant)
        #expect(kind(".karte", in: list) == .type)
        #expect(kind("color", in: list) == .constant)
        #expect(kind("#fff", in: list) == .number)
        #expect(kind("calc", in: list) == .function)
        #expect(kind("const", in: list) == .keyword)
        #expect(kind("/\"/", in: list) == .string)
        #expect(kind("// Ende", in: list) == .comment)
        #expect(kind("`x ${f(\"}\")} y`", in: list) == .string)
        #expect(kind("p", in: list) == .type)
    }

    @Test func markdown() {
        let list = tokens("# Titel\n- [x] **fett** und `code` [Link](https://a.de)\n> Zitat\n```python\ndef f(): pass\n```\nsnake_case_name", .markdown)
        #expect(kind("# Titel", in: list) == .constant)
        #expect(kind("-", in: list) == .keyword)
        #expect(kind("[x]", in: list) == .number)
        #expect(kind("**fett**", in: list) == .builtin)
        #expect(kind("`code`", in: list) == .string)
        #expect(kind("[Link]", in: list) == .function)
        #expect(kind(">", in: list) == .type)
        #expect(kind("```python", in: list) == .decorator)
        #expect(kind("def", in: list) == .keyword)
        #expect(!list.contains { $0.text.contains("case") })
    }

    /// While the model writes, every beginning of the code is coloured: the tokens stay in order and inside the text.
    @Test func everyBeginningIsFine() {
        let html = "<!-- ä --><div a=\"1\" b>x &lt; 😀<style>a{b:url('c')}/* d */</style><script>`${a}`/b/ 'c\\'</script></div>"
        let markdown = "# a\n- [ ] **b** `c` [d](e) <b>f</b> \\\n```html\n<p>\n```\n~~g~~ _h_ <https://i.de>"
        for (code, language) in [(html, CodeLanguage.html), (markdown, .markdown)] {
            let units = Array(code.utf16)
            for length in 0...units.count {
                let text = String(decoding: units[..<length], as: UTF16.self)
                var position = 0
                for token in CodeHighlighter.tokens(in: text, language: language) {
                    #expect(token.range.location >= position && NSMaxRange(token.range) <= text.utf16.count)
                    position = NSMaxRange(token.range)
                }
                _ = CodeFormatter.format(text, language: language)
            }
        }
    }

    @Test func languages() {
        #expect(CodeLanguage(fence: "HTML") == .html)
        #expect(CodeLanguage(fence: "md") == .markdown)
        #expect(CodeLanguage.detect("<!doctype html>\n<p>") == .html)
        #expect(CodeLanguage.detect("<div class=\"a\">x</div>") == .html)
        #expect(CodeLanguage.detect("<T>(x: T)") == nil)
        #expect(CodeLanguage.detect("## Titel\n\n**fett**") == .markdown)
        #expect(CodeLanguage.detect("## Kommentar\n- a: 1\n- b: 2") == nil)
        #expect(CodeSnippet.snippets(in: "```html\n<p>x</p>\n```\n\n```python\nx = 1\n```").map(\.language) == [.python])
    }

    /// A growing block ends up with the same colours as one that is shown at once.
    @Test @MainActor func growingCodeKeepsItsColours() {
        let code = "x = 1\ns = \"\"\"a\nb\"\"\"\ndef f(): # c\n    return None"
        let plain: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(Theme.textPrimary)]
        let grown = NSTextStorage(), whole = NSTextStorage(string: code, attributes: plain)
        var tokens: [CodeToken] = []
        for length in 1...code.count {
            grown.append(NSAttributedString(string: String(Array(code)[length - 1]), attributes: plain))
            let new = CodeHighlighter.tokens(in: String(code.prefix(length)), language: .python)
            ChatCodeView.recolour(grown, from: tokens, to: new)
            tokens = new
        }
        ChatCodeView.recolour(whole, from: [], to: tokens)
        for position in 0..<whole.length {
            let a = grown.attribute(.foregroundColor, at: position, effectiveRange: nil) as? NSColor
            let b = whole.attribute(.foregroundColor, at: position, effectiveRange: nil) as? NSColor
            #expect(a == b)
        }
    }
}
