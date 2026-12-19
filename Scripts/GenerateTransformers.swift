#!/usr/bin/env swift
// SPDX-License-Identifier: Apache-2.0
//
// Generates the newtype monad-transformer stacks (`ReaderTArray`, `WriterTOptional`, …).
//
// Run from the package root:
//
//     swift Scripts/GenerateTransformers.swift
//
// The output is checked in. Library consumers never run this script and it adds no build-time
// dependency. Every file under `Sources/*/Transformer/Generated/` is owned by this script: the
// directories are wiped and rewritten on each run, so never edit them by hand.
//
// Adding a stack: add one `Stack(...)` line to `inventory` below and re-run. A stack is described by
// its outer and inner `Layer`, its `Kind` (functor only, applicative-only `TransformerStack`, or
// lawful-monad `MonadT`) and, for stacks whose nested-type functions don't follow the usual names,
// a few `Override`s. See CONTRIBUTING.md ("Transformer stacks") for the full rules.

import Foundation

// MARK: - Model

/// One layer of a stack. The same layer behaves differently as the outer and as the inner layer.
enum Layer: String, CaseIterable {
    case array = "Array"
    case optional = "Optional"
    case result = "Result"
    case either = "Either"
    case nonEmpty = "NonEmpty"
    case writer = "Writer"
    case validation = "Validation"
    case reader = "Reader"
    case stateful = "Stateful"
    case publisher = "Publisher"
    case asyncStream = "AsyncStream"

    /// Name used in struct names and in the nested-type free functions (`applyReaderArray`).
    var name: String { rawValue }

    /// Lifting property on the outer type (`reader.readerT`).
    var liftName: String { name.prefix(1).lowercased() + name.dropFirst() + "T" }

    /// Context parameters this layer adds as the OUTER layer, with their declaration constraint.
    var outerParams: [Param] {
        switch self {
        case .array,
             .optional,
             .nonEmpty,
             .asyncStream: []
        case .result: [Param("E", "Error")]
        case .either: [Param("L")]
        case .writer: [Param("W", "Monoid")]
        case .validation: [Param("E", "Semigroup")]
        case .reader: [Param("Env")]
        case .stateful: [Param("S")]
        case .publisher: [Param("Failure", "Error")]
        }
    }

    /// Context parameters this layer adds as the INNER layer.
    var innerParams: [Param] {
        switch self {
        case .array,
             .optional,
             .nonEmpty,
             .asyncStream: []
        case .result,
             .publisher: [Param("E", "Error")]
        case .either: [Param("L")]
        case .writer: [Param("W", "Monoid")]
        case .validation: [Param("E", "Semigroup")]
        case .reader: [Param("Env")]
        case .stateful: [Param("S")]
        }
    }

    /// The layer's type around `inner`, using the given context parameter names.
    func type(around inner: String, _ ctx: [String], asInner: Bool) -> String {
        switch self {
        case .array: "[\(inner)]"
        case .optional: "\(inner)?"
        case .result: "Result<\(inner), \(ctx[0])>"
        case .either: "Either<\(ctx[0]), \(inner)>"
        case .nonEmpty: "NonEmpty<\(inner)>"
        case .writer: "Writer<\(ctx[0]), \(inner)>"
        case .validation: "Validation<\(ctx[0]), \(inner)>"
        case .reader: "Reader<\(ctx[0]), \(inner)>"
        case .stateful: "Stateful<\(ctx[0]), \(inner)>"
        case .publisher: asInner ? "any Publisher<\(inner), \(ctx[0])>" : "AnyPublisher<\(inner), \(ctx[0])>"
        case .asyncStream: "AsyncStream<\(inner)>"
        }
    }

    /// `pure` of the layer as the outer layer, around the inner `pure` expression.
    func outerPure(_ inner: String) -> String {
        switch self {
        case .publisher: "Just(\(inner)).setFailureType(to: Failure.self).eraseToAnyPublisher()"
        case .asyncStream: "AsyncStream.just(\(inner))"
        default: ".pure(\(inner))"
        }
    }

    /// The module that owns the layer's type.
    var isCore: Bool { [.array, .optional, .result, .publisher, .asyncStream].contains(self) }

    /// How the outer type is extended with the lifting property.
    var lift: Lift {
        switch self {
        case .array: Lift(ext: "Array", elem: "Element", ctx: [], convert: { _ in "Element.coerceArray(self)" })
        case .optional: Lift(ext: "Optional", elem: "Wrapped", ctx: [], convert: { "map(Wrapped.\($0))" })
        case .result: Lift(ext: "Result", elem: "Success", ctx: ["Failure"], convert: { "map(Success.\($0))" })
        case .either: Lift(ext: "Either", elem: "B", ctx: ["A"], convert: { "map(B.\($0))" })
        case .nonEmpty: Lift(ext: "NonEmpty", elem: "A", ctx: [], convert: { "NonEmpty(head: A.\($0)(head), tail: A.coerceArray(tail))" })
        case .writer: Lift(ext: "Writer", elem: "A", ctx: ["W"], convert: { "mapWriter(A.\($0))" })
        case .validation: Lift(ext: "Validation", elem: "A", ctx: ["E"], convert: { "map(A.\($0))" })
        case .reader: Lift(ext: "Reader", elem: "Output", ctx: ["Environment"], convert: { "mapReader(Output.\($0))" })
        case .stateful: Lift(ext: "Stateful", elem: "A", ctx: ["S"], convert: { "mapStateful(A.\($0))" })
        case .publisher: Lift(ext: "Publisher", elem: "Output", ctx: ["Failure"], convert: { "map(Output.\($0)).eraseToAnyPublisher()" })
        case .asyncStream: Lift(ext: "AsyncStream", elem: "Element", ctx: [], convert: { _ in "Element.coerceAsyncStream(self)" })
        }
    }

    /// The inner-shape protocol constraining the lifting extension, and its identity conversion.
    var shape: Shape {
        switch self {
        case .array: Shape(proto: "ArrayLike", convert: "asArray", ctx: [], value: "Element")
        case .optional: Shape(proto: "OptionalLike", convert: "asOptional", ctx: [], value: "Wrapped")
        case .result: Shape(proto: "ResultLike", convert: "asResult", ctx: ["Failure"], value: "Success")
        case .either: Shape(proto: "EitherLike", convert: "asEither", ctx: ["Left"], value: "Right")
        case .nonEmpty: Shape(proto: "NonEmptyLike", convert: "asNonEmpty", ctx: [], value: "Element")
        case .writer: Shape(proto: "WriterLike", convert: "asWriter", ctx: ["Log"], value: "Value")
        case .validation: Shape(proto: "ValidationLike", convert: "asValidation", ctx: ["Errors"], value: "Value")
        case .reader: Shape(proto: "ReaderLike", convert: "asReader", ctx: ["Environment"], value: "Output")
        case .stateful: Shape(proto: "StatefulLike", convert: "asStateful", ctx: ["State"], value: "Value")
        case .asyncStream: Shape(proto: "AsyncStreamLike", convert: "asAsyncStream", ctx: [], value: "Element")
        // `any Publisher<A, E>` is an existential, which can't conform to a protocol: lift any concrete
        // publisher instead (implicitly erased to the existential).
        case .publisher: Shape(proto: "Publisher", convert: "", ctx: ["Failure"], value: "Output")
        }
    }
}

struct Param {
    let name: String
    let constraint: String?

    init(_ name: String, _ constraint: String? = nil) {
        self.name = name
        self.constraint = constraint
    }

    /// `Error`, `Monoid` and `Semigroup` all refine `Sendable`.
    var impliesSendable: Bool { constraint != nil }

    var declaration: String { constraint.map { "\(name): \($0)" } ?? name }

    var sendableDeclaration: String { "\(name): \(constraint ?? "Sendable")" }
}

struct Lift {
    let ext: String
    let elem: String
    let ctx: [String]
    let convert: (String) -> String
}

struct Shape {
    let proto: String
    let convert: String
    let ctx: [String]
    let value: String
}

enum Kind {
    /// Functor surface only.
    case functor
    /// Functor + applicative, no lawful monad: `TransformerStack`.
    case applicative
    /// Functor + applicative + monad: `MonadT`.
    case monad
}

/// Deviations from the default delegation to the nested-type functions.
enum Override {
    /// The stack has no `apply…` free function: derive `apply` from its `liftA2`.
    case applyViaLiftA2
    /// The stack's bind is the free function `flatMapT<Outer><Inner>(_:_:)` instead of a `flatMapT` method.
    case freeFlatMap
    /// Custom body for `map` (the nested `mapT` is not closed over the stack, e.g. `AsyncMapSequence`).
    case map(String)
    /// Custom body for `liftA2`'s returned closure (`lhs`, `rhs`, `fn` in scope); also derives `seqRight` / `seqLeft` from it.
    case liftA2(String)
    /// Custom body for `flatMap` (`fn` in scope).
    case flatMap(String)
    /// Custom body for `pure` (`value` in scope).
    case pure(String)
}

struct Stack {
    let outer: Layer
    let inner: Layer
    let kind: Kind
    let overrides: [Override]

    init(_ outer: Layer, _ inner: Layer, _ kind: Kind, _ overrides: [Override] = []) {
        self.outer = outer
        self.inner = inner
        self.kind = kind
        self.overrides = overrides
    }

    var name: String { "\(outer.name)T\(inner.name)" }
    var infix: String { "\(outer.name)\(inner.name)" }
    var isCore: Bool { outer.isCore && inner.isCore }
    var module: String { isCore ? "CoreFP" : "DataStructure" }
    var operatorModule: String { isCore ? "CoreFPOperators" : "DataStructureOperators" }
    var usesCombine: Bool { outer == .publisher || inner == .publisher }

    /// Inner context parameters, renamed when they collide with an outer one.
    var innerParams: [Param] {
        let outerNames = Set(outer.outerParams.map(\.name))
        return inner.innerParams.map { param in
            guard outerNames.contains(param.name) else { return param }
            let renamed = ["E": "Err", "Env": "InnerEnv"][param.name] ?? "Inner\(param.name)"
            return Param(renamed, param.constraint)
        }
    }

