# Faster Tools

A Claude Code plugin that nudges your agent to speed up slow commands it keeps re-running.

Agents often build a script or test run that works, then re-run it again and again without noticing it takes minutes each time. Faster Tools notices for it.

## How it works

- **At the start of each session**, it tells the agent the rule: if a command you'll run again is slow, speed it up before re-running it.
- **After each shell command**, it records how long the command took. Commands that run in the background are timed from start to finish too.
- **When a slow command repeats**, the agent gets a short note, clearly marked as coming from this plugin, suggesting ways to make it faster:
  - run independent parts in parallel
  - wait for a specific condition instead of sleeping a fixed time
  - use timeouts sized to what it's actually waiting for
  - narrow what the command covers

It only speaks up on a command's 2nd slow run, then its 4th, 8th and so on, so something that's necessarily slow (a full build, say) doesn't nag. The agent is told it's fine to say so in a line and carry on.

Re-runs of the same command are matched by name, ignoring things like pipes, redirects, environment variables and flags, so `cd app && node test.mjs 2>&1 | grep FAIL` and `node test.mjs` count as the same command.

It never blocks or changes a command, and it never touches permissions. It only adds notes to the agent's context.

## Install

```bash
claude plugin install faster-tools --marketplace codeandcats/agent-resources
```

Or, inside Claude Code:

```
/plugin marketplace add codeandcats/agent-resources
/plugin install faster-tools@agent-resources
```

It needs [jq](https://jqlang.org), which is built into macOS 15 and later. Without it, the plugin says so once at the start of a session and otherwise does nothing.

Updates arrive when you update the marketplace (`/plugin`, then the Marketplaces tab), or automatically if you turn on auto-update for it there.

## Settings

| Environment variable | Default | What it does |
| --- | --- | --- |
| `FASTER_TOOLS_THRESHOLD` | `60` | How many seconds a command must take to count as slow. |

To have a command that's known to be slow left alone, add the comment `# slow-ok` to it.

## What it stores

A small log of slow commands for each session, kept in the plugin's data folder and deleted when the session ends (or after two days, if a session ends without cleaning up). Nothing leaves your machine.
