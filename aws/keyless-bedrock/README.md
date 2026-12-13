# Keyless Access to Amazon Bedrock

**Goal:** run Claude Code on Amazon Bedrock with no AWS key: none on the agent, and none in Warden.
Claude Code runs on Claude, and asks Amazon's Nova models for help, through the same Warden role.
Then you ask for models the agent may not use, and see who refuses each one.

Terraform sets up both sides, AWS and Warden.

| You ask Claude Code to | Model | What happens | Who decides |
|---|---|---|---|
| write a haiku | Claude Sonnet | it works | |
| have Nova translate it | Nova Micro | it works | |
| have a bigger Nova do it | Nova Pro | refused | AWS IAM |
| switch to Opus | Claude Opus | refused, and AWS never sees the request | Warden's policy |
| do anything, as an agent nobody registered | any | refused | Warden's groups |

---

## The problem

An agent that calls Bedrock usually holds an AWS access key, or a Bedrock API key. The key works
from anywhere, for anyone who copies it, and with every model the account allows. Moving the key
into a gateway helps the agent, but now the gateway holds it.

## The solution

The agent has one thing: its identity, a JWT. It signs its Bedrock calls with it, in place of an
AWS secret key.

Warden checks the signature and the model in the request, then signs a short statement saying who
the agent is. AWS checks that signature and answers with credentials that last an hour at most.
Warden signs the call again with them and sends it to Bedrock. The agent never sees them.

```
 Claude Code ──the Bedrock call, signed with its JWT──► Warden ──signed statement──► AWS STS
 aws CLI                                                  │   ◄──1-hour credentials───┘
                                                          └──the call, signed again──► Bedrock Runtime
```

Claude models and Amazon models answer the same Bedrock API, so one Warden role serves both.

AWS needs Warden's public keys to check its signature. Warden runs on your laptop, where AWS can't
reach it, so Terraform copies the keys to a small public bucket.

## Prerequisites

