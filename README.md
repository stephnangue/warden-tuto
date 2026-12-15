# warden-tuto

Hands-on, self-contained tutorials for [Warden](https://github.com/stephnangue/warden) — the
identity-aware egress proxy for AI agents. Each tutorial is a single folder you can clone, `cd`
into, and bring up with one command.

## How to use

```bash
git clone https://github.com/stephnangue/warden-tuto.git
cd warden-tuto/<tutorial-folder>
# follow that folder's README.md
```

Each folder ships a `README.md` walkthrough and everything it needs — Terraform files, a
`docker-compose.yml`, or for `access-delegation-agent-substrate` a local kind cluster — and stands
entirely on its own. Pick whichever tutorial you want and run it in isolation.

## Prerequisites

Shared across the tutorials (each README repeats what it actually needs):

- **[Claude Code](https://docs.claude.com/en/docs/claude-code)** — the agent used to drive the demos
- **Terraform** or **OpenTofu**, 1.11 or later, and an account to test with — for the tutorials by
  platform
- **Docker** and **Docker Compose** — for the tutorials by concept
- The **Warden CLI** on your `PATH` — each tutorial says which version it needs, and its walkthrough
  installs the latest release:
  ```bash
  curl -sL https://wardengateway.com/install.sh | bash
  ```
- Any per-tutorial credential the walkthrough calls out (e.g. a GitHub PAT)

## Tutorials by platform

Terraform sets up both sides: the platform and Warden.

| Tutorial | What you'll learn |
|----------|-------------------|
| [anthropic/keyless-inference](./anthropic/keyless-inference/) | Run Claude Code with no Anthropic API key, on the agent or in Warden. Warden trades the agent's identity for a 15-minute Anthropic token through workload identity federation, its policy decides which models the agent may use, and Anthropic's federation rule decides which agents it trusts. |
| [aws/keyless-api](./aws/keyless-api/) | Let Claude read a report in Amazon S3 with no AWS key, on the agent or in Warden. Claude discovers its role through Warden's MCP server, AWS trusts Warden's signature for one registered agent, and you see which requests Warden refuses and which ones AWS does. |
| [aws/keyless-bedrock](./aws/keyless-bedrock/) | Run Claude Code on Amazon Bedrock with no AWS key, on the agent or in Warden, and let it ask Amazon Nova models through the same Warden role. Warden's policy picks model families from the request path, the IAM role picks exact models, and you see which calls each one refuses. |
| [github/act-with-consent](./github/act-with-consent/) | Let Claude work in GitHub for the person who uses it, with the access they granted: they authorize a GitHub App once, and can take it back. OpenBao's OAuth app engine keeps their grant; Warden reaches it with no credential, and reads a token of that person only. Warden's policy checks that the person chose this agent (`may_act`), OpenBao gives no one else's grant, and GitHub refuses once the person revokes the app. |
| [gitlab/act-for-user](./gitlab/act-for-user/) | Let Claude work in GitLab for the person who signed in, so that GitLab shows that person as the author. Warden checks both the agent and the person, then creates a fine-grained token of that person for one project, deleted when their sign-in ends. GitLab and OpenBao run in Docker; the bot's own token stays in OpenBao, which Warden reaches with no credential. |
| [gitlab/ship-a-feature](./gitlab/ship-a-feature/) | Give Claude a GitLab issue and let it ship it alone: one merge request per part, each merged once its pipeline passes, then one into `main` for a person to merge. It works as its own GitLab account, a service account, with no token of its own: Warden makes a fine-grained one per hour, for one project. GitLab keeps `main` for people, Warden's policy makes every merge request name its issue, and Warden teaches the agent how to ship, through a skill. |
| [llm/key-in-openbao](./llm/key-in-openbao/) | Run Claude Code on DeepSeek, an LLM platform that has no federation, with no key on the agent. The key sits in OpenBao at a path of one agent or one team; Warden signs in to OpenBao with no credential and reads the key for the agent that calls, OpenBao's policy decides which path each agent reaches, and Warden's policy decides which models. The same setup serves Mistral, Cohere and any other key-only platform. |

## Tutorials by concept

| Tutorial | What you'll learn |
|----------|-------------------|
| [policy-mcp-tool-filtering](./policy-mcp-tool-filtering/) | Filter which MCP tools an agent can see and call, using a Warden policy — demonstrated live through Claude, before and after the filter. Warden + Ory Hydra (JWT) fronting GitHub's MCP server. |
| [access-mcp-role-assertion](./access-mcp-role-assertion/) | Give one agent a single identity and four roles, asserting a different one per MCP call — then watch it get refused a repo no role it can assume permits. The answer to ambient authority. Warden + Ory Hydra (JWT) fronting GitHub's MCP server. |
| [access-mcp-grade-rest-api](./access-mcp-grade-rest-api/) | Use a plain REST API as efficiently as an MCP server — no GitHub MCP server in the middle. One identity, four fine-grained roles over the GitHub REST API driven by `gh api`, each with a tool-sized role-scoped skill (all sharing one base recipe), plus a forbidden role. Warden + Ory Hydra (JWT) fronting the GitHub REST API. |
| [access-delegation-openbao](./access-delegation-openbao/) | Let an agent call GitHub **as a specific human** — real delegation, not impersonation — with no long-lived GitHub credential outside the vault, and the vault itself refusing any pairing the human's identity provider never authorized. Warden + OpenBao (transit, JWT/CEL, the OAuth app engine, a templated policy) + Keycloak, fronting GitHub's MCP server. |
| [access-delegation-agent-substrate](./access-delegation-agent-substrate/) | Give each person their own Claude Code agent on [Agent Substrate](https://ate.dev/docs/), doing real work for them — a GitHub repository and pull request for Alice, a broken Kubernetes app fixed for Bob — while the agent holds no credential and never sees the person's token. Warden trusts Substrate's actor JWT for the agent and the person's JWT for the user, and its policies bind both to the work. Warden + Agent Substrate on kind, fronting GitHub's MCP server, GitHub git, the Kubernetes API and the Anthropic API. |

_More tutorials are on the way._

## License

[Mozilla Public License 2.0](./LICENSE).
