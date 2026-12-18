// SPDX-License-Identifier: Apache-2.0
import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

// MARK: - Option parsing

struct PrismsEmitFlags {
    var prisms: Bool
    var cases: Bool
    var match: Bool

    static var all: PrismsEmitFlags { PrismsEmitFlags(prisms: true, cases: true, match: true) }

    var emitsPrismStruct: Bool { prisms }
}

private func parseOptions(from node: AttributeSyntax) -> PrismsEmitFlags {
    guard
        let args = node.arguments?.as(LabeledExprListSyntax.self),
        let firstArg = args.first
    else {
        return .all
    }

    let names = collectOptionNames(from: firstArg.expression)

    if names.contains("all") || names.isEmpty {
        return .all
    }

    return PrismsEmitFlags(
        prisms: names.contains("prisms"),
        cases: names.contains("cases"),
        match: names.contains("match")
    )
}

private func collectOptionNames(from expr: ExprSyntax) -> Set<String> {
    if let array = expr.as(ArrayExprSyntax.self) {
        return Set(array.elements.compactMap { element in
            element.expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
        })
    }
    if let member = expr.as(MemberAccessExprSyntax.self) {
        return [member.declName.baseName.text]
    }
    return []
}

// MARK: - Case model

struct CaseInfo {
    let name: String
    let params: [ParamInfo]

    struct ParamInfo {
        let label: String?
        let type: String
    }

    var focusType: String {
        switch params.count {
        case 0:
            "Void"

        case 1:
            params[0].type

        default:
            "(\(params.map(\.type).joined(separator: ", ")))"
        }
    }

    private var bindings: String { (0..<params.count).map { "let v\($0)" }.joined(separator: ", ") }
    private var tuple: String { (0..<params.count).map { "v\($0)" }.joined(separator: ", ") }
    private var reviewArgs: String {
        params
            .enumerated()
            .map { i, p in "\(p.label.map { "\($0): " } ?? "")t.\(i)" }
            .joined(separator: ", ")
    }

    func previewBody(enumName: String) -> String {
        switch params.count {
        case 0:
            "(_ s: \(enumName)) in guard case .\(name) = s else { return nil }; return ()"

        case 1:
            "(_ s: \(enumName)) in guard case .\(name)(let a) = s else { return nil }; return a"

        default:
            "(_ s: \(enumName)) in guard case .\(name)(\(bindings)) = s else { return nil }; return (\(tuple))"
        }
    }

    func reviewExpr(enumName: String) -> String {
        switch params.count {
        case 0:
            "{ (_: Void) in \(enumName).\(name) }"

        case 1:
            "\(enumName).\(name)"

        default:
            "{ (t: \(focusType)) in \(enumName).\(name)(\(reviewArgs)) }"
        }
    }
}

// MARK: - Macro

public struct PrismsMacro: MemberMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let enumDecl = declaration.as(EnumDeclSyntax.self) else {
            context.diagnose(Diagnostic(node: node, message: PrismsDiagnostic.notAnEnum))
            return []
        }
        return generatePrismMembers(enumDecl: enumDecl, flags: parseOptions(from: node), node: node, context: context)
    }
}

/// The member-generation core of `@Prisms`, factored out so `@ApplyOptics` can drive it. Assumes the
/// caller already dispatched on enum-ness; still guards `private`.
func generatePrismMembers(
    enumDecl: EnumDeclSyntax,
    flags: PrismsEmitFlags,
    node: AttributeSyntax,
    context: some MacroExpansionContext
) -> [DeclSyntax] {
    let access = accessKeyword(from: enumDecl.modifiers)
    guard access != "private" else {
        context.diagnose(Diagnostic(node: node, message: PrismsDiagnostic.privateHostUnsupported))
        return []
    }

    let enumName = enumDecl.name.trimmed.text
    let cases = collectCases(from: enumDecl)

    var members: [DeclSyntax] = []

    if flags.emitsPrismStruct {
        members.append(makePrismsStruct(enumName: enumName, access: access, cases: cases))
        members.append(makeStaticPrism(access: access))
        members.append(contentsOf: makeCaseProperties(access: access, cases: cases))
    }

    if flags.cases {
        members.append(makeCasesEnum(enumName: enumName, access: access, cases: cases))
        members.append(makeIsFunc(access: access, hasCases: !cases.isEmpty))
    }

    if flags.match, !cases.isEmpty {
        members.append(makeMatchFunc(access: access, cases: cases))
    }

    return members
}

