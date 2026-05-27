# claude-code-on-k3s

A Kubernetes template for running a fleet of [Claude Code](https://claude.com/claude-code) bots — **one bot per namespace, one Deployment per bot**, with persistent workspace, personality-as-code via ConfigMap, and a `boot.sh` entrypoint that rebuilds the system prompt at every restart.

Designed for the case where you want multiple long-lived Claude Code instances (one per Slack channel, one per team, one per integration) sharing a cluster without sharing state.

## What you get

```
manifests/
├── 00-namespace.yaml.tmpl                  # claude-code-<bot>
├── 10-pvcs.yaml.tmpl                       # persistent workspace
├── 20-configmap-personality.yaml.tmpl      # SOUL.md + TOOLS.md
├── 30-deployment.yaml.tmpl                 # pod with mounts + probes
└── 40-secret.example.yaml                  # placeholders for tokens
entrypoint/
├── boot.sh                                 # regen system prompt, then launch
└── regen-system-prompt.sh                  # concat SOUL+TOOLS atomically
examples/
├── soul-example.md                         # personality starting point
├── tools-example.md                        # tools doc starting point
└── deploy-bot.sh                           # render + kubectl apply
docs/
├── architecture.md                         # the volume & namespace model
├── multi-bot-setup.md                      # running >1 bot
└── troubleshooting.md                      # the failures you'll actually hit
```

Each `.yaml.tmpl` uses `envsubst`-style placeholders (`${BOT_NAME}`,
`${WORKSPACE_SIZE}`, `${NODE_NAME}`, …). The `deploy-bot.sh` script renders
them into `manifests/generated/<bot>/` and `kubectl apply`s.

## Quick start

```bash
git clone https://github.com/MatheusHenriquePrates/claude-code-on-k3s
cd claude-code-on-k3s

# Render manifests for one bot (does not apply)
./examples/deploy-bot.sh demo-bot

# Inspect what got rendered
ls manifests/generated/demo-bot/
cat manifests/generated/demo-bot/30-deployment.yaml

# Apply when you're ready
./examples/deploy-bot.sh demo-bot --apply

# Create the per-bot Secret (you must fill in the values)
cp manifests/40-secret.example.yaml secret.demo-bot.yaml
$EDITOR secret.demo-bot.yaml          # set ANTHROPIC_API_KEY etc.
kubectl apply -f secret.demo-bot.yaml

# Watch the bot come up
kubectl -n claude-code-demo-bot get pods -w
```

Adding a second, third, fourth bot is the same three commands with a different name. Bots are independent — different namespace, different PV, different Secret, different ConfigMap.

## The "personality as code" pattern

Claude Code traditionally configures its instructions through files inside the working directory. That works for a single instance you operate by hand, but breaks down when you want:

- The personality to be versioned in git (not living in someone's home directory on the node)
- Multiple bots with different personalities sharing the same image
- Reverting a personality change to be `git revert` instead of "SSH to the node, find the workspace, open `system-prompt.txt`, paste yesterday's version"

The pattern this template enforces:

1. **SOUL.md + TOOLS.md live in a Kubernetes ConfigMap.** They are declared in `manifests/20-configmap-personality.yaml.tmpl`, which means they're in your git repo. Editing the personality is editing the file, then `kubectl apply`.
2. **The ConfigMap is mounted read-only at `/personality`.** The bot can read its own personality but cannot accidentally modify it.
3. **`boot.sh` rebuilds `system-prompt.txt` from `/personality/*.md` on every container start.** That file lives in the workspace (persistent), so the running CLI sees it — but it's *always* a derived artifact, never the source of truth.
4. **To change personality, edit the ConfigMap and restart the pod.** `kubectl -n <ns> rollout restart deploy/<bot>-claude-code` does it. `boot.sh` runs, rebuilds `system-prompt.txt`, and the bot loads with the new personality.

This is what makes `git revert` work end-to-end. Without step 3, the workspace's `system-prompt.txt` would drift from the ConfigMap content over time and you'd have no idea which version was actually running.

## The volume model

Each pod has four volume mounts with very different lifetimes:

| Mount | Type | Persists? | Why |
|---|---|---|---|
| `/home/claude/app/workspace` | PersistentVolume (Retain) | **Yes** | Bot's working memory: SOUL.md, TOOLS.md, system-prompt.txt, scratch files, anything the bot writes |
| `/personality` | ConfigMap (RO) | Versioned in git | Source of truth for personality; concatenated into workspace's system-prompt.txt on every boot |
| `/home/claude/.claude` | emptyDir | No | Claude Code CLI's local state. Disposable — re-created on every pod start. Keeps the workspace clean. |
| `/tmp` | emptyDir Memory | No | tmpfs. Prevents accidental writes from bloating the node's root partition. |

The PV uses `persistentVolumeReclaimPolicy: Retain`. A clumsy `kubectl delete ns` cannot wipe weeks of accumulated workspace data — you need an explicit `delete pv` + `rm` on the node.

See [docs/architecture.md](docs/architecture.md) for a diagram and the reasoning behind one-namespace-per-bot.

## Configuration knobs

`examples/deploy-bot.sh` exposes everything via env vars with sensible defaults:

| Env var | Default | What |
|---|---|---|
| `BOT_NAME` | *(required positional arg)* | Used in namespace, PV, PVC, Deployment, Secret names |
| `NODE_NAME` | `k3s-node-1` | Which node holds the local-path workspace |
| `HOST_WORKSPACE_PATH` | `/opt/claude-code-bots` | Parent directory on the node for all bots' workspaces |
| `WORKSPACE_SIZE` | `5Gi` | PV size — increase if the bot writes large files |
| `BOT_IMAGE` | `claude-code-bot:latest` | Your bot container image |
| `IMAGE_PULL_POLICY` | `IfNotPresent` | Set to `Never` for local-built images on the node |
| `MEMORY_LIMIT` | `4Gi` | Container memory limit |
| `CPU_LIMIT` | `1000m` | Container CPU limit |
| `LIVENESS_PROCESS_PATTERN` | `node.*bridge.js` | `pgrep -f` pattern for the liveness probe |

Override any of them before calling `deploy-bot.sh`:

```bash
WORKSPACE_SIZE=20Gi MEMORY_LIMIT=8Gi NODE_NAME=k3s-big-node \
  ./examples/deploy-bot.sh heavy-bot --apply
```

## Building the bot image

This template doesn't ship a Dockerfile because the bot image is your own — the wrappers, bridges, and personality entrypoints vary too much. What it *does* assume:

1. The image installs the [Claude Code](https://docs.claude.com/en/docs/claude-code) CLI as the user `claude`.
2. The user `claude` exists with a home directory at `/home/claude`.
3. The image's entrypoint or CMD invokes `entrypoint/boot.sh` from this repo (or your equivalent that rebuilds `system-prompt.txt`).
4. Your bot's actual main process (Telegram bridge, Slack bridge, scheduled task runner, etc.) is what `boot.sh` `exec`s to at the end. Override via `BOT_ENTRYPOINT_CMD` env var.

A minimal example:

```dockerfile
FROM node:20-bookworm

# Install Claude Code CLI as user "claude"
RUN useradd -m -s /bin/bash claude
USER claude
RUN npm install -g @anthropic/claude-code

# Bring in the entrypoint from this template
USER root
COPY entrypoint/ /entrypoint/
RUN chmod +x /entrypoint/*.sh

# Your bridge code goes here
COPY app/ /app/
ENV BOT_ENTRYPOINT_CMD="node /app/bridge.js"

USER claude
ENTRYPOINT ["/entrypoint/boot.sh"]
```

## Removing a bot

```bash
BOT=demo-bot

# Workload only (workspace stays — re-deploying the bot resumes its state):
kubectl delete ns claude-code-${BOT}

# Workload + workspace + on-disk data:
kubectl delete ns claude-code-${BOT}
kubectl delete pv cc-${BOT}-workspace
ssh <node> "sudo rm -rf /opt/claude-code-bots/${BOT}/workspace"
```

## What this is NOT

- **Not an operator.** There's no controller watching CRDs. Bots are static manifests applied by hand or by your CI. If you want declarative reconciliation, wrap this in Flux/ArgoCD or write a real operator.
- **Not a Helm chart.** The templating is `envsubst`, deliberately. Helm adds value when you have hundreds of bots; for tens, the friction of values.yaml outweighs the gain.
- **Not a way to scale one bot horizontally.** Claude Code maintains per-process state — two replicas with the same workspace will corrupt each other. The `replicas: 1` and `strategy: Recreate` are deliberate.
- **Not opinionated about your bridge.** Telegram, Slack, WhatsApp, scheduled cron, MCP server — the template is agnostic. The Deployment just runs `BOT_ENTRYPOINT_CMD` and probes for a process pattern.

## License

MIT. See [LICENSE](LICENSE).