    /// `NonEmpty<X>` requires `X: Sendable`, so a NonEmpty outer forces Sendable on everything inside.
    var params: [Param] {
        let value = Param("A", inner == .nonEmpty || outer == .nonEmpty ? "Sendable" : nil)
        let inside = innerParams.map { param in
            outer == .nonEmpty && !param.impliesSendable ? Param(param.name, "Sendable") : param
        }
        return outer.outerParams + inside + [value]
    }

    var contextNames: [String] { params.dropLast().map(\.name) }

    func innerType(_ value: String, _ ctx: [String]) -> String {
        inner.type(around: value, Array(ctx.suffix(innerParams.count)), asInner: true)
    }

    func outerType(_ value: String, _ ctx: [String]) -> String {
        outer.type(around: innerType(value, ctx), Array(ctx.prefix(outer.outerParams.count)), asInner: false)
    }

    /// `O` for the given value type and context names.
    func oType(_ value: String = "A", ctx: [String]? = nil) -> String { outerType(value, ctx ?? contextNames) }

    /// `I` for the given value type.
    func iType(_ value: String = "A") -> String { innerType(value, contextNames) }

    /// The struct type applied to the given value type, e.g. `ReaderTArray<Env, B>`.
    func applied(_ value: String) -> String { "\(name)<\((contextNames + [value]).joined(separator: ", "))>" }

    /// Haskell escape-hatch name. Rule (in order):
    /// 1. by the OUTER layer for Reader / Stateful / streams: `mapReaderT`, `mapStateT`, `mapPublisherT`, `mapAsyncStreamT`;
    /// 2. by the INNER layer for Optional / Either / Result / Writer: `mapMaybeT`, `mapExceptT`, `mapWriterT`;
    /// 3. otherwise (a Compose-like stack) by the OUTER layer: `mapArrayT`, `mapOptionalT`, `mapEitherT`, ….
    var escapeHatch: String {
        switch outer {
        case .reader: return "mapReaderT"
        case .stateful: return "mapStateT"
        case .publisher: return "mapPublisherT"
        case .asyncStream: return "mapAsyncStreamT"
        default: break
        }
        switch inner {
        case .optional: return "mapMaybeT"
        case .either,
             .result: return "mapExceptT"
        case .writer: return "mapWriterT"
        default: return "map\(outer.name)T"
        }
    }

    var availability: String? {
        if inner == .publisher { return "@available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)" }
        if usesCombine || outer == .asyncStream || inner == .asyncStream {
            return "@available(macOS 10.15, iOS 13.0, tvOS 13.0, watchOS 6.0, *)"
        }
        return nil
    }

    enum SendableMode { case always, conditional, never }

    var sendableMode: SendableMode {
        if outer == .publisher { return .never }
        if outer == .reader || outer == .stateful { return .always }
        if inner == .publisher { return .never }
        return params.allSatisfy(\.impliesSendable) ? .always : .conditional
    }

    /// The where-clause shared by every algebraic member: all parameters Sendable.
    var memberWhere: String {
        let missing = params.filter { !$0.impliesSendable }.map { "\($0.name): Sendable" }
        return missing.isEmpty ? "" : " where \(missing.joined(separator: ", "))"
    }

    var layersDoc: String { "outer `\(outer.name)`, inner `\(inner.name)`" }

    var customMap: String? { overrides.lazy.compactMap { if case let .map(body) = $0 { body } else { nil } }.first }
    var customLiftA2: String? { overrides.lazy.compactMap { if case let .liftA2(body) = $0 { body } else { nil } }.first }
    var customFlatMap: String? { overrides.lazy.compactMap { if case let .flatMap(body) = $0 { body } else { nil } }.first }
    var customPure: String? { overrides.lazy.compactMap { if case let .pure(body) = $0 { body } else { nil } }.first }
    var applyViaLiftA2: Bool { overrides.contains { if case .applyViaLiftA2 = $0 { true } else { false } } }
    var freeFlatMap: Bool { overrides.contains { if case .freeFlatMap = $0 { true } else { false } } }
}

// MARK: - Inventory

/// Every transformer stack of the library. Struct name = `<Outer>T<Inner>`.
let inventory: [Stack] = [
    // CoreFP
    Stack(.array, .optional, .monad),
    Stack(.array, .result, .monad),
    Stack(.publisher, .array, .applicative, [.applyViaLiftA2]),
    Stack(.publisher, .optional, .monad, [.freeFlatMap]),
    Stack(.publisher, .result, .monad, [.freeFlatMap]),
    Stack(.asyncStream, .array, .applicative, [.applyViaLiftA2]),
    Stack(.asyncStream, .optional, .monad, [.freeFlatMap]),
    Stack(.asyncStream, .result, .monad, [.freeFlatMap]),
    Stack(.optional, .array, .monad),
    Stack(.optional, .result, .monad),
    // DataStructure — Either
    Stack(.array, .either, .monad),
    Stack(.asyncStream, .either, .monad, [.freeFlatMap]),
    Stack(.either, .array, .applicative),
    Stack(.either, .nonEmpty, .applicative),
    Stack(.either, .optional, .monad, [.freeFlatMap]),
    Stack(.either, .result, .monad, [.freeFlatMap]),
    Stack(.either, .stateful, .applicative),
    Stack(.either, .validation, .applicative),
    Stack(.either, .writer, .monad),
    Stack(.optional, .either, .monad),
    Stack(.publisher, .either, .monad, [.freeFlatMap]),
    // DataStructure — NonEmpty
    Stack(.nonEmpty, .either, .monad),
    Stack(.nonEmpty, .optional, .monad),
    Stack(.nonEmpty, .result, .monad),
    Stack(.optional, .nonEmpty, .monad),
    // DataStructure — Reader
    Stack(.reader, .array, .monad),
    Stack(.reader, .asyncStream, .monad, [
        .applyViaLiftA2,
        // The nested `mapT` / `flatMapT` return `AsyncMapSequence` / `AsyncThrowingFlatMapSequence`,
        // which aren't closed over the stack; use the closed stream helpers (same concat semantics as
        // the existing `liftA2ReaderAsyncStream`).
        .map("rawValue.mapReader { AsyncStream<B>.mapStream($0, fn) }"),
        .flatMap("Reader { env in AsyncStream<B>.concatMap(rawValue(env)) { fn($0).rawValue(env) } }")
    ]),
    Stack(.reader, .either, .monad),
    Stack(.reader, .nonEmpty, .monad),
    Stack(.reader, .optional, .monad),
    Stack(.reader, .publisher, .monad, [
        .pure("Reader<Env, A>.pure(value).mapReader { Just($0).setFailureType(to: E.self) }")
    ]),
    Stack(.reader, .reader, .monad),
    Stack(.reader, .result, .monad),
    Stack(.reader, .stateful, .monad),
    Stack(.reader, .validation, .applicative),
    Stack(.reader, .writer, .monad),
    // DataStructure — Stateful
    Stack(.array, .stateful, .applicative),
    Stack(.asyncStream, .stateful, .functor, [
        .map("AsyncStream<Stateful<S, B>>.mapStream(rawValue) { $0.mapStateful(fn) }")
    ]),
    Stack(.optional, .stateful, .applicative),
    Stack(.publisher, .stateful, .applicative, [.applyViaLiftA2]),
    Stack(.result, .stateful, .applicative),
    Stack(.stateful, .array, .applicative),
    Stack(.stateful, .asyncStream, .applicative, [
        .applyViaLiftA2,
        // Closed over `AsyncStream` (the nested `mapT` returns `AsyncMapSequence`). The inner
        // applicative is AsyncStream's own `liftA2` (`ap`, cartesian, derived from concat bind), not zip.
        .map("rawValue.mapStateful { AsyncStream<B>.mapStream($0, fn) }"),
        // A fresh stream per run: `Stateful.pure(AsyncStream.just(value))` would share one single-pass
        // stream across every run of the state computation (empty from the second run on).
        .pure("Stateful<S, A>.pure(value).mapStateful { AsyncStream.just($0) }"),
        .liftA2("""
        Stateful { state in
            let streamA = lhs.rawValue.runInPlace(&state)
            let streamB = rhs.rawValue.runInPlace(&state)
            return AsyncStream<A>.liftA2(fn)(streamA, streamB)
        }
        """)
    ]),
    Stack(.stateful, .either, .monad),
    Stack(.stateful, .nonEmpty, .applicative),
    Stack(.stateful, .optional, .monad),
    Stack(.stateful, .publisher, .applicative, [
        // `applyStatefulPublisher` takes a non-`@Sendable` function stream; derive `apply` from `liftA2`.
        .applyViaLiftA2,
        .pure("Stateful<S, A>.pure(value).mapStateful { Just($0).setFailureType(to: E.self) }")
    ]),
    Stack(.stateful, .reader, .applicative),
    Stack(.stateful, .result, .monad),
    Stack(.stateful, .validation, .applicative),
    Stack(.stateful, .writer, .monad),
    // DataStructure — Validation
    Stack(.validation, .array, .applicative),
    Stack(.validation, .either, .applicative),
    Stack(.validation, .nonEmpty, .applicative),
    Stack(.validation, .optional, .applicative),
    Stack(.validation, .reader, .applicative),
    Stack(.validation, .result, .applicative),
    Stack(.validation, .stateful, .applicative),
    Stack(.validation, .writer, .applicative),
    // DataStructure — Writer
    Stack(.array, .writer, .monad),
    Stack(.asyncStream, .writer, .monad, [
        .map("AsyncStream<Writer<W, B>>.mapStream(rawValue) { $0.mapWriter(fn) }")
    ]),
    Stack(.optional, .writer, .monad),
    Stack(.publisher, .writer, .monad),
    Stack(.result, .writer, .monad),
    Stack(.writer, .array, .applicative),
    Stack(.writer, .asyncStream, .applicative, [
        // AsyncStream's own `liftA2` (`ap`: cartesian, derived from concat bind), logs combined.
        .applyViaLiftA2,
        .map("rawValue.mapWriter { AsyncStream<B>.mapStream($0, fn) }"),
        .liftA2("""
        Writer(
            AsyncStream<A>.liftA2(fn)(lhs.rawValue.value, rhs.rawValue.value),
            W.combine(lhs.rawValue.log, rhs.rawValue.log)
        )
        """)
    ]),
    Stack(.writer, .either, .monad),
    Stack(.writer, .nonEmpty, .applicative),
    Stack(.writer, .optional, .monad),
    Stack(.writer, .publisher, .applicative, [
        // `applyWriterPublisher` takes a non-`@Sendable` function stream; derive `apply` from `liftA2`.
        .applyViaLiftA2,
        .pure("Writer<W, A>.pure(value).mapWriter { Just($0).setFailureType(to: E.self) }")
    ]),
    Stack(.writer, .reader, .applicative),
    Stack(.writer, .result, .monad),
    Stack(.writer, .stateful, .applicative),
    Stack(.writer, .validation, .applicative)
]

