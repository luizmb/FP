// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// Three generic formats, each written as small named codecs and checked against both round-trip
// laws with `printParseViolation` / `parsePrintViolation`.

private typealias C<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>
private typealias G<A> = Gen<SplitMix64, A>

private let exampleSeed = SplitMix64(seed: 0xC0DEC)

/// Strings of up to `length` characters drawn from `first` and `others`.
private func strings(of first: Character, _ others: String, upTo length: Int) -> G<Substring> {
    G<String>.string(of: G<Character>.character(in: NonEmpty(head: first, tail: Array(others))), count: G<Int>.int(in: 0 ... length))
        .map { Substring($0) }
}

// MARK: - Shared pieces

private struct NotANumber: Error {}

private let digits = PartialIso<[Character], Int, NotANumber>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { number in number >= 0 ? .success(Array(String(number))) : .failure(NotANumber()) }
)
private let number = C<Character>.digit.some().map(digits, expecting: "number")
private let comma = C<Void>.literal(",")

// MARK: - A key/value list: `name=ada;age=36`

private struct Entry: Equatable, Sendable {
    let key: String
    let value: Int
}

private let entryIso = PartialIso<(String, Int), Entry, Never>(
    apply: { .success(Entry(key: $0.0, value: $0.1)) },
    unapply: { .success(($0.key, $0.value)) }
)
private let key = C<String>.string(while: get(\.isLetter))
private let entry = key.seqLeft(C<Void>.literal("=")).zip(number).map(entryIso, expecting: "entry")
private let entries = entry.sepBy(C<Void>.literal(";"))

private let entryGen: G<Entry> = G<String>.string(
    of: G<Character>.character(in: NonEmpty(head: "a", tail: Array("bcxyz"))),
    count: G<Int>.int(in: 1 ... 6)
)
.flatMap { key in G<Int>.int(in: 0 ... 9_999).map { Entry(key: key, value: $0) } }

@Suite("Codec examples — key/value list") struct KeyValueExampleTests {
    @Test func parsesAndPrints() {
        #expect(entries.parseAll("a=1;bc=22") == .success([Entry(key: "a", value: 1), Entry(key: "bc", value: 22)]))
        #expect(entries.print([Entry(key: "a", value: 1), Entry(key: "bc", value: 22)]) == .success("a=1;bc=22"))
    }

    @Test func printThenParse() {
        #expect(entries.printParseViolation(forAll: entryGen.array(ofCount: G<Int>.int(in: 0 ... 5)), using: exampleSeed) == nil)
    }

    @Test func parseThenPrint() {
        // No `0` in the alphabet: `a=07` parses to 7, which prints as `a=7` (the format isn't canonical
        // for leading zeros).
        #expect(entries.parsePrintViolation(forAll: strings(of: "a", "b=;123", upTo: 12), count: 300, using: exampleSeed) == nil)
    }

    @Test func leadingZerosAreNotCanonical() {
        #expect(entries.parsePrintViolation("a=07") == .reprinted(input: "a=07", parsed: [Entry(key: "a", value: 7)], printed: "a=7"))
    }
}

// MARK: - Arithmetic: `1+2*(3+4)`

private indirect enum Expr: Equatable, Sendable {
    case number(Int)
    case add(Expr, Expr)
    case mul(Expr, Expr)
}

private struct EmptyChain: Error {}

/// `[a, b, c]` ↔ `op(op(a, b), c)`: a left-nested chain of one operator, as a list of its operands.
private func chain(
    _ build: @escaping @Sendable (Expr, Expr) -> Expr,
    _ split: @escaping @Sendable (Expr) -> (Expr, Expr)?
) -> PartialIso<[Expr], Expr, EmptyChain> {
    @Sendable func operands(_ expr: Expr) -> [Expr] {
        split(expr).map { operands($0.0) + [$0.1] } ?? [expr]
    }
    return PartialIso(
        apply: { terms in terms.first.map { .success(terms.dropFirst().reduce($0, build)) } ?? .failure(EmptyChain()) },
        unapply: { .success(operands($0)) }
    )
}

private let numberPrism = Prism<Expr, Int>(
    preview: { if case let .number(value) = $0 { value } else { nil } },
    review: Expr.number
)
private let sums = chain(Expr.add) { if case let .add(lhs, rhs) = $0 { (lhs, rhs) } else { nil } }
private let products = chain(Expr.mul) { if case let .mul(lhs, rhs) = $0 { (lhs, rhs) } else { nil } }

