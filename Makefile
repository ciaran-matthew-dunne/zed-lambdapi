EXT_DIR     := $(shell pwd)
GRAMMAR_DIR ?= $(abspath $(EXT_DIR)/../tree-sitter-lambdapi)
GRAMMAR_SRC := $(GRAMMAR_DIR)/grammars
GRAMMAR_URL := https://github.com/ciaran-matthew-dunne/tree-sitter-lambdapi
LAMBDAPI_DIR ?= $(abspath $(EXT_DIR)/../lambdapi)
TS          ?= tree-sitter
# The zed-extension CLI that Zed's extension registry builds extensions with
# (pinned as in zed-industries/extensions' CI); `make zed-extension-cli`
# downloads it (Linux x86_64).
ZED_EXT_SHA := 9ee3c503a4bbbc6b4a0f8a789acca4871d773223
ZED_EXTENSION ?= $(EXT_DIR)/.cache/zed-extension
LSP_LOG     := /tmp/lambdapi_lsp_log.txt
ifeq ($(shell uname -s),Darwin)
ZED_LOG     := $(HOME)/Library/Logs/Zed/Zed.log
else
ZED_LOG     := $(HOME)/.local/share/zed/logs/Zed.log
endif

# In-place edit of extension.toml that works with both GNU and BSD tools.
EDIT_TOML   := perl -pi -e

# Default: regenerate grammar, commit, update rev, and prompt to install
all: dev

# --- Grammar ---

# Regenerate parser.c from grammar.js. ABI 14 loads in every Zed version.
grammar:
	cd $(GRAMMAR_SRC) && $(TS) generate --abi=14

# Run tree-sitter tests
test:
	cd $(GRAMMAR_SRC) && $(TS) test

# Parse the Lambdapi test suite, the installed Stdlib and test/
corpus:
	TREE_SITTER="$(TS)" $(GRAMMAR_DIR)/scripts/parse-corpus.sh \
	  $(LAMBDAPI_DIR)/tests/OK "$$(opam var lib)/lambdapi/lib_root/Stdlib" test

# Parse a file: make parse F=file.lp
parse:
	cd $(GRAMMAR_SRC) && $(TS) parse "$(abspath $(F))"

# Test highlighting: make highlight F=file.lp
highlight:
	cd $(GRAMMAR_SRC) && $(TS) highlight "$(abspath $(F))"

# Check that every Zed query compiles against the grammar
queries:
	@cd $(GRAMMAR_SRC) && for q in $(EXT_DIR)/languages/lambdapi/*.scm; do \
	  $(TS) query "$$q" $(EXT_DIR)/test/test.lp >/dev/null || exit 1; \
	  echo "ok $$(basename $$q)"; \
	done

# --- Git (tree-sitter-lambdapi) ---

# Commit all changes in tree-sitter-lambdapi
commit-grammar:
	cd $(GRAMMAR_DIR) && \
	if [ -n "$$(git status --porcelain)" ]; then \
		git add -A && \
		git commit -m "update grammar"; \
	else \
		echo "tree-sitter-lambdapi: nothing to commit"; \
	fi

# Push tree-sitter-lambdapi to remote
push-grammar:
	cd $(GRAMMAR_DIR) && git push

# --- Extension sync ---

# Update extension.toml rev to latest tree-sitter-lambdapi commit
sync:
	@REV=$$(git -C $(GRAMMAR_DIR) rev-parse HEAD) && \
	$(EDIT_TOML) 's|^rev = ".*"|rev = "'$$REV'"|' extension.toml && \
	echo "extension.toml rev = $$REV"

# Switch extension.toml to local file:// URL
local:
	@$(EDIT_TOML) 's|^repository = "https://github.com/[^/]*/tree-sitter-lambdapi"|repository = "file://$(GRAMMAR_DIR)"|' extension.toml
	@echo "Switched to local grammar"

# Switch extension.toml to GitHub URL
remote:
	@$(EDIT_TOML) 's|^repository = "file://.*"|repository = "$(GRAMMAR_URL)"|' extension.toml
	@echo "Switched to remote grammar"

# --- Full workflows ---

# Dev cycle: regenerate, commit grammar, sync rev, ready to install
dev: grammar commit-grammar local sync
	@echo ""
	@echo "Ready. In Zed: 'zed: install dev extension' → select $(EXT_DIR)"

# Release: push the grammar, then point extension.toml at it on GitHub
release: grammar commit-grammar push-grammar remote sync
	@REV=$$(git -C $(GRAMMAR_DIR) rev-parse HEAD) && \
	echo "Released with grammar rev $$REV"

# Show current state
status:
	@echo "=== extension.toml ==="
	@grep -A3 '\[grammars.lambdapi\]' extension.toml
	@echo ""
	@echo "=== tree-sitter-lambdapi ==="
	@git -C $(GRAMMAR_DIR) log --oneline -3
	@echo ""
	@git -C $(GRAMMAR_DIR) status --short

# --- Logs ---

# Tail Zed editor logs (live)
zed-logs:
	tail -f $(ZED_LOG)

# Tail lambdapi LSP server logs (live)
lsp-logs:
	tail -f $(LSP_LOG)

# Show recent Zed errors
zed-errors:
	@grep -n 'ERROR\|WARN' $(ZED_LOG) | tail -30

# Show recent LSP log (last 50 lines)
lsp-tail:
	@tail -50 $(LSP_LOG)

# Show recent Zed errors and LSP log
logs:
	@echo "=== Zed errors (recent) ==="
	@grep 'ERROR' $(ZED_LOG) | tail -10
	@echo ""
	@echo "=== LSP log (recent) ==="
	@tail -20 $(LSP_LOG)

# --- Zed ---

# Download the registry's zed-extension CLI into .cache/
zed-extension-cli:
	mkdir -p .cache
	curl -fL --retry 3 -o $(ZED_EXTENSION) \
	  https://zed-extension-cli.nyc3.digitaloceanspaces.com/$(ZED_EXT_SHA)/x86_64-unknown-linux-gnu/zed-extension
	chmod +x $(ZED_EXTENSION)

# Build the extension in place as the registry does (extension.wasm and
# grammars/lambdapi.wasm), checking that its languages and queries load
zed-build:
	mkdir -p .cache/zed-out .cache/zed-scratch
	$(ZED_EXTENSION) --source-dir $(EXT_DIR) --scratch-dir .cache/zed-scratch \
	  --output-dir .cache/zed-out

# Run the extension in an off-screen Zed and check highlighting, diagnostics,
# hover and go-to-definition (Linux; see tools/zed-smoke-test.sh)
zed-test:
	tools/zed-smoke-test.sh .cache/zed-smoke

# --- LSP integration tests ---

# Run LSP integration tests against test/ corpus
test-lsp:
	python3 tools/test-lsp.py

# Run LSP tests with verbose output
test-lsp-v:
	python3 tools/test-lsp.py -v

# Run all tests (grammar + queries + corpus + LSP)
test-all: test queries corpus test-lsp

.PHONY: zed-extension-cli zed-build zed-test all grammar test corpus parse highlight queries commit-grammar push-grammar sync local remote dev release status zed-logs lsp-logs zed-errors lsp-tail logs test-lsp test-lsp-v test-all
