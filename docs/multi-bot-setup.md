# Running multiple bots

The template is designed to be applied once per bot, with `BOT_NAME` and a
handful of env vars varying between them. There is no "fleet operator" — bots
are independent and the surface is just `kubectl apply`.

## The per-bot pattern

For each bot, you need:

1. A name (`demo-bot`, `team-channel-bot`, `ops-helper`, …)
2. The personality (`SOUL.md` + `TOOLS.md`)
3. The secret (Anthropic API key, Telegram token, …)
4. A host directory for the workspace (will be created on first `kubectl apply`)

That's it. Everything else is templated.

## Deploying

```bash
# One-time per bot:
./examples/deploy-bot.sh demo-bot                    # renders only (review)
./examples/deploy-bot.sh demo-bot --apply            # renders + applies

# Per-bot secret (not auto-generated — you fill the values manually):
cp manifests/40-secret.example.yaml secret.demo-bot.yaml
$EDITOR secret.demo-bot.yaml
kubectl apply -f secret.demo-bot.yaml
```

The render step writes to `manifests/generated/<bot-name>/`, so you can
diff between bots or between revisions of the same bot.

## Customizing one bot

Most knobs are env vars in `examples/deploy-bot.sh`:

```bash
WORKSPACE_SIZE=10Gi \
MEMORY_LIMIT=8Gi \
NODE_NAME=k3s-node-3 \
./examples/deploy-bot.sh power-hungry-bot --apply
```

To customize beyond what env vars cover, render first and edit the YAML in
`manifests/generated/<bot-name>/` before applying. The next render will
overwrite, so make those edits part of a wrapper script you own.

## Customizing the personality

Each bot's `SOUL.md` and `TOOLS.md` live in the ConfigMap rendered from
`manifests/20-configmap-personality.yaml.tmpl`. The template includes
placeholder content. To set real personality content:

1. Edit `manifests/20-configmap-personality.yaml.tmpl` to inline your text,
   OR
2. After `deploy-bot.sh demo-bot`, replace the ConfigMap with a one-off:
   ```bash
   kubectl -n claude-code-demo-bot create configmap personality \
     --from-file=SOUL.md=./personalities/demo-bot/SOUL.md \
     --from-file=TOOLS.md=./personalities/demo-bot/TOOLS.md \
     --dry-run=client -o yaml | kubectl apply -f -
   kubectl -n claude-code-demo-bot rollout restart deploy/demo-bot-claude-code
   ```

The rollout restart is what makes `boot.sh` rebuild the workspace's
`system-prompt.txt` from the new ConfigMap content.

## Inspecting a bot

```bash
NS=claude-code-demo-bot
DEP=demo-bot-claude-code

# Where is the pod?
kubectl -n "$NS" get pods -o wide

# Is the bridge process actually alive?
kubectl -n "$NS" exec -it deploy/"$DEP" -- ps -ef | grep -v grep | grep node

# Logs
kubectl -n "$NS" logs -f deploy/"$DEP"

# What did boot.sh assemble for the system prompt?
kubectl -n "$NS" exec -it deploy/"$DEP" -- cat /home/claude/app/workspace/system-prompt.txt | head -50

# Workspace contents
kubectl -n "$NS" exec -it deploy/"$DEP" -- ls -lah /home/claude/app/workspace

# Restart (e.g. after changing the ConfigMap)
kubectl -n "$NS" rollout restart deploy/"$DEP"
```

## Removing a bot

```bash
BOT=demo-bot

# Delete the workload but keep the workspace
kubectl delete ns claude-code-${BOT}
# (PV stays because reclaimPolicy: Retain — re-deploying recreates the PVC and re-binds)

# Or wipe everything including the workspace
kubectl delete ns claude-code-${BOT}
kubectl delete pv cc-${BOT}-workspace
sudo rm -rf ${HOST_WORKSPACE_PATH}/${BOT}/workspace
```

The `Retain` reclaim policy on the workspace PV is deliberate: a clumsy
`kubectl delete ns` shouldn't be able to wipe weeks of accumulated bot
memory. You need an explicit `delete pv` + `rm` to actually lose data.