// expression := term ("+" term)*;  term := factor ("*" factor)*;  factor := number | "(" expression ")"
@Sendable private func expression() -> C<Expr> {
    term().sepBy(C<Void>.literal("+")).map(sums, expecting: "expression")
}

@Sendable private func term() -> C<Expr> {
    factor().sepBy(C<Void>.literal("*")).map(products, expecting: "term")
}

@Sendable private func factor() -> C<Expr> {
    C<Expr>.oneOf(
        number.map(numberPrism.partial(), expecting: "number"),
        C<Void>.literal("(").seqRight(C<Expr>.lazy(expression)).seqLeft(C<Void>.literal(")"))
    )
}

private func exprGen(depth: Int) -> G<Expr> {
    let leaf = G<Int>.int(in: 0 ... 99).map(Expr.number)
    guard depth > 0 else { return leaf }
    let pair = exprGen(depth: depth - 1).flatMap { lhs in exprGen(depth: depth - 1).map { (lhs, $0) } }
    return G<Expr>.frequency(NonEmpty(head: (2, leaf), tail: [(1, pair.map(Expr.add)), (1, pair.map(Expr.mul))]))
}

@Suite("Codec examples — arithmetic") struct ArithmeticExampleTests {
    @Test func precedenceAndParentheses() {
        #expect(expression().parseAll("1+2*3") == .success(.add(.number(1), .mul(.number(2), .number(3)))))
        #expect(expression().parseAll("(1+2)*3") == .success(.mul(.add(.number(1), .number(2)), .number(3))))
        #expect(expression().print(.mul(.add(.number(1), .number(2)), .number(3))) == .success("(1+2)*3"))
        #expect(expression().print(.add(.number(1), .add(.number(2), .number(3)))) == .success("1+(2+3)"))
    }

    @Test func printThenParse() {
        #expect(expression().printParseViolation(forAll: exprGen(depth: 4), count: 200, using: exampleSeed) == nil)
    }

    @Test func parseThenPrintOnCanonicalInputs() {
        for input: Substring in ["1", "1+2*3", "(1+2)*3", "1+(2+3)", "2*(3*4)"] {
            #expect(expression().parsePrintViolation(input) == nil)
        }
    }

    @Test func redundantParenthesesAreNotCanonical() {
        #expect(expression().parsePrintViolation("(1)") == .reprinted(input: "(1)", parsed: .number(1), printed: "1"))
    }
}

// MARK: - A recursive structure: `[1,[2,3],[]]`

private indirect enum Tree: Equatable, Sendable {
    case leaf(Int)
    case node([Tree])
}

private let leafPrism = Prism<Tree, Int>(
    preview: { if case let .leaf(value) = $0 { value } else { nil } },
    review: Tree.leaf
)
private let nodePrism = Prism<Tree, [Tree]>(
    preview: { if case let .node(children) = $0 { children } else { nil } },
    review: Tree.node
)

@Sendable private func tree() -> C<Tree> {
    C<Tree>.oneOf(
        number.map(leafPrism.partial(), expecting: "number"),
        C<Void>.literal("[")
            .seqRight(C<Tree>.lazy(tree).sepBy(comma))
            .seqLeft(C<Void>.literal("]"))
            .map(nodePrism.partial(), expecting: "list")
    )
}

private func treeGen(depth: Int) -> G<Tree> {
    let leaf = G<Int>.int(in: 0 ... 99).map(Tree.leaf)
    guard depth > 0 else { return leaf }
    let node = treeGen(depth: depth - 1).array(ofCount: G<Int>.int(in: 0 ... 3)).map(Tree.node)
    return G<Tree>.frequency(NonEmpty(head: (1, leaf), tail: [(1, node)]))
}

@Suite("Codec examples — nested lists") struct NestedListExampleTests {
    @Test func parsesAndPrints() {
        let value = Tree.node([.leaf(1), .node([.leaf(2), .leaf(3)]), .node([])])
        #expect(tree().parseAll("[1,[2,3],[]]") == .success(value))
        #expect(tree().print(value) == .success("[1,[2,3],[]]"))
    }

    @Test func printThenParse() {
        #expect(tree().printParseViolation(forAll: treeGen(depth: 4), count: 200, using: exampleSeed) == nil)
    }

    @Test func parseThenPrint() {
        #expect(tree().parsePrintViolation(forAll: strings(of: "[", "],12", upTo: 10), count: 300, using: exampleSeed) == nil)
    }
}
