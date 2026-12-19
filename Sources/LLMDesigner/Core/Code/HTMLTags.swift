import Foundation

/// What the highlighter and the formatter know about HTML's elements.
enum HTMLTags {
    /// Elements without content and without an end tag.
    static let void: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
    ]

    /// Elements that stand on lines of their own: white space around them doesn't show in the browser.
    static let block: Set<String> = [
        "html", "head", "body", "title", "meta", "link", "base", "script", "style", "noscript", "template",
        "address", "article", "aside", "blockquote", "center", "dialog", "dd", "details", "summary", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr",
        "legend", "li", "main", "menu", "nav", "ol", "ul", "optgroup", "option", "p", "pre", "search", "section",
        "table", "caption", "colgroup", "col", "thead", "tbody", "tfoot", "tr", "td", "th", "source", "track", "param", "area",
    ]

    /// Elements that flow with the text: white space around them shows as a gap and is neither added nor taken away.
    static let inline: Set<String> = [
        "a", "abbr", "audio", "b", "bdi", "bdo", "br", "button", "canvas", "cite", "code", "data", "datalist", "del", "dfn",
        "em", "embed", "i", "iframe", "img", "input", "ins", "kbd", "label", "map", "mark", "meter", "object", "output",
        "picture", "progress", "q", "ruby", "s", "samp", "select", "small", "span", "strong", "sub", "sup", "svg", "textarea",
        "time", "u", "var", "video", "wbr",
    ]

    static let known = block.union(inline)

    /// Elements whose content is no HTML, or whose white space shows as it is.
    static let raw: Set<String> = ["script", "style", "pre", "textarea"]
}
