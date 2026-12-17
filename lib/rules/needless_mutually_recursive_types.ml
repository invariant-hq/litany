(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"needless-mutually-recursive-types" ~group:Rule.Style
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"and-chained type that is not mutually recursive with its group"
    ~doc:
      {|An `and`-chained type group asserts to the reader that its members
are mutually recursive. A member that participates in no reference
cycle with its siblings makes the assertion false coupling: the group
reads as co-dependent, refactors move it as a block, and the actual
dependency structure is hidden.

    (* bad *)  type t1 = A of t2 and t2 = B of t1 and t3 = C of t1
    (* good *) type t1 = A of t2 and t2 = B of t1
               type t3 = C of t1

Fires once per multi-declaration group that has a member mutually
reachable with no sibling over the identity-resolved reference graph
and on no forward reference — it references no later sibling, and no
earlier sibling references it — at the first such member, the message
naming every such member: each can be taken out of the chain as its
own `type` item, the rest of the group kept in its order (type
declarations are recursive by default, so even a self-recursive
singleton extracts cleanly, unlike `let`). Members of a
genuine cycle are never named, and a singleton group has no `and` to
indict. Nor is a member on a forward reference: a top-down declaration
(`type worker = { job : job option } and job = …`, the main type first
and its helpers after `and`) is an order the author chose, and
splitting it would need reordering it — 14 of 15 sampled findings
before this exclusion were that shape. Edges are by
declaration identity, so a same-named outer type never confuses the
graph, and under `nonrec` no sibling edge can exist — every member of
a multi-declaration `nonrec` group is named. No fix: splitting the
group is a reordering of declarations, not a span edit, and computing a correct order is out of
scope.

References: zanuda `mutually_rec_types`.|}
    ()

(* [names [a; b; c]] is ["a, b and c"]. *)
let names = function
  | [] -> ""
  | [ a ] -> a
  | l -> (
      match List.rev l with
      | last :: rest -> String.concat ", " (List.rev rest) ^ " and " ^ last
      | [] -> "")

(* One message per group, naming every extractable member: [~whole] when
   no member of the group is in a cycle. *)
let message ~whole = function
  | [ name ] when not whole ->
      Printf.sprintf
        "%s is declared with 'and' but is not mutually recursive with its \
         group — declare it as its own type"
        name
  | members when whole ->
      Printf.sprintf
        "%s are declared with 'and' but none is mutually recursive with \
         another — declare each as its own type"
        (names members)
  | members ->
      Printf.sprintf
        "%s are declared with 'and' but are not mutually recursive with their \
         group — declare each as its own type"
        (names members)

(* Edges by declaration identity: [di -> dj] iff [dj]'s ident appears as
   a [Pident] head in [di]'s type references. Sibling references are
   always unqualified (group members live in no module), so the [Pident]
   head is the complete carrier; a same-named outer type is a different
   [Ident] and contributes no edge. Reachability is a closure over the
   tiny group — quadratic is fine at fixture-scale groups. *)
let rule =
  Rule.type_decl meta @@ fun _ctx ds ->
  match ds with
  | [] | [ _ ] -> []
  | _ -> (
      let arr = Array.of_list ds in
      let n = Array.length arr in
      let ids = Array.map (fun d -> d.Typedtree.typ_id) arr in
      let reach = Array.make_matrix n n false in
      Array.iteri
        (fun i d ->
          List.iter
            (function
              | Path.Pident id ->
                  Array.iteri
                    (fun j tj -> if Ident.same id tj then reach.(i).(j) <- true)
                    ids
              | _ -> ())
            (Pat.type_refs d))
        arr;
      (* A forward edge — an earlier member referencing a later one — is
         a top-down declaration, the main type first and its helpers
         after [and]: a member on one cannot be split out where it
         stands. Read before the closure, over direct references. *)
      let forward i =
        let found = ref false in
        for j = 0 to n - 1 do
          if (j > i && reach.(i).(j)) || (j < i && reach.(j).(i)) then
            found := true
        done;
        !found
      in
      let forward = Array.init n forward in
      for k = 0 to n - 1 do
        for i = 0 to n - 1 do
          for j = 0 to n - 1 do
            if reach.(i).(k) && reach.(k).(j) then reach.(i).(j) <- true
          done
        done
      done;
      let mutual i =
        let found = ref false in
        for j = 0 to n - 1 do
          if j <> i && reach.(i).(j) && reach.(j).(i) then found := true
        done;
        !found
      in
      (* One finding per group, at the first extractable member's name:
         one [and] chain is one decision, however many members it
         carries. *)
      let extractable =
        List.filteri (fun i _ -> (not (mutual i)) && not forward.(i)) ds
      in
      match extractable with
      | [] -> []
      | (first : Typedtree.type_declaration) :: _ ->
          let whole = List.length extractable = n in
          [
            Finding.v ~loc:first.typ_name.loc
              (message ~whole
                 (List.map
                    (fun (d : Typedtree.type_declaration) -> d.typ_name.txt)
                    extractable));
          ])