// MARK: - Emission helpers

let header = """
// SPDX-License-Identifier: Apache-2.0
// Generated by Scripts/GenerateTransformers.swift; do not edit.
// Regenerate with `swift Scripts/GenerateTransformers.swift` from the package root.
"""

func indent(_ text: String, by level: Int = 1) -> String {
    let pad = String(repeating: "    ", count: level)
    return text.split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.isEmpty ? "" : pad + $0 }
        .joined(separator: "\n")
}

/// Indents every line but the first (the first sits at the interpolation point).
func indentTail(_ text: String, by level: Int) -> String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    guard let first = lines.first else { return text }
    return ([String(first)] + lines.dropFirst().map { indent(String($0), by: level) }).joined(separator: "\n")
}

/// Renames whole-word identifiers (`A` → `B`, `Env` → `Env2`) in a type expression.
func rename(_ text: String, _ map: [String: String]) -> String {
    var output = ""
    var word = ""
    func flush() {
        output += map[word] ?? word
        word = ""
    }
    for char in text {
        if char.isLetter || char.isNumber || char == "_" {
            word.append(char)
        } else {
            flush()
            output.append(char)
        }
    }
    flush()
    return output
}

func availabilityPrefix(_ stack: Stack) -> String { stack.availability.map { "\($0)\n" } ?? "" }

func wrapCombine(_ stack: Stack, imports: [String], body: String) -> String {
    let importLines = imports.map { "import \($0)" }
    guard stack.usesCombine else {
        let importBlock = importLines.isEmpty ? "" : importLines.joined(separator: "\n") + "\n\n"
        return header + "\n\n" + importBlock + body + "\n"
    }
    let combineImports = (["Combine"] + imports).sorted().map { "import \($0)" }.joined(separator: "\n")
    return header + "\n\n#if canImport(Combine)\n" + indent(combineImports + "\n\n" + body) + "\n#endif\n"
}

// MARK: - Struct file

func structFile(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let name = stack.name
    let generics = stack.params.map(\.declaration).joined(separator: ", ")
    let conformance = stack.kind == .monad ? "MonadT" : "TransformerStack"
    let renames = Dictionary(uniqueKeysWithValues: stack.params.map { ($0.name, $0.name == "A" ? "B" : $0.name + "2") })
    let hatchGenerics = stack.params.map { Param(renames[$0.name] ?? $0.name, $0.constraint).declaration }
        .joined(separator: ", ")
    let hatchStruct = rename("\(name)<\(stack.params.map(\.name).joined(separator: ", "))>", renames)
    let kindDoc = switch stack.kind {
    case .monad: "A lawful monad (`MonadT`): functor, applicative and monad surface."
    case .applicative: "No lawful monad exists for this stack, so it is applicative-only (`TransformerStack`), like Haskell's `Compose`."
    case .functor: "Functor surface only."
    }

    var parts: [String] = []
    parts.append("""
    /// The `\(stack.oType())` stack (\(stack.layersDoc)) as its own type.
    ///
    /// \(kindDoc)
    /// Wrap a nested value with `init(_:)` or the `.\(stack.outer.liftName)` lifting property, and leave with `rawValue`.
    \(avail)public struct \(name)<\(generics)>: \(conformance) {
        /// The inner layer of the stack.
        public typealias I = \(stack.iType())
        /// The whole nested value.
        public typealias O = \(stack.outer.type(around: "I", Array(stack.contextNames.prefix(stack.outer.outerParams.count)), asInner: false))

        /// The wrapped nested value.
        public let rawValue: O

        /// Wraps a nested value.
        /// - Parameter rawValue: The nested value.
        public init(rawValue: O) {
            self.rawValue = rawValue
        }

        /// Wraps a nested value (unlabelled, for point-free use).
        /// - Parameter rawValue: The nested value.
        public init(_ rawValue: O) {
            self.rawValue = rawValue
        }

        /// Escape hatch: transforms the whole nested value, reaching the full API of the underlying types.
        /// `\(stack.escapeHatch) (fmap f)` covers "transform the inner value".
        /// - Parameter fn: Transformation of the nested value.
        /// - Returns: The stack over the transformed nested value.
        public func \(stack.escapeHatch)<\(hatchGenerics)>(
            _ fn: (O) -> \(hatchStruct).O
        ) -> \(hatchStruct) {
            \(hatchStruct)(fn(rawValue))
        }
    }
    """)

    switch stack.sendableMode {
    case .always:
        parts.append("\(avail)extension \(name): Sendable {}")
    case .conditional:
        let conditions = stack.params.filter { !$0.impliesSendable }.map { "\($0.name): Sendable" }.joined(separator: ", ")
        parts.append("\(avail)extension \(name): Sendable where \(conditions) {}")
    case .never:
        break
    }

    if stack.outer == .reader { parts.append(readerExtension(stack)) }
    if stack.outer == .stateful { parts.append(statefulExtension(stack)) }
    if stack.outer == .writer { parts.append(writerExtension(stack)) }
    parts.append(functorExtension(stack))
    if stack.kind != .functor { parts.append(applicativeExtension(stack)) }
    if stack.kind == .monad { parts.append(monadExtension(stack)) }
    if stack.implements(.monadTrans) { parts.append(layerLiftExtension(stack)) }
    if stack.implements(.monadReader) { parts.append(monadReaderExtension(stack)) }
    if stack.implements(.monadState) { parts.append(monadStateExtension(stack)) }
    if stack.implements(.monadWriter) { parts.append(monadWriterExtension(stack)) }
    if stack.implements(.monadError) { parts.append(monadErrorExtension(stack)) }
    if stack.implements(.alternative) { parts.append(alternativeExtension(stack)) }
    if stack.implements(.bifunctor), let bimap = bifunctorExtension(stack) { parts.append(bimap) }
    if stack.implements(.zip) { parts.append(zipExtension(stack)) }
    if stack.implements(.traversable) { parts.append(traversableExtension(stack)) }
    if stack.implements(.mfunctor) { parts.append(mfunctorExtension(stack)) }
    if stack.notStream, let errorSide = errorSideExtension(stack) { parts.append(errorSide) }
    parts.append(liftExtension(stack))

    let imports = stack.isCore ? [] : ["CoreFP"]
    return wrapCombine(stack, imports: imports, body: parts.joined(separator: "\n\n"))
}

func readerExtension(_ stack: Stack) -> String {
    let global = stack.applied("A").replacingOccurrences(of: "<Env,", with: "<GlobalEnv,")
    return """
    // MARK: - Reader

    \(availabilityPrefix(stack))public extension \(stack.name) {
        /// Wraps a function of the environment.
        /// - Parameter fn: Computes the inner layer from the environment.
        init(_ fn: @escaping @Sendable (Env) -> I) {
            self.init(Reader(fn))
        }

        /// Runs the stack against an environment.
        /// runReaderT :: ReaderT r m a -> r -> m a
        /// - Parameter env: The environment.
        /// - Returns: The inner layer.
        func run(_ env: Env) -> I {
            rawValue.run(env)
        }

        /// Runs the stack against an environment, same as ``run(_:)``.
        /// - Parameter env: The environment.
        /// - Returns: The inner layer.
        func callAsFunction(_ env: Env) -> I {
            run(env)
        }

        /// Adapts the stack to a larger environment by extracting this one from it first.
        /// withReaderT :: (r' -> r) -> ReaderT r m a -> ReaderT r' m a
        /// - Parameter fn: Extracts `Env` from a `GlobalEnv`.
        /// - Returns: The stack running against `GlobalEnv`.
        func contramap<GlobalEnv>(
            _ fn: @escaping @Sendable (GlobalEnv) -> Env
        ) -> \(global) {
            \(global)(rawValue.contramap(fn))
        }

        /// Curried, point-free form of ``contramap(_:)``.
        /// withReaderT :: (r' -> r) -> ReaderT r m a -> ReaderT r' m a
        /// - Parameter fn: Extracts `Env` from a `GlobalEnv`.
        /// - Returns: A function adapting a stack to `GlobalEnv`.
        static func contramap<GlobalEnv>(
            _ fn: @escaping @Sendable (GlobalEnv) -> Env
        ) -> @Sendable (\(stack.applied("A"))) -> \(global) {
            { $0.contramap(fn) }
        }
    }
    """
}

func statefulExtension(_ stack: Stack) -> String {
    """
    // MARK: - Running

    \(availabilityPrefix(stack))public extension \(stack.name) {
        /// Wraps a state-threading function.
        /// - Parameter fn: Computes the inner layer, updating the state in place.
        init(_ fn: @escaping @Sendable (inout S) -> I) {
            self.init(Stateful(fn))
        }

        /// Runs the stack from an initial state.
        /// runStateT :: StateT s m a -> s -> m (a, s)
        /// - Parameter initial: The initial state.
        /// - Returns: The inner layer and the final state.
        func run(_ initial: S) -> (value: I, state: S) {
            var state = initial
            let value = rawValue.runInPlace(&state)
            return (value, state)
        }

        /// Runs the stack from an initial state, keeping only the inner layer.
        /// evalStateT :: StateT s m a -> s -> m a
        /// - Parameter initial: The initial state.
        /// - Returns: The inner layer.
        func eval(_ initial: S) -> I {
            run(initial).value
        }

        /// Runs the stack from an initial state, keeping only the final state.
        /// execStateT :: StateT s m a -> s -> m s
        /// - Parameter initial: The initial state.
        /// - Returns: The final state.
        func exec(_ initial: S) -> S {
            run(initial).state
        }
    }
    """
}

func writerExtension(_ stack: Stack) -> String {
    """
    // MARK: - Running

    \(availabilityPrefix(stack))public extension \(stack.name) {
        /// Pairs an inner layer with its log.
        /// - Parameters:
        ///   - value: The inner layer.
        ///   - log: The accumulated log.
        init(_ value: I, log: W) {
            self.init(Writer(value, log))
        }

        /// The inner layer and the log.
        /// runWriterT :: WriterT w m a -> m (a, w)
        /// - Returns: The inner layer and the log.
        func run() -> (value: I, log: W) {
            (rawValue.value, rawValue.log)
        }
    }
    """
}

