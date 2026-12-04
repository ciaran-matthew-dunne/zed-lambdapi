use zed_extension_api::{
    self as zed,
    lsp::Completion, lsp::Symbol,
    CodeLabel, CodeLabelSpan, Result,
};

struct LambdapiExtension;

/// Lambdapi binary path and shell environment.
type LambdapiEnv = (String, Vec<(String, String)>);

/// Find the lambdapi binary: `LAMBDAPI_PATH` if set in the worktree's shell
/// environment, otherwise `lambdapi` on its `PATH`.
///
/// The shell environment is passed on to the server, which finds the
/// library root itself (`lambdapi lsp` has no `--lib-root` option since
/// Lambdapi 4): `$LAMBDAPI_LIB_ROOT/lib/lambdapi/lib_root` if set, else
/// `$OPAM_SWITCH_PREFIX/lib/lambdapi/lib_root`, else
/// `/usr/local/lib/lambdapi/lib_root`.
fn find_lambdapi(
    worktree: &zed::Worktree,
) -> std::result::Result<LambdapiEnv, String> {
    let env = worktree.shell_env();

    let lambdapi_path = env
        .iter()
        .find(|(k, _)| k == "LAMBDAPI_PATH")
        .map(|(_, v)| v.clone())
        .or_else(|| worktree.which("lambdapi"))
        .ok_or(
            "lambdapi not found on PATH. Install it with \
             `opam install lambdapi`, make sure your shell runs \
             `eval $(opam env)`, or set LAMBDAPI_PATH.",
        )?;

    Ok((lambdapi_path, env))
}

impl zed::Extension for LambdapiExtension {
    fn new() -> Self {
        Self
    }

    fn language_server_command(
        &mut self,
        _language_server_id: &zed::LanguageServerId,
        worktree: &zed::Worktree,
    ) -> Result<zed::Command> {
        let (lambdapi_path, env) = find_lambdapi(worktree)?;

        Ok(zed::Command {
            command: lambdapi_path,
            args: vec!["lsp".to_string(), "--standard-lsp".to_string()],
            env,
        })
    }

    fn label_for_symbol(
        &self,
        _language_server_id: &zed::LanguageServerId,
        symbol: Symbol,
    ) -> Option<CodeLabel> {
        // Lambdapi 4.0 reports symbols as Function or Constant; later
        // versions report inductive types as Enum and their constructors
        // as EnumMember.
        let (prefix, highlight) = match symbol.kind {
            zed::lsp::SymbolKind::Function => ("symbol ", "keyword"),
            zed::lsp::SymbolKind::Constant => ("symbol ", "keyword"),
            zed::lsp::SymbolKind::Variable => ("symbol ", "keyword"),
            zed::lsp::SymbolKind::Class | zed::lsp::SymbolKind::Enum => {
                ("inductive ", "keyword")
            }
            zed::lsp::SymbolKind::Constructor
            | zed::lsp::SymbolKind::EnumMember => ("| ", "punctuation.delimiter"),
            _ => return None,
        };

        let code = format!("{}{} : TYPE", prefix, symbol.name);
        let prefix_len = prefix.len();
        let name_len = symbol.name.len();

        Some(CodeLabel {
            spans: vec![
                CodeLabelSpan::literal(prefix, Some(highlight.to_string())),
                CodeLabelSpan::code_range(prefix_len..prefix_len + name_len),
            ],
            filter_range: (prefix_len..prefix_len + name_len).into(),
            code,
        })
    }

    fn label_for_completion(
        &self,
        _language_server_id: &zed::LanguageServerId,
        completion: Completion,
    ) -> Option<CodeLabel> {
        let detail = completion.detail.as_deref().unwrap_or("");
        let name_len = completion.label.len();

        match completion.kind {
            // Tactic keyword (detail is a one-line description, always
            // present in the initial response) or hypothesis introduced
            // by an earlier tactic (detail carries the type,
            // "h: π (x = y)").
            Some(zed::lsp::CompletionKind::Keyword)
            | Some(zed::lsp::CompletionKind::Variable) => {
                let code = if detail.is_empty() {
                    completion.label.clone()
                } else {
                    format!("{} {}", completion.label, detail)
                };
                let mut spans = vec![CodeLabelSpan::code_range(0..name_len)];
                if !detail.is_empty() {
                    spans.push(CodeLabelSpan::literal(
                        format!("  {}", detail),
                        Some("comment".to_string()),
                    ));
                }
                Some(CodeLabel {
                    spans,
                    filter_range: (0..name_len).into(),
                    code,
                })
            }
            // Module path (require/open and qualified-name
            // completion). Rendered as a literal, NOT as code: a bare
            // dotted path doesn't parse, and tree-sitter's error
            // recovery then finds keyword fragments inside the
            // identifiers ("on" in "Stdlib.Conj") and highlights
            // them.
            Some(zed::lsp::CompletionKind::Module) => {
                Some(CodeLabel {
                    spans: vec![CodeLabelSpan::literal(
                        completion.label.clone(),
                        None,
                    )],
                    filter_range: (0..name_len).into(),
                    code: String::new(),
                })
            }
            // Declared symbol. Detail is filled in lazily by
            // [completionItem/resolve]; the initial render lands here
            // with [detail = ""], then re-renders when resolution
            // completes.
            _ => {
                let prefix = "symbol ".len();
                if detail.is_empty() {
                    let code = format!("symbol {}", completion.label);
                    Some(CodeLabel {
                        spans: vec![
                            CodeLabelSpan::literal(
                                "symbol ", Some("keyword".to_string())),
                            CodeLabelSpan::code_range(
                                prefix..prefix + name_len),
                        ],
                        filter_range: (prefix..prefix + name_len).into(),
                        code,
                    })
                } else {
                    let code = format!(
                        "symbol {} : {}", completion.label, detail);
                    Some(CodeLabel {
                        spans: vec![
                            CodeLabelSpan::literal(
                                "symbol ", Some("keyword".to_string())),
                            CodeLabelSpan::code_range(
                                prefix..prefix + name_len),
                            CodeLabelSpan::literal(" : ", None),
                            CodeLabelSpan::literal(
                                detail, Some("type".to_string())),
                        ],
                        filter_range: (prefix..prefix + name_len).into(),
                        code,
                    })
                }
            }
        }
    }
}

zed::register_extension!(LambdapiExtension);
