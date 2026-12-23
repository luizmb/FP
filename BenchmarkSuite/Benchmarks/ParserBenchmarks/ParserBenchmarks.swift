import Benchmark
import CoreFP
import DataStructure

// Parser and printer combinators on text, measured in time, instructions, mallocs and
// retains/releases. Compare a change with `swift package benchmark baseline update <name>` before
// and after, then `baseline compare`.
//
// - sequencing and repetition: a 10k-entry `key=value;…` list, parsed and printed;
// - choice: 10k words, each matched against ten alternatives (Parsec choice, no backtracking);
// - recursion: nested lists, about 10k leaves, built through `lazy`;
// - appends: printing 100k single characters, the case where each piece is one in-place append.

typealias TextCodec<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

struct NotANumber: Error {}

struct Entry: Equatable, Sendable {
    let key: String
    let value: Int
}

let digitsIso = PartialIso<[Character], Int, NotANumber>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { number in number >= 0 ? .success(Array(String(number))) : .failure(NotANumber()) }
)
let entryIso = PartialIso<(String, Int), Entry, Never>(
    apply: { .success(Entry(key: $0.0, value: $0.1)) },
    unapply: { .success(($0.key, $0.value)) }
)

let number = TextCodec<Character>.digit.some().map(digitsIso, expecting: "number")
let key = TextCodec<String>.string(while: get(\.isLetter))
let entry = key.seqLeft(TextCodec<Void>.literal("=")).zip(number).map(entryIso, expecting: "entry")
let entries = entry.sepBy(TextCodec<Void>.literal(";"))

let keywords = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet"]
let keyword = TextCodec<Void>.oneOf(
    TextCodec<Void>.literal("alpha"),
    TextCodec<Void>.literal("bravo"),
    TextCodec<Void>.literal("charlie"),
    TextCodec<Void>.literal("delta"),
    TextCodec<Void>.literal("echo"),
    TextCodec<Void>.literal("foxtrot"),
    TextCodec<Void>.literal("golf"),
    TextCodec<Void>.literal("hotel"),
    TextCodec<Void>.literal("india"),
    TextCodec<Void>.literal("juliet")
)
let keywordList = keyword.sepBy(TextCodec<Void>.literal(" "))

indirect enum Tree: Sendable {
    case leaf(Int)
    case node([Tree])
}

let leafPrism = Prism<Tree, Int>(
    preview: { if case let .leaf(value) = $0 { value } else { nil } },
    review: Tree.leaf
)
let nodePrism = Prism<Tree, [Tree]>(
    preview: { if case let .node(children) = $0 { children } else { nil } },
    review: Tree.node
)

@Sendable func tree() -> TextCodec<Tree> {
    TextCodec<Tree>.oneOf(
        number.map(leafPrism.partial(), expecting: "number"),
        TextCodec<Void>.literal("[")
            .seqRight(TextCodec<Tree>.lazy(tree).sepBy(TextCodec<Void>.literal(",")))
            .seqLeft(TextCodec<Void>.literal("]"))
            .map(nodePrism.partial(), expecting: "list")
    )
}

func makeTree(depth: Int, width: Int) -> Tree {
    depth == 0 ? .leaf(width) : .node((0 ..< width).map { _ in makeTree(depth: depth - 1, width: width) })
}

let letters = TextCodec<Character>.letter.many()

/// The fixture's text; empty if it can't be printed, which the parse benchmarks would then show.
func printed<A>(_ codec: TextCodec<A>, _ value: A) -> Substring {
    switch codec.print(value) {
    case let .success(text):
        text

    case .failure:
        ""
    }
}

typealias Transcript<A: Sendable> = ClassicPrinter<[UInt8], Never, A>

let field = Transcript<[UInt8]> { bytes, output in
    output.append(contentsOf: bytes)
    return .success(())
}

/// Six fields, as in an SRP proof: composing them shouldn't allocate when it runs.
let sixFields = Transcript<[UInt8]>.combine(mconcat([field, field, field]), mconcat([field, field, field]))

func config() -> Benchmark.Configuration {
    Benchmark.Configuration(
        metrics: [.wallClock, .instructions, .mallocCountTotal, .retainCount, .releaseCount],
        // Raw counts, so a small change in instructions or allocations isn't hidden by K/M rounding.
        units: [.instructions: .count, .mallocCountTotal: .count, .retainCount: .count, .releaseCount: .count],
        maxDuration: .seconds(2)
    )
}

let benchmarks: @Sendable () -> Void = {
    let entryValues = (0 ..< 10_000).map { Entry(key: String(repeating: "k", count: 1 + $0 % 5), value: $0) }
    let entryText = printed(entries, entryValues)

    Benchmark("parse — key=value list (10k entries)", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(entries.parseAll(entryText))
        }
    }

    Benchmark("print — key=value list (10k entries)", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(entries.print(entryValues))
        }
    }

    let keywordText = Substring((0 ..< 10_000).map { keywords[$0 % keywords.count] }.joined(separator: " "))
    Benchmark("parse — choice among 10 literals (10k words)", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(keywordList.parseAll(keywordText))
        }
    }

    let nested = makeTree(depth: 4, width: 10)
    let nestedText = printed(tree(), nested)
    Benchmark("parse — nested lists through lazy (10k leaves)", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(tree().parseAll(nestedText))
        }
    }

    Benchmark("print — nested lists through lazy (10k leaves)", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(tree().print(nested))
        }
    }

    let manyLetters = Array(repeating: Character("x"), count: 100_000)
    Benchmark("print — 100k single-character appends", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(letters.print(manyLetters))
        }
    }

    let fieldBytes = [UInt8](repeating: 7, count: 32)
    Benchmark("print — classic printer, 6 fields (1k runs into one output)", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            var output: [UInt8] = []
            output.reserveCapacity(6 * 32 * 1_000)
            for _ in 0 ..< 1_000 {
                blackHole(sixFields.print(fieldBytes, into: &output))
            }
            blackHole(output)
        }
    }
}