/// MonadTrans in both directions: `liftOuter` takes the outer layer around a plain value (the inner layer
/// filled with `pure`), `liftInner` takes the inner layer (the outer one filled with `pure`). Haskell's single
/// `lift` is one or the other depending on the stack, so both are named by the layer they take.
func layerLiftExtension(_ stack: Stack) -> String {
    let outerAroundA = stack.outer.type(around: "A", Array(stack.contextNames.prefix(stack.outer.outerParams.count)), asInner: false)
    return """
    // MARK: - Lifting one layer

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Lifts the outer layer around a plain value, filling the inner layer with `pure`.
        /// lift :: m a -> t m a  (when the outer layer is the base monad)
        /// - Parameter outer: The outer layer around a value.
        /// - Returns: The stack.
        static func liftOuter(_ outer: \(outerAroundA)) -> \(stack.applied("A")) {
            \(stack.applied("A"))(outer.map { I.pure($0) })
        }

        /// Lifts the inner layer, filling the outer layer with `pure`.
        /// lift :: m a -> t m a  (when the inner layer is the base monad)
        /// - Parameter inner: The inner layer.
        /// - Returns: The stack.
        static func liftInner(_ inner: I) -> \(stack.applied("A")) {
            \(stack.applied("A"))(.pure(inner))
        }
    }
    """
}

func functorExtension(_ stack: Stack) -> String {
    let self_ = stack.applied("A")
    let target = stack.applied("B")
    let mapBody = stack.customMap ?? "rawValue.mapT(fn)"
    return """
    // MARK: - Functor

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Maps the value inside both layers.
        /// fmap :: (a -> b) -> t a -> t b
        /// - Parameter fn: Transformation of the innermost value.
        /// - Returns: The stack with the transformed value.
        func map<B: Sendable>(
            _ fn: @escaping @Sendable (A) -> B
        ) -> \(target) {
            \(target)(\(mapBody))
        }

        /// Curried, point-free form of ``map(_:)``.
        /// fmap :: (a -> b) -> t a -> t b
        /// - Parameter fn: Transformation of the innermost value.
        /// - Returns: A function mapping `fn` over a stack.
        static func fmap<B: Sendable>(
            _ fn: @escaping @Sendable (A) -> B
        ) -> @Sendable (\(self_)) -> \(target) {
            { $0.map(fn) }
        }
    }
    """
}

func applicativeExtension(_ stack: Stack) -> String {
    let selfA = stack.applied("A")
    let selfB = stack.applied("B")
    let fnStack = stack.applied("@Sendable (Input) -> A")
    let inputStack = stack.applied("Input")
    let lhsType = stack.applied("A1")
    let rhsType = stack.applied("A2")
    // A Reader is re-runnable but an AsyncStream is single-pass: build the stream inside each run,
    // or every run after the first would see an exhausted stream.
    let readerStreamPure = stack.outer == .reader && stack.inner == .asyncStream
        ? "Reader { (_: Env) in AsyncStream.just(value) }" // `const(…)` would build one stream eagerly
        : nil
    let pure = stack.customPure ?? readerStreamPure ?? stack.outer.outerPure(
        stack.outer == .publisher || stack.outer == .asyncStream
            ? (stack.inner == .asyncStream ? "AsyncStream.just(value)" : "I.pure(value)")
            : (stack.inner == .asyncStream ? "AsyncStream.just(value)" : ".pure(value)")
    )
    let liftA2Body = indentTail(
        stack.customLiftA2.map { "\(selfA)(\n\(indent($0))\n)" }
            ?? "\(selfA)(liftA2\(stack.infix)(fn)(lhs.rawValue, rhs.rawValue))",
        by: 3
    )
    let applyBody = stack.applyViaLiftA2
        ? "\(selfA).liftA2 { (function: @Sendable (Input) -> A, input: Input) in function(input) }(ff, fa)"
        : "\(selfA)(apply\(stack.infix)(ff.rawValue, fa.rawValue))"
    let seqRightBody = stack.customLiftA2 != nil
        ? "\(selfB).liftA2 { (_: A, right: B) in right }(self, rhs)"
        : "\(selfB)(seqRight\(stack.infix)(rawValue, rhs.rawValue))"
    let seqLeftBody = stack.customLiftA2 != nil
        ? "\(selfA).liftA2 { (left: A, _: B) in left }(self, rhs)"
        : "\(selfA)(seqLeft\(stack.infix)(rawValue, rhs.rawValue))"
    return """
    // MARK: - Applicative

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Lifts a value into both layers.
        /// pure :: a -> t a
        /// - Parameter value: The value to lift.
        /// - Returns: The minimal stack holding `value`.
        static func pure(_ value: A) -> \(selfA) {
            \(selfA)(\(pure))
        }

        /// Applies the functions inside a stack to the values inside another.
        /// (<*>) :: t (a -> b) -> t a -> t b
        /// - Parameters:
        ///   - ff: The stack of functions.
        ///   - fa: The stack of arguments.
        /// - Returns: The stack of results.
        static func apply<Input: Sendable>(
            _ ff: \(fnStack),
            _ fa: \(inputStack)
        ) -> \(selfA) {
            \(applyBody)
        }

        /// Lifts a binary function to work on two stacks.
        /// liftA2 :: (a1 -> a2 -> a) -> t a1 -> t a2 -> t a
        /// - Parameter fn: The binary function.
        /// - Returns: A function combining two stacks with `fn`.
        static func liftA2<A1: Sendable, A2: Sendable>(
            _ fn: @escaping @Sendable (A1, A2) -> A
        ) -> @Sendable (\(lhsType), \(rhsType)) -> \(selfA) {
            { lhs, rhs in
                \(liftA2Body)
            }
        }

        /// Sequences two stacks, keeping the right result.
        /// (*>) :: t a -> t b -> t b
        /// - Parameter rhs: The stack whose result is kept.
        /// - Returns: The combined stack.
        func seqRight<B: Sendable>(
            _ rhs: \(selfB)
        ) -> \(selfB) {
            \(seqRightBody)
        }

        /// Sequences two stacks, keeping the left result.
        /// (<*) :: t a -> t b -> t a
        /// - Parameter rhs: The stack whose result is discarded.
        /// - Returns: The combined stack.
        func seqLeft<B: Sendable>(
            _ rhs: \(selfB)
        ) -> \(selfA) {
            \(seqLeftBody)
        }
    }
    """
}

func monadExtension(_ stack: Stack) -> String {
    let selfA = stack.applied("A")
    let selfB = stack.applied("B")
    let flatMapBody = stack.customFlatMap
        ?? (stack.freeFlatMap
            ? "flatMapT\(stack.infix)(rawValue) { fn($0).rawValue }"
            : "rawValue.flatMapT { fn($0).rawValue }")
    return """
    // MARK: - Monad

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Monadic bind over the whole stack.
        /// (>>=) :: t a -> (a -> t b) -> t b
        /// - Parameter fn: Continuation returning the next stack.
        /// - Returns: The bound stack.
        func flatMap<B: Sendable>(
            _ fn: @escaping @Sendable (A) -> \(selfB)
        ) -> \(selfB) {
            \(selfB)(\(flatMapBody))
        }

        /// Curried, point-free form of ``flatMap(_:)``.
        /// (=<<) :: (a -> t b) -> t a -> t b
        /// - Parameter fn: Continuation returning the next stack.
        /// - Returns: A function binding a stack to `fn`.
        static func bind<B: Sendable>(
            _ fn: @escaping @Sendable (A) -> \(selfB)
        ) -> @Sendable (\(selfA)) -> \(selfB) {
            { $0.flatMap(fn) }
        }

        /// Kleisli composition (left-to-right).
        /// (>=>) :: (a0 -> t a) -> (a -> t b) -> a0 -> t b
        /// - Parameters:
        ///   - fn1: The first step.
        ///   - fn2: The second step.
        /// - Returns: The composed step.
        static func kleisli<A0, B: Sendable>(
            _ fn1: @escaping @Sendable (A0) -> \(selfA),
            _ fn2: @escaping @Sendable (A) -> \(selfB)
        ) -> @Sendable (A0) -> \(selfB) {
            { fn1($0).flatMap(fn2) }
        }

        /// Kleisli composition (right-to-left).
        /// (<=<) :: (a -> t b) -> (a0 -> t a) -> a0 -> t b
        /// - Parameters:
        ///   - fn2: The second step.
        ///   - fn1: The first step.
        /// - Returns: The composed step.
        static func kleisliBack<A0, B: Sendable>(
            _ fn2: @escaping @Sendable (A) -> \(selfB),
            _ fn1: @escaping @Sendable (A0) -> \(selfA)
        ) -> @Sendable (A0) -> \(selfB) {
            { fn1($0).flatMap(fn2) }
        }
    }
    """
}

func liftExtension(_ stack: Stack) -> String {
    let lift = stack.outer.lift
    let shape = stack.inner.shape
    let elem = lift.elem
    let args = lift.ctx + shape.ctx.map { "\(elem).\($0)" } + ["\(elem).\(shape.value)"]
    let target = "\(stack.name)<\(args.joined(separator: ", "))>"
    // Publisher isn't one of our shape protocols; the existential erasure needs a Sendable metatype.
    var conditions = ["\(elem): \(stack.inner == .publisher ? "Publisher & SendableMetatype" : shape.proto)"]
    for (param, arg) in zip(stack.params, args) where param.constraint == "Sendable" {
        conditions.append("\(arg): Sendable")
    }
    let conversion: String = switch (stack.outer, stack.inner) {
    case (_, .publisher):
        // Implicitly erases the concrete publisher to the `any Publisher` the stack stores.
        lift.convert("").replacingOccurrences(of: "(\(elem).)", with: " { $0 }")
    case (.nonEmpty, _):
        // Spelled with its type arguments: inside `extension NonEmpty`, a bare `NonEmpty` means `Self`.
        "NonEmpty<\(stack.inner.type(around: args.last ?? "", Array(args.dropLast()), asInner: true))>"
            + "(head: \(elem).\(shape.convert)(head), tail: \(elem).coerceArray(tail))"
    default:
        lift.convert(shape.convert)
    }
    return """
    // MARK: - Lifting

    \(availabilityPrefix(stack))public extension \(lift.ext) where \(conditions.joined(separator: ", ")) {
        /// Lifts this nested value into the ``\(stack.name)`` stack (O(1), no copy).
        var \(stack.outer.liftName): \(target) {
            \(target)(\(conversion))
        }
    }
    """
}

