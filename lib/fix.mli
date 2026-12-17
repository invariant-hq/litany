(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

(** Source fixes attached to findings.

    A fix is a titled replacement of a unit's editable source, tagged with an
    {!type:applicability} that says whether [--fix] applies it alone.

    {b A safe fix is made of pieces} ({!safe}): bytes of the unit, verbatim
    ({!src}); names, which the engine spells ({!name}); and tokens that are not
    names ({!tok}). Before a safe fix is offered the engine proves it at the
    site, against the unit it was found in:

    + {e Names.} For each name piece, the shortest spelling that resolves at the
      site to the declaration the rule named: the last component, then each
      longer suffix of its canonical path ([map], [Option.map],
      [Stdlib.Option.map]); an operator only bare, since a qualified operator is
      not infix. No spelling proves: the fix is not offered, the finding stays.
    + {e Bytes.} Every {!src} location slices cleanly out of the unit's source.
    + {e Comments.} No comment inside the replaced span is lost.
    + {e What the rule cannot see.} The replaced span holds, outside the {!src}
      pieces, no type annotation and no attribute, and each value name it
      deletes is, by its path, the declaration the typed tree records: a module
      that only copies [List]'s interface ([module type of List]) may bind its
      own [map].

    The applier then refuses a result that does not parse with the parser for
    the file's kind. What [Safe] means: the engine proves the four points above,
    and the rule's author answers for the rest: that the rewrite computes the
    same value with the same effects and has the same type, which the type
    checker infers in another order once the code has moved. The rule's goldens
    test it: each fixed fixture must compile.

    An {!unsafe} fix is text the rule wrote; it is applied only under
    [--fix --unsafe] and its title says what may change. A piece fix whose
    rewrite may change behavior is {!downgrade}d: its names are proven all the
    same.

    This module is inert data: the proof and the spelling are the engine's, the
    application mechanics (ordering, conflicts, digest re-check, reparse) the
    applier's. Edits are in the byte coordinates of the editable source captured
    at join time. *)

(** {1:applicability Applicability and availability} *)

(** The type for fix applicability. *)
type applicability =
  | Safe  (** Proven as above. Applied by [--fix]. *)
  | Unsafe
      (** Applying the fix may change behavior; the fix's title says how.
          Applied only by [--fix --unsafe]. *)

val applicability_to_string : applicability -> string
(** [applicability_to_string a] is ["safe"] or ["unsafe"] — the fix-line and
    JSON vocabulary. *)

(** The type for a rule's fix promise, declared in [Rule.meta] and enforced by
    the rule test suites and at registry construction: a [Never] rule whose
    callback returns a fix is a rule failure, and an [Always] rule's fixture
    must exercise a compiled [.fixed] golden.

    {b Note.} The first case is [Never], not [None], so rule code that matches
    [option] values constantly never shadows [Stdlib.None]. *)
type availability =
  | Never  (** The rule never returns a fix. *)
  | Sometimes  (** The rule returns a fix when it can slice the source. *)
  | Always  (** Every finding of the rule carries a fix. *)

val availability_to_string : availability -> string
(** [availability_to_string a] is ["never"], ["sometimes"], or ["always"] —
    [litany rules]' table vocabulary. *)

(** {1:names Names} *)

(** The type for the declarations a fix names. Matchable, not constructible:
    {!value} and {!nil} make them. *)
type name = private
  | Value of Naming.Name.t  (** A value, by canonical name. *)
  | Nil  (** The predefined empty list [[]]. *)

val value : string -> name
(** [value canonical] names the value whose canonical name is [canonical], in
    the grammar of [Pat.ident] ([Stdlib.Option.map], [Stdlib.(&&)]). Hoist it as
    a pattern is hoisted: the name is parsed and numbered once.

    Raises [Invalid_argument] on a malformed name — a programmer error at the
    rule, as in [Pat.ident]. *)

val nil : name
(** [nil] names the predefined [[]]. It is written [[]] where no type, exception
    or open in scope declares a constructor [[]], and withholds the fix
    elsewhere: the predefined constructor has no qualified spelling. *)

(** {1:pieces Pieces} *)

(** The type for the pieces of a safe fix's replacement, in order. Matchable,
    not constructible. *)
type piece = private
  | Src of Location.t  (** The unit's bytes under the location, verbatim. *)
  | Name of name  (** A name, spelled by the engine. *)
  | Tok of string  (** Tokens that are not names. *)

val src : Location.t -> piece
(** [src loc] is the unit's bytes under [loc], verbatim: an operand the rule
    keeps, a binder the author wrote, the text between two edited places. A
    location that does not slice cleanly out of the unit's source (ghost,
    offset-inconsistent, a preprocessed unit) withholds the fix. *)

val name : name -> piece
(** [name n] is [n], spelled by the engine where it is written. *)

val tok : string -> piece
(** [tok s] is [s] verbatim. Raises [Invalid_argument] when [s] holds anything a
    program can rebind: an identifier, an operator ([=], [&&], [::], [.()], …),
    a constructor keyword ([true], [false]), or [()], [[]] and [begin end]. What
    passes: whitespace, keywords other than the operator keywords ([or], [mod],
    [land], …), [( ) [ ] { } , ; : :> | -> ~ ?], labels ([~default:]), integer
    literals (a negative one only right after [(]), and string and character
    literals. *)

(** {1:fixes Fixes} *)

type edit = {
  span : Span.t;  (** The byte range replaced. *)
  text : string;
      (** The replacement bytes. [""] deletes the range; an empty [span] inserts
          [text] at its position. *)
}
(** The type for byte-range edits: replace [span] with [text]. *)

type t
(** The type for fixes. *)

val safe : Location.t -> piece list -> title:string -> t
(** [safe loc pieces ~title] is the [Safe] fix replacing the bytes under [loc]
    with [pieces], offered once the engine proved them (above). Offsets are
    taken as by {!Span.of_location}, which also documents the raising cases: a
    dummy location is a rule failure, not a dropped finding. *)

val unsafe : Location.t -> string -> title:string -> t
(** [unsafe loc text ~title] is the [Unsafe] fix replacing the bytes under [loc]
    with [text]. Nothing in [text] is proven. *)

val delete : Location.t -> title:string -> t
(** [delete loc ~title] is [safe loc [] ~title]: a deletion writes no name, so
    it is [Safe] once the engine checked that it loses no comment. *)

val downgrade : t -> t
(** [downgrade f] is [f] applied only under [--fix --unsafe]: a piece fix whose
    rewrite may change behavior, with its names proven all the same. *)

(** {1:queries Queries} *)

val title : t -> string
(** [title f] is the user-facing description of [f]. *)

val applicability : t -> applicability
(** [applicability f] is [f]'s applicability after any engine downgrade. *)

val edits : t -> edit list
(** [edits f] is [f]'s edits, in increasing {!Span.compare} order of their
    spans. Raises [Invalid_argument] on a piece fix the engine has not proven;
    every fix a report carries is proven. *)

val replacement : t -> string option
(** [replacement f] is the text [f] writes when it is a single edit, [None] when
    it has several. Raises as {!edits}. *)

(** {1:fmt Formatting} *)

val pp : Format.formatter -> t -> unit
(** [pp ppf f] formats [f]'s title, applicability, and edits for debugging. The
    output is not stable. *)

(**/**)

(* Engine plumbing, not rule-author surface: the catalog never calls these
   (test/rules/namespace_discipline.sh). *)

val pieces : t -> (Location.t * piece list) option
(** [pieces f] is [f]'s location and pieces while the engine has not proven
    them, [None] once [f] is text. *)

val proven : t -> string -> t
(** [proven f text] is the piece fix [f] with its pieces rendered to [text]: one
    edit of [f]'s span. Raises [Invalid_argument] if [f] is text. *)

val v : applicability -> title:string -> edit list -> t
(** [v a ~title edits] is a fix of text edits: the engine's own fixes and the
    applier's tests. Raises [Invalid_argument] if [edits] is empty or two edits
    conflict (overlap, or an insertion point strictly inside a replaced range),
    the relation [Apply.plan] documents. *)

val names : unit -> Naming.Name.t list
(** [names ()] is every name {!value} made in this process, sorted: the literal
    audit's list. *)
