import Foundation

/// A tiny XML DOM used for OPF, NCX, FB2 metadata and DOCX properties.
public final class XMLNode {
    public enum Content {
        case text(String)
        case node(XMLNode)
    }

    public let name: String
    public var attributes: [String: String]
    public var children: [XMLNode] = []
    public private(set) var content: [Content] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func appendText(_ value: String) {
        if case .text(let existing)? = content.last {
            content[content.count - 1] = .text(existing + value)
        } else {
            content.append(.text(value))
        }
    }

    func appendChild(_ node: XMLNode) {
        children.append(node)
        content.append(.node(node))
    }

    /// Direct text children, without descendant text.
    public var text: String {
        content.reduce(into: "") { partial, item in
            if case .text(let value) = item { partial += value }
        }
    }

    public var localName: String {
        name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
    }

    public func attr(_ key: String) -> String? {
        if let direct = attributes[key] { return direct }
        let wanted = key.lowercased()
        if let exact = attributes.first(where: { $0.key.lowercased() == wanted })?.value { return exact }
        return attributes.first(where: { ($0.key.split(separator: ":").last.map(String.init)?.lowercased() ?? "") == wanted })?.value
    }

    public func children(named name: String) -> [XMLNode] {
        let wanted = name.lowercased()
        return children.filter { $0.localName == wanted }
    }

    public func descendants(named name: String? = nil) -> [XMLNode] {
        let wanted = name?.lowercased()
        var result: [XMLNode] = []
        func visit(_ node: XMLNode) {
            for child in node.children {
                if wanted == nil || child.localName == wanted { result.append(child) }
                visit(child)
            }
        }
        visit(self)
        return result
    }

    public func firstDescendant(named name: String) -> XMLNode? {
        descendants(named: name).first
    }

    /// Concatenates direct text and descendant text in document order.
    public var allText: String {
        readableText
    }

    /// Concatenates text and children in true document order. XMLParser's SAX
    /// callbacks allow us to preserve the interleaving with a separate builder.
    public var readableText: String {
        var result = ""
        for item in content {
            switch item {
            case .text(let value): result += value
            case .node(let node): result += node.readableText
            }
        }
        return result
    }
}

public final class XMLTreeParser: NSObject, XMLParserDelegate {
    private var root: XMLNode?
    private var stack: [XMLNode] = []
    private var stopAfterClosingLocalName: String?
    public private(set) var parseError: Error?

    public static func parse(data: Data, stopAfterClosing localName: String? = nil) -> XMLNode? {
        let delegate = XMLTreeParser()
        delegate.stopAfterClosingLocalName = localName?.lowercased()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        let completed = parser.parse()
        if !completed, delegate.root == nil {
            delegate.parseError = parser.parserError
        }
        return delegate.root
    }

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let node = XMLNode(name: elementName, attributes: attributeDict)
        if let parent = stack.last {
            parent.appendChild(node)
        } else {
            root = node
        }
        stack.append(node)
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.appendText(string)
    }

    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        // XMLParser's foundCDATA hands over raw bytes; they are already decoded
        // by the parser before delivery as characters in most cases. CDATA is
        // rare in metadata, so decode leniently here.
        if let s = String(data: CDATABlock, encoding: .utf8) {
            stack.last?.appendText(s)
        }
    }

    public func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let ended = stack.popLast()
        if let stop = stopAfterClosingLocalName, let ended = ended, ended.localName == stop {
            parser.abortParsing()
        }
    }
}

extension XMLNode {
    public convenience init(parsing data: Data) throws {
        guard let node = XMLTreeParser.parse(data: data) else {
            throw BookError.corrupted("XML 内容无法解析。")
        }
        self.init(name: node.name, attributes: node.attributes)
        self.children = node.children
        self.content = node.content
    }
}
