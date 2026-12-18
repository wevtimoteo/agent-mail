defmodule AgentMail.Transport do
  alias AgentMail.{Envelope, IMAP}

  def folders do
    folders = System.fetch_env!("AGENT_MAIL_FOLDERS") |> JSON.decode!()
    true = is_map(folders) and Enum.sort(Enum.uniq(Map.values(folders))) == ["received", "sent"]
    folders
  end

  def fetch("apple", _) do
    args = [
      "-l",
      "JavaScript",
      "priv/mail.js",
      System.fetch_env!("AGENT_MAIL_APPLE_ACCOUNT"),
      JSON.encode!(folders())
    ]

    {raw, 0} =
      System.cmd("/usr/bin/osascript", args,
        stderr_to_stdout: true,
        env: [{"AGENT_MAIL_IMAP_PASSWORD", nil}, {"AGENT_MAIL_IMAP_TOKEN", nil}]
      )

    Enum.map(JSON.decode!(raw), &Envelope.apple/1)
  end

  def fetch("imap", account), do: IMAP.session(account, &IMAP.fetch(&1, folders()))
end
