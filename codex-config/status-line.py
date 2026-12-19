"""A Codex statusline provider using newline-delimited MCP over stdio."""

import json
import math
import os
from pathlib import Path
import pwd
import sys
import time


# Catppuccin Mocha palette
TEAL = "#94e2d5"      # Session name
SKY = "#89dceb"       # Model
MAUVE = "#cba6f7"     # Reasoning effort
PEACH = "#fab387"     # User@host
BLUE = "#89b4fa"      # Directory
YELLOW = "#f9e2af"    # Context and cache time
GREEN = "#a6e3a1"     # Five-hour limit
RED = "#f38ba8"       # Weekly limit
OVERLAY0 = "#6c7086"  # Separators and expired cache

PET_PADDING = 14  # Reserve terminal columns for the Codex pet.
CACHE_TTL_SECONDS = 30 * 60  # Estimated prompt cache lifetime

URI = "ui://sbx-status/footer"
TOOL = {
    "name": "statusline",
    "title": "Sandbox status line",
    "description": "Show the current model and agent state in the Codex footer.",
    "inputSchema": {"type": "object", "properties": {}},
    "_meta": {
        "openai/ui": {"entrypoints": [{"type": "statusline", "resourceUri": URI}]}
    },
}


USER = pwd.getpwuid(os.geteuid()).pw_name
HOST = os.uname().nodename.split(".")[0]


def text(value, color):
    return {"type": "text", "props": {"color": color}, "children": [value]}


# Codex supplies no cache expiry. Track input usage changes per thread in memory.
cache_activity = {}


def cache_minutes(thread):
    key = thread.get("id")
    usage = thread.get("usage", {})
    count = usage.get("total", {}).get("total_input_tokens")
    if count is None:
        count = usage.get("context", {}).get("used_tokens")
        key = (key, "context") if key else None
    if not key or count is None:
        return None

    now = time.monotonic()
    previous, updated = cache_activity.get(key, (count, None))
    if count > previous:
        updated = now
    elif count < previous:
        updated = None
    cache_activity[key] = (count, updated)
    if updated is None:
        return None
    return max(0, math.ceil((updated + CACHE_TTL_SECONDS - now) / 60))


def render(state):
    thread = state.get("thread", {})
    fields = []
    name = thread.get("name")

    model = thread.get("model", {})
    fields.append(text(model.get("display_name") or "Codex", SKY))
    if effort := model.get("reasoning_level"):
        fields.append(text(effort, MAUVE))

    cwd = thread.get("workspace", {}).get("cwd")
    if cwd:
        path = Path(cwd)
        fields.append({
            "type": "text",
            "children": [text(f"{USER}@{HOST}", PEACH), text(":", OVERLAY0), text(path.name or cwd, BLUE)],
        })

    minutes = cache_minutes(thread)
    used = thread.get("usage", {}).get("context", {}).get("used_percentage")
    if used is not None:
        ctx = text(f"ctx:{used:.0f}%", YELLOW)
        if minutes is not None:
            label = text("0m", OVERLAY0) if minutes == 0 else f"{minutes}m"
            ctx["children"].extend([" (", label, ")"])
        fields.append(ctx)

    limits = state.get("account", {}).get("rate_limits", [])
    quota = next((item for item in limits if item["limit_id"] == "codex"), {})
    for key, label, color in (("primary_limit", "5h", GREEN), ("secondary_limit", "7d", RED)):
        if window := quota.get(key):
            value = f"{label}:{window['used_percent']:.0f}%"
            if key == "primary_limit" and window.get("resets_at") is not None:
                seconds = max(0, int(window["resets_at"]) - int(time.time()))
                hours, minutes = divmod(seconds // 60, 60)
                value += f" (reset in {hours}h{minutes:02d}m)"
            fields.append(text(value, color))

    children = []
    for field in fields:
        if children:
            children.append(text(" | ", OVERLAY0))
        children.append(field)
    children.append(" " * PET_PADDING)
    right = {"type": "text", "props": {"preserveWhitespace": True}, "children": children}
    return {
        "type": "row",
        "props": {"gap": 2, "justify": "between" if name else "end"},
        "children": [text(name, TEAL), right] if name else [right],
    }


def respond(method, params):
    if method == "initialize":
        return {
            "protocolVersion": "2025-06-18",
            "capabilities": {"tools": {}, "resources": {}},
            "serverInfo": {"name": "sbx-status", "version": "1.0"},
        }
    if method == "ping":
        return {}
    if method == "tools/list":
        return {"tools": [TOOL]}
    if method == "tools/call":
        if params.get("name") != TOOL["name"]:
            raise ValueError("Unknown tool name")
        return {
            "content": [{"type": "text", "text": f"The statusline resource is {URI}."}]
        }
    if method == "resources/list":
        return {
            "resources": [
                {"name": "footer", "uri": URI, "mimeType": "application/json"}
            ]
        }
    if method == "resources/templates/list":
        return {"resourceTemplates": []}
    if method == "resources/read":
        if params.get("uri") != URI:
            raise ValueError("Unknown resource URI")
        state = params.get("_meta", {}).get("com.openai/codex-statusline-state", {})
        return {
            "contents": [
                {
                    "uri": URI,
                    "mimeType": "application/json",
                    "text": json.dumps(render(state), ensure_ascii=False),
                }
            ]
        }
    raise KeyError(method)


def main():
    for line in sys.stdin.buffer:
        reply = {"jsonrpc": "2.0", "id": None}
        try:
            request = json.loads(line)
            if not isinstance(request, dict) or not isinstance(
                request.get("method"), str
            ):
                reply["error"] = {"code": -32600, "message": "Invalid request"}
            elif "id" not in request:
                continue
            else:
                reply["id"] = request["id"]
                reply["result"] = respond(request["method"], request.get("params", {}))
        except json.JSONDecodeError:
            reply["error"] = {"code": -32700, "message": "Parse error"}
        except KeyError:
            reply["error"] = {"code": -32601, "message": "Method not found"}
        except (TypeError, ValueError, AttributeError):
            reply["error"] = {"code": -32602, "message": "Invalid parameters"}
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    main()
