---
name: cormac-browser
description: Control Cormac's in-app browser cards. Use when the user asks to open a website in Cormac, use cormac-browser, browse with Cormac, inspect a webpage, click/type/scroll in a browser card, or close a browser card.
allowed-tools: Bash(cormac-browser *)
---

# Cormac Browser

`cormac-browser` is a shell command available in Cormac-launched terminal sessions. It is not a native Claude tool. Use the Bash tool to run it.

Before the first use in a session, check that it is available:

```bash
command -v cormac-browser
```

If it is missing, tell the user to open a new Cormac terminal or coding-agent card so the Cormac environment is refreshed.

## Common Commands

```bash
cormac-browser open https://slashdot.org
cormac-browser close
cormac-browser list
cormac-browser state
cormac-browser navigate https://example.com
cormac-browser search "query"
cormac-browser click 3
cormac-browser input 5 "text"
cormac-browser scroll down
cormac-browser find_text "text"
cormac-browser evaluate "document.title"
cormac-browser screenshot /tmp/cormac-browser.png
```

The command prints JSON. Inspect `ok`, `error`, and `result`. Report failures plainly instead of claiming the command is not a tool.