- **An AWS account for testing**, and the **[AWS CLI](https://aws.amazon.com/cli/)** signed in to
  it. You need the right to create S3 buckets, IAM roles and an IAM OIDC provider. The account must
  allow public bucket policies.
- **Claude Sonnet 4.6 and Haiku 4.5 on Bedrock.** Anthropic asks each AWS account for a short
  use-case form before its first Claude call. In the
  [Bedrock console](https://console.aws.amazon.com/bedrock/home#/providers/anthropic), in
  `us-east-1`, submit it from Anthropic's page, then open **Claude Sonnet 4.6** in the playground
  and send one message, and the same with **Claude Haiku 4.5**: the first use accepts each model's
  AWS Marketplace terms, which the agent's IAM role may not do. Access can take 15 minutes. Check
  that both answer:
  ```bash
  for m in us.anthropic.claude-sonnet-4-6 us.anthropic.claude-haiku-4-5-20251001-v1:0; do
    aws bedrock-runtime converse --region us-east-1 --model-id $m \
      --messages '[{"role": "user", "content": [{"text": "Say hi"}]}]' \
      --query 'output.message.content[0].text' --output text
  done
  ```
  Amazon's Nova models need nothing.
- **[Terraform](https://developer.hashicorp.com/terraform/install)** or
  **[OpenTofu](https://opentofu.org/docs/intro/install/)**, 1.11 or later. With OpenTofu, type
  `tofu` wherever you see `terraform`.
- **[Claude Code](https://docs.claude.com/en/docs/claude-code)**
- `openssl` and `jq`
- **Warden v0.23.0 or later**:
  ```bash
  curl -sL https://wardengateway.com/install.sh | bash
  warden --version
  ```

The cost is a few cents of model tokens, and a small bucket deleted at the end. Claude models are
billed through AWS Marketplace, with no fee beyond the tokens.

```bash
git clone https://github.com/stephnangue/warden-tuto.git
cd warden-tuto/aws/keyless-bedrock
```

## Step 1: start Warden

In a **first terminal**:

```bash
warden server -dev
```

Dev mode keeps everything in memory, and lets anyone who can reach it sign in as an administrator.
It listens on your machine only.

## Step 2: set up AWS and Warden

In a **second terminal**, the one signed in to AWS:

```bash
export WARDEN_ADDR=http://127.0.0.1:8400
warden login -role=warden-admin      # no browser: the dev server signs you in

./agent-jwt.sh key                   # the key that signs the agent's identity
terraform init
terraform apply
```

`terraform apply` lists 19 resources. Type `yes`. It also prints a warning that `coding-agent` is
now claimed: that is expected.

The IAM role it creates may call four models, each through its US inference profile, and no other:

| Model | Inference profile |
|---|---|
| Claude Sonnet 4.6 | `us.anthropic.claude-sonnet-4-6` |
| Claude Haiku 4.5 | `us.anthropic.claude-haiku-4-5-20251001-v1:0` |
| Amazon Nova Micro | `us.amazon.nova-micro-v1:0` |
| Amazon Nova Lite | `us.amazon.nova-lite-v1:0` |

## Step 3: become the agent

Open a **third terminal**, in the same folder. It plays `coding-agent`:

```bash
export JWT=$(./agent-jwt.sh coding-agent)        # the agent's identity

# Bedrock, through Warden
export CLAUDE_CODE_USE_BEDROCK=1 AWS_REGION=$(terraform output -raw region)
export AWS_ENDPOINT_URL=$(terraform output -raw gateway_url)
export ANTHROPIC_BEDROCK_BASE_URL=$AWS_ENDPOINT_URL
export AWS_ACCESS_KEY_ID=model-user AWS_SECRET_ACCESS_KEY=$JWT AWS_SESSION_TOKEN=$JWT

# keep your own AWS and Anthropic access out of this terminal
unset AWS_PROFILE ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL
export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
```

There is no AWS credential here. The Warden role's name, `model-user`, takes the place of the
access key ID, and the agent's JWT the place of the secret. Claude Code and the AWS CLI sign their
calls with it as with any AWS key, and need no plugin: Warden checks that signature, then signs
each call again with the credentials AWS gave it.

`agent-jwt.sh` stands in for the platform that would give the agent its identity, such as
Kubernetes or GitHub Actions.

## Step 4: ask Claude Code

```bash
cd workspace
claude
```

Accept the prompt to trust the folder. It holds two files:

- [`.claude/settings.json`](./workspace/.claude/settings.json) pins the Bedrock models behind
  Claude Code's `sonnet`, `haiku` and `opus`, starts it on Sonnet, and keeps it away from your AWS
  files and the `warden` command. It also lets Claude Code retry a refused call once only: it
  would otherwise retry Warden's refusals for minutes before showing them.
- [`CLAUDE.md`](./workspace/CLAUDE.md) tells Claude how to ask a Nova model, and to make the call
  you ask for even if it expects a refusal. Otherwise it may decline by itself, and you'd see no
  refusal from Warden or AWS.

Claude asks you before each `aws` command. Read the command, then allow it. Claude's words will
differ from the ones below.

**1. "Write a haiku about a key nobody holds."**

```
No hand grips the key —
trust flows through identity,
the lock opens still.
```

Each of Claude's own calls went to Bedrock through Warden, with Sonnet 4.6.

**2. "Ask Nova Micro to translate your haiku into French."**

Claude runs a command like this one:

```bash
aws bedrock-runtime converse --model-id us.amazon.nova-micro-v1:0 \
  --messages '[{"role": "user", "content": [{"text": "Translate this haiku into French: ..."}]}]' \
  --query 'output.message.content[0].text' --output text
```

and shows Nova's French:

> « Pas de main ne tient la clé — / la confiance coule à travers l'identité, / le verrou s'ouvre
> encore. »

The AWS CLI used the same identity and the same Warden role as Claude Code.

**3. "Ask Nova Pro the same."**

```
An error occurred (AccessDeniedException) when calling the Converse operation: User:
arn:aws:sts::123456789012:assumed-role/warden-bedrock-0b10ef86-be74614d/warden-bedrock is not
authorized to perform: bedrock:InvokeModel on resource:
arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.amazon.nova-pro-v1:0 because no
identity-based policy allows the bedrock:InvokeModel action
```

Claude reads it and says who refused: AWS, not Warden. Warden lets every Nova model through; the
IAM role allows Micro and Lite.

**4. Switch to Opus with `/model opus`, and ask anything.**

```
AWS authentication failed · refresh your AWS credentials (SSO sign-in, access keys, API key or
proxy token) and retry · if credentials are current, check AWS permissions and model access ·
API Error: 403 Warden: permission denied
```

The role's policy in Warden allows Claude Sonnet and Haiku. Bedrock puts the model in the path of
each call, `/model/<inference profile>/...`, and Warden refused this one before it reached AWS.
Your account may well have Opus: Warden is what stops it here.

Claude Code starts with advice about AWS credentials: it gives it for any 403. The message after
`API Error: 403` is the reason, and `Warden:` says who gave it.

Switch back with `/model sonnet`.

## Step 5: try as another agent

Leave Claude Code with `/exit`. In the same terminal, take the identity of an agent nobody
registered:

```bash
export JWT=$(../agent-jwt.sh other-agent)
export AWS_SECRET_ACCESS_KEY=$JWT AWS_SESSION_TOKEN=$JWT
claude
```

Say hello:

```
AWS authentication failed · ... · API Error: 403 Warden: role "model-user" is not assumable
through auth/agents/: no group grants it to this caller
```

The JWT is valid, but the role is granted to `coding-agent` alone.

## Step 6: read the record

Warden wrote down every call. In the second terminal:

```bash
jq -c 'select(.type == "response" and (.request.path | startswith("gateway/model/")))
  | {agent: .auth.alias_name, model: (.request.path | split("/")[2]),
     status: .response.status_code, lease: .response.credential.lease_id}' audit.log
```

```json
{"agent":"coding-agent","model":"us.anthropic.claude-sonnet-4-6","status":200,"lease":"sts:ASIA5EXAMPLE1"}
{"agent":"coding-agent","model":"us.anthropic.claude-sonnet-4-6","status":200,"lease":"sts:ASIA5EXAMPLE1"}
{"agent":"coding-agent","model":"us.amazon.nova-micro-v1:0","status":200,"lease":"sts:ASIA5EXAMPLE1"}
{"agent":"coding-agent","model":"us.anthropic.claude-sonnet-4-6","status":200,"lease":"sts:ASIA5EXAMPLE1"}
{"agent":"coding-agent","model":"us.amazon.nova-pro-v1:0","status":403,"lease":"sts:ASIA5EXAMPLE2"}
{"agent":"coding-agent","model":"us.anthropic.claude-opus-4-6-v1","status":403,"lease":null}
{"agent":"coding-agent","model":"us.anthropic.claude-opus-4-6-v1","status":403,"lease":null}
{"agent":"other-agent","model":"us.anthropic.claude-sonnet-4-6","status":403,"lease":null}
{"agent":"other-agent","model":"us.anthropic.claude-sonnet-4-6","status":403,"lease":null}
```

Claude Code tries a refused call more than once, and each try is a line. A `null` lease means
Warden refused the call before using any AWS credential. Otherwise, the part
after `sts:` is the `accessKeyId` in CloudTrail, so you can match a Bedrock call to the agent
behind it.

And look at what Warden stores to reach AWS:

```bash
warden cred source read aws
```

```json
{
  "config": {
    "auth_method": "oidc_federation",
    "region": "us-east-1"
  },
  "name": "aws",
  "type": "aws"
}
```

No key.

---

## What just happened

- **[`aws.tf`](./aws.tf)** tells AWS to trust Warden's signature, for one agent (`sub`) acting in
  one Warden role (`warden_role`), and gives the IAM role four models.
- **[`warden.tf`](./warden.tf)** registers the agent, gives its role two model families, and points
  the role at the IAM role.
- **Claude Code** needed Bedrock mode, the endpoint, and the role and JWT in the AWS variables. The
  AWS CLI needed the same variables. Any AWS SDK works the same way.

The two limits do different jobs. Warden sees each request and its model, so its policy says *which
families*: Claude Sonnet and Haiku, and Nova. IAM says *which models exactly*. Warden's refusals
cost nothing, since AWS never sees the call; IAM is the last word, whatever Warden lets through.

**These are guardrails for a demo, not isolation.** Claude Code runs as you, on your machine. The
settings in `workspace/` keep it away from your AWS profile and from the `warden` command, but a
dev server trusts anyone who can reach it. In production, the agent runs on its own machine or pod,
with its own identity only.

## The same calls without Claude Code

<details>
<summary>In the third terminal, after step 3</summary>

```bash
ask() {
  aws bedrock-runtime converse --model-id "$1" \
    --messages '[{"role": "user", "content": [{"text": "Write a haiku about a key nobody holds."}]}]' \
    --query 'output.message.content[0].text' --output text
}

ask us.anthropic.claude-sonnet-4-6   # works
ask us.amazon.nova-micro-v1:0        # works
ask us.amazon.nova-pro-v1:0          # refused by AWS
ask us.anthropic.claude-opus-4-6-v1  # refused by Warden
```

For step 5, use `./agent-jwt.sh` instead of `../agent-jwt.sh`, and skip the `claude` part.

</details>

## If something stops working

- **You restarted Warden.** Its memory is gone, signing keys included. In the second terminal, run
  `warden login -role=warden-admin`, then `terraform apply`. The first call works again after about
  15 seconds.
- **`Not authorized to perform sts:AssumeRoleWithWebIdentity`, or `InvalidAccessKeyId`.** AWS is
  still setting up the new role. Wait 15 seconds and try again.
- **`Model use case details have not been submitted for this account`**, or Claude Code says the
  model `is not available on your bedrock deployment`. Submit Anthropic's form and use each model
  once yourself, as in the prerequisites, then wait up to 15 minutes.
- **`is not available for this account`** from AWS, even after the form. AWS doesn't offer that
  model to your account yet: newer Claude models can be held back for some accounts. Ask AWS
  Support, or stay on the models this tutorial uses.
- **`InvalidAccessKeyId`, with a message that starts with `Warden:`.** The agent's JWT lasts an
  hour. Leave Claude Code, set `JWT`, `AWS_SECRET_ACCESS_KEY` and `AWS_SESSION_TOKEN` again as in
  step 3, and restart it.

## In production

- **Public keys:** use one of Warden's [publishers](https://wardengateway.com/federation/publishers/)
  instead of Terraform's copy, so AWS gets each new key when Warden changes its signing key.
- **Signing key:** keep it in a KMS, with a
  [signer](https://wardengateway.com/federation/oidc-issuer/).
- **Agent identity:** use the JWT your platform already issues, instead of `agent-jwt.sh`.
- **Spend:** give each agent or team its own application inference profile, so that AWS Cost
  Explorer shows what each one spends.

## Clean up

Do this **before** you stop Warden, in the second terminal:

```bash
terraform destroy
rm -f agent.key agent.pub.pem audit.log
```

Then stop Warden with Ctrl-C. If you stopped it first, start it again, run
`warden login -role=warden-admin`, then `terraform destroy`.

The Marketplace subscriptions to the Claude models stay, and cost nothing unless used. Cancel them
in the AWS Marketplace console if you want.
