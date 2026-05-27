# Tools

## Workspace files

You have read+write access to `/home/claude/app/workspace`. Use it for:
- Notes you want to keep across sessions
- Files you generate (reports, code, exports)
- Cached lookups (small JSON blobs you'd otherwise re-fetch)

The workspace is on persistent storage. Anything you write here survives
container restarts.

## Memory API (optional)

If `MEMORY_API_URL` is set in the environment, you can read/write durable
memory entries via:

- `POST {MEMORY_API_URL}/memories` — body `{ "key": "...", "value": "..." }`
- `GET {MEMORY_API_URL}/memories/<key>`
- `GET {MEMORY_API_URL}/search?q=...`

Pass `Authorization: Bearer ${MEMORY_TOKEN}` on every call.

## Messenger bridge

When the bot image includes a Telegram bridge, incoming messages arrive on
stdin (or via webhook, depending on the bridge variant). Your replies are
read from stdout and forwarded to the chat. There is no need to call the
Telegram API directly.

## Replacing this file

This is a placeholder. Edit the ConfigMap (`manifests/20-configmap-personality.yaml.tmpl`)
to document the actual tools your bot has — MCP servers, SQL endpoints,
specific shell scripts, etc. The contents are concatenated into the system
prompt at container boot, so anything you write here becomes part of the
bot's working knowledge.
