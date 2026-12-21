# @codeandcats/agent-resources

A collection of AI skills and Claude Code plugins.

## Prerequisites

- [Node.js](https://nodejs.org) (required by some skills for setup)
- [jq](https://jqlang.org) (required by some plugins; built into macOS 15 and later)

## Skills

### Markdown to PDF

Converts markdown files to PDF with syntax-highlighted code blocks and rendered Mermaid diagrams.

Installs `md-to-pdf` locally at a pinned version so the agent can permanently approve a single, known binary — rather than requiring broad permissions like `node <script>` that would allow arbitrary code execution.

```bash
npx skills add codeandcats/md-to-pdf
```

## Plugins

This repo is also a [Claude Code plugin marketplace](https://code.claude.com/docs/en/discover-plugins). Adding the marketplace installs nothing by itself: you pick just the plugins you want, and they only update when you choose to.

### Faster Tools

Nudges your agent to speed up slow commands it keeps re-running.

When the same slow command (a minute or more) runs again in a session, the agent gets a short note suggesting it speed that command up first: by running independent parts in parallel, waiting for a specific condition instead of sleeping, using timeouts sized to what it's waiting for, or narrowing what the command covers. Commands that run in the background are timed too. [More details](plugins/faster-tools/README.md).

```bash
claude plugin install faster-tools --marketplace codeandcats/agent-resources
```
