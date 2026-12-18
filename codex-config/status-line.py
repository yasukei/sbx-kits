"""A Codex statusline provider using newline-delimited MCP over stdio."""

import json
import os
from pathlib import Path
import pwd
import sys
import time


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


def render(state):
    thread = state.get("thread", {})
    fields = []
    if name := thread.get("name"):
        fields.append(text(name, "#94e2d5"))

    model = thread.get("model", {})
    fields.append(text(model.get("display_name") or "Codex", "#89dceb"))
    if effort := model.get("reasoning_level"):
        fields.append(text(effort, "#cba6f7"))

    cwd = thread.get("workspace", {}).get("cwd")
    if cwd:
        path = Path(cwd)
        fields.append({
            "type": "text",
            "children": [text(f"{USER}@{HOST}", "#fab387"), text(":", "#6c7086"), text(path.name or cwd, "#89b4fa")],
        })

    used = thread.get("usage", {}).get("context", {}).get("used_percentage")
    if used is not None:
        fields.append(text(f"ctx:{used:.0f}%", "#f9e2af"))

    limits = state.get("account", {}).get("rate_limits", [])
    quota = next((item for item in limits if item["limit_id"] == "codex"), {})
    for key, label, color in (("primary_limit", "5h", "#a6e3a1"), ("secondary_limit", "7d", "#f38ba8")):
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
            children.append(text(" | ", "#6c7086"))
        children.append(field)
    return {"type": "text", "children": children}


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
