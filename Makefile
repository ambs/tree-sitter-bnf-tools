CARGO       ?= cargo
TS          ?= tree-sitter
TS_MIN      := 0.25
GRAMMAR_DIR := tree-sitter-bnf
PARSER_C    := $(GRAMMAR_DIR)/src/parser.c
BNF_TOOL    := $(CARGO) run --quiet -p ts-bnf-tool --
GRAMMAR_BNF := grammar/bnf.bnf
RAILROAD    := grammar/railroad.svg
GRAPH_PDF   := grammar/graph.pdf
# The diagram shown in README.md and docs/tutorial/10-visualising.md, and its source.
EXAMPLE_BNF := docs/railroad-example.bnf
EXAMPLE_SVG := docs/railroad-example.svg
SVG_CHECK_DIR := target/grammar-check
BNF_SELFCHECK_DIR := target/bnf-selfcheck

.DEFAULT_GOAL := help

.PHONY: help generate test-grammar ts-version-check build release test check typecheck lint fmt fmt-check clean publish publish-guard install grammar grammar-check railroad-check graph-check bnf-self-check audit FORCE

help: ## Show this help
	@echo "Usage: make <target>"
	@grep -E '^[a-zA-Z_-]+:.*?##' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  %-16s %s\n", $$1, $$2}'

$(PARSER_C): $(GRAMMAR_DIR)/grammar.js
	cd $(GRAMMAR_DIR) && $(TS) generate

generate: $(PARSER_C) ## Regenerate parser from grammar.js (runs only if grammar.js changed)

# The SVGs depend on the tool's code and crates as much as on their source
# grammar, which file timestamps cannot tell, so they are always re-rendered.
$(RAILROAD): $(GRAMMAR_BNF) $(PARSER_C) FORCE
	$(BNF_TOOL) railroad $(GRAMMAR_BNF) -o $(RAILROAD)

$(EXAMPLE_SVG): $(EXAMPLE_BNF) $(PARSER_C) FORCE
	$(BNF_TOOL) railroad $(EXAMPLE_BNF) -o $(EXAMPLE_SVG)

FORCE:

$(GRAPH_PDF): $(GRAMMAR_BNF) $(PARSER_C)
	$(BNF_TOOL) graph --format pdf $(GRAMMAR_BNF) -o $(GRAPH_PDF)

grammar: $(RAILROAD) $(EXAMPLE_SVG) $(GRAPH_PDF) ## Regenerate the committed diagrams (railroad SVGs and grammar/graph.pdf)

grammar-check: railroad-check graph-check ## Fail if any committed diagram is stale

