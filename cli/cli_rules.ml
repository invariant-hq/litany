(*---------------------------------------------------------------------------
   Copyright (c) 2026 Invariant Systems. All rights reserved.
   SPDX-License-Identifier: ISC
  ---------------------------------------------------------------------------*)

open Cmdliner

(* Everything derives from [Rule.meta] — the one-declaration law: this
   table cannot drift from what the engine runs because there is nothing
   else to read. The default-state column is [Litany.Rule.on_by_default],
   the very predicate selection's [default] token resolves through —
   never re-spelled here. *)

(* One JSON object per rule, one per line, in catalog order. *)
let json_line r =
  let str = Litany.Render.json_string in
  Printf.printf
    "{\"name\":%s,\"group\":%s,\"stability\":%s,\"fix\":%s,\"options\":[%s],\"on_by_default\":%b,\"summary\":%s}\n"
    (str (Litany.Rule.name r))
    (str (Litany.Rule.Group.to_string (Litany.Rule.group r)))
    (str (Litany.Rule.Stability.to_string (Litany.Rule.stability r)))
    (str (Cli_common.fix_word r))
    (String.concat "," (List.map str (Litany.Rule.options r)))
    (Litany.Rule.on_by_default r)
    (str (Litany.Rule.summary r))

let table catalog =
  let name_w =
    List.fold_left
      (fun w r -> max w (String.length (Litany.Rule.name r)))
      0 catalog
  in
  List.iter
    (fun r ->
      Printf.printf "%-*s  %-11s  %-7s  %-9s  %-3s  %s\n" name_w
        (Litany.Rule.name r)
        (Litany.Rule.Group.to_string (Litany.Rule.group r))
        (Litany.Rule.Stability.to_string (Litany.Rule.stability r))
        (Cli_common.fix_word r)
        (if Litany.Rule.on_by_default r then "on" else "off")
        (Litany.Rule.summary r))
    catalog;
  let n = List.length catalog in
  let on = List.length (List.filter Litany.Rule.on_by_default catalog) in
  let in_group g =
    List.length (List.filter (fun r -> Litany.Rule.group r = g) catalog)
  in
  let pedantic = in_group Litany.Rule.Pedantic in
  let restriction = in_group Litany.Rule.Restriction in
  let nursery =
    List.length
      (List.filter
         (fun r -> Litany.Rule.stability r = Litany.Rule.Stability.Nursery)
         catalog)
  in
  (* The census names the two shelves' one distinguishing fact — outside
     [all]; restriction is cherry-picked — so a reader without the manual
     can see it from the table alone. *)
  Printf.printf
    "%d rules · %d on by default (stable correctness, suspicious, perf) · %d \
     pedantic (outside all) · %d restriction (cherry-picked; outside all) · \
     %d nursery\n"
    n on pedantic restriction nursery

let rules ~catalog format =
  (match format with
  | `Text -> table catalog
  | `Json -> List.iter json_line catalog);
  Cli_common.exit_ok

let format_arg =
  let doc =
    "Output format: $(b,text) (the table and its census line) or $(b,json) \
     (JSON Lines: one object per rule with its name, group, stability, fix \
     promise, the option keys it accepts, whether it is on by default, and \
     its summary)."
  in
  Arg.(
    value
    & opt (enum [ ("text", `Text); ("json", `Json) ]) `Text
    & info [ "format" ] ~docv:"FMT" ~doc)

let man =
  [
    `S Manpage.s_description;
    `P
      "$(iname) lists the built-in catalog, one rule per line: name, group \
       (correctness, suspicious, perf, style, pedantic, restriction), \
       stability tier (stable or nursery), fix promise (never, sometimes, \
       always), whether the rule is on by default, and its one-line summary. \
       The table derives from the same declarations the engine runs, so it \
       cannot drift. $(b,--format json) prints the same catalog as JSON \
       Lines, with the option keys each rule accepts.";
    `P
      "Group is policy: stable correctness, suspicious, and perf rules are the \
       default set. Nursery rules are off under every group and set until \
       graduated — select them with $(b,--select nursery) or by exact name. \
       Pedantic rules are true but rarely acted on, or encode an opinion — \
       outside $(b,all), selected by $(b,--select pedantic) or by name. \
       Restriction rules are house policies over legitimate code — outside \
       $(b,all), cherry-picked by exact name. $(b,litany explain) $(i,RULE) \
       prints one rule's full story.";
  ]

let cmd ~catalog =
  let info =
    Cmd.info "rules" ~doc:"List the rule catalog." ~man ~exits:Cli_common.exits
  in
  Cmd.v info Term.(const (rules ~catalog) $ format_arg)
