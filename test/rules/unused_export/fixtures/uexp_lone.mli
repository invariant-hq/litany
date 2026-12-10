val alone : int (* silent — nothing uses it: dead-code's *)
val kept : int [@@litany.allow "dead-code: external consumers exist"] (* FIRE *)
