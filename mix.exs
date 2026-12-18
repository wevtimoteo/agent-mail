defmodule AgentMail.MixProject do
  use Mix.Project

  def project do
    [
      app: :agent_mail,
      version: "0.2.0",
      elixir: "~> 1.18",
      deps: [{:exqlite, "~> 0.40.0"}, {:mail, "~> 0.5.2"}]
    ]
  end

  def application, do: [extra_applications: [:crypto, :logger, :ssl]]
end