# Renders each SVG afresh and compares it with the committed file, so a change in
# the tool's output is caught even when no .bnf file changed. The renderer is
# pure Rust and deterministic, so the bytes match across machines.
railroad-check: $(PARSER_C)
	@mkdir -p $(SVG_CHECK_DIR)
	@stale=0; \
	for pair in $(GRAMMAR_BNF):$(RAILROAD) $(EXAMPLE_BNF):$(EXAMPLE_SVG); do \
		bnf=$${pair%:*}; svg=$${pair#*:}; out=$(SVG_CHECK_DIR)/$$(basename $$svg); \
		$(BNF_TOOL) railroad $$bnf -o $$out || exit 1; \
		if ! cmp -s $$out $$svg; then \
			echo "grammar-check: $$svg is stale — run 'make grammar' and commit it" >&2; \
			stale=1; \
		fi; \
	done; \
	exit $$stale

# The PDF's staleness is checked via git history rather than by unconditionally
# re-rendering and byte-diffing: Graphviz's PDF backend is not
# byte-reproducible across `dot` versions, so a fresh render on a different
# Graphviz version than produced the committed graph.pdf would spuriously
# fail even when grammar/bnf.bnf never changed (see #296). If bnf.bnf and the
# PDF are both clean and bnf.bnf's last commit is an ancestor of the PDF's last
# commit, the committed PDF is presumed current and nothing is re-rendered.
# Otherwise (either has uncommitted changes, or bnf.bnf changed more recently)
# fall back to regenerating and byte-diffing, which is deterministic within a
# single machine/run.
graph-check:
	@if git diff --quiet -- $(GRAMMAR_BNF) $(GRAPH_PDF) && \
	    git diff --cached --quiet -- $(GRAMMAR_BNF) $(GRAPH_PDF); then \
		bnf_commit=$$(git log -1 --format=%H -- $(GRAMMAR_BNF)); \
		pdf_commit=$$(git log -1 --format=%H -- $(GRAPH_PDF)); \
		if [ -z "$$bnf_commit" ] || [ "$$pdf_commit" = "$$bnf_commit" ] || \
		   { [ -n "$$pdf_commit" ] && git merge-base --is-ancestor $$bnf_commit $$pdf_commit; }; then \
			echo "grammar-check: $(GRAMMAR_BNF) unchanged since $(GRAPH_PDF) was last committed — skipping regeneration"; \
			exit 0; \
		fi; \
	fi; \
	$(MAKE) $(GRAPH_PDF); \
	git diff --exit-code $(GRAPH_PDF) || \
		(echo "grammar-check: $(GRAPH_PDF) is stale — commit it" >&2; exit 1)

# Compares grammars via tree-sitter's own canonical grammar.json rather than
# diffing generated JS text against grammar.js: that text differs in
# formatting, comments, and arrow-function style even when the grammars are
# structurally identical. grammar.json strips all of that away.
bnf-self-check: $(GRAMMAR_BNF) $(PARSER_C) ## Verify grammar/bnf.bnf compiles to the same grammar as tree-sitter-bnf/grammar.js
	@rm -rf $(BNF_SELFCHECK_DIR)
	@mkdir -p $(BNF_SELFCHECK_DIR)
	$(BNF_TOOL) convert $(GRAMMAR_BNF) --no-header > $(BNF_SELFCHECK_DIR)/grammar.js
	cd $(BNF_SELFCHECK_DIR) && $(TS) generate --no-parser grammar.js
	@python3 -c "import json; d = json.load(open('$(BNF_SELFCHECK_DIR)/src/grammar.json')); d.pop('\$$schema', None); json.dump(d, open('$(BNF_SELFCHECK_DIR)/actual.json', 'w'), indent=2, sort_keys=True)"
	@python3 -c "import json; d = json.load(open('$(GRAMMAR_DIR)/src/grammar.json')); d.pop('\$$schema', None); json.dump(d, open('$(BNF_SELFCHECK_DIR)/expected.json', 'w'), indent=2, sort_keys=True)"
	@diff -u $(BNF_SELFCHECK_DIR)/expected.json $(BNF_SELFCHECK_DIR)/actual.json || \
		(echo "bnf-self-check: $(GRAMMAR_BNF) no longer compiles to the same grammar as $(GRAMMAR_DIR)/grammar.js — see diff above" >&2; exit 1)

ts-version-check: ## Check that tree-sitter-cli >= TS_MIN is installed
	@TS_VER=$$($(TS) --version 2>/dev/null | sed 's/tree-sitter //'); \
	if [ -z "$$TS_VER" ]; then \
		echo "Error: tree-sitter not found. Install with: npm install -g tree-sitter-cli@$(TS_MIN)" >&2; \
		exit 1; \
	fi; \
	if [ "$$(printf '%s\n' "$(TS_MIN)" "$$TS_VER" | sort -V | head -1)" != "$(TS_MIN)" ]; then \
		echo "Error: tree-sitter >= $(TS_MIN) required (found $$TS_VER). Upgrade with: npm install -g tree-sitter-cli" >&2; \
		exit 1; \
	fi

test-grammar: ts-version-check $(PARSER_C) ## Run tree-sitter corpus tests
	cd $(GRAMMAR_DIR) && $(TS) test

build: $(PARSER_C) ## Build all crates (debug)
	$(CARGO) build

release: $(PARSER_C) ## Build all crates (release)
	$(CARGO) build --release

test: $(PARSER_C) ## Run all Rust tests
	$(CARGO) test

typecheck: $(PARSER_C) ## Fast type-check without linking
	$(CARGO) check

check: fmt-check lint typecheck test test-grammar grammar-check bnf-self-check audit ## Run all checks (fmt, lint, typecheck, tests, corpus, audit)

lint: $(PARSER_C) ## Run clippy
	$(CARGO) clippy -- -D warnings

audit: ## Check dependencies against the RustSec advisory database
	@if ! $(CARGO) audit --version >/dev/null 2>&1; then \
		echo "Error: cargo-audit not found. Install with: cargo install cargo-audit" >&2; \
		exit 1; \
	fi
	$(CARGO) audit

fmt: ## Format Rust source
	$(CARGO) fmt

fmt-check: ## Check formatting without modifying
	$(CARGO) fmt --check

install: $(PARSER_C) ## Install ts-bnf-tool locally (cargo install --path)
	$(CARGO) install --path tools

# cargo publish needs --allow-dirty because tree-sitter-bnf/src/ (generated
# parser output) is gitignored yet listed in Cargo.toml's `include`, so cargo
# always sees it as uncommitted. This guard makes sure --allow-dirty isn't
# also hiding a real, unrelated uncommitted change: `git status --porcelain`
# already excludes gitignored paths, so any output here is unexpected.
publish-guard: ## Fail if the working tree has uncommitted changes beyond the gitignored generated files
	@dirty=$$(git status --porcelain); \
	if [ -n "$$dirty" ]; then \
		echo "publish: working tree has uncommitted changes; commit or stash them before publishing:" >&2; \
		echo "$$dirty" >&2; \
		exit 1; \
	fi

# ts-bnf-runtime goes first: generated `--partial-trees` crates depend on it, and
# ts-bnf-tool needs it on crates.io to be packaged (its tests build such
# crates). It and the tool share a version, so they are always released together.
publish: publish-guard ## Publish crates to crates.io (ts-bnf-runtime and tree-sitter-bnf first, then ts-bnf-tool)
	$(CARGO) publish -p ts-bnf-runtime
	$(CARGO) publish -p tree-sitter-bnf --allow-dirty
	@echo "Waiting for crates.io index to update..."
	sleep 30
	$(CARGO) publish -p ts-bnf-tool --allow-dirty

clean: ## Remove build artifacts
	$(CARGO) clean
	rm -rf $(GRAMMAR_DIR)/src