// MARK: - Operator file

func operatorFile(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let ctx = stack.params.dropLast().map(\.sendableDeclaration)
    let valueConstraint = stack.params.last?.constraint ?? "Sendable"
    func generics(_ names: [String]) -> String {
        (ctx + names.map { "\($0): \(valueConstraint)" }).joined(separator: ", ")
    }
    func kleisliGenerics() -> String { (ctx + ["A0", "A: \(valueConstraint)", "B: \(valueConstraint)"]).joined(separator: ", ") }
    let fa = stack.applied("A")
    let fb = stack.applied("B")
    let tag = stack.name
    var ops: [String] = []
    ops.append("""
    /// (<$>) :: (a -> b) -> \(tag) a -> \(tag) b
    \(avail)public func <£> <\(generics(["A", "B"]))>(
        _ fn: @escaping @Sendable (A) -> B,
        _ fa: \(fa)
    ) -> \(fb) {
        fa.map(fn)
    }

    /// (<&>) :: \(tag) a -> (a -> b) -> \(tag) b
    \(avail)public func <&> <\(generics(["A", "B"]))>(
        _ fa: \(fa),
        _ fn: @escaping @Sendable (A) -> B
    ) -> \(fb) {
        fn <£> fa
    }

    /// ($>) :: \(tag) a -> b -> \(tag) b
    \(avail)public func £> <\(generics(["A", "B"]))>(
        _ fa: \(fa),
        _ value: B
    ) -> \(fb) {
        fa.map(const(value))
    }

    /// (<$) :: b -> \(tag) a -> \(tag) b
    \(avail)public func <£ <\(generics(["A", "B"]))>(
        _ value: B,
        _ fa: \(fa)
    ) -> \(fb) {
        fa £> value
    }
    """)
    if stack.kind != .functor {
        ops.append("""
        /// (<*>) :: \(tag) (a -> b) -> \(tag) a -> \(tag) b
        \(avail)public func <*> <\(generics(["A", "B"]))>(
            _ ff: \(stack.applied("@Sendable (A) -> B")),
            _ fa: \(fa)
        ) -> \(fb) {
            \(fb).apply(ff, fa)
        }

        /// (*>) :: \(tag) a -> \(tag) b -> \(tag) b
        \(avail)public func *> <\(generics(["A", "B"]))>(
            _ lhs: \(fa),
            _ rhs: \(fb)
        ) -> \(fb) {
            lhs.seqRight(rhs)
        }

        /// (<*) :: \(tag) a -> \(tag) b -> \(tag) a
        \(avail)public func <* <\(generics(["A", "B"]))>(
            _ lhs: \(fa),
            _ rhs: \(fb)
        ) -> \(fa) {
            lhs.seqLeft(rhs)
        }
        """)
    }
    if stack.kind == .monad {
        ops.append("""
        /// (>>=) :: \(tag) a -> (a -> \(tag) b) -> \(tag) b
        \(avail)public func >>- <\(generics(["A", "B"]))>(
            _ fa: \(fa),
            _ fn: @escaping @Sendable (A) -> \(fb)
        ) -> \(fb) {
            fa.flatMap(fn)
        }

        /// (=<<) :: (a -> \(tag) b) -> \(tag) a -> \(tag) b
        \(avail)public func -<< <\(generics(["A", "B"]))>(
            _ fn: @escaping @Sendable (A) -> \(fb),
            _ fa: \(fa)
        ) -> \(fb) {
            fa >>- fn
        }

        /// (>=>) :: (a0 -> \(tag) a) -> (a -> \(tag) b) -> a0 -> \(tag) b
        \(avail)public func >=> <\(kleisliGenerics())>(
            _ fn1: @escaping @Sendable (A0) -> \(fa),
            _ fn2: @escaping @Sendable (A) -> \(fb)
        ) -> @Sendable (A0) -> \(fb) {
            \(fa).kleisli(fn1, fn2)
        }

        /// (<=<) :: (a -> \(tag) b) -> (a0 -> \(tag) a) -> a0 -> \(tag) b
        \(avail)public func <=< <\(kleisliGenerics())>(
            _ fn2: @escaping @Sendable (A) -> \(fb),
            _ fn1: @escaping @Sendable (A0) -> \(fa)
        ) -> @Sendable (A0) -> \(fb) {
            fn1 >=> fn2
        }
        """)
    }
    if stack.implements(.alternative) {
        ops.append("""
        /// (<|>) :: \(tag) a -> \(tag) a -> \(tag) a
        \(avail)public func <|> <\(generics(["A"]))>(
            _ lhs: \(fa),
            _ rhs: @autoclosure @escaping @Sendable () -> \(fa)
        ) -> \(fa) {
            \(fa).alt(lhs, rhs())
        }
        """)
    }
    let imports = stack.isCore ? ["CoreFP"] : ["CoreFP", "CoreFPOperators", "DataStructure"]
    return wrapCombine(stack, imports: imports, body: ops.joined(separator: "\n\n"))
}

// MARK: - mtl (#127 step 3)

extension Stack {
    /// The where-clause of `memberWhere` without the value parameter, plus `extra` conditions: for
    /// extensions that pin `A` (`A == Env`, `A == Void`), where `A: Sendable` would be redundant.
    func pinnedWhere(_ extra: [String]) -> String {
        let missing = params.dropLast().filter { !$0.impliesSendable }.map { "\($0.name): Sendable" }
        return " where " + (missing + extra).joined(separator: ", ")
    }

    var notStream: Bool { !(outer.isStream || inner.isStream) }

    /// The context parameter of the given layer (`Env`, `S`, `W`, `E`, `L`, …), as named in this stack.
    func contextName(of layer: Layer) -> String? {
        if outer == layer { return outer.outerParams.first?.name }
        if inner == layer { return innerParams.first?.name }
        return nil
    }
}

func monadReaderExtension(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let selfA = stack.applied("A")
    return """
    // MARK: - MonadReader

    \(avail)public extension \(stack.name)\(stack.memberWhere) {
        /// Reads a value from the environment.
        /// asks :: (r -> a) -> m a
        /// - Parameter fn: Projects the value from the environment.
        /// - Returns: The stack holding the projected value.
        static func asks(_ fn: @escaping @Sendable (Env) -> A) -> \(selfA) {
            \(selfA) { I.pure(fn($0)) }
        }

        /// Runs the stack against a modified environment.
        /// local :: (r -> r) -> m a -> m a
        /// - Parameter fn: Transforms the environment before this stack sees it.
        /// - Returns: The stack running against the transformed environment.
        func local(_ fn: @escaping @Sendable (Env) -> Env) -> \(selfA) {
            \(selfA)(rawValue.local(fn))
        }
    }

    \(avail)public extension \(stack.name)\(stack.pinnedWhere(["A == Env"])) {
        /// The environment itself.
        /// ask :: m r
        static var ask: \(selfA) {
            asks { $0 }
        }
    }
    """
}

func monadStateExtension(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let selfA = stack.applied("A")
    return """
    // MARK: - MonadState

    \(avail)public extension \(stack.name)\(stack.memberWhere) {
        /// Reads a value from the state.
        /// gets :: (s -> a) -> m a
        /// - Parameter fn: Projects the value from the state.
        /// - Returns: The stack holding the projected value, leaving the state alone.
        static func gets(_ fn: @escaping @Sendable (S) -> A) -> \(selfA) {
            \(selfA) { state in I.pure(fn(state)) }
        }

        /// Reads the state and replaces it in one step.
        /// state :: (s -> (a, s)) -> m a
        /// - Parameter fn: Computes the value and the next state from the current state.
        /// - Returns: The stack holding the value, with the state replaced.
        static func state(_ fn: @escaping @Sendable (S) -> (A, S)) -> \(selfA) {
            \(selfA) { state in
                let (value, next) = fn(state)
                state = next
                return I.pure(value)
            }
        }
    }

    \(avail)public extension \(stack.name)\(stack.pinnedWhere(["A == S"])) {
        /// The state itself.
        /// get :: m s
        static var get: \(selfA) {
            gets { $0 }
        }
    }

    \(avail)public extension \(stack.name)\(stack.pinnedWhere(["A == Void"])) {
        /// Replaces the state.
        /// put :: s -> m ()
        /// - Parameter new: The new state.
        /// - Returns: The stack that replaces the state.
        static func put(_ new: S) -> \(selfA) {
            \(selfA) { state in
                state = new
                return I.pure(())
            }
        }

        /// Transforms the state.
        /// modify :: (s -> s) -> m ()
        /// - Parameter fn: Computes the next state from the current one.
        /// - Returns: The stack that transforms the state.
        static func modify(_ fn: @escaping @Sendable (S) -> S) -> \(selfA) {
            \(selfA) { state in
                state = fn(state)
                return I.pure(())
            }
        }
    }
    """
}

func monadWriterExtension(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let selfA = stack.applied("A")
    let w = stack.contextName(of: .writer) ?? "W"
    let listened = stack.applied("(A, \(w))")
    let outerWriter = stack.outer == .writer
    let tellBody = outerWriter ? "\(selfA)(Writer(I.pure(()), log))" : "\(selfA)(.pure(Writer((), log)))"
    let listenBody = outerWriter
        ? """
        let log = rawValue.log
                return \(listened)(Writer(rawValue.value.map { ($0, log) }, log))
        """
        : "\(listened)(rawValue.map { $0.listen() })"
    let censorBody = outerWriter
        ? "\(selfA)(Writer(rawValue.value, fn(rawValue.log)))"
        : "\(selfA)(rawValue.map { $0.censor(fn) })"
    return """
    // MARK: - MonadWriter

    \(avail)public extension \(stack.name)\(stack.memberWhere) {
        /// Pairs the value with the log written so far.
        /// listen :: m a -> m (a, w)
        /// - Returns: The stack holding the value and the log.
        func listen() -> \(listened) {
            \(listenBody)
        }

        /// Transforms the log written so far.
        /// censor :: (w -> w) -> m a -> m a
        /// - Parameter fn: Transforms the log.
        /// - Returns: The stack with the transformed log.
        func censor(_ fn: @escaping @Sendable (\(w)) -> \(w)) -> \(selfA) {
            \(censorBody)
        }
    }

    \(avail)public extension \(stack.name)\(stack.pinnedWhere(["A == Void"])) {
        /// Writes to the log.
        /// tell :: w -> m ()
        /// - Parameter log: The entry to append.
        /// - Returns: The stack that writes `log`.
        static func tell(_ log: \(w)) -> \(selfA) {
            \(tellBody)
        }
    }
    """
}

