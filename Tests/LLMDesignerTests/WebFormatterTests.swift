import Testing
@testable import LLMDesigner

@Suite("CSS und JavaScript formatieren")
struct WebFormatterTests {
    @Test func aByteOrderMarkGoes() {
        for (code, language) in [("<!DOCTYPE html>\n<p>a</p>", CodeLanguage.html), ("a {\n  b: c;\n}", .css), ("let a = 1;", .javascript)] {
            #expect(CodeFormatter.format("\u{FEFF}" + code, language: language) == CodeFormatter.format(code, language: language))
        }
    }

    @Test func css() {
        #expect(CSSFormatter.format("h1,h2:is(a,b){color:red;margin:0 auto}/* x */\n\n\n.a::before{content:\"a;b}\"}@media (max-width:600px){body{margin:1rem}}.leer{}") == """
        h1,
        h2:is(a,b) {
          color: red;
          margin: 0 auto
        } /* x */

        .a::before {
          content: "a;b}"
        }
        @media (max-width:600px) {
          body {
            margin: 1rem
          }
        }
        .leer {}
        """)
        // The address of a picture holds a semicolon, and a list in a value keeps its breaks.
        #expect(CSSFormatter.format("a{background:url(data:image/png;base64,AAA=)}") == "a {\n  background: url(data:image/png;base64,AAA=)\n}")
        #expect(CSSFormatter.format("a{font-family:\"A\",\nserif;}\n") == "a {\n  font-family: \"A\",\n    serif;\n}\n")
        #expect(CSSFormatter.format("{{ farbe }}{a:b}") == "{{ farbe }}{a:b}")
    }

    @Test func statementsGetTheirLines() {
        #expect(JavaScriptFormatter.format("const a=1;function f(x,y){if(x>y){return x*2}\nelse{return -y}}\n") == """
        const a = 1;
        function f(x, y) {
          if (x > y) {
            return x * 2
          } else {
            return -y
          }
        }

        """)
        #expect(JavaScriptFormatter.format("switch(k){case 1:a();break;default:b()}") == "switch (k) {\n  case 1:\n    a();\n    break;\n  default:\n    b()\n}")
        #expect(JavaScriptFormatter.format("for(let i=0;i<3;i++)f(i)") == "for (let i = 0; i < 3; i++) f(i)")
        #expect(JavaScriptFormatter.format("a.on('x',e=>{e.stop();go()})") == "a.on('x', e => {\n  e.stop();\n  go()\n})")
    }

    /// JavaScript ends statements at line breaks: one before a bracket or behind `return` must stay where it is.
    @Test func lineBreaksKeepTheirMeaning() {
        #expect(JavaScriptFormatter.format("return\nx") == "return\nx")
        #expect(JavaScriptFormatter.format("let a=b\n++c") == "let a = b\n++c")
        #expect(JavaScriptFormatter.format("list\n  .map(f)\n  .filter(g)") == "list\n  .map(f)\n  .filter(g)")
    }

    @Test func stringsTemplatesAndExpressionsStayAsTheyAre() {
        for code in ["const a = /[/{]+'/g.test(b);", "const t = `a  ${x  ?  `i${1}` : \"}\"}  \n  b`;", "const s = 'a  {  b';", "const n = 1e-9 + 0xE-1 + .5;", "const q = a / b / c;", "const r = - -x + +y;"] {
            #expect(CodeFormatter.withoutSpace(JavaScriptFormatter.format(code)) == CodeFormatter.withoutSpace(code))
        }
        #expect(JavaScriptFormatter.format("const a=/[/{]+'/g.test(b)") == "const a = /[/{]+'/g.test(b)")
        #expect(JavaScriptFormatter.format("const t=`a  ${x  ?  1:2}  \n  b`") == "const t = `a  ${x  ?  1:2}  \n  b`")
        #expect(JavaScriptFormatter.format("x= - -y") == "x = - -y")
    }

    /// What can't be read to its end comes back untouched.
    @Test func brokenCodeStays() {
        for code in ["if(a){b()", "a='offen", "f(a]]", "`offen ${a", "/* offen", "{% if x %}a=1{% endif %}", "<!--\na=1\n//-->", ""] {
            #expect(JavaScriptFormatter.format(code) == code)
        }
    }

    @Test func formattingTwiceChangesNothing() {
        let code = """
        // Spiel
        class Ball extends Ding{#r=2;constructor(x){super(x);this.x=x}static from(o){return new Ball(o.x)}*items(){yield*this.list}get size(){return this.#r*2}}
        const opts={eins:'erste Zeichenkette',zwei:'zweite Zeichenkette',drei:'dritte Zeichenkette',vier:[1,2]};
        async function f(){const{a,b}=await g();try{x()}catch(e){y()}finally{z()}return{a,b}}
        do{i++}while(i<5)
        label:for(const x of xs){continue label}
        """
        let once = JavaScriptFormatter.format(code)
        #expect(once != code)
        #expect(JavaScriptFormatter.format(once) == once)
        #expect(CodeFormatter.withoutSpace(once) == CodeFormatter.withoutSpace(code))
        let css = CSSFormatter.format("a,b{c:d}\n@media print{a{b:c}}")
        #expect(CSSFormatter.format(css) == css)
    }

    @Test func scriptsInAPageGetTheSameLayout() {
        #expect(HTMLFormatter.format("<body><script>\nlet a=1;if(a){b()}\nc()</script></body>").contains("    if (a) {\n      b()\n    }"))
    }

    @Test func languagesAndColours() {
        #expect(CodeLanguage(fence: "css") == .css)
        #expect(CodeLanguage(fence: "js") == .javascript)
        #expect(!CodeHighlighter.tokens(in: "a { color: red; }", language: .css).isEmpty)
        #expect(CodeHighlighter.tokens(in: "const a = 'x'; // y", language: .javascript).contains { $0.kind == .comment })
        #expect(CodeIndentation.nextIndent(after: "  a {", language: .css) == "    ")
        #expect(CodeIndentation.nextIndent(after: "  case 1:", language: .javascript) == "    ")
    }
}
