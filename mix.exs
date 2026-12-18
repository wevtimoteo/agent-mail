defmodule AgentMail.MixProject do
  use Mix.Project
  def project, do: [app: :agent_mail, version: "0.1.0", elixir: "~> 1.18"]
  def application, do: [extra_applications: [:crypto, :logger]]
end