// MARK: - Prismatic conformance

extension PrismsMacro: ExtensionMacro {
    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        // Only enums, only when the prism namespace is emitted (`static var prism` is the
        // conformance witness), and only when the compiler actually asked for the conformance
        // (`protocols` is empty when the type already conforms).
        guard let enumDecl = declaration.as(EnumDeclSyntax.self) else { return [] }
        return try prismaticExtensionDecls(
            enumDecl: enumDecl,
            type: type,
            flags: parseOptions(from: node),
            protocols: protocols
        )
    }
}

/// The `Prismatic`-conformance extension of `@Prisms`, factored out for `@ApplyOptics`. Emits only when
/// the prism namespace is present and the compiler asked for the conformance (`protocols` non-empty).
func prismaticExtensionDecls(
    enumDecl: EnumDeclSyntax,
    type: some TypeSyntaxProtocol,
    flags: PrismsEmitFlags,
    protocols: [TypeSyntax]
) throws -> [ExtensionDeclSyntax] {
    guard accessKeyword(from: enumDecl.modifiers) != "private",
          flags.emitsPrismStruct,
          protocols.contains(where: { isProtocol("Prismatic", $0) })
    else { return [] }
    return [try ExtensionDeclSyntax("extension \(type.trimmed): Prismatic {}")]
}

// MARK: - Parsing

func collectCases(from enumDecl: EnumDeclSyntax) -> [CaseInfo] {
    enumDecl.memberBlock.members.flatMap { member -> [CaseInfo] in
        guard let caseDecl = member.decl.as(EnumCaseDeclSyntax.self) else { return [] }
        return caseDecl.elements.map { element in
            let params = element.parameterClause?.parameters.map { param in
                CaseInfo.ParamInfo(
                    label: param.firstName?.text,
                    type: param.type.trimmedDescription
                )
            } ?? []
            return CaseInfo(name: element.name.text, params: params)
        }
    }
}

private func accessKeyword(from modifiers: DeclModifierListSyntax) -> String {
    for modifier in modifiers {
        let text = modifier.name.text
        switch text {
        case "open",
             "public",
             "package",
             "internal",
             "fileprivate",
             "private":
            return text

        default:
            continue
        }
    }
    return ""
}

private func accessPrefix(_ access: String) -> String {
    access.isEmpty ? "" : "\(access) "
}

// MARK: - Code generation

/// The `Prisms` struct holds one `Prism` per case as a get-only computed property, so it has no
/// stored properties and `Prisms()` is free: reading `Host.prism.caseName` (or a case accessor,
/// which delegates here) builds only that case's prism, not every case's. Key paths into the
/// struct (`\Prisms.caseName`) work the same as with stored fields. The host's access propagates
/// to the struct and its members so external callers can read `Host.prism.caseName` at the
/// appropriate level.
private func makePrismsStruct(enumName: String, access: String, cases: [CaseInfo]) -> DeclSyntax {
    let prefix = accessPrefix(access)
    let fields = cases
        .map { info in
            let preview = "{ \(info.previewBody(enumName: enumName)) }"
            let review = info.reviewExpr(enumName: enumName)
            let typeAnn = "CoreFP.Prism<\(enumName), \(info.focusType)>"
            return "\(prefix)var \(info.name): \(typeAnn) { CoreFP.prism(preview: \(preview), review: \(review)) }"
        }
        .joined(separator: "; ")
    return DeclSyntax(stringLiteral: "\(prefix)struct Prisms: Sendable { \(fields) }")
}

/// One plain computed property per case, named after the case and typed `FocusType?` —
/// `nil` when `self` isn't that case. Each delegates to the `Prism` this macro already
/// generated for that case, so there's no duplicated pattern-matching logic. Emitted for
/// every case including those with no payload (`Void?`) and multiple payloads (a tuple),
/// matching the `Prisms` struct's own per-case coverage. Deliberately a named property,
/// not `@dynamicMemberLookup` — the macro can name every case explicitly at expansion
/// time, so there's no need for the runtime-dispatched indirection a hand-written
/// equivalent would otherwise require.
private func makeCaseProperties(access: String, cases: [CaseInfo]) -> [DeclSyntax] {
    let prefix = accessPrefix(access)
    return cases.map { info in
        let type = optionalTypeString(info.focusType)
        return DeclSyntax(stringLiteral: "\(prefix)var \(info.name): \(type) { Self.prism.\(info.name).preview(self) }")
    }
}