func monadErrorExtension(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let selfA = stack.applied("A")
    switch stack.inner {
    case .optional:
        return """
        // MARK: - MonadError

        \(avail)public extension \(stack.name)\(stack.memberWhere) {
            /// The failed stack (`nil` inside).
            /// throwError :: () -> m a
            /// - Returns: The stack holding `nil`.
            static func throwError() -> \(selfA) {
                \(selfA)(O.pure(nil))
            }

            /// Recovers from `nil` with another stack; values pass through.
            /// catchError :: m a -> (() -> m a) -> m a
            /// - Parameter handler: The stack to run instead of `nil`.
            /// - Returns: The recovered stack.
            func catchError(_ handler: @escaping @Sendable () -> \(selfA)) -> \(selfA) {
                \(selfA)(rawValue.flatMap { inner in
                    switch inner {
                    case .none:
                        handler().rawValue

                    case .some:
                        O.pure(inner)
                    }
                })
            }
        }
        """
    default:
        let err = stack.contextName(of: stack.inner) ?? "E"
        let (failure, failurePattern) = stack.inner == .either ? (".left", ".left") : (".failure", ".failure")
        let success = stack.inner == .either ? ".right" : ".success"
        return """
        // MARK: - MonadError

        \(avail)public extension \(stack.name)\(stack.memberWhere) {
            /// The stack failed with `error`.
            /// throwError :: e -> m a
            /// - Parameter error: The failure.
            /// - Returns: The failed stack.
            static func throwError(_ error: \(err)) -> \(selfA) {
                \(selfA)(O.pure(\(failure)(error)))
            }

            /// Recovers from a failure with another stack; values pass through.
            /// catchError :: m a -> (e -> m a) -> m a
            /// - Parameter handler: Builds the stack to run from the failure.
            /// - Returns: The recovered stack.
            func catchError(_ handler: @escaping @Sendable (\(err)) -> \(selfA)) -> \(selfA) {
                \(selfA)(rawValue.flatMap { inner in
                    switch inner {
                    case let \(failurePattern)(error):
                        handler(error).rawValue

                    case \(success):
                        O.pure(inner)
                    }
                })
            }
        }
        """
    }
}

/// The error side of an error-carrying inner layer: `mapError` for `Result` / `Validation`, `mapLeft` for
/// `Either` (whose left isn't necessarily an error). Emitted on every non-stream stack with such an inner
/// layer, monad or not.
func errorSideExtension(_ stack: Stack) -> String? {
    let errorSides: [Layer: (method: String, constraint: String?)] = [
        .result: ("mapError", "Error"),
        .validation: ("mapError", "Semigroup"),
        .either: ("mapLeft", nil)
    ]
    guard let (method, constraint) = errorSides[stack.inner],
          let err = stack.contextName(of: stack.inner),
          let param = stack.params.first(where: { $0.name == err }) else { return nil }
    let err2 = "\(err)2"
    let declared = param.constraint ?? constraint
    let generic = declared.map { "\(err2): \($0)" } ?? err2
    let target = "\(stack.name)<\((stack.contextNames.map { $0 == err ? err2 : $0 } + ["A"]).joined(separator: ", "))>"
    return """
    // MARK: - Error side

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Transforms the \(stack.inner == .either ? "left side" : "failure") of the inner layer, leaving values alone.
        /// \(stack.inner == .either ? "first" : "withExceptT") :: (e -> e') -> t e a -> t e' a
        /// - Parameter fn: Transforms the \(stack.inner == .either ? "left value" : "failure").
        /// - Returns: The stack with the transformed \(stack.inner == .either ? "left side" : "failure").
        func \(method)<\(generic)>(_ fn: @escaping @Sendable (\(err)) -> \(err2)) -> \(target) {
            \(target)(rawValue.map { $0.\(method)(fn) })
        }
    }
    """
}

// MARK: - Alternative, Bifunctor, Zip (#127 step 4)

extension Stack {
    /// Alternative through the inner layer (MaybeT / ExceptT style: run the left side, fall back to the
    /// right one when its inner value failed), as opposed to through the outer layer (Compose style).
    var alternativeViaInner: Bool {
        inner.facts.alternative && (kind == .monad || outer == .reader || outer == .stateful)
    }
}

func alternativeExtension(_ stack: Stack) -> String {
    let avail = availabilityPrefix(stack)
    let selfA = stack.applied("A")
    let body: String
    let empty: String?
    if stack.alternativeViaInner {
        let successPattern: String? = switch stack.inner {
        case .optional: ".some"
        case .result,
             .validation: ".success"
        case .either: ".right"
        default: nil
        }
        body = if let successPattern {
            """
            \(selfA)(lhs.rawValue.flatMap { left in
                        switch left {
                        case \(successPattern):
                            O.pure(left)

                        default:
                            rhs().rawValue.map { right in I.alt(left, right) }
                        }
                    })
            """
        } else {
            """
            \(selfA)(lhs.rawValue.flatMap { left in
                        rhs().rawValue.map { right in I.alt(left, right) }
                    })
            """
        }
        empty = switch stack.inner {
        case .optional: "\(selfA)(O.pure(nil))"
        case .array: "\(selfA)(O.pure([]))"
        default: nil
        }
    } else {
        body = "\(selfA)(O.alt(lhs.rawValue, rhs().rawValue))"
        empty = switch stack.outer {
        case .optional: "\(selfA)(rawValue: nil)"
        case .array: "\(selfA)(rawValue: [])"
        default: nil
        }
    }
    let how = stack.alternativeViaInner
        ? "Runs `lhs`; where its \(stack.inner.name) value failed, runs `rhs` and combines with `\(stack.inner.name).alt`."
        : "Combines the two with `\(stack.outer.name).alt` on the outer layer."
    let emptyMember = empty.map { """


        /// The identity of ``alt(_:_:)``: no value.
        /// empty :: f a
        static var empty: \(selfA) {
            \($0)
        }
    """ } ?? ""
    return """
    // MARK: - Alternative

    \(avail)public extension \(stack.name)\(stack.memberWhere) {
        /// Choice. \(how)
        /// (<|>) :: f a -> f a -> f a
        /// - Parameters:
        ///   - lhs: The first choice.
        ///   - rhs: The fallback, built only when needed.
        /// - Returns: The combined stack.
        static func alt(
            _ lhs: \(selfA),
            _ rhs: @autoclosure @escaping @Sendable () -> \(selfA)
        ) -> \(selfA) {
            \(body)
        }\(emptyMember)
    }
    """
}

func bifunctorExtension(_ stack: Stack) -> String? {
    guard let err = stack.contextName(of: stack.inner),
          let param = stack.params.first(where: { $0.name == err }) else { return nil }
    let err2 = "\(err)2"
    let errGeneric = "\(err2): \(param.constraint ?? "Sendable")"
    let target = "\(stack.name)<\((stack.contextNames.map { $0 == err ? err2 : $0 } + ["B"]).joined(separator: ", "))>"
    let signature: String
    let call: String
    switch stack.inner {
    case .result:
        signature = """
        func bimap<B: Sendable, \(errGeneric)>(
                _ valueFn: @escaping @Sendable (A) -> B,
                _ errorFn: @escaping @Sendable (\(err)) -> \(err2)
            ) -> \(target)
        """
        call = "$0.bimap(valueFn, errorFn)"
    case .either:
        signature = """
        func bimap<\(errGeneric), B: Sendable>(
                _ leftFn: @escaping @Sendable (\(err)) -> \(err2),
                _ rightFn: @escaping @Sendable (A) -> B
            ) -> \(target)
        """
        call = "$0.bimap(leftFn, rightFn)"
    case .validation:
        signature = """
        func bimap<\(errGeneric), B: Sendable>(
                _ errorFn: @escaping @Sendable (\(err)) -> \(err2),
                _ valueFn: @escaping @Sendable (A) -> B
            ) -> \(target)
        """
        call = "$0.bimap(errorFn, valueFn)"
    default:
        return nil
    }
    return """
    // MARK: - Bifunctor

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Maps both sides of the inner \(stack.inner.name) at once, in the same argument order as `\(stack.inner.name).bimap`.
        /// bimap :: (a -> b) -> (c -> d) -> t a c -> t b d
        \(signature) {
            \(target)(rawValue.map { \(call) })
        }
    }
    """
}

func zipExtension(_ stack: Stack) -> String {
    let pair = stack.applied("(A, B)")
    let fb = stack.applied("B")
    let fc = stack.applied("C")
    return """
    // MARK: - Zip

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Pairs the values of two stacks (applicative, left to right).
        /// zip :: f a -> f b -> f (a, b)
        /// - Parameter other: The second stack.
        /// - Returns: The stack holding both values.
        func zip<B: Sendable>(_ other: \(fb)) -> \(pair) {
            \(pair).liftA2 { ($0, $1) }(self, other)
        }

        /// Combines the values of two stacks with `fn` (applicative, left to right).
        /// zipWith :: (a -> b -> c) -> f a -> f b -> f c
        /// - Parameters:
        ///   - other: The second stack.
        ///   - fn: Combines the two values.
        /// - Returns: The stack holding the combined value.
        func zipWith<B: Sendable, C: Sendable>(
            _ other: \(fb),
            _ fn: @escaping @Sendable (A, B) -> C
        ) -> \(fc) {
            \(fc).liftA2(fn)(self, other)
        }
    }
    """
}

// MARK: - Traversable / Foldable

/// An applicative a traversal can collect its effects in. Swift has no higher-kinded types, so each
/// target is its own overload, on the base types and on the stacks alike.
enum TraverseTarget: CaseIterable {
    case optional, array, result, either, validation

