# Sendable-First Composition

Why every composition surface takes `@Sendable` closures, what that asks of your code, and where side
effects belong.

## Overview

FP is a **Sendable-first** library. Composition (functor / applicative / monad / transformer operators, function helpers, optics, etc.) requires `@Sendable` closures end-to-end; side effects live at the boundary, outside the composition layer.

This is a deliberate FP discipline rather than a Swift concurrency quirk: composition should be pure, and `@Sendable` is the strongest static guarantee Swift gives us that a closure carries no side-channel state.

## Closures should ideally capture *nothing*

`@Sendable` rules out closures that capture non-Sendable values (mutable view-controller state, services, classes), and that's the first line of defence. But the deeper FP principle is stronger: **the closures you pass to `map` / `flatMap` / `<*>` / `compose` / `>=>` ideally shouldn't capture anything at all**, not even Sendable values.

A closure that captures a captured variable introduces hidden inputs (or hidden outputs). Two flavours:

- **Effect**: the closure writes to something outside itself: increments a counter, mutates a class property, logs, sends a network request. The function's *output* depends on more than its arguments; it changes the world.
- **Co-effect**: the closure reads from something outside itself: a global, a singleton, the current time, a flag stored in `self`. The function's output depends on more than its arguments; it observes the world.

Either kind of capture breaks **referential transparency**: the property that `f(x)` always returns the same value for the same `x`, and that replacing `f(x)` with its result anywhere in the program doesn't change behaviour. Without referential transparency, equational reasoning collapses: you can no longer refactor by substitution, test by passing arguments, or rely on the functor/applicative/monad laws.

The library can't enforce capture-freeness at the type level (Swift has no `@Pure` attribute), so it does the next-best thing and requires `@Sendable`, which at least blocks non-Sendable captures. The intent is for you to go further:

```swift-sketch
// ❌ Co-effect: reads `formatter` from the enclosing scope
let formatter = DateFormatter()  // (Sendable struct, would compile)
let render = { (date: Date) -> String in formatter.string(from: date) }

// ❌ Effect: writes `count` from the enclosing scope
var count = 0
let increment = { (n: Int) -> Int in count += 1; return n + count }

// ✅ Capture-free: depends only on its argument
let render = { (date: Date) -> String in
    DateFormatter().string(from: date)   // or pass the formatter as an argument
}

// ✅ State threaded explicitly through the type system
let increment: @Sendable (Int) -> Stateful<Int, Int> = { n in
    Stateful<Int, Int> { state in state += 1; return n + state }
}
```

Where state, dependencies, environments, or accumulated logs are unavoidable, the library gives you a *type* to represent them: `Stateful` for mutation, `Reader` for dependencies, `Writer` for accumulated logs, `Either` / `Validation` for failure. Lift the would-be capture into one of those, and the closure stays capture-free while the dependency becomes visible in the function's type signature.

Closures that capture nothing can't surprise you. That's the bar; `@Sendable` is the floor.

## What's `Sendable` in the library

| Layer | Sendable status |
|---|---|
| All algebraic types (`Either`, `Validation`, `Reader`, `Stateful`, `Writer`, `Loading`, `Newtype`, `Endo`, `EndoMut`, `Iso`, `Lens`, `Prism`, `AffineTraversal`, transformer stacks such as `ReaderTArray`, …) | **Conditionally** `Sendable` when their type parameters are Sendable |
| `NonEmpty`, `IdentifiedArray` | Always `Sendable`; their element (and id) types are *required* to be `Sendable` |
| `Semigroup`, `Monoid`, `SumType2`, `FunctionWrapper`, `CaseMatchable`, `HasCases`, `HasMax`, `HasMin`, `SIMDMonoidScalar` | Refine `Sendable` (conformers must be Sendable) |
| `apply` / `<*>` / `flatMap` / `>>-` / `>=>` / `liftA2` / `fmap` / `<£>` / `>>>` / composition helpers (`compose`, `curry`, `flip`, `withArg`, …) | Take and return `@Sendable` closures |
| `KeyPath` / `WritableKeyPath` | Retroactively `@unchecked Sendable` (immutable metadata, safe to share) |

## Lifting `KeyPath` into `@Sendable` functions

Swift's implicit `KeyPath → (Root) -> Value` conversion produces a closure that is **not** `@Sendable`, even though `KeyPath` itself is Sendable. To pass a key path into composition, lift it explicitly:

```swift
import CoreFP            // `get(_:)`, the unambiguous free function
import CoreFPOperators   // prefix `^`, the terse form

struct User: Sendable { var name: String }

let predicate1 = compose(get(\User.name), equals("Alice"))      // 1. Unambiguous
let predicate2 = compose(^\User.name, equals("Alice"))          // 2. Operator
let predicate3 = compose({ (user: User) in user.name }, equals("Alice"))   // 3. Explicit closure
```

The `^` prefix operator is overloaded:
- `^\Person.age` on a `WritableKeyPath` returns a `Lens<Person, Int>`.
- `^\Person.name` on a `KeyPath` (`let` property) returns either a curried Lens builder or a `@Sendable (Person) -> String` getter, picked by call-site context. When the context is ambiguous, fall back to `get(_:)`.

## Side effects at the boundary

A `@Sendable` closure can capture `self` only if `self` is itself Sendable. View controllers, view models, and most reference types aren't, and shouldn't be smuggled into composition. The library uses two boundary patterns:

```swift-sketch
// 1. Combine: `sink` is non-@Sendable, accepts non-Sendable self
publisher
    .map(parseUser)             // pure composition, @Sendable closures
    .sink { [weak self] user in self?.update(user) }   // boundary

// 2. Reader: pass dependencies through the environment, not via capture
reader.run(env)            // returns a value; act on `self` next to it
```

## Composition surfaces forbid `inout` captures

`Stateful<S, A>` stores `@Sendable (inout S) -> A` and threads state through `flatMap`. The `@Sendable` requirement forbids capturing an `inout` from an enclosing scope into the closure body, so applicative / monad combinators evaluate each sub-`Stateful` *before* wrapping the next `@Sendable` block:

```swift-sketch
Stateful<S, B> { s in
    let f = sf.runInPlace(&s)           // run sf first  (state advances)
    let a = sa.runInPlace(&s)           // run sa second (state advances again)
    return ...                   // combine results inside the @Sendable body
}
```

This matches the standard left-to-right applicative semantics for State.

## Algebra protocols imply `Sendable`

Because the algebra layer is intended for value types you compose and pass around, `Semigroup` (and therefore `Monoid`, `SumType2`, etc.) refine `Sendable`. The standard numeric, string, array, set, dictionary, and option types satisfy this trivially. If you write a custom `Semigroup`, the conforming type must be `Sendable`, usually free for value types.

## See Also

- <doc:OperatorVocabulary>
- <doc:MonadTransformers>
