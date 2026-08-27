# Sources Manifest — Routing Context to Relevant Information

When priest invokes lurker for context gathering, priest first routes the task to relevant sources. This prevents unnecessary API calls and keeps context focused.

## What is a source?

A **source** is any place lurker can gather information:
- `git` — a repository's commit history and files
- `prior-art` — earlier runs' findings (priest's own corpus)
- `slack` — Slack workspace messages
- `jira` — Jira tickets and boards
- `asana` — Asana tasks and projects
- `notion` — Notion databases and pages
- `file` — local files in the repo

Each source has:
- **id** — unique name (`main-repo`, `feedback-issues`, etc.)
- **type** — what kind of source it is
- **scope** — `local` (no auth needed) or `external` (requires config)
- **profile** — which account/workspace scope it belongs to
- **keywords** — words that trigger this source in routing

## How routing works

Priest routes tasks to sources using patterns in `.claude/sources-manifest.json`:

```json
{
  "routing": {
    "patterns": [
      {
        "match": "(?i)(crusher|workflow|plugin)",
        "sources": ["main-repo", "crusher-plugin"],
        "reason": "Task involves crusher plugin"
      }
    ],
    "fallback": ["main-repo"]
  }
}
```

When you run `/priest <task>`:
1. Priest calls `bin/priest-route-sources "<task>"`
2. Routes to first matching pattern (regex search, case-insensitive)
3. If no match, uses `fallback` sources
4. Invokes lurker with those sources

Routing is **deterministic** — same task always gets the same sources.

## Setting up your sources

### Step 1: Add available sources

Edit `.claude/sources-manifest.json` under `sources`:

```json
{
  "sources": [
    {
      "id": "main-repo",
      "type": "git",
      "scope": "local",
      "description": "The priest repository",
      "profile": "local"
    },
    {
      "id": "jira-backlog",
      "type": "jira",
      "scope": "external",
      "description": "Jira board for feature backlog",
      "workspace": "acme-jira",
      "profile": "acme"
    }
  ]
}
```

Required fields:
- `id` — must be unique, lowercase letters/dashes only
- `type` — one of: git, prior-art, slack, jira, asana, notion, file
- `scope` — `local` or `external`
- `description` — what this source contains
- `profile` — which authentication scope this belongs to

Optional:
- `workspace` — for external sources, the workspace/project name
- `keywords` — words that hint this source is relevant (for routing)

### Step 2: Add routing patterns

Patterns match against the task description. First match wins.

```json
{
  "routing": {
    "patterns": [
      {
        "match": "(?i)(design|architecture)",
        "sources": ["main-repo", "product-docs"],
        "reason": "Architecture questions need design docs"
      }
    ],
    "fallback": ["main-repo"]
  }
}
```

- `match` — regex pattern (case-insensitive with `(?i)`)
- `sources` — array of source IDs to query
- `reason` — why this routing was chosen (for debugging)

Patterns are matched in order; first to match is used.

### Step 3: Ensure profiles are configured

Each source belongs to a `profile`. Profiles are in `~/.claude/priest/profiles/`:

```bash
mkdir -p ~/.claude/priest/profiles
```

Create `~/.claude/priest/profiles/acme.json`:

```json
{
  "profile": "acme",
  "sources": [
    {"id": "jira-backlog", "kind": "jira", "workspace": "acme-jira"},
    {"id": "team-slack", "kind": "slack", "workspace": "acme-slack"}
  ]
}
```

Verify with:

```bash
bin/priest-context --profiles
```

## Testing your routing

Test the routing without invoking lurker:

```bash
# JSON output
bin/priest-route-sources "Fix bug in workflow" --json

# Human-readable
bin/priest-route-sources "Improve architectural design"
```

This shows which sources would be queried for that task.

## Troubleshooting

### All tasks route to fallback
- Your patterns may be too specific (regex syntax issues)
- Use `bin/priest-route-sources` to debug
- Check that patterns don't have typos

### "No profile configured" error
- Create `~/.claude/priest/profiles/<name>.json`
- Ensure the profile name matches a source's `profile` field
- Run `bin/priest-context --profiles` to verify

### External sources unreachable
- Profile configured, but auth token missing
- lurker will report `unconfigured` or `denied`
- This is not a routing problem — it's an auth configuration issue

## What lurker does with routing

Lurker receives the routed sources from priest but **always fetches fresh data**.

It never:
- Caches data from previous runs
- Skips sources in the profile just because they weren't routed
- Makes assumptions about what data matters

It always:
- Reads the latest state from each source in the profile
- Reports which sources were queried and what they returned
- Carries full provenance — where every claim came from

Routing is an optimization, not a correctness mechanism.
