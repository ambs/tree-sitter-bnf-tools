# Changelog

All notable changes to this project will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed
- `railroad` now renders with version 0.4 of the `railroad` crate. The diagrams
  look the same, but the embedded stylesheet's selectors are now scoped to
  theme classes (`.railroad-themed`, `.railroad-theme-light`) instead of
  `svg.railroad`, and the root `<svg>` carries those classes next to
  `railroad`. Check any CSS of your own that overrides or replaces the embedded
  rules.

## [0.6.0-beta.3] - 2026-11-18

### Changed
- `scaffold` now runs `rustfmt` (edition 2021, no options of its own) over the
  Rust files it writes, so a freshly scaffolded crate passes `cargo fmt
  --check` and a rerun no longer leaves a whitespace-only diff in the
  regenerated `visitor.rs`/`ast.rs`. Only files written on that run are
  formatted: `bindings/rust/lib.rs`, `examples/walk.rs` and `examples/ast.rs`
  keep your edits on a rerun, as before. A missing or failing `rustfmt` is a
  warning, not an error, and leaves the files unformatted. A fresh `lib.rs`
  now lists `pub mod ast;` and its `parse_ast` re-export before `pub mod
  visitor;`, the order `rustfmt` keeps, and a rerun that adds `--ast-types` to
  an older `lib.rs` inserts them there too (#496).

### Fixed
- `scaffold --ast-types --partial-trees`: the generated `ast.rs` tripped
  `clippy::match_single_binding` (an error under `-D warnings`) for every rule
  whose named children are all labelled. Such a rule's `<Rule>Child` enum has
  only the `Token` and `Error` variants, and its `Recover` impl dispatched on
  the node kind with a `match` whose sole arm was the catch-all. It now reports
  the unexpected kind straight after a plain `let found = …` binding. The
  output for an enum with at least one node-kind variant is unchanged (#501).

## [0.6.0-beta.2] - 2026-11-13

### Added
- `scaffold --ast-types --partial-trees`: the generated typed AST can now be
  built from a parse tree that contains syntax errors. Instead of failing on
  the first `ERROR`/`MISSING` node, `runtime::recover::<Root>(node)` returns a
  `Recovered<Root>` with whatever could be built (single-valued fields become
  `Option<T>`) plus a position-ordered list of `Diagnostic`s. The flag changes
  the shape of the generated `ast.rs`, so it is chosen once at scaffold time
  and recorded in `ts-bnf-tool.toml`; leave it off and a scaffold is a plain
  `--ast-types` one. In this mode every non-leaf struct also gets `_children`,
  a list of its *unlabelled* children — the kinds it refers to and the string
  literals it spells out, but not extras or `MISSING` points — so a grammar
  without field labels still produces a usable tree instead of `_span`-only
  structs. The list's element is a per-kind enum (`<Kind>Child`) with a
  variant for each child kind, `Token` for a literal, and `Error`: a broken
  region of the source (an `ERROR` node) stays in the tree, in source order
  under its parent, as a `runtime::ErrorRegion { span, text }` instead of
  being dropped. Every node also implements the new `runtime::Reflect`
  trait — `kind()` (the tree-sitter kind), `span()`, `text()` (`Some` only for
  a leaf or a token), `children()` (labelled fields and unlabelled children in
  source order, literals included, each paired with the grammar field label it
  sits under, or `None`) and `is_named()` — so one generic loop can walk any
  tree instead of a function per type. The generated enums implement it by
  delegating to the variant they hold, and a parent's `children()` yields that
  inner node, never the enum. `examples/ast.rs` prints the recovered tree and
  each diagnostic, exiting 1 if there were any (#487).
- **`ts-bnf-runtime`, a new crate** (released with `ts-bnf-tool`, same version):
  the part of a `--partial-trees` crate's `ast::runtime` that has nothing to do
  with tree-sitter — `Pragma`, `Span`, `Token`, `ErrorRegion`, `Diagnostic`,
  `DiagnosticKind`, `Recovered`, `DEFAULT_MAX_DEPTH`, and the `Reflect` trait
  with `walk`, `Walk` and `Visit` — declared once instead of copied into every
  generated crate. Two generated crates used to have unrelated, incompatible
  `Reflect`/`Span`/`Diagnostic` types, so a program handling several languages
  needed a conversion for each; now they are the same types, and code written
  once against `&dyn ts_bnf_runtime::Reflect` accepts the typed tree of any of
  them. The crate has no dependencies (tree-sitter included). A
  `--partial-trees` scaffold writes `ts-bnf-runtime = "<the tool's version>"`
  into the new crate's `Cargo.toml`, and the generated `ast::runtime`
  re-exports the items, so `ast::runtime::Span`, `::Reflect`, `::walk`,
  `::Recovered` and the rest resolve as before; `recover`, `recover_with_limit`,
  `Recover`, `Context` and the conversions from a tree-sitter node stay
  generated. `Diagnostic::at(node, kind)`, which cannot be an inherent method
  on a type from another crate, is now a free function used only by the
  generated code. Plain `--ast-types` output is unchanged. `Cargo.toml` is
  never edited on a rerun, so a crate that lacks the dependency (one scaffolded
  as plain `--ast-types`, say) gets a warning naming the line to add (#492).
- `scaffold --ast-types --partial-trees`: `runtime::walk(&root)`, a depth-first,
  source-order iterator over every node of a typed tree as a `Visit { node,
  field, depth }`, with an explicit stack instead of recursion, so nobody
  writes the traversal again and a tree of any depth is walked safely; and a
  **depth guard**. Building the typed tree is recursive, and a few hundred
  levels of nesting (parentheses, say) in the input used to abort the whole
  process with a stack overflow on a 2 MiB stack — not a panic that could be
  caught. `runtime::recover` now stops at `runtime::DEFAULT_MAX_DEPTH` (256
  levels): the subtree past the limit is not built (its field is `None`, or it
  is left out of its list) and a `TooDeep { limit }` diagnostic reports its
  span; `runtime::recover_with_limit` takes another limit for a caller whose
  stack is bigger. The walk that reports `ERROR`/`MISSING` nodes is iterative
  too, so a syntax error deep in a deep tree is still found. Plain
  `--ast-types` (whose `TryFrom` impls have nowhere to carry a limit) has no
  such guard (#487).
- `scaffold --ast-types` generates `parse_ast(source: &str)` into `ast.rs`,
  re-exported at the crate root, so a program can get the typed tree without
  touching tree-sitter: it parses, wraps the root node and builds the tree in
  one call. It returns `Result<Root, Box<dyn Error>>`; with `--partial-trees`,
  `Result<Recovered<Root>, Box<dyn Error>>`, where a syntax error is not an
  `Err` but comes back in the result. `lib.rs` gets `pub use
  ast::parse_ast;` — also on a rerun of a crate scaffolded before this, unless
  its `lib.rs` already mentions `parse_ast`. `examples/ast.rs` now uses it
  (#487).

### Changed
- **Breaking for generated `ast.rs` code:** the `_pragma: runtime::Pragma`
  field of every generated struct, which recorded only where a node starts,
  is replaced by `_span: runtime::Span`: the node's byte range in the source
  plus where it starts and ends, each a `runtime::Pragma` (still 1-indexed,
  with the character columns and BOM handling `Pragma` already had). This
  applies to plain `--ast-types` as well as `--partial-trees`. A
  `--partial-trees` `Diagnostic` now carries the same `span` in place of its
  separate `byte_range` and `start`. Regenerate `ast.rs` and replace
  `node._pragma` with `node._span.start` (#487).
- **Breaking for generated `ast.rs` code:** a bare literal value — a labelled
  token field, a list of them, or the `Token` variant of an enum that holds
  either a kind or a literal — is now a `runtime::Token { kind, text, span }`
  instead of a `String`, in plain `--ast-types` as well as `--partial-trees`,
  so it keeps where the literal was, not only what it said. Replace `tok` with
  `tok.text` where a `String` was used (#487).
- **Breaking for library users of `ts_bnf_tool`:** `RustAst::new` takes a new
  trailing `BuildMode` argument, `render_scaffold`'s `ast_types: bool` is now
  `ast: Option<BuildMode>`, and `ScaffoldRequest` has a new `partial_trees`
  field (#487).
- `railroad --annotate`: the per-kind `annotation-<kind>` CSS class is now
  on a `<g>` wrapping each annotation box, instead of sharing the box's own
  `labeledbox` group. railroad 0.3.10 no longer lets callers override the
  class of its built-in nodes. **Breaking for custom stylesheets:** a
  selector like `g.labeledbox.annotation-field > rect` must become
  `g.annotation-field > g.labeledbox > rect` (#475).

### Fixed
- `scaffold --ast-types`: a grammar rule literally named `token` that shares
  an enum with a literal alternative (`a: (token | 'x')`) generated two
  variants called `Token` and did not compile; that rule's variant is now
  `TokenNode`. The same applies to a rule named `error` in a `--partial-trees`
  children enum. Only a variant that would have clashed is renamed (#487).
- `scaffold --ast-types`: the positions a generated AST node reports
  (`runtime::Pragma` — `_span.start` and `_span.end`, or `_pragma` before the
  `_span` change above) now use a **character** column instead of a byte
  column — on a line containing multibyte characters such as `ç` or `ã` the
  column used to overshoot by one per extra byte — and no longer count a
  leading UTF-8 byte-order mark as part of line 1, which used to shift every
  column on the first line by 3. Regenerate `ast.rs` to pick this up (#490).
- `scaffold --ast-types` no longer rejects a grammar whose "kind or literal"
  child set is shared by several rules or fields under different names, with
  `error: kind 'x' and shape [x, $token] both generate 'X'; rename one of
  them …`. That error blamed the user for an enum they never wrote: with no
  single owner to name the shared enum after, it fell back to its kind names,
  which for one kind is the kind's own struct name. Such an enum is now named
  `<Kind>OrToken`. Only a name that would have clashed changes, so every
  grammar that generated before generates identical output (#487).

## [0.6.0-beta.1] - 2026-09-30

### Added
- `convert`'s generated `grammar.js` now includes the standard
  `tree-sitter init` preamble — `/// <reference types="tree-sitter-cli/dsl" />`
  and `// @ts-check` — right after the existing "Generated by ts-bnf-tool …"
  header comment, giving editor IntelliSense and `tsc`-based type checking
  of the DSL calls (`$`, `seq`, `choice`, `prec`, …) to anyone who opens or
  hand-tweaks the generated file. Suppressed by `--no-header` along with the
  rest of the header (#322).
- `check` now warns when a `%precedences` string-literal level has no
  `%prec`/`%prec.left`/`%prec.right`/`%prec.dynamic` annotation naming it,
  or when a non-first `%reserved` set has no rule-level `%reserved`
  annotation naming it — e.g. `warning: %precedences level 'unary' is
  declared but never used by a %prec annotation`. Both directions of the
  cross-reference were already checked (undefined uses were already
  errors); this catches the reverse case of a dead declaration, typically
  a leftover from refactoring or a typo on the use side (#324).
- `editors/vscode/`: a minimal local extension providing a TextMate grammar
  for the BNF dialect (rule names, `->`/`=>`, literals, patterns,
  directives, comments), so VS Code users get `.bnf` syntax highlighting.
  Documented in the new VS Code section of `docs/editors.md` (#325).
- `check` now emits a second diagnostic pointing at the earlier declaration
  whenever a rule, `%axiom`, or `%word` is declared more than once — e.g.
  `warning: previous definition of rule 'item' is here (lib.bnf:1)`
  alongside the existing `warning: rule 'item' is defined more than once
  (main.bnf:2)`. Previously the message named only the new, conflicting
  declaration; for a duplicate coming from a different file via `%include`,
  the other definition was unfindable — sometimes the message even named
  the *wrong* file, pointing at a correct, single definition while the real
  duplicate lived in the included file (#319).
- `tree-sitter-bnf`'s Rust binding (`bindings/rust/lib.rs`) now exports
  `HIGHLIGHTS_QUERY`, `INJECTIONS_QUERY`, `LOCALS_QUERY`, `TAGS_QUERY`,
  `FOLDS_QUERY`, and `INDENTS_QUERY` — the six query files already shipped
  in the published crate (`Cargo.toml`'s `include` already lists
  `queries/*`) but previously unreachable from Rust: the grammar
  template's commented-out block only listed four of them, and left even
  those commented out. Every other tree-sitter grammar crate exports
  these, and downstream tools (highlighters, `ctags`-style indexers,
  anything building a `tree_sitter::Query`) expect to find them (#405).
- `check` (and, by extension, every subcommand that reuses its
  cross-reference checks — `convert` aborts on it by default) now detects
  rules that can never derive a terminal string, e.g. `a -> a ;` or a
  mutual cycle with no terminal escape: `` error: rule 'a' can never derive
  a terminal string (line N) ``. Previously such a grammar passed `check`
  clean and only failed once handed to `tree-sitter generate`, with an
  opaque `Unresolved conflict for symbol sequence` error. Left recursion
  itself is still not flagged — only rules that are actually unbuildable
  (#406).
- `scaffold` subcommand: scaffolds a complete, self-contained Rust crate for
  parsing and traversing a BNF-described language — the tree-sitter parser,
  a generated ANTLR-style `Visitor<'tree>` trait (one documented `visit_*`
  method per visible node kind, each taking a `SourceNode<'tree>` — a
  `tree_sitter::Node` bundled with the source text it was parsed from, so
  overrides can call `Node::utf8_text` without threading `source` through
  by hand — a `visit()` dispatcher, and a `combine`-based fold, with
  dedicated hooks for tree-sitter's `ERROR` and `MISSING` recovery nodes),
  and a runnable `examples/walk.rs` that works with no code changes. The
  generated crate builds standalone even inside an existing Cargo
  workspace, and re-running `scaffold` after a grammar change regenerates
  the parser and `Visitor` trait without touching hand-edited
  `Cargo.toml`/`bindings/rust/lib.rs`/`examples/walk.rs`. See
  [Generating a processing scaffold](docs/tutorial/11-generating-a-scaffold.md)
  (#210, #330).
- `scaffold --ast-types`: generates `bindings/rust/ast.rs` alongside the
  existing `Visitor` trait — one typed struct per grammar rule (or, for a
  field whose value can be more than one kind, a generated enum), each with
  a `TryFrom<SourceNode<'tree>>` impl, sharing one `BuildError` type across
  all of them. Every generated type derives `Debug`, so `{:#?}` recursively
  pretty-prints an entire typed tree with no per-kind code. A runnable
  `examples/ast.rs` builds the grammar's root node and prints it, the same
  bar `examples/walk.rs` already meets. Re-running `scaffold --ast-types`
  regenerates `ast.rs` without touching hand-edited `examples/ast.rs`
  (#342).
- `scaffold --ast-types --merge-config <path>`: collapses several grammar
  kinds into one Rust `enum` via a `merge` entry, or renames a single
  kind's generated type via a `passthrough` entry, driven by a TOML config
  file validated against the grammar before anything is written. Any
  visible kind not named by a `merge`, `passthrough`, or `ignore` entry is
  reported to stderr (advisory only — it still generates normally as an
  ordinary baseline struct); `ignore = ["*"]` opts out of this report
  entirely (#342).
- `convert --generate`: `-o` is now a short alias for `--output-dir`,
  matching `-o`'s meaning as "write output here" on `railroad`/`graph`/
  `highlights`/`rename` (#379).
- `scaffold` now bundles the grammar's own `.bnf` — including any
  `%include`d files, preserving their relative paths — into the generated
  crate, alongside a new `ts-bnf-tool.toml` recording how it was scaffolded
  (the bundled grammar's filename, `--name`, `--ast-types`, and
  `--merge-config`) and a `Makefile` with a `generate` target that reruns
  `scaffold` whenever the bundled grammar or `ts-bnf-tool.toml` changes.
  Pointing `scaffold` at the crate's own directory instead of a `.bnf` file
  reruns it using the settings recorded in `ts-bnf-tool.toml`, with no
  flags needed; a rerun refuses to proceed if the `.bnf` filename given
  names a different file than the one already bundled, rather than
  silently swapping it in (#395).

### Changed
- `check --json` diagnostics now carry source location as structured
  `file`/`line`/`column` fields instead of baking it into `message` text —
  e.g. `{"severity":"warning","message":"rule 'unused' is never
  referenced","line":3}` rather than a `"message"` ending in `(line 3)`.
  Consumers that parsed a location back out of `message` should read these
  fields instead. Fields are omitted when a diagnostic has no location to
  report. Plain-text (`check`, and every other subcommand's syntax-error
  output) is unaffected for most diagnostics — the same `(file:line)`/`(line
  N)` suffix is still rendered, now computed from the structured fields at
  display time — except syntax-error messages, whose location moves from a
  leading `syntax error at file:line:col ...` to a trailing `... (file:line:col)`
  suffix, consistent with every other diagnostic (#319).
- `tree-sitter-bnf` and `ts-bnf-tool` now declare `rust-version = "1.90"`,
  the actual minimum toolchain required by their current dependency graphs
  (#412).

### Removed
- `tree-sitter-bnf`'s Node.js language binding scaffolding
  (`bindings/node/`, `package.json`): it was never functional (mismatched
  `nan`/`node-addon-api` templates, no build/test in CI, never published to
  npm) and `tree-sitter.json` already declared `"node": false` (#412).

### Fixed
- `rename` now rejects a target rule name that doesn't match the BNF
  dialect's own rule-name syntax (`[A-Za-z_][A-Za-z0-9_]*`) — e.g. one
  starting with a digit, or containing a space — with an error and a
  non-zero exit, before anything is written. Previously it accepted any
  string and wrote it straight through: with `--in-place` this silently
  overwrote the source file with BNF that no longer parses, while exiting
  0 (#399).
- `tree-sitter-bnf`'s published package metadata (`Cargo.toml`,
  `tree-sitter.json`, and the C build scaffolding's `CMakeLists.txt`/
  `Makefile`) now points at this repository instead of the tree-sitter
  grammar template's placeholder
  (`https://github.com/tree-sitter/tree-sitter-bnf`) — previously the
  crates.io page for `tree-sitter-bnf` linked to an unrelated repo.
  `tree-sitter.json`'s hardcoded version is also bumped to match the
  current `0.5.0` workspace version (#400).
- `firsts`: a rule referencing an `%externals`-declared name, directly or
  transitively, now correctly shows that name as a leading terminal
  instead of an empty FIRST set — `first_sets()` had no way to represent
  an external token (it has no BNF-visible body to look up), so it
  silently contributed nothing (#406).
- `convert`/`scaffold`: a grammar using `%reserved` emitted
  `` reserved: ($) => ({...}) `` — a callback returning an object — which
  `tree-sitter generate` rejects with `Grammar's 'reserved' property must
  be an object.`, breaking every grammar using `%reserved` even though
  `check`/`convert --strict` both reported success. `reserved` is now
  emitted as a plain object, matching what tree-sitter actually requires
  (#416, thanks @nu11ptr for the precise repro and root-cause diagnosis).
- A rule body nested thousands of parenthesised groups deep no longer
  crashes every subcommand with a raw stack overflow (SIGABRT, exit 134)
  and no diagnostic. `check`/`convert`/`firsts`/`format`/`highlights`/
  `railroad`/`graph`/`scaffold` now all report `` error: expression
  nesting too deep (limit 1000) `` and exit cleanly instead (#409).
- `tree-sitter-bnf/queries/highlights.scm` now captures all 10 directive
  keywords as `@keyword` — `%word`, `%externals`, `%precedences`, and
  `%reserved` previously got no capture at all and rendered unstyled in any
  editor using these queries. The `,` and `:` list-separator tokens used by
  several directives are now captured as `@punctuation.delimiter` too
  (#401).
- `convert --generate`/`scaffold`: a missing `tree-sitter` CLI now errors with
  `` `tree-sitter` not found on PATH; install tree-sitter-cli >= 0.25: npm
  install -g tree-sitter-cli `` instead of a raw OS error, matching `graph`'s
  existing treatment of a missing `dot`. Both this and a `tree-sitter
  generate` failure now also note that `grammar.js`, `queries/highlights.scm`,
  and `tree-sitter.json` were already written to the output directory and are
  safe to leave — rerunning once the problem is fixed completes the crate
  without re-prompting for anything (#403).
- The required `tree-sitter-cli` minimum version is now stated consistently
  everywhere (`Makefile`, `Cargo.toml`, `README.md`) as `>= 0.25` — the
  actual requirement for the ABI 15 output `convert --generate`/`scaffold`
  produce. Previously `make ts-version-check` still gated on the stale
  `0.24.4`, so a contributor on that version passed the check and only then
  hit unexplained `scaffold`/`convert --generate` failures (#404).
- `ts-bnf-tool --version`/`-V` now report the tool's version instead of
  erroring with "unexpected argument" (#407).
- `graph`: unknown `--start` rule and missing Graphviz `dot` errors no longer
  print a doubled `error: error:` prefix (#408, thanks @cestercian).
- `convert`/`convert --generate`/`scaffold`: a hyphenated grammar name
  (from `--name`, or an ordinary filename stem like `my-lang.bnf`) is now
  accepted instead of rejected — `check_grammar_name` validates the
  normalized (`-` -> `_`) identifier form, matching what tree-sitter's own
  `grammar()` call requires, rather than the raw name. `scaffold`
  additionally keeps the hyphen in `Cargo.toml`'s `[package] name`
  (Cargo's own package-naming convention) while normalizing everywhere a
  strict identifier is required: the tree-sitter grammar name, the
  generated C parser symbol, and the module path `examples/*.rs` imports
  (#378).
- `convert`: a symbol combining a field label with a `?` Kleene operator
  (e.g. `name: symbol?`) now emits `optional(field("name", ...))` instead of
  `field("name", optional(...))`, matching the idiom tree-sitter grammars
  use themselves — the field is now absent, not merely unset, when the
  optional symbol doesn't appear. `+`/`*` combined with a field label are
  unaffected (#331).

## [0.5.0] - 2026-07-28

### Added
- `editors/emacs/bnf-ts-mode.el`: a `treesit`-based Emacs major mode for
  `.bnf` files (syntax highlighting, structural navigation, imenu, and
  indentation), with a new "Emacs" section in `docs/editors.md` covering
  how to build the grammar and install the mode.
- `make install` target: installs `ts-bnf-tool` locally via `cargo install --path tools`.
- `railroad --annotate` flag: draws tree-sitter-specific annotations
  (`field`, `token`, `token.immediate`, `alias`, `prec`) as labeled boxes
  instead of rendering them transparently. Works in both single-file and
  `--split` modes (#182).

### Changed
- `%axiom` resolution is now scoped to the top-level file (#295). An
  `%axiom` declared in an `%include`d file no longer conflicts with, or is
  adopted by, the including file: it is silently ignored, and the composed
  grammar's start symbol is either the top-level file's own `%axiom` or the
  first rule declared directly in that file. Previously, two `%axiom`
  declarations across an include boundary produced an error, and an included
  file's `%axiom` was adopted when the includer had none — both behaviors are
  removed. Standalone use of an included file is unaffected.

### Fixed
- The "never referenced" rule warning now checks true reachability from the
  root rule instead of a flat "is this name mentioned anywhere" test, so a
  rule that only references itself, or a group of rules that only reference
  each other in a cycle disconnected from the root, is correctly flagged as
  unreferenced instead of silently escaping the check (#304).
- An unreachable rule that references another unreachable rule no longer
  produces a separate warning for the rule it references (#306). Only the
  island's own entry point — the rule nothing else in the island points
  to — is reported; the rules it pulls in are already explained by that
  warning. An island with no entry point at all, such as a mutual cycle
  disconnected from the root, still reports every rule in it, since there is
  no single rule to blame.
- A file reached more than once via `%include` — directly or transitively,
  e.g. a "diamond" where two included files both include a common third file
  — is now merged only once instead of once per include path (#301). This
  removes spurious "rule defined more than once" warnings and a spurious
  duplicate-`%word` error for diamond includes. Two genuinely different files
  that happen to declare the same rule name still produce the duplicate-rule
  warning; circular includes are still a hard error.

## [0.4.0] - 2026-06-28

### Added

#### Docs
- New tutorial page `docs/tutorial/03-concepts.md` covering tree-sitter grammar
  concepts (LR parsing, shift-reduce conflicts, operator precedence, GLR
  conflicts, keyword extraction, external scanners, hidden nodes/supertypes,
  extras). Linked from the index and from each directive in
  `04-directives.md`. (#259)
- New tutorial page `docs/tutorial/07-worked-example.md`: a step-by-step
  walkthrough of a boolean/arithmetic expression language that requires
  operator-precedence annotations (`%prec.left`) and keyword extraction
  (`%word`), demonstrating the full toolchain on a realistic, non-trivial
  grammar. (#259)
- Each directive section in `docs/tutorial/04-directives.md` now opens with a
  "Background:" link to the corresponding concept explanation in
  `03-concepts.md`. (#259)

#### `tree-sitter-bnf`
- `%prec` (and `.left`/`.right`/`.dynamic`) annotations accept a quoted
  string name in place of the integer level, e.g. `%prec 'unary'`,
  generating `prec('unary', …)` in `grammar.js`. The name must match a
  string item declared in some `%precedences` group; `check` reports an
  error for a named level with no matching declaration. (#243)
- `%reserved setName: [r1, r2, 'literal'], otherSet: []` directive for named
  reserved-word sets, and a rule-level `(body %reserved setName)` annotation
  to override the global set for a specific occurrence. Maps to tree-sitter's
  `reserved:` grammar field and `reserved('setName', body)` call respectively.
  The first declared set is the implicit global set; multiple `%reserved`
  lines are additive. Referencing an undefined rule name, or annotating with
  an undeclared set name, is an error; string literals are not checked. (#175)
- `%externals name1, name2, 'literal'` directive for external scanner tokens.
  Maps to tree-sitter's `externals:` grammar field; items may be rule names or
  quoted string literals. Multiple `%externals` lines are additive. Declared
  names are exempt from undefined-reference errors, since they are defined
  by the external C scanner rather than the BNF. (#172)
- `%precedences [g1a, g1b], [g2a, g2b]` directive for named precedence levels.
  Groups are listed in descending priority order; members may be rule names or
  quoted string literals. Maps to tree-sitter's `precedences:` grammar field.
  Multiple `%precedences` lines are additive. Referencing an undefined rule name
  is an error; string literals are not checked. (#174)
- `%word ruleName` directive: declares the identifier token for keyword
  extraction and better error recovery. Maps to tree-sitter's `word:` grammar
  field. Duplicate declarations are an error; naming an undefined rule is an
  error. (#173)
- Patterns accept an optional JS regex flag suffix: `/select/i` is now valid
  syntax. The suffix is carried verbatim through `convert` and `format`, and
  `tree-sitter generate` serializes it as the `flags` field in `grammar.json`
  (flag validity is checked there, not by `check`). (#198)
- Precedence levels accept negative integers: `%prec -1` is now valid syntax.
  The sign is carried verbatim through `convert` (`prec(-1, …)`) and
  `format`. (#196)
- Literal escape semantics are now specified, in the tutorial and in
  `grammar/bnf.bnf`: a literal's content is emitted verbatim into `grammar.js`
  and read as a JavaScript string, so JS escape sequences (`\n`, `\0`, `\xNN`,
  `\\`, escaped quotes, …) apply by passthrough. Escapes are deliberately not
  validated by `check`, so escapes JS adds in the future work without tool
  changes. (#201)

#### `ts-bnf-tool`
- `convert --generate` now writes a minimal `tree-sitter.json` to the output
  directory (if one does not already exist). This satisfies tree-sitter ≥ 0.25's
  requirement for ABI 15 generation, eliminating the fallback-to-ABI-14 warning.
  An existing `tree-sitter.json` is never overwritten. (#199)

### Changed

#### `tree-sitter-bnf`
- Raw line breaks inside literals are now a syntax error. Use `\n` (a JS
  escape, passed through verbatim) for an embedded newline instead. (#208)

#### `ts-bnf-tool`
- `check` now reports undefined-rule-reference issues as errors instead of
  warnings: undefined references in rule bodies, `%conflicts`, `%precedences`,
  `%inline`, `%supertypes`, `%extras`, and `%reserved` (both the rule-name and
  set-name forms). These conditions are unconditionally fatal to
  `tree-sitter generate`, so `make check`/CI now catches them instead of
  passing and failing later at generation time — breaking for grammars that
  previously relied on `check` passing despite one of these warnings. Only
  the "rule never referenced" check remains a warning, since it is stylistic
  rather than fatal. (#236)
- Syntax errors now report file, line, column and a source snippet for every
  error in the input (capped at 10), instead of a bare `Error: SyntaxError`.
  `check` routes them through the regular diagnostics output (plain and
  `--json`) and exits 2 — breaking for scripts that relied on exit 1 — while
  the other subcommands abort with the located messages on stderr. (#200)

### Removed

#### `ts-bnf-tool`
- `check` no longer reports left recursion as an error — tree-sitter (GLR)
  supports it. The counts remain in `check --summary`. (#197)

### Fixed

#### `ts-bnf-tool`
- `check` now errors when a `%externals` name is also given a rule
  definition, instead of staying silent until `tree-sitter generate` fails
  with `ExternalTokenNonTerminal`. (#246)
- `check` now errors when the resolved start rule — set via `%axiom`, or
  implicitly the first-declared rule — is hidden (`_`-prefixed). Upstream
  `tree-sitter generate` already rejects such a grammar with "A grammar's
  start rule must be visible"; `check` previously had no equivalent
  diagnostic. (#241)
- `check` now also errors when the resolved start rule is hidden because
  it's listed in `%supertypes`, which unconditionally hides a rule even
  without a `_` prefix. Previously neither `check` nor upstream
  `tree-sitter generate` rejected this case, producing a generated parser
  whose root node is flagged invisible yet unavoidably appears at the root
  of the syntax tree. (#253)
- `check` now errors when a `%supertypes` rule's body reduces to a pure
  token, or when one of its alternatives spans more than one step.
  Previously both shapes passed `check` but failed real `tree-sitter
  generate` with `SupertypeTerminal` or `InvalidSupertype` respectively. A
  name declared only via `%externals` (no rule body) is now also reported
  as an undefined rule, since a supertype must have an actual body to
  check. (#245)
- `check` now errors when `%inline` names the resolved start rule, a name
  also declared via `%externals`, or a rule whose body reduces to a pure
  token. Previously all three passed `check` but failed real `tree-sitter
  generate` with `ProcessInlinesError::FirstRule`, `ExternalToken`, or
  `Token` respectively. (#244)
- `check` now errors when `%word`'s target rule's body isn't a pure token,
  or is structurally identical to another rule's body (naming the
  conflicting rule). Previously both shapes passed `check` but failed real
  `tree-sitter generate` with `NonTerminalWordTokenError`. (#242)

## [0.3.0] - 2026-06-11

### Added

#### `tree-sitter-bnf`
- `axiomDirective` grammar rule: `%axiom ruleName` is now valid syntax.
  The `%axiom` keyword is highlighted as `@keyword` in `highlights.scm`.
- `includeDirective` grammar rule: `%include "path.bnf"` is now valid syntax.
  The `%include` keyword is highlighted as `@keyword` in `highlights.scm`.

#### `ts-bnf-tool`
- `graph` subcommand: emits a directed rule-dependency graph from a BNF grammar.
  Default output is Graphviz DOT (`--format dot`); Mermaid flowchart is
  available with `--format mermaid`. Rendered formats `svg`, `pdf`, and `png`
  are produced by shelling out to `dot` (Graphviz); `pdf` and `png` require
  `-o <file>`. The start symbol (the `%axiom` rule if declared, otherwise the
  first production) is highlighted with `shape=doublecircle` (DOT) or a `★`
  suffix (Mermaid). Undefined references
  are styled as dashed nodes (DOT) or carry a `⚠` suffix (Mermaid) and emit a
  warning to stderr. DOT node IDs are always quoted and Mermaid node IDs carry
  a trailing underscore (labels show the real rule name), so rule names that
  collide with Graphviz or Mermaid keywords (`node`, `edge`, `end`, …) stay
  valid. `--start <rule>` restricts output to the subgraph reachable
  from the named rule. Grammar files composed with `%include` are supported.
- `railroad` subcommand: generates railroad / syntax diagrams (SVG) from a BNF
  grammar. Supports single-file mode (all rules stacked in one SVG, with
  `#rule-<name>` fragment anchors and cross-rule links), split mode
  (`--split --output-dir <dir>`, one `<rule>.svg` per rule with relative-path
  links between files), and single-rule mode (`--rule <name>`). Non-terminal
  references to undefined rules emit a `warning:` to stderr but still produce a
  valid SVG node; exit code remains 0. No external binary is required.
- `%include "path.bnf"` directive: splits a large grammar across multiple files.
  Paths are resolved relative to the including file. Included files are merged
  in order, as if their contents were inlined at the `%include` site.
  Recursive includes (A→B→C) are supported. Circular includes (A→B→A) are
  detected and reported as an error. Including a file from stdin is an error.
  Duplicate rule names across files produce a warning (last definition wins);
  duplicate `%axiom` declarations are an error (first wins).
  All directives (`%extras`, `%inline`, `%supertypes`, `%conflicts`) from
  included files are merged additively. The `check`, `firsts`, `convert`, and
  `format` subcommands all operate on the fully-merged grammar.
- `check --summary`: appends a compact grammar metrics block to the output after
  diagnostics. Reports rule count (with leaf and unreachable breakdowns), unique
  terminal count (literals and patterns separately), undefined-reference count,
  left-recursive rule count (direct vs. mutual), and FIRST-set size statistics
  (min / max / avg). Summary is printed to stdout; diagnostics remain on stderr.
  Exit code is unaffected.
- `rename` subcommand: safely renames a rule definition and all its references
  (rule bodies, `%axiom`, `%inline`, `%supertypes`, `%extras`, `%conflicts`) in one pass.
  Supports `--in-place` / `-i` for atomic in-place rewrite and `-o <file>` to write to a separate file.
  Exits non-zero if the source rule is not defined or the target name is already taken.
- `highlights` subcommand: generates a skeleton `highlights.scm` from a BNF grammar using naming-convention heuristics. Rules whose bodies contain no terminals are omitted; unrecognised rules get a `; TODO: @???` placeholder. Supports `-o <file>` to write directly to a file and `--no-todos` to suppress placeholder entries.
- `--json` flag on `check`: emits output as a JSON object `{"diagnostics":[…]}` to stdout instead of plain text to stderr. Combined with `--summary`, a `"summary":{…}` key is added to the same object.
- `--json` flag on `firsts`: emits FIRST sets as a JSON object `{"rule": ["terminal", ...]}` to stdout instead of plain text.
- `%axiom ruleName` directive: declares an explicit root (start) rule.
  - `check`: emits an error if the named rule is undefined, and an error if
    `%axiom` is declared more than once in the same file.
  - `check`: the unreachable-rule check now exempts the axiom rule instead of
    the first-declared rule when `%axiom` is present.
  - `format`: `%axiom` is emitted first among directives (before `%extras`).
  - `convert`: the axiom rule is emitted first in `grammar.js`'s `rules:`
    block so tree-sitter treats it as the start symbol.

### Changed

#### Documentation
- README simplified into an overview with links into the documentation; the
  per-subcommand reference moved into the tutorial chapters.
- The tutorial was split into eight chapters under `docs/tutorial/`, with a
  documentation index at `docs/index.md` (also the GitHub Pages home).
- The railroad and graph examples in README and tutorial now use a small
  arithmetic grammar, shown alongside the diagrams. The diagrams for the BNF
  dialect's own grammar are published as `grammar/railroad.svg` and
  `grammar/graph.pdf`.
- The documentation is now published as a website at
  <https://ambs.github.io/tree-sitter-bnf-tools/>.

### Fixed

#### `ts-bnf-tool`
- `check` no longer treats alias display names (`(body => name)`) as rule
  references, matching tree-sitter alias semantics. An undefined alias label
  no longer emits a spurious `undefined rule reference` warning, and a rule
  mentioned *only* as an alias label is now correctly reported as never
  referenced.
- `railroad`: rule-name labels in generated SVG were cropped due to
  `text-anchor:middle` from the railroad crate's stylesheet. Labels now
  carry an explicit `text-anchor:start` override so names are fully visible.

## [0.2.0] - 2026-06-02

### Changed

- CI workflows now pin `tree-sitter-cli` to 0.26.9 for reproducible builds
- `make test-grammar` now requires `tree-sitter-cli` ≥ 0.24.4 and exits with a
  clear error message if the installed version is older

### Added

#### `tree-sitter-bnf`
- `folds.scm`: fold query that marks each `rule` node as foldable, making long
  grammars navigable in editors that support tree-sitter folding
- `docs/editors.md`: step-by-step setup guide for Neovim (nvim-treesitter) and
  Helix, covering parser installation, query file placement, and filetype registration

#### `ts-bnf-tool`
- `check`: warns about rules that are never referenced by any other rule
  (unreachable rule detection, issue #40). The root rule (first in the file)
  is always exempt, as are rules listed in `%extras` (e.g. whitespace handlers
  that are intentionally absent from rule bodies).
- `format --strip-comments` / `--no-strip-comments`: `--strip-comments` is the
  default; it strips all `#` comments from the output and, in `--check` mode,
  excludes comments from the comparison so a correctly-formatted file with comments
  still passes. Use `--no-strip-comments` to suppress stripping once comment
  round-tripping is implemented (see issue #148).
- `format` subcommand: pretty-prints a `.bnf` file in canonical style (consistent
  spacing around `->`, `|`, and `;`; one alternative per line when a rule exceeds
  80 characters; directives emitted first in canonical order). Supports `--in-place`
  (`-i`) for atomic in-place rewriting and `--check` for CI use.
- `convert` now emits a `// <file>:<line>` comment above each rule in the `rules: { … }` block,
  mapping generated JavaScript back to the originating BNF source line; omitted by `--rules-only`
- `convert` and `check` now warn when the same rule name is defined more than once;
  the second definition wins
- `convert` now warns when the derived grammar name is not a valid JavaScript identifier
  (e.g. `my-grammar.bnf` → name `my-grammar` contains a hyphen); suppressible with
  `--no-check`, and treated as a fatal warning by `--strict`. Use `--name` to override.
- `convert --strict`: exits non-zero when warnings are present; output is still written before
  exiting so the file is available for inspection; conflicts with `--no-check`
- `convert` now emits a `// Generated by ts-bnf-tool v<version> from <file> — do not edit by hand.`
  comment at the top of every `grammar.js` output by default; use `--no-header` to suppress it
- `firsts --no-check` (`-n`): skips all static checks and suppresses warnings,
  mirroring the same flag on `convert`
- `visitors::parse_source`: new public library function that parses a BNF source
  string and returns the `Grammar` DOM and diagnostics, eliminating duplicated
  parser setup boilerplate in consumers
- `firsts` subcommand: prints the FIRST set of each rule — the terminals that
  can appear as the first token of any string derived from that rule
- `check` subcommand: runs all static checks and exits non-zero on any issue;
  designed for CI pipelines
- Left-recursion detection in `check`: flags directly and mutually left-recursive
  rules with a diagnostic error; tree-sitter cannot generate a parser for
  left-recursive grammars
- `convert --no-check` (`-n`): skips all static checks and suppresses warnings,
  converting unconditionally; useful when warnings are expected or handled elsewhere

### Fixed

#### `ts-bnf-tool`
- All diagnostic messages now include a source line number, e.g.:
  - `rule 'expr' is directly left-recursive (line 3)`
  - `%inline references undefined rule '_helper' (line 1)`
  - `%conflicts references undefined rule 'ghost' (line 2)`
  - `%supertypes references undefined rule 'expr' (line 4)`
  - `%extras references undefined rule 'ws' (line 1)`

#### `ts-bnf-tool`
- `check` subcommand: diagnostic output is now sorted alphabetically by message,
  giving stable, reproducible warnings regardless of `HashSet` iteration order

### Changed

#### `ts-bnf-tool`
- **Breaking:** subcommand is now required. `ts-bnf-tool <file>` no longer works;
  use `ts-bnf-tool convert <file>` instead.
- Diagnostics now carry a severity level (`error` or `warning`). Left-recursion
  is now an **error** (previously a warning); `convert` aborts on errors unless
  `--no-check` is passed. `check` exits **2** on errors, **1** on warnings-only,
  and **0** when clean.

## [0.1.0] - 2026-05-25

### Added

#### `tree-sitter-bnf`
- Tree-sitter grammar and Rust bindings for a BNF dialect
- Syntax highlight queries (`highlights.scm`, `injections.scm`, `locals.scm`, `tags.scm`, `indents.scm`)
- Self-describing grammar (`grammar/bnf.bnf`)

#### `ts-bnf-tool`
- Convert `.bnf` files to tree-sitter `grammar.js` notation (default output)
- `--rules-only`: print rule bodies without boilerplate
- `--generate`: write `grammar.js` and run `tree-sitter generate` in one step
- `--name`, `--output-dir`: control grammar name and output location
- Read from stdin via `-` filename
- BNF dialect features:
  - Literals (`'text'`, `"text"`), patterns (`/regex/`), non-terminal references
  - Sequences, alternatives (`|`), grouping
  - Kleene operators: `*`, `+`, `?`
  - Token expressions (`<< >>`) and token-immediate expressions (`<<! >>`)
  - Field labels (`name: symbol`)
  - Alias groups (`(body => name)`)
  - Precedence annotations (`%prec`, `%prec.left`, `%prec.right`, `%prec.dynamic`)
  - Grammar directives: `%conflicts`, `%inline`, `%supertypes`, `%extras`
  - Line comments (`#`)
  - Warning on undefined rule references in directive and rule bodies

[Unreleased]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.6.0-beta.3...HEAD
[0.6.0-beta.3]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.6.0-beta.2...v0.6.0-beta.3
[0.6.0-beta.2]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.6.0-beta.1...v0.6.0-beta.2
[0.6.0-beta.1]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.5.0...v0.6.0-beta.1
[0.5.0]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/ambs/tree-sitter-bnf-tools/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/ambs/tree-sitter-bnf-tools/releases/tag/v0.1.0
