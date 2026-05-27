# Architecture

## One pod per bot

The fundamental unit is one Deployment per bot, each in its own namespace
`claude-code-<bot-name>`. The Deployment has `replicas: 1` and a Recreate
strategy. Two replicas would corrupt each other because they share a
ReadWriteOnce workspace volume.

A bot looks like this:

```
                            ┌─────────────────────────────┐
                            │   Namespace                  │
                            │   claude-code-<bot-name>     │
                            │                              │
   workspace PV ──RWO──>  ┌─┴────────────────────┐         │
   (host path, Retain)    │  Pod                  │        │
                          │  ├── /workspace       │  bot   │
                          │  ├── /personality (CM)│  process│
                          │  ├── /tmp (tmpfs)     │        │
                          │  └── /home/claude/.claude (emptyDir)
                          │                       │        │
                          │  envFrom: <bot>-env   │        │
                          └────┬──────────────────┘        │
                               │                            │
                          ┌────▼─────────────┐              │
                          │  Secret <bot>-env │  ANTHROPIC_API_KEY,
                          └──────────────────┘   TELEGRAM_TOKEN, etc.
                            └─────────────────────────────┘
```

## Volume layout

Each pod mounts four kinds of volume, with different lifetimes:

| Mount | Type | Why | What's in it |
|---|---|---|---|
| `/home/claude/app/workspace` | PV (Retain) | **Survives everything** | SOUL.md, TOOLS.md, system-prompt.txt, scratch files the bot writes, any per-conversation state the bot wants to keep |
| `/personality` | ConfigMap (RO) | Versioned in git | SOUL.md and TOOLS.md as the source of truth — `boot.sh` concatenates these into the workspace's system-prompt.txt on every restart |
| `/home/claude/.claude` | emptyDir | Disposable per restart | The Claude Code CLI's local state (sessions, response cache). Recreating it on every restart is fine and keeps the workspace clean. |
| `/tmp` | emptyDir Memory | Disposable, fast | tmpfs. Prevents workspace writes from accidentally landing in `/tmp` and bloating the node. |

The "personality as code" pattern is what `boot.sh` enforces: any change to
SOUL.md or TOOLS.md takes effect on the next pod restart, because `boot.sh`
rebuilds `system-prompt.txt` from the ConfigMap before launching the bot.
The workspace's copy of `system-prompt.txt` is always derived, never the
source of truth.

## Why a separate namespace per bot

The natural alternative would be one namespace `claude-code-bots` with N
Deployments inside it. We chose namespace-per-bot deliberately:

1. **RBAC is per-namespace by default.** Granting "the operator of bot X
   can edit bot X but not the others" is a Role + RoleBinding inside that
   namespace, no special selectors needed.
2. **`kubectl -n claude-code-<bot>` is the natural verb.** Operators always
   work with one bot at a time; this matches that mental model.
3. **NetworkPolicies are per-namespace.** Isolating one bot's egress
   (e.g. only allow it to reach `memory-api.internal`) is a single
   NetworkPolicy file scoped to one namespace.
4. **You can quota independently.** ResourceQuotas attach to namespaces.
   If one bot starts misbehaving, capping its CPU/memory doesn't require
   labelling individual pods.

The cost is mild manifest duplication and N extra namespaces showing up
in `kubectl get ns`. Worth it for the isolation.

## Why hostNetwork is opt-in

A common reason to enable `hostNetwork: true` is when the bot needs to
reach a memory API or MCP server bound to the host's loopback
(e.g. `127.0.0.1:8080` and `127.0.0.1:9090`). That works, but:

- It bypasses NetworkPolicies (they only apply to pod IPs, not the host IP).
- The pod sees the host's real IP for any outbound traffic, which is
  usually not what you want for client-tracking on downstream services.
- `dnsPolicy: ClusterFirstWithHostNet` is mandatory or DNS breaks subtly.

In the public template, `hostNetwork` is commented out. Enable it only if
you understand the trade-off and need it. The alternative is to expose the
host service as a Kubernetes `Service` of `type: ExternalName` and have
the bot reach it by service DNS — same effect, none of the downsides.

## Why no Service / Ingress

The bot is a consumer, not a producer. It doesn't expose HTTP. It bridges
some external messaging channel (Telegram, WhatsApp, Slack, …) by long-poll
or webhook, both of which it initiates. There is nothing to put a Service
in front of.

If your variant of "Claude Code bot" does expose HTTP (e.g. you wrote an
admin endpoint into the bridge), add a Service + Ingress per-bot, in the
bot's own namespace. The deployment template doesn't include one because
the common case doesn't need it.
