The restricted-global-mutable-state cram: the kind gate end to end — a
nested dune project with a library and an executable, the same toplevel
ref in both, selection by exact name. The fixture is built for real
inside the sandbox; cram commands run inside dune, so the shell unsets
INSIDE_DUNE exactly as a user's shell has it.

(Under a GitHub Actions job litany check auto-selects the github report
format; this cram pins the text page, so the selector is unset for the
whole session.)

  $ unset GITHUB_ACTIONS

  $ mkdir -p proj/lib proj/bin && cd proj
  $ cat > dune-project <<'EOP'
  > (lang dune 3.20)
  > EOP
  $ cat > lib/dune <<'EOP'
  > (library (name statelib))
  > EOP
  $ cat > lib/statelib.ml <<'EOP'
  > let counter = ref 0
  > let registry : (string, int) Hashtbl.t = Hashtbl.create 16
  > 
  > type state = { mutable hits : int }
  > 
  > let stats = { hits = 0 }
  > 
  > let tick () =
  >   let c = ref 0 in
  >   incr c;
  >   !c
  > 
  > let table : (string, int) Hashtbl.t lazy_t = lazy (Hashtbl.create 16)
  > EOP
  $ cat > bin/dune <<'EOP'
  > (executable (name main))
  > EOP
  $ cat > bin/main.ml <<'EOP'
  > let counter = ref 0
  > 
  > let () =
  >   incr counter;
  >   print_int !counter
  > EOP

Selected by exact name — the rule is Restriction, outside default and
all, so only the exact name runs it. The library's toplevel ref, table,
mutable-record global, and lazy cache fire (the lazy with its own
message: concurrent forcing raises Lazy.Undefined); its local ref stays
clean; and the executable's byte-identical toplevel ref never fires —
executables own their process.

  $ env -u INSIDE_DUNE litany check --select restricted-global-mutable-state
  File "lib/statelib.ml", line 1, characters 4-11:
  1 | let counter = ref 0
          ^^^^^^^
  Warning 0 [restricted-global-mutable-state]: toplevel mutable state in a library is a process-wide global; create it in the caller and pass it down
    
  File "lib/statelib.ml", line 2, characters 4-12:
  2 | let registry : (string, int) Hashtbl.t = Hashtbl.create 16
          ^^^^^^^^
  Warning 0 [restricted-global-mutable-state]: toplevel mutable state in a library is a process-wide global; create it in the caller and pass it down
    
  File "lib/statelib.ml", line 6, characters 4-9:
  6 | let stats = { hits = 0 }
          ^^^^^
  Warning 0 [restricted-global-mutable-state]: toplevel mutable state in a library is a process-wide global; create it in the caller and pass it down
    
  File "lib/statelib.ml", line 13, characters 4-9:
  13 | let table : (string, int) Hashtbl.t lazy_t = lazy (Hashtbl.create 16)
           ^^^^^
  Warning 0 [restricted-global-mutable-state]: a toplevel lazy in a library is forced racily: two domains forcing it at once raise Lazy.Undefined; use Lazy.Mutexed (OCaml 5.5) or create it in the caller
  
  1 rule selected · 2 units · 4 findings · 0 skipped
  [1]

