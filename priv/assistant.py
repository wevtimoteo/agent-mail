"""Feed one explicitly selected conversation to a CLI over stdin."""
import os
import subprocess
import sys
import tempfile

CLIENTS = {
    "claude": ["claude", "-p", "--tools", "", "--strict-mcp-config",
               "--no-session-persistence", "--setting-sources", "", "--disable-slash-commands"],
    "codex": ["codex", "exec", "--ephemeral", "--ignore-user-config",
              "--skip-git-repo-check", "--sandbox", "read-only", "--disable", "shell_tool",
              "--disable", "unified_exec", "-c", 'web_search="disabled"', "-"],
}

if __name__ == "__main__":
    size = int.from_bytes(sys.stdin.buffer.read(4), "big")
    data = sys.stdin.buffer.read(size)
    env = {k: v for k, v in os.environ.items() if k in {
        "HOME", "PATH", "LANG", "USER", "TMPDIR", "CODEX_HOME", "CLAUDE_CONFIG_DIR"
    }}
    with tempfile.TemporaryDirectory() as work:
        try:
            result = subprocess.run(CLIENTS[sys.argv[1]], input=data, cwd=work, env=env,
                                    capture_output=True, timeout=120, check=True)
            print(result.stdout[:50000].decode(errors="replace"))
        except (OSError, subprocess.SubprocessError):
            sys.exit(1)