    var name: String {
        switch self {
        case .optional: "an `Optional`"
        case .array: "an `Array` (every combination)"
        case .result: "a `Result` (stops at the first failure)"
        case .either: "an `Either` (stops at the first `left`)"
        case .validation: "a `Validation` (accumulates every failure)"
        }
    }

    /// Generic parameters the target adds after `B`.
    var generics: String {
        switch self {
        case .optional,
             .array: ""
        case .result: ", FE: Error"
        case .either: ", FL: Sendable"
        case .validation: ", FE: Semigroup"
        }
    }

    /// `Optional`, `Array` and `Result` are CoreFP types; `Either` and `Validation` live in DataStructure.
    var isCore: Bool { [.optional, .array, .result].contains(self) }

    func type(_ value: String) -> String {
        switch self {
        case .optional: "\(value)?"
        case .array: "[\(value)]"
        case .result: "Result<\(value), FE>"
        case .either: "Either<FL, \(value)>"
        case .validation: "Validation<FE, \(value)>"
        }
    }
}

extension Layer {
    /// The applicatives this base type's own `traverse` overloads collect into: every target, for every
    /// traversable layer (#127).
    var traverseTargets: [TraverseTarget] {
        facts.traversable ? TraverseTarget.allCases : []
    }

    /// `foldMap` of a value of this layer, with `fn` the per-element function.
    func foldMap(_ value: String, _ fn: String) -> String {
        switch self {
        case .array: "\(value).reduce(M.identity) { M.combine($0, \(fn)($1)) }"
        case .writer: "\(fn)(\(value).value)"
        default: "\(value).foldMap(\(fn))"
        }
    }
}

/// The targets a stack traverses into, split by the module that can name them: a CoreFP stack's
/// `Either` / `Validation` traversals go into DataStructure (`traversalsOutsideCore`).
func traverseTargets(_ stack: Stack, core: Bool) -> [TraverseTarget] {
    TraverseTarget.allCases.filter {
        stack.outer.traverseTargets.contains($0) && stack.inner.traverseTargets.contains($0)
            && (!stack.isCore || $0.isCore == core)
    }
}

/// `Either` / `Validation` traversals of a CoreFP stack, emitted in DataStructure.
func traversalsOutsideCore(_ stack: Stack) -> String {
    """
    \(header)

    import CoreFP

    // MARK: - Traversable into DataStructure applicatives

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
    \(traversals(stack, traverseTargets(stack, core: false)).joined(separator: "\n\n"))
    }

    """
}

func traversals(_ stack: Stack, _ targets: [TraverseTarget]) -> [String] {
    let fb = stack.applied("B")
    return targets.map { target in
        let innerType = stack.iType()
        let collected = target.type(stack.iType("B"))
        // An optional array is the point of traversing an Array layer into Optional; one line, so the
        // lint comment can sit above it without SwiftFormat re-indenting a chain.
        let body = target == .optional && stack.inner == .array
            ? """
            // swiftlint:disable:next discouraged_optional_collection
                    rawValue.traverse { (inner: \(innerType)) -> \(collected) in inner.traverse(fn) }.map { \(fb)(rawValue: $0) }
            """
            : """
            rawValue
                        .traverse { (inner: \(innerType)) -> \(collected) in inner.traverse(fn) }
                        .map { \(fb)(rawValue: $0) }
            """
        return """
            /// Runs `fn` on every value, outer layer first, and collects the effects in \(target.name).
            /// traverse :: Applicative f => (a -> f b) -> t a -> f (t b)
            /// - Parameter fn: The effectful function.
            /// - Returns: The stack of results inside the collected effect.
            func traverse<B: Sendable\(target.generics)>(_ fn: (A) -> \(target.type("B"))) -> \(target.type(fb)) {
                \(body)
            }

            /// Turns a stack of effects into the effect of a stack.
            /// sequence :: Applicative f => t (f b) -> f (t b)
            func sequence<B: Sendable\(target.generics)>() -> \(target.type(fb)) where A == \(target.type("B")) {
                traverse { $0 }
            }
        """
    }
}

func traversableExtension(_ stack: Stack) -> String {
    let innerFold = stack.inner.foldMap("$0", "fn")
    let foldBody = switch stack.outer {
    case .array: "rawValue.reduce(M.identity) { M.combine($0, \(stack.inner.foldMap("$1", "fn"))) }"
    case .writer: stack.inner.foldMap("rawValue.value", "fn")
    default: "rawValue.foldMap { \(innerFold) }"
    }
    return """
    // MARK: - Traversable / Foldable

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
    \(traversals(stack, traverseTargets(stack, core: true)).joined(separator: "\n\n"))

        /// Maps every value to a monoid and combines them, outer layer first.
        /// foldMap :: Monoid m => (a -> m) -> t a -> m
        /// - Parameter fn: Maps a value to the monoid.
        /// - Returns: The combination, or `M.identity` when there is no value.
        func foldMap<M: Monoid>(_ fn: (A) -> M) -> M {
            \(foldBody)
        }
    }
    """
}

// MARK: - MFunctor

/// `hoist` changes one layer and keeps the other. Swift can't name the stack a new layer makes (no
/// higher-kinded types), so it returns the nested value, and the lifting property (`.readerT`,
/// `.arrayT`, …) picks the matching stack.
func mfunctorExtension(_ stack: Stack) -> String {
    let outerCtx = Array(stack.contextNames.prefix(stack.outer.outerParams.count))
    let result = stack.outer.type(around: "I2", outerCtx, asInner: false)
    return """
    // MARK: - MFunctor

    \(availabilityPrefix(stack))public extension \(stack.name)\(stack.memberWhere) {
        /// Changes the inner layer with `nat` and keeps the outer one. `nat` should be a natural
        /// transformation (it changes the layer, not the value inside it). Lift the result into the
        /// stack of the new layers with its lifting property (`.\(stack.outer.liftName)`).
        /// hoist :: (forall a. m a -> n a) -> t m b -> t n b
        /// - Parameter nat: Turns the inner layer into another one.
        /// - Returns: The nested value with the new inner layer.
        func hoistInner<I2: Sendable>(_ nat: @escaping @Sendable (I) -> I2) -> \(result) {
            rawValue.map(nat)
        }
    }
    """
}

// MARK: - Capabilities (#127)

// Which operations each stack should have is derived here, not remembered. Each `Layer` states the facts
// the rules need (`facts`); each `Capability` has one composition rule (`Stack.composes`), the Haskell
// instance it mirrors. `Stack.implements` records what the templates emit today, so the coverage report
// shows every gap.
// `--check` verifies the facts against the base types' API (and the naming standard), so the table can't
// drift from the code.

/// What a layer can do on its own, as its base type provides it.
struct LayerFacts {
    var traversable = false
    var alternative = false
    var bifunctor = false
    var zip = false
    /// Carries a failure (structural: no API witness yet, `throwError` / `catchError` arrive with #127).
    var error = false
    var env = false
    var state = false
    var log = false
}

extension Layer {
    var facts: LayerFacts {
        switch self {
        case .array: LayerFacts(traversable: true, alternative: true, zip: true)
        case .optional: LayerFacts(traversable: true, alternative: true, zip: true, error: true)
        case .result: LayerFacts(traversable: true, alternative: true, bifunctor: true, zip: true, error: true)
        case .either: LayerFacts(traversable: true, alternative: true, bifunctor: true, zip: true, error: true)
        case .nonEmpty: LayerFacts(traversable: true, zip: true)
        case .validation: LayerFacts(traversable: true, alternative: true, bifunctor: true, zip: true, error: true)
        case .writer: LayerFacts(traversable: true, zip: true, log: true)
        case .reader: LayerFacts(zip: true, env: true)
        case .stateful: LayerFacts(zip: true, state: true)
        case .publisher: LayerFacts(alternative: true, bifunctor: true, zip: true, error: true)
        case .asyncStream: LayerFacts(zip: true)
        }
    }

    var isStream: Bool { self == .publisher || self == .asyncStream }

    /// Where the base type's API lives, for `--check`.
    var sourceFolders: [String] {
        let folder = switch self {
        case .publisher: "Combine"
        case .asyncStream: "ModernConcurrency"
        default: name
        }
        let modules = isCore ? ["CoreFP", "CoreFPOperators"] : ["DataStructure", "DataStructureOperators"]
        return modules.map { "Sources/\($0)/\(folder)" }
    }
}

enum Capability: String, CaseIterable {
    case running = "Running"
    case monadTrans = "MonadTrans"
    case mfunctor = "MFunctor"
    case monadReader = "MonadReader"
    case monadState = "MonadState"
    case monadWriter = "MonadWriter"
    case monadError = "MonadError"
    case bifunctor = "Bifunctor"
    case alternative = "Alternative"
    case traversable = "Traversable"
    case zip = "Zip"

    /// The members the capability adds, under the naming standard.
    var members: String {
        switch self {
        case .running: "closure `init`, `run` (`eval`, `exec` for state)"
        case .monadTrans: "`liftOuter`, `liftInner`"
        case .mfunctor: "`hoistInner`"
        case .monadReader: "`ask`, `asks`, `local`, `contramap`"
        case .monadState: "`get`, `gets`, `put`, `modify`, `state`"
        case .monadWriter: "`tell`, `listen`, `censor`"
        case .monadError: "`throwError`, `catchError`, `mapError` (`mapLeft` for `Either`)"
        case .bifunctor: "`bimap`"
        case .alternative: "`<|>` / `alt`, `empty`"
        case .traversable: "`traverse`, `sequence`, `foldMap`"
        case .zip: "`zip`, `zipWith`"
        }
    }

    /// The composition rule, as it reads in the report.
    var rule: String {
        switch self {
        case .running: "outer is Reader, Stateful or Writer"
        case .monadTrans: "every stack"
        case .mfunctor: "every stack"
        case .monadReader: "outer is Reader"
        case .monadState: "outer is Stateful"
        case .monadWriter: "Writer in either position, and the stack is a monad"
        case .monadError: "inner carries an error, and the stack is a monad"
        case .bifunctor: "inner is a bifunctor"
        case .alternative: "inner is Alternative and the stack is a monad (or outer is Reader / Stateful); or outer is Alternative (Compose)"
        case .traversable: "both layers are traversable"
        case .zip: "the stack is applicative"
        }
    }
}

enum Verdict {
    /// The template emits it.
    case emitted
    /// The rule says it composes, the template doesn't emit it yet.
    case missing
    /// It doesn't compose for this stack.
    case notApplicable
    /// A stream layer: tracked in ReactiveConcurrency#43.
    case deferred

