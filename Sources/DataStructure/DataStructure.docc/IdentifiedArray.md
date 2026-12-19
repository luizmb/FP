# ``IdentifiedArray``

`IdentifiedArray<ID, Element>` is a `Sendable`, value-type (copy-on-write) ordered collection that keeps a **user-defined order exactly like `Array`** while offering **O(1)** lookup and in-place update by a stable identifier.

Order lives in the element buffer; a side index — a custom open-addressing hash table of `UInt32` offsets — maps `id → position` and never dictates order, so unsorted `UUID`s never reshuffle your data. Identifiers are unique: inserting an element whose id already exists replaces it in place (last-wins), keeping its position.

```swift
import DataStructure

struct User: Identifiable { let id: Int; var name: String }

// Construction — Identifiable elements
var users: IdentifiedArrayOf<User> = IdentifiedArray([
    User(id: 1, name: "Alice"),
    User(id: 2, name: "Bob"),
])

users[id: 1]?.name      // "Alice"  — O(1)
users.elements          // [User(1), User(2)] — ordered
users.ids               // [1, 2]
users.count             // 2
```

`IdentifiedArrayOf<E>` is a typealias for `IdentifiedArray<E.ID, E>` where `E: Identifiable`.

---

## Construction

```swift
// Identifiable — id derived from Element.id
let fromUsers = IdentifiedArray([User(id: 1, name: "Alice")])

// Non-Identifiable — supply the id via key path…
struct Project: Sendable { let slug: String; var title: String }
let loadedProjects = [Project(slug: "fp", title: "FP"), Project(slug: "swiftrex", title: "SwiftRex")]
let bySlug = IdentifiedArray(loadedProjects, id: \Project.slug)

// …or a closure
let bySlugClosure = IdentifiedArray(loadedProjects, id: { (project: Project) in project.slug })

// Empty (Identifiable)
var empty = IdentifiedArrayOf<User>()
```

Duplicate ids in the source are resolved last-wins: the first occurrence fixes the position, the last supplies the value.

---

## Lookup & mutation

```swift
var team = IdentifiedArray([User(id: 1, name: "Alice"), User(id: 2, name: "Bob")])

// Lookup — O(1)
team[id: 2]                 // Optional(User(id: 2, name: "Bob"))
team.contains(id: 2)        // true
team.position(id: 2)        // Optional(1)

// Update in place — O(1), keeps position
team[id: 2] = User(id: 2, name: "Robert")

// Append at the tail — O(1) amortised (or replace in place if id exists)
team.append(User(id: 3, name: "Carol"))

// Insert at a position — O(n) (order preserved → tail reindex)
team.insert(User(id: 0, name: "Zed"), at: 0)

// Remove — O(n)
team.remove(id: 1)
team.remove(at: 0)
```

The `[id:]` setter mirrors the collection `[id:]` subscript, including the id-mismatch no-op guard:

| `newValue`            | matching id exists | result            |
|-----------------------|:---:|---------------------------|
| `nil`                 | yes | remove                    |
| `nil`                 | no  | no-op                     |
| `v` where `v.id == id`| yes | replace in place          |
| `v` where `v.id == id`| no  | append to end             |
| `v` where `v.id != id`| —   | no-op (id-mismatch guard) |

---

## Collection conformance

`IdentifiedArray` is a `RandomAccessCollection` over its elements (integer-indexed, like `Array`):

```swift
let roster = IdentifiedArray([User(id: 1, name: "Alice"), User(id: 2, name: "Bob")])

roster[0]                 // User(id: 1, name: "Alice") — positional
roster.first?.name        // "Alice"
roster.map(\.id)          // [1, 2]
for user in roster {      // iterates in order
    print(user.name)
}
```

It is also `Equatable` / `Hashable` (by element sequence) and `CustomStringConvertible`.

---

## Complexity

Versus a plain `[Element]` using `first(where:)` / `firstIndex(where:)`:

| Operation | `[Element]` | `IdentifiedArray` |
|---|---|---|
| lookup / update by id | O(n) | **O(1)** |
| append | O(1) | O(1) amortised |
| insert / remove at position | O(n) | O(n) (tail reindex) |
| ordered iteration | O(n) | O(n) |

The index is a hand-rolled open-addressing table (linear probing, power-of-two capacity, 0.75 load factor, backward-shift deletion) of `UInt32` offsets, plus a parallel cache of ids so probing and reindexing never call the `id` closure. Positional insert/remove reindex the shifted tail with a flat integer scan rather than rehashing every element.

---

## Optics

`IdentifiedArray` is a first-class optical citizen — every optic composes with `>>>` / `<<<` (import `DataStructureOperators` / `CoreFPOperators`).

```swift
// O(1) AffineTraversal focusing one element by id, zero-copy in-place mutation
IdentifiedArrayOf<User>.ix(id: 2).preview(users)?.name
IdentifiedArrayOf<User>.ix(id: 2) >>> ^\.name          // compose deeper

// AffineTraversal by position
IdentifiedArrayOf<User>.ix(0)

// Traversal over every element (or a predicate subset)
IdentifiedArrayOf<User>.traversed
IdentifiedArrayOf<User>.traversed(where: { $0.id.isMultiple(of: 2) })

// Iso / Prism to Array
IdentifiedArrayOf<User>.arrayIso                       // lawful Iso  <-> [Element]
IdentifiedArrayOf<User>.dedupPrism                     // Prism [Element] -> IdentifiedArray (iff ids unique)

// Lawful keyed iso — pairs the lookup with the order a bare dictionary would lose
IdentifiedArrayOf<User>.orderedDictionaryIso           // Iso <-> (ids: [ID], lookup: [ID: Element])
```

