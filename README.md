# Lambdapi for Zed

[Zed](https://zed.dev) extension for [Lambdapi](https://github.com/Deducteam/lambdapi), a proof assistant based on the λΠ-calculus modulo rewriting.

## Features

- **Syntax highlighting** of Lambdapi 4 syntax: commands, modifiers, tactics, queries (including `search`), rewrite rules, pattern variables, qualified and escaped identifiers
- **Language server**: diagnostics, hover (type of a symbol), go to definition, document symbols, via `lambdapi lsp`
- **Outline** of symbols, inductive types, constructors, rules and notations
- **Task** `Lambdapi: check <file>` (`task: spawn`), which runs `lambdapi check` on the current file
- **Indentation**, **bracket matching** for `()`, `[]`, `{}`, auto-closing of `"…"`, `{| |}` and `/* */`, and comment toggling
- **Vim text objects**: `af`/`if` for a symbol and its proof or body, `ac`/`ic` for an inductive type, `gc` for comments

Parsing uses [tree-sitter-lambdapi](https://github.com/ciaran-matthew-dunne/tree-sitter-lambdapi), which parses all of Lambdapi's test suite and standard library.

## Requirements

- [Zed](https://zed.dev) on Linux or macOS
- [Lambdapi](https://github.com/Deducteam/lambdapi) 4.0 or later, installed with [opam](https://opam.ocaml.org/):

  ```bash
  opam install lambdapi
  ```

The extension starts `lambdapi lsp --standard-lsp` from the shell environment of the project, so `lambdapi` must be on the `PATH` of your login shell. With opam, make sure your shell runs `eval $(opam env)` (`opam init` offers to add this to your shell configuration). To use another binary, set `LAMBDAPI_PATH`.

Lambdapi finds its library root (where `Stdlib` and other installed libraries live) from `OPAM_SWITCH_PREFIX`, or from `LAMBDAPI_LIB_ROOT` if set. Open the folder containing your `lambdapi.pkg` as the Zed project so that the language server resolves your own modules.

## Installation

Until the extension is published in the Zed extension registry, install it as a dev extension. This needs Rust installed with [rustup](https://www.rust-lang.org/tools/install), which Zed uses to compile the extension.

```bash
git clone https://github.com/ciaran-matthew-dunne/zed-lambdapi
```

In Zed, open the command palette, run `zed: install dev extension` and select the cloned directory. Zed downloads and compiles the grammar, then compiles the extension.

Open the folder containing your `lambdapi.pkg` and a `.lp` file. Zed starts language servers only in folders you trust: accept the prompt to trust the folder (or trust it later from the title bar).

## Unicode input

Lambdapi uses Unicode symbols (`→`, `λ`, `Π`, `≔`, `↪`, `∀`, `∃`, `∧`, `∨`, …). The [unikodo](https://github.com/Deducteam/unikodo) Zed extension completes [unicode-math](https://ctan.org/pkg/unicode-math) macro names into these characters (type `\to` for `→`, `\lambda` for `λ`). Install it alongside this one.

## Troubleshooting

- **No diagnostics or hover**: check that you trusted the folder, that `lambdapi lsp --help` works in a terminal opened in the project, then look for `lambdapi-lsp` in Zed's log (`zed: open log`). The server writes its own log to `/tmp/lambdapi_lsp_log.txt`.
- **`Stdlib` not found**: the standard library is a separate package, from the [Lambdapi opam repository](https://github.com/Deducteam/opam-lambdapi-repository):

  ```bash
  opam repository add lambdapi https://github.com/deducteam/opam-lambdapi-repository.git
  opam install lambdapi-stdlib
  ```

  Also check that `OPAM_SWITCH_PREFIX` is set in your shell.
- **Every `symbol`, `require` and `rule` keyword is underlined**: Lambdapi reports each command that checks as a hint diagnostic with the message "OK". To hide hints, set `"diagnostics_max_severity": "info"` in your Zed settings; this also hides the results of queries such as `compute`, which Lambdapi reports as hints too.

## Development

The grammar lives in a [separate repository](https://github.com/ciaran-matthew-dunne/tree-sitter-lambdapi); clone it next to this one. The [tree-sitter CLI](https://tree-sitter.github.io/) is needed for grammar work.

```bash
make dev        # regenerate the grammar, commit it, point extension.toml at the local clone
make test-all   # grammar corpus, query compilation, parse of Lambdapi's tests and Stdlib, LSP tests
make release    # push the grammar and point extension.toml at its GitHub commit
```

`make corpus` expects a Lambdapi source checkout in `../lambdapi` (override with `LAMBDAPI_DIR=...`). `tools/test-lsp.py` runs integration tests of the language server on `test/test.lp`.

To test the extension in Zed itself, without touching your own Zed setup (Linux, needs Xvfb, xdotool, ffmpeg and Mesa's Vulkan drivers):

```bash
make zed-extension-cli   # once: download the CLI that Zed's registry builds extensions with
make zed-build           # build extension.wasm and the grammar in place, as the registry does
make zed-test            # run an off-screen Zed on test/test.lp; checks the language server,
                         # diagnostics, hover and go-to-definition, keeps screenshots in .cache/
```

```
src/zed-lambdapi.rs      extension: starts the language server, labels symbols
extension.toml           manifest: grammar source and revision, language server
languages/lambdapi/      language configuration and tree-sitter queries
test/                    test.lp, a Lambdapi package exercising the syntax
tools/test-lsp.py        language server integration tests
tools/zed-smoke-test.sh  end-to-end test in an off-screen Zed
```

## License

MIT