/// Always a computed `static var prism: Prisms { Prisms() }`: a `static let` is rejected in any
/// generic context, which includes an enum nested in a generic type (invisible to the macro).
/// `Prisms` is a struct of stored prisms, so building one per access is cheap.
private func makeStaticPrism(access: String) -> DeclSyntax {
    DeclSyntax(stringLiteral: "\(accessPrefix(access))static var prism: Prisms { Prisms() }")
}

private func makeIsFunc(access: String, hasCases: Bool) -> DeclSyntax {
    let prefix = accessPrefix(access)
    if !hasCases {
        return DeclSyntax(stringLiteral: "\(prefix)func `is`(_ c: Cases) -> Bool { false }")
    }
    return DeclSyntax(stringLiteral: "\(prefix)func `is`(_ c: Cases) -> Bool { c.matches(self) }")
}

/// `match(caseA:caseB:…)`: an exhaustive fold with one closure per case, labelled by the case name.
/// Forgetting a case is a "missing argument" compile error, the same guarantee `switch` gives. The
/// body is a plain `switch`, so it needs nothing beyond the language. Names are always backticked, so
/// a case named after a keyword (`` case `default` ``) still works as a label and as a local name.
private func makeMatchFunc(access: String, cases: [CaseInfo]) -> DeclSyntax {
    let prefix = accessPrefix(access)
    let parameters = cases
        .map { info in
            let types = info.params.map(\.type).joined(separator: ", ")
            return "`\(bareName(info.name))`: (\(types)) -> R"
        }
        .joined(separator: ", ")
    let clauses = cases
        .map { info in
            let name = bareName(info.name)
            guard !info.params.isEmpty else { return "case .`\(name)`: `\(name)`()" }
            let values = (0..<info.params.count).map { "v\($0)" }.joined(separator: ", ")
            return "case let .`\(name)`(\(values)): `\(name)`(\(values))"
        }
        .joined(separator: "\n")
    return DeclSyntax(stringLiteral: "\(prefix)func match<R>(\(parameters)) -> R {\nswitch self {\n\(clauses)\n}\n}")
}

/// A case name without the backticks it may have been declared with.
private func bareName(_ name: String) -> String {
    name.filter { $0 != "`" }
}

private func makeCasesEnum(enumName: String, access: String, cases: [CaseInfo]) -> DeclSyntax {
    let prefix = accessPrefix(access)

    guard !cases.isEmpty else {
        return DeclSyntax(stringLiteral: """
        \(prefix)enum Cases: CoreFP.CaseMatchable { \
        \(prefix)typealias Subject = \(enumName) \
        \(prefix)func matches(_ value: \(enumName)) -> Bool { false } \
        }
        """)
    }
    let caseDeclarations = "case " + cases.map(\.name).joined(separator: ", ")
    let matchClauses = cases
        .map { info in "case (.\(info.name), .\(info.name)): return true" }
        .joined(separator: "; ")
    let defaultClause = cases.count == 1 ? "" : "; default: return false"
    return DeclSyntax(stringLiteral: """
    \(prefix)enum Cases: CoreFP.CaseMatchable { \
    \(prefix)typealias Subject = \(enumName); \
    \(caseDeclarations); \
    \(prefix)func matches(_ value: \(enumName)) -> Bool { switch (self, value) { \(matchClauses)\(defaultClause) } } \
    }
    """)
}

// MARK: - Diagnostics

private enum PrismsDiagnostic: DiagnosticMessage {
    case notAnEnum
    case privateHostUnsupported

    var message: String {
        switch self {
        case .notAnEnum:
            "@Prisms can only be applied to enums"

        case .privateHostUnsupported:
            "@Prisms cannot be applied to `private` enums. Change the declaration to `fileprivate`, "
                + "`internal`, or higher. (`private` is the only access level whose type-scope semantics "
                + "block the generated namespace; `fileprivate` is functionally identical at file scope.)"
        }
    }

    var diagnosticID: MessageID { .init(domain: "FPMacrosPlugin", id: "\(self)") }

    var severity: DiagnosticSeverity {
        switch self {
        case .notAnEnum,
             .privateHostUnsupported:
            .error
        }
    }
}
