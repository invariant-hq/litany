(* Fixture for needless-mutually-recursive-types: each FIRE marker sits
   on the name of the first and-chained declaration of a group that is
   mutually reachable with no sibling — one finding per group, naming
   every such member; every other declaration is a spec negative plus
   one adversarial extra. Nothing in the compiler diagnoses any of
   this. *)

(* Spec positive 1: a bottom-up chain with no cycle — every member
   references only earlier ones, so each can stand where it is: one
   finding naming every member. *)
type t1 = A (* FIRE *) of int
and t2 = B of t1
and t3 = C of { a : t1; b : t2 }

(* Spec negative 0: the same chain top-down — the main type first, its
   helpers after [and] — is a deliberate order; no member can be split
   out where it stands. *)
type d1 = D1 of { a : d2; b : d3 }
and d2 = D2 of d3
and d3 = D3 of int

(* Spec positive 2: the cycle is clean, the rider reports. *)
type q1 = Q1 of q2
and q2 = Q2 of q1
and q3 = Q3 of q1 (* FIRE *)

(* Spec positive 3: the nine-member group — the g5/g6 cycle is clean,
   the top-down chain g1..g4 into it and the helper g7 are forward
   references and clean, one finding names the members that reference
   only earlier ones, the manifest-only tail included. *)
type g1 = G1 of g2
and g2 = G2 of g3
and g3 = G3 of g4
and g4 = G4 of g5
and g5 = G5 of g6
and g6 = G6 of g5 * g7
and g7 = G7 of int
and g8 = G8 of g5 (* FIRE *)
and g9 = int

(* Spec positive 4: under nonrec no sibling edge can exist — every
   member of a multi-declaration nonrec group is named, derived rather
   than special-cased. *)
type nonrec na = NA (* FIRE *)
and nb = NB

(* Spec negative 1: one cycle, silent. *)
type c1 = D of c2
and c2 = E of c1

(* Spec negative 2: a singleton group has no 'and' to indict —
   self-recursion is what plain [type] already expresses. *)
type tree = Leaf | Node of tree * tree

(* Spec negative 3, adversarial shadowing: the outer sc never confuses
   the graph — edges are by identity, and the group's own sc is a fresh
   ident. The rider still reports; the cycle stays clean. *)
type sc = int

module Shadowing = struct
  type sa = SA of sb
  and sb = SB of sa
  and sc = SC of sa (* FIRE *)
end

(* Adversarial extra: a cycle closed through a constraint — the
   whole-declaration walk covers the churned constraints field, so both
   members are mutual and silent. *)
type y1 = Y1 of y1 y2
and 'a y2 = Y2 constraint 'a = y1
