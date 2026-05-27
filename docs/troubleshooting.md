# Troubleshooting

## Pod stuck in `Pending`

```bash
kubectl -n claude-code-<bot> describe pod <pod>
```

Common reasons:

| Event | Cause | Fix |
|---|---|---|
| `0/1 nodes available: 1 node(s) didn't match Pod's node affinity` | The PV's `nodeAffinity` requires a hostname that doesn't exist in the cluster | Set `NODE_NAME=<actual-hostname>` and re-deploy |
| `0/1 nodes available: 1 Insufficient memory` | The node doesn't have `MEMORY_LIMIT` free | Lower the limit or schedule on a bigger node |
| `pod has unbound immediate PersistentVolumeClaims` | The PV path doesn't exist on the host yet | `ssh <node>; mkdir -p <HOST_WORKSPACE_PATH>/<bot>/workspace` |

## Pod is `Running` but the bot is silent

The bot is responsible for connecting outbound (to Telegram, the LLM
endpoint, etc.). If it's silent:

```bash
# Is the bridge process even up?
kubectl -n claude-code-<bot> exec -it deploy/<bot>-claude-code -- ps -ef

# Is the personality file there?
kubectl -n claude-code-<bot> exec -it deploy/<bot>-claude-code -- ls -la /personality

# Did boot.sh assemble a system prompt?
kubectl -n claude-code-<bot> exec -it deploy/<bot>-claude-code -- cat /home/claude/app/workspace/system-prompt.txt | head -20

# Logs from the bot's main process
kubectl -n claude-code-<bot> logs -f deploy/<bot>-claude-code
```

If `system-prompt.txt` is empty, the ConfigMap probably wasn't applied or
the bot image's `boot.sh` isn't running. Either rebuild the image with
this template's `entrypoint/boot.sh` or override `BOT_ENTRYPOINT_CMD`
to invoke the entrypoint explicitly.

## Pod restarts repeatedly (CrashLoopBackOff)

```bash
kubectl -n claude-code-<bot> logs deploy/<bot>-claude-code --previous
```

Top three causes in practice:

1. **Missing env var.** The bot is reading `ANTHROPIC_API_KEY` (or whatever)
   and it isn't set in the Secret. Check `kubectl -n claude-code-<bot> get secret <bot>-env -o yaml | grep -v '\[a-z]'` for what's actually present.
2. **OOMKilled.** The bot was bigger than `MEMORY_LIMIT`. Look for
   `lastState.terminated.reason: OOMKilled` in `kubectl describe pod`.
   Raise the limit or look at why one session blew up so much memory.
3. **Liveness probe failing.** The `pgrep` in the deployment looks for a
   process pattern (`node.*bridge.js` by default). If your image uses a
   different entrypoint, override `LIVENESS_PROCESS_PATTERN` and redeploy.

## Workspace doesn't persist across restarts

This usually means the PV bound to the wrong host path or the host path
is on a non-persistent filesystem (e.g. tmpfs, overlay).

```bash
# Where does the PV say the data lives?
kubectl get pv cc-<bot>-workspace -o jsonpath='{.spec.local.path}'

# Does that path actually exist on the right node?
kubectl get pv cc-<bot>-workspace -o jsonpath='{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]}'

# SSH to that node and verify it's on a real disk:
df /opt/claude-code-bots/<bot>/workspace
```

## Two pods stuck because the workspace is RWO

Symptoms: a new ReplicaSet is `Pending` because it cannot mount the PVC,
while the old one is still `Running` or `Terminating`.

This is what the `Recreate` strategy is supposed to prevent. If you see it,
something forced a RollingUpdate (e.g. a manual `kubectl rollout` with
`--strategy=RollingUpdate`, or a Helm chart that overrides it). Force the
old pod to release:

```bash
kubectl -n claude-code-<bot> delete pod <old-pod> --grace-period=10
```

Then re-verify `kubectl get deploy <bot>-claude-code -o yaml | grep -A2 strategy:` says `Recreate`.

## I want to peek at the conversation state from outside the pod

Workspace volumes are local-path mounts. If you're on the node:

```bash
sudo ls -la /opt/claude-code-bots/<bot>/workspace
sudo cat /opt/claude-code-bots/<bot>/workspace/system-prompt.txt
```

If you're not on the node, `kubectl cp` works:

```bash
kubectl -n claude-code-<bot> cp deploy/<bot>-claude-code:/home/claude/app/workspace ./local-workspace-snapshot
```

Treat workspace contents as if they were the bot's diary — anything
sensitive the bot was told ends up there.
