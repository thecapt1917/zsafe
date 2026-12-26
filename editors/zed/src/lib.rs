use zed_extension_api::{self as zed, settings::LspSettings, LanguageServerId, Result};

struct ZsafeExtension;

impl zed::Extension for ZsafeExtension {
    fn new() -> Self {
        Self
    }

    fn language_server_command(
        &mut self,
        language_server_id: &LanguageServerId,
        worktree: &zed::Worktree,
    ) -> Result<zed::Command> {
        let binary_path = LspSettings::for_worktree(language_server_id.as_ref(), worktree)
            .ok()
            .and_then(|s| s.binary)
            .and_then(|b| b.path)
            .or_else(|| worktree.which("zsafe-lsp"))
            .unwrap_or_else(|| "D:/DEV/Zig/zsafe/zig-out/bin/zsafe-lsp.exe".to_string());

        Ok(zed::Command {
            command: binary_path,
            args: vec![],
            env: worktree.shell_env(),
        })
    }
}

zed::register_extension!(ZsafeExtension);