    var symbol: String {
        switch self {
        case .emitted: "✓"
        case .missing: "✗"
        case .notApplicable: "·"
        case .deferred: "→RC"
        }
    }
}

extension Stack {
    /// Whether `capability`'s rule says it composes for this stack.
    func composes(_ capability: Capability) -> Bool {
        let (o, i) = (outer.facts, inner.facts)
        switch capability {
        case .running: return [.reader, .stateful, .writer].contains(outer)
        case .monadTrans,
             .mfunctor: return true
        case .monadReader: return outer == .reader
        case .monadState: return outer == .stateful
        case .monadWriter: return (outer == .writer || inner == .writer) && kind == .monad
        case .monadError: return i.error && kind == .monad
        case .bifunctor: return i.bifunctor
        case .alternative:
            let viaInner = i.alternative && (kind == .monad || outer == .reader || outer == .stateful)
            let viaOuter = o.alternative && !(outer == .reader || outer == .stateful)
            return viaInner || viaOuter
        case .traversable: return o.traversable && i.traversable
        case .zip: return kind != .functor
        }
    }

    /// What the templates emit today.
    func implements(_ capability: Capability) -> Bool {
        switch capability {
        case .running: [.reader, .stateful, .writer].contains(outer)
        case .monadTrans: notStream
        case .monadReader,
             .monadState,
             .monadWriter,
             .monadError,
             .alternative,
             .bifunctor,
             .zip,
             .traversable,
             .mfunctor: notStream && composes(capability)
        }
    }

    func verdict(_ capability: Capability) -> Verdict {
        if implements(capability) { return .emitted }
        if outer.isStream || inner.isStream { return .deferred }
        return composes(capability) ? .missing : .notApplicable
    }
}

// MARK: - Coverage report

func coverageReport() -> String {
    let capabilities = Capability.allCases
    var lines = [
        "# Transformer capability coverage",
        "",
        "Generated by `Scripts/GenerateTransformers.swift`; do not edit. Regenerate with",
        "`swift Scripts/GenerateTransformers.swift` from the package root. See #127.",
        "",
        "✓ emitted · ✗ the rule says it composes, not emitted yet · `·` doesn't compose · →RC stream layer,",
        "tracked in ReactiveConcurrency#43.",
        "",
        "## Totals",
        ""
    ]
    for capability in capabilities {
        let verdicts = inventory.map { $0.verdict(capability) }
        let count: (Verdict) -> Int = { v in verdicts.filter { $0.symbol == v.symbol }.count }
        lines.append("- **\(capability.rawValue)**: \(count(.emitted)) emitted, \(count(.missing)) missing, "
            + "\(count(.notApplicable)) not applicable, \(count(.deferred)) deferred")
    }
    lines += ["", "## Rules", ""]
    for capability in capabilities {
        lines.append("- **\(capability.rawValue)** (\(capability.members)): \(capability.rule).")
    }
    lines += ["", "## Stacks", "", "| Stack | " + capabilities.map(\.rawValue).joined(separator: " | ") + " |"]
    lines.append("|---|" + capabilities.map { _ in "---" }.joined(separator: "|") + "|")
    for stack in inventory.sorted(by: { $0.name < $1.name }) {
        lines.append("| `\(stack.name)` | " + capabilities.map { stack.verdict($0).symbol }.joined(separator: " | ") + " |")
    }
    return lines.joined(separator: "\n") + "\n"
}

// MARK: - Check (`--check`)

/// API that witnesses a layer fact. A fact the table claims must be witnessed in the layer's folders; a
/// witness found for a fact the table denies is drift too.
let witnesses: [(fact: String, pattern: String, value: (LayerFacts) -> Bool)] = [
    ("traversable", #"func traverse\b"#, \.traversable),
    ("alternative", #"func <\|> "#, \.alternative),
    ("bifunctor", #"func bimap\b"#, \.bifunctor),
    ("zip", #"func zip\b"#, \.zip),
    ("env", #"static var ask\b"#, \.env),
    ("state", #"static var get\b"#, \.state),
    ("log", #"static func tell\b"#, \.log)
]

/// Names the naming standard replaces. A match is a violation unless it is listed in `pendingRenames`.
let forbiddenNames: [(layer: Layer, pattern: String, standard: String)] = [
    (.result, #"func mapLeft\b"#, "map"),
    (.result, #"func mapRight\b"#, "mapError"),
    (.publisher, #"func mapLeft\b"#, "map"),
    (.publisher, #"func mapRight\b"#, "mapError"),
    (.either, #"func mapRight\b"#, "map"),
    (.validation, #"func mapSuccess\b"#, "map"),
    (.validation, #"func mapFailure\b"#, "mapError"),
    (.reader, #"\brunReader\b"#, "run"),
    (.stateful, #"\brunStateful\b"#, "run"),
    (.writer, #"\brunWriter\b"#, "run")
]

/// Names the naming standard requires on the base types: a capability spelled the same way on a base
/// type and on every stack that has it.
let requiredNames: [(layer: Layer, pattern: String, name: String)] = [
    (.reader, #"let run: "#, "run"),
    (.reader, #"static var ask\b"#, "ask"),
    (.reader, #"static func asks\b"#, "asks"),
    (.reader, #"func local\b"#, "local"),
    (.reader, #"func contramap\b"#, "contramap"),
    (.stateful, #"func run\(_ initial"#, "run"),
    (.stateful, #"func eval\b"#, "eval"),
    (.stateful, #"func exec\b"#, "exec"),
    (.stateful, #"static var get\b"#, "get"),
    (.stateful, #"static func gets\b"#, "gets"),
    (.stateful, #"static func put\b"#, "put"),
    (.stateful, #"static func modify\b"#, "modify"),
    (.stateful, #"static func state\b"#, "state"),
    (.writer, #"func run\(\)"#, "run"),
    (.writer, #"static func tell\b"#, "tell"),
    (.writer, #"func listen\b"#, "listen"),
    (.writer, #"func censor\b"#, "censor"),
    (.result, #"static func throwError\b"#, "throwError"),
    (.result, #"func catchError\b"#, "catchError"),
    (.optional, #"static func throwError\b"#, "throwError"),
    (.optional, #"func catchError\b"#, "catchError"),
    (.either, #"static func throwError\b"#, "throwError"),
    (.either, #"func catchError\b"#, "catchError"),
    (.validation, #"func mapError\b"#, "mapError"),
    (.either, #"func mapLeft\b"#, "mapLeft")
]

/// Known violations, waiting for their rename. Listing one that's already fixed fails the check too.
let pendingRenames: Set<String> = []

func sources(in folders: [String]) -> String {
    folders.flatMap { folder -> [String] in
        let url = root.appendingPathComponent(folder)
        guard let files = fileManager.enumerator(at: url, includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }.joined(separator: "\n")
}

func matches(_ pattern: String, in text: String) -> Bool {
    text.range(of: pattern, options: .regularExpression) != nil
}

func checkCapabilities() -> [String] {
    var problems: [String] = []
    for layer in Layer.allCases {
        let text = sources(in: layer.sourceFolders)
        for witness in witnesses {
            let claimed = witness.value(layer.facts)
            let found = matches(witness.pattern, in: text)
            if claimed, !found {
                problems.append("\(layer.name): the table claims \(witness.fact), but no `\(witness.pattern)` in \(layer.sourceFolders)")
            }
            if !claimed, found {
                problems.append("\(layer.name): `\(witness.pattern)` exists, but the table doesn't claim \(witness.fact)")
            }
        }
    }
    for rule in requiredNames where !matches(rule.pattern, in: sources(in: rule.layer.sourceFolders)) {
        problems.append("\(rule.layer.name) is missing `\(rule.name)` from the naming standard")
    }
    var stillPending: Set<String> = []
    for rule in forbiddenNames {
        let name = "\(rule.layer.name).\(rule.pattern.replacingOccurrences(of: #"func "#, with: "").replacingOccurrences(of: #"\b"#, with: ""))"
        guard matches(rule.pattern, in: sources(in: rule.layer.sourceFolders)) else { continue }
        if pendingRenames.contains(name) {
            stillPending.insert(name)
        } else {
            problems.append("\(name) breaks the naming standard: use `\(rule.standard)`")
        }
    }
    for name in pendingRenames.subtracting(stillPending) {
        problems.append("\(name) is listed in pendingRenames but no longer exists: remove it from the list")
    }
    return problems
}

// MARK: - Main

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let fileManager = FileManager.default

if CommandLine.arguments.contains("--check") {
    let problems = checkCapabilities()
    guard problems.isEmpty else {
        FileHandle.standardError.write(Data((problems.map { "error: \($0)" }.joined(separator: "\n") + "\n").utf8))
        exit(1)
    }
    print("Capability table matches the base types.")
    exit(0)
}

func generatedDirectory(_ module: String) -> URL {
    root.appendingPathComponent("Sources/\(module)/Transformer/Generated", isDirectory: true)
}

let names = inventory.map(\.name)
if Set(names).count != names.count {
    FileHandle.standardError.write(Data("Duplicate stack in inventory\n".utf8))
    exit(1)
}

for module in ["CoreFP", "DataStructure", "CoreFPOperators", "DataStructureOperators"] {
    let directory = generatedDirectory(module)
    try? fileManager.removeItem(at: directory)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
}

for stack in inventory {
    if stack.isCore, stack.implements(.traversable), !traverseTargets(stack, core: false).isEmpty {
        let url = generatedDirectory("DataStructure").appendingPathComponent("\(stack.name)+Traversable.swift")
        try traversalsOutsideCore(stack).write(to: url, atomically: true, encoding: .utf8)
    }
    let structURL = generatedDirectory(stack.module).appendingPathComponent("\(stack.name).swift")
    try structFile(stack).write(to: structURL, atomically: true, encoding: .utf8)
    let operatorURL = generatedDirectory(stack.operatorModule).appendingPathComponent("\(stack.name)+Operators.swift")
    try operatorFile(stack).write(to: operatorURL, atomically: true, encoding: .utf8)
}

try coverageReport().write(to: root.appendingPathComponent("docs/transformer-coverage.md"), atomically: true, encoding: .utf8)
print("Generated \(inventory.count) transformer stacks and docs/transformer-coverage.md.")
