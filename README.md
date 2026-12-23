# sbx-kits

My personal [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) kits (schema v3).
Used together with [yasukei/sbx-workspace](https://github.com/yasukei/sbx-workspace).

## Kits

| Kit | Kind | Description |
|---|---|---|
| [`base`](base/) | mixin | Common setup for every sandbox |
| [`network`](network/) | mixin | Network access my projects need |
| [`claude-config`](claude-config/) | mixin | My Claude Code settings |
| [`codex-config`](codex-config/) | mixin | My Codex settings |
| [`agy-config`](agy-config/) | mixin | My Antigravity CLI (agy) settings |

## Develop

```sh
# Validate
sbx kit validate ./base

# Inspect the resolved kit
sbx kit inspect ./base                 # summary
sbx kit inspect ./base --format yaml   # full content

# Use in a new sandbox
sbx run claude --kit ./base --kit ./network --kit ./claude-config
sbx run codex --kit ./base --kit ./network --kit ./codex-config
sbx run docker.io/sbx/antigravity:latest --kit ./base --kit ./network --kit ./agy-config
```
