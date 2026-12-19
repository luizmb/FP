// SPDX-License-Identifier: Apache-2.0
import CoreFP

public extension NonEmpty {
    /// traverse :: (a -> [b]) -> NonEmpty a -> [NonEmpty b]
    /// Every combination, head first: the list applicative.
    func traverse<B>(_ fn: (A) -> [B]) -> [NonEmpty<B>] {
        let heads = fn(head)
        let tails = tail.reduce([[B]]([[]])) { partial, element in
            let options = fn(element)
            return partial.flatMap { prefix in options.map { prefix + [$0] } }
        }
        return heads.flatMap { head in tails.map { NonEmpty<B>(head: head, tail: $0) } }
    }

    /// sequence :: NonEmpty [b] -> [NonEmpty b]
    func sequence<B>() -> [NonEmpty<B>] where A == [B] {
        traverse(CoreFP.id)
    }
}