`ix(id:).lift` mutates the focused element in place without CoW-copying the buffer:

```swift
let bump = EndoMut<User> { $0.name = $0.name.uppercased() }
let mutate = IdentifiedArrayOf<User>.ix(id: 2).lift(bump)
mutate(&users)   // only the matched element is touched; the buffer is not copied
```

The `.dictionary` getter projects to `[ID: Element]` but is explicitly **lossy** — it drops order, so it is a getter, *not* an iso. Use `orderedDictionaryIso` when you need a lawful round-trip.

For non-`Identifiable` elements, `arrayIso(id:)`, `dedupPrism(id:)`, and `orderedDictionaryIso(id:)` take an explicit id closure.

---

## Algebra and the lawful surface

`IdentifiedArray` is a **`Semigroup`**: `<>` appends the right-hand elements into the left-hand one with last-wins on duplicate ids, keeping left-hand positions. This is associative.

```swift
let left = IdentifiedArray([User(id: 1, name: "Alice"), User(id: 2, name: "Bob")])
let right = IdentifiedArray([User(id: 2, name: "Bobby"), User(id: 3, name: "Carol")])
(left <> right).ids                 // [1, 2, 3]
(left <> right)[id: 2]?.name        // "Bobby"  — right value wins, left position kept
```

It deliberately has **no `Functor` / `Applicative` / `Monad` / `Monoid`**:

- A lawful (structure-preserving) `Functor` may not change the collection's count. An element-type-changing `map` that re-keys can collapse duplicate ids (last-wins), shrinking the count — so it is not a lawful functor. (Same reason `Set` is not a `Functor`.)
- `Applicative` / `Monad` would require free concatenation, producing duplicate ids the type forbids; collapsing to restore uniqueness breaks their laws.
- `Monoid` needs an empty `identity`, but `static var identity` cannot supply the `id` closure an arbitrary `Element` requires.

For value transforms that change the element type, bridge through `.elements` (the fully lawful `Array` functor/monad) and rebuild with `dedupPrism` (which surfaces id collisions) or `arrayIso` (last-wins normalise) — at a copy cost:

```swift
let renamed = IdentifiedArray(
    users.elements.map { User(id: $0.id, name: $0.name.uppercased()) }
)
```

In-place, same-identity edits stay on the type via `subscript(id:)`, `ix(id:)`, and `traversed`.

---

## See also

- [`NonEmpty`](NonEmpty.md) — the other constrained collection (Semigroup, no Monoid)
- Safe collection access (`[safe:]`, `[id:]`) in [Everyday Helpers](../corefp/everydayhelpers), and the `ix` optics in [Optics](../corefp/optics)

---

## For Haskell developers

`IdentifiedArray` doesn't map to a single Haskell type — it's a Swift-ecosystem-specific data structure solving a Swift-ecosystem-specific problem (SwiftUI's `ForEach`/diffing needs stable per-element identity *and* a user-controlled order, together, in one value). Its real-world inspiration is a Swift library, not a Haskell one: Point-Free's `swift-identified-collections`, which this type's API (`IdentifiedArrayOf<E>`, `subscript(id:)`, last-wins on duplicate insert) closely mirrors.

The closest Haskell-side concept is a combination, not a single type: `Data.Map`/`Data.IntMap` (from `containers`) for O(log n) — not O(1), Haskell has no open-addressing hash map in `containers` — keyed lookup, paired with a separate insertion-order-tracking structure, since plain `Map`/`IntMap` are ordered by key, not by insertion. Nothing in `containers` or common Haskell collection packages combines both properties in one type the way `IdentifiedArray` does.

| This library | Closest Haskell-ecosystem parallel |
|---|---|
| `IdentifiedArray<ID, Element>` | no single type; conceptually `Map k v` (`containers`) + a separate insertion-order list |
| `subscript(id:)` lookup/update | `Data.Map.lookup` / `Data.Map.insert` (keyed access, different complexity/ordering) |
| `.elements` (ordered `[Element]`) | `Data.Map.elems`, but note `elems` is key-ordered, not insertion-ordered |
| `<>` (Semigroup, last-wins) | `Data.Map.union`, though `union` is **left**-biased where this type is **right/last**-biased — `Data.Map.unionWith (flip const)` is the closer match |
| `ix(id:)` / `traversed` (optics) | no `containers` equivalent; closest is manual `Data.Map.adjust` / `at` from `lens` |
| deliberately no `Functor`/`Monad`/`Monoid` | same reasoning `Data.Map` isn't a lawful `Functor` in its keys, only in `Functor (Map k)`'s values |

**References:**
- [`swift-identified-collections`](https://github.com/pointfreeco/swift-identified-collections) (Point-Free) — the direct real-world inspiration for this type's shape and API
- [`Data.Map`](https://hackage.haskell.org/package/containers/docs/Data-Map.html) / [`Data.IntMap`](https://hackage.haskell.org/package/containers/docs/Data-IntMap.html) (`containers`) — the closest built-in Haskell parallel, modulo ordering and complexity differences noted above
