import Foundation
import SwiftParser
import SwiftSyntax

struct Violation: Encodable {
    let line: Int
    let rule: String
    let message: String
}

final class RuleVisitor: SyntaxVisitor {
    let converter: SourceLocationConverter
    let isGlassFile: Bool
    var violations: [Violation] = []

    init(converter: SourceLocationConverter, isGlassFile: Bool) {
        self.converter = converter
        self.isGlassFile = isGlassFile
        super.init(viewMode: .sourceAccurate)
    }

    private func record(_ node: some SyntaxProtocol, rule: String, message: String) {
        let loc = converter.location(for: node.positionAfterSkippingLeadingTrivia)
        violations.append(Violation(line: loc.line, rule: rule, message: message))
    }

    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        let name = node.declName.baseName.text
        let anchor: any SyntaxProtocol = node.declName
        if !isGlassFile {
            if name == "glassEffect" || name == "glassEffectID" || name == "tabBarMinimizeBehavior" || name == "tabViewBottomAccessory" {
                record(anchor, rule: "glass-encapsulation", message: "use GxuDesign glass wrappers instead of .\(name)")
            }
            if name == "glass", let call = node.parent?.parent?.as(FunctionCallExprSyntax.self),
               call.calledExpression.trimmedDescription.hasSuffix("buttonStyle") {
                record(anchor, rule: "glass-encapsulation", message: "use GxuDesign GlassButton instead of .buttonStyle(.glass)")
            }
        }
        if name == "toolbarBackground" {
            record(anchor, rule: "no-toolbar-background", message: "preserve system toolbar background instead of .toolbarBackground")
        }
        if name == "foregroundColor" {
            record(anchor, rule: "modern-swiftui", message: "use .foregroundStyle instead of deprecated .foregroundColor")
        }
        if name == "cornerRadius" {
            record(anchor, rule: "modern-swiftui", message: "use .clipShape(.rect(cornerRadius:)) instead of deprecated .cornerRadius")
        }
        if name == "main", node.base?.trimmedDescription == "UIScreen" {
            record(anchor, rule: "modern-swiftui", message: "avoid UIScreen.main; read container geometry or environment")
        }
        return .visitChildren
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        let name = node.baseName.text
        if !isGlassFile && name == "GlassEffectContainer" {
            record(node, rule: "glass-encapsulation", message: "use GxuDesign GlassGroup instead of GlassEffectContainer")
        }
        if name == "NavigationView" {
            record(node, rule: "modern-swiftui", message: "use NavigationStack or NavigationSplitView instead of NavigationView")
        }
        if name == "print", node.parent?.is(FunctionCallExprSyntax.self) == true {
            record(node, rule: "no-bare-print", message: "avoid bare print(); use ErrorLog or structured logging")
        }
        return .visitChildren
    }

    override func visit(_ node: IdentifierTypeSyntax) -> SyntaxVisitorContinueKind {
        let name = node.name.text
        if name == "ObservableObject" || name == "NavigationView" {
            record(node, rule: "modern-swiftui", message: "avoid legacy \(name); use @Observable or NavigationStack")
        }
        if !isGlassFile && name == "GlassEffectContainer" {
            record(node, rule: "glass-encapsulation", message: "use GxuDesign GlassGroup instead of GlassEffectContainer")
        }
        return .visitChildren
    }

    override func visit(_ node: AttributeSyntax) -> SyntaxVisitorContinueKind {
        let name = node.attributeName.trimmedDescription
        if name == "StateObject" || name == "ObservedObject" || name == "Published" {
            record(node, rule: "modern-swiftui", message: "use @Observable/@State instead of @\(name)")
        }
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if let member = node.calledExpression.as(MemberAccessExprSyntax.self),
           member.declName.baseName.text == "listRowInsets" {
            let text = node.arguments.trimmedDescription
            if text.range(of: #"(leading|trailing)\s*:\s*0\b"#, options: .regularExpression) != nil {
                record(member.declName, rule: "list-row-insets", message: "avoid zero horizontal listRowInsets; use section headers for edge alignment")
            }
        }
        if !isGlassFile, node.calledExpression.trimmedDescription == "GlassGroup" {
            let counter = GlassGroupCounter()
            counter.walk(node)
            if counter.glassButtons >= 2 && counter.glassIDs < counter.glassButtons {
                record(node.calledExpression, rule: "glass-group-id", message: "multi-button GlassGroup requires .gxuGlassID(_:in:) on each GlassButton for morphing")
            }
        }
        return .visitChildren
    }
}

final class GlassGroupCounter: SyntaxVisitor {
    var glassButtons = 0
    var glassIDs = 0

    init() { super.init(viewMode: .sourceAccurate) }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if node.calledExpression.trimmedDescription == "GlassButton" {
            glassButtons += 1
        }
        if let member = node.calledExpression.as(MemberAccessExprSyntax.self),
           member.declName.baseName.text == "gxuGlassID" {
            glassIDs += 1
        }
        return .visitChildren
    }
}

var results: [String: [Violation]] = [:]
for path in CommandLine.arguments.dropFirst() {
    let source = try String(contentsOfFile: path, encoding: .utf8)
    let tree = Parser.parse(source: source)
    let converter = SourceLocationConverter(fileName: path, tree: tree)
    let isGlassFile = path.hasSuffix("Packages/GxuDesign/Sources/GxuDesign/Glass.swift") || path == "Glass.swift"
    let visitor = RuleVisitor(converter: converter, isGlassFile: isGlassFile)
    visitor.walk(tree)
    if !visitor.violations.isEmpty {
        results[path] = visitor.violations
    }
}
print(String(decoding: try JSONEncoder().encode(results), as: UTF8.self))
