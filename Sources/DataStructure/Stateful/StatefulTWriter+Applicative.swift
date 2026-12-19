// SPDX-License-Identifier: Apache-2.0
import CoreFP
import Foundation

// StatefulTWriter: outer = Stateful, inner = Writer
// Type: Stateful<S, Writer<W, A>>

/// apply for StatefulTWriter: Stateful<S,Writer<W,(A->B)>> -> Stateful<S,Writer<W,A>> -> Stateful<S,Writer<W,B>>
func applyStatefulWriter<S, W: Monoid, A, B>(
    _ sf: Stateful<S, Writer<W, @Sendable (A) -> B>>,
    _ sa: Stateful<S, Writer<W, A>>
) -> Stateful<S, Writer<W, B>> {
    Stateful<S, Writer<W, B>> { s in
        let wf = sf.runInPlace(&s)
        let wa = sa.runInPlace(&s)
        return Writer<W, B>(wf.value(wa.value), W.combine(wf.log, wa.log))
    }
}

/// liftA2 for StatefulTWriter
func liftA2StatefulWriter<S, W: Monoid, A, B, C>(
    _ fn: @escaping @Sendable (A, B) -> C
) -> (Stateful<S, Writer<W, A>>, Stateful<S, Writer<W, B>>) -> Stateful<S, Writer<W, C>> {
    { sa, sb in
        Stateful<S, Writer<W, C>> { s in
            let wa = sa.runInPlace(&s)
            let wb = sb.runInPlace(&s)
            return Writer<W, C>(fn(wa.value, wb.value), W.combine(wa.log, wb.log))
        }
    }
}

/// seqRight for StatefulTWriter
func seqRightStatefulWriter<S, W: Monoid, A, B>(
    _ lhs: Stateful<S, Writer<W, A>>,
    _ rhs: Stateful<S, Writer<W, B>>
) -> Stateful<S, Writer<W, B>> {
    Stateful<S, Writer<W, B>> { s in lhs.runInPlace(&s).seqRight(rhs.runInPlace(&s)) }
}

/// seqLeft for StatefulTWriter
func seqLeftStatefulWriter<S, W: Monoid, A, B>(
    _ lhs: Stateful<S, Writer<W, A>>,
    _ rhs: Stateful<S, Writer<W, B>>
) -> Stateful<S, Writer<W, A>> {
    Stateful<S, Writer<W, A>> { s in lhs.runInPlace(&s).seqLeft(rhs.runInPlace(&s)) }
}
