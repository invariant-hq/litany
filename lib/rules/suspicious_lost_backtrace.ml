(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Litany

let meta =
  Rule.meta ~name:"suspicious-lost-backtrace" ~group:Rule.Suspicious
    ~since:"1.0" ~fix:Rule.Never
    ~summary:"work between catching and re-raising can overwrite the backtrace"
    ~doc:
      {|`raise e` on a handler-bound exception compiles to a backtrace-
preserving reraise — but what it preserves is the *current* per-domain
backtrace buffer, and any raise that happens in between, even one that
is caught, rewrites that buffer. A handler that logs, unlocks, or cleans
up before re-raising can therefore report the wrong backtrace.

    (* bad *)  try f () with e -> log_error e; raise e
    (* good *) try f () with
               | e ->
                   let bt = Printexc.get_raw_backtrace () in
                   log_error e;
                   Printexc.raise_with_backtrace e bt

Fires on `try` handlers and `match … with exception` arms that bind
their exception to a bare variable without a guard, do at least one
statement of work (a sequence or `let` spine), and end in `raise` of
exactly that variable; the finding anchors at the final reraise. The
bare `try f () with e -> raise e` already preserves the backtrace and
does not fire; neither do guards, `raise_notrace` (explicit discard),
`Printexc.raise_with_backtrace` (the remedy), re-raises of a different
or wrapped exception, or handlers matching a specific exception pattern.
Nor does a handler whose every statement, or the argument of an
`ignore` statement, is a field assignment or a call, on plain operands
(variables, field reads, constants, and constructors, tuples, and
records of those, as in `state := Failed e`), of a primitive that
cannot catch an exception internally: a value declared `external`
(`Sys.remove`, `:=`; not the primitives that run OCaml code — `@@`,
`|>`, `Lazy.force`, `Effect.perform` — nor a call with a
function-typed argument), or one of `Unix.close`, `Mutex.lock`,
`Mutex.unlock`, `Condition.signal`, `Condition.broadcast`, `close_in`,
`incr`, and `decr`, C or compiler primitives behind a `val` — a raise
inside them propagates instead of rewriting the buffer and returning.
`close_out_noerr` and `close_in_noerr` are not on that list: each is
`try … with _ -> ()` around the close, exactly the hidden caught raise
this rule is about. A higher-order call over such a primitive
(`List.iter Unix.close fds`) still fires. No fix: the rewrite
introduces a binding and reorders the handler.

References: OCaml 5.5 stdlib, `printexc.mli:57-60`: "If the call is
after some exception-catching code (before in the handler, or in a
when-guard during the matching of the exception handler), the backtrace
may correspond to a later exception than the handled one." The two
`_noerr` closes are at `stdlib.ml:393-395` and `:480`. Counterparts:
FSharpLint FL0073 (on by default; "it loses valuable stacktrace
information from the original exception") and Credo
`RaiseInsideRescue` (on by default).|}
    ()

let message =
  "work before this reraise can overwrite the backtrace it preserves; capture \
   Printexc.get_raw_backtrace first and finish with \
   Printexc.raise_with_backtrace"

(* The two hosts, each surfacing its case list: [try_] tolerates effect
   cases, [match_] refuses effect-carrying matches (the view contracts). *)
let try_handlers = Pat.(try_ drop __)
let match_arms = Pat.(match_ drop __)

(* A handler case binding its exception to a bare variable, guard-less. *)
let handler_case = Pat.(case pvar none __)
let exception_arm = Pat.(case (pexception pvar) none __)

(* The statement spine: sequences (keep both legs) and lets (keep the
   bound expressions and the body). [let P = E in BODY] with a
   constructor pattern — [let () = restore () in …] especially —
   typechecks as a one-case match, and a guard-less single value case
   cannot select: it is a let in compiled form and belongs to the spine
   too (pinned in the fixture). *)
let seq_step = Pat.(seq_ __ __)
let let_match = Pat.(match_ __ (case (pvalue drop) none __ ^:: nil))

let spine_step u (e : Typedtree.expression) =
  match Pat.run seq_step u e (fun s rest -> ([ s ], rest)) with
  | Some _ as step -> step
  | None -> (
      match e.exp_desc with
      | Typedtree.Texp_let (_, vbs, body) ->
          Some
            ( List.map (fun (vb : Typedtree.value_binding) -> vb.vb_expr) vbs,
              body )
      | _ -> Pat.run let_match u e (fun s rest -> ([ s ], rest)))

(* The residue must be exactly [raise e] on the bound variable. *)
let reraise = Pat.(apply (ident "Stdlib.raise") (var ^:: nil))

(* Primitives that cannot catch an exception internally: C externals or
   compiler primitives (checked in the 5.5 sources), so any raise inside
   them escapes rather than rewriting the backtrace buffer and returning.
   The list is the review's sightings ([Unix.close], [Mutex.unlock]) and
   their direct kin; [close_out_noerr]/[close_in_noerr] are [try … with _
   -> ()] in [stdlib.ml] and must never join it. *)
let primitive_call =
  Pat.(
    apply
      (idents
         [
           "Unix.close";
           "Stdlib.Mutex.lock";
           "Stdlib.Mutex.unlock";
           "Stdlib.Condition.signal";
           "Stdlib.Condition.broadcast";
           "Stdlib.close_in";
           "Stdlib.(:=)";
           "Stdlib.incr";
           "Stdlib.decr";
         ])
      __)

let field_read = Pat.(efield __)
let tuple = Pat.(etuple __)
let record = Pat.(erecord __)

(* Operands that evaluate without running code: variables, constants,
   field reads, and constructors, tuples, and records built of those
   (an allocation runs no OCaml code). *)
let rec plain u (e : Typedtree.expression) =
  match e.exp_desc with
  | Typedtree.Texp_ident _ | Typedtree.Texp_constant _ -> true
  | Typedtree.Texp_construct (_, _, args) -> List.for_all (plain u) args
  | Typedtree.Texp_variant (_, arg) -> Option.for_all (plain u) arg
  | _ -> (
      match Pat.run field_read u e (fun _ subject -> subject) with
      | Some subject -> plain u subject
      | None -> (
          match Pat.run tuple u e Fun.id with
          | Some es -> List.for_all (plain u) es
          | None -> (
              match Pat.run record u e (fun fields ext -> (fields, ext)) with
              | Some (fields, ext) ->
                  Option.for_all (plain u) ext
                  && List.for_all
                       (fun f ->
                         Option.for_all (plain u) (Pat.Field.definition f))
                       fields
              | None -> false)))

(* A call whose head is an [external]: C code or a compiler primitive,
   which cannot catch an exception and return. The primitives that run
   OCaml code — application, [Lazy.force], effects — are out, as is any
   call with a function-typed argument. The primitive's name is read by
   type-directed disambiguation: the rule names no [Primitive] field. *)
let runs_code =
  [
    "%apply";
    "%revapply";
    "%lazy_force";
    "%perform";
    "%reperform";
    "%resume";
    "%runstack";
  ]

let call = Pat.(apply __ __)

let external_call u (e : Typedtree.expression) =
  match Pat.run call u e (fun f args -> (f, args)) with
  | Some ({ exp_desc = Typedtree.Texp_ident (_, _, vd); _ }, args) -> (
      match vd.val_kind with
      | Types.Val_prim p ->
          (not (List.mem p.prim_name runs_code))
          && List.for_all
               (fun (a : Typedtree.expression) ->
                 plain u a
                 &&
                 match Types.get_desc a.exp_type with
                 | Types.Tarrow _ -> false
                 | _ -> true)
               args
      | _ -> false)
  | _ -> false

let ignore_ = Pat.(apply (ident "Stdlib.ignore") (__ ^:: nil))

(* A statement that cannot hide a caught raise: an allowlisted or
   [external] primitive on plain operands, a field assignment of plain
   operands, a plain expression (a [let x = y]), or [ignore] of one. *)
let rec inert u (e : Typedtree.expression) =
  plain u e
  || external_call u e
  ||
  match Pat.run primitive_call u e Fun.id with
  | Some args -> List.for_all (plain u) args
  | None -> (
      match Pat.run ignore_ u e Fun.id with
      | Some e' -> inert u e'
      | None -> (
          match e.exp_desc with
          | Typedtree.Texp_setfield (subject, _, _, value) ->
              plain u subject && plain u value
          | _ -> false))

let check_case u (id, rhs) =
  let rec strip stmts e =
    match spine_step u e with
    | Some (s, e') -> strip (List.rev_append s stmts) e'
    | None -> (stmts, e)
  in
  match strip [] rhs with
  | [], _ -> None
  | stmts, _ when List.for_all (inert u) stmts -> None
  | _, residue -> (
      match Pat.run reraise u residue Fun.id with
      | Some p when Path.same p (Path.Pident id) ->
          Some (Finding.v ~loc:residue.Typedtree.exp_loc message)
      | Some _ | None -> None)

let rule =
  Rule.expr ~first:[ Pat.first try_handlers; Pat.first match_arms ] meta
  @@ fun ctx e ->
  let u = Ctx.unit ctx in
  let per_case p cs =
    List.filter_map
      (fun c ->
        Option.bind (Pat.run p u c (fun id rhs -> (id, rhs))) (check_case u))
      cs
  in
  match Pat.run try_handlers u e Fun.id with
  | Some cs -> per_case handler_case cs
  | None -> (
      match Pat.run match_arms u e Fun.id with
      | Some cs -> per_case exception_arm cs
      | None -> [])
