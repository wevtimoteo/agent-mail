defmodule AgentMail.Store do
  def call(config, action, args \\ []) do
    cmd = ["-I", "-B", "priv/store.py", config.source, config.account, action | args]

    case System.cmd("python3", cmd, env: config.env, stderr_to_stdout: true) do
      {output, 0} -> JSON.decode!(output)
      _ -> :error
    end
  end
end
