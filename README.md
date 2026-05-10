# huelaude

Drive a Philips Hue lamp from [Claude Code](https://claude.com/claude-code) lifecycle hooks, so the light on your desk reflects what Claude is doing: dim blue while it's working, green when it's idle, red when it's waiting on you.

## How it works

Claude Code fires hooks at points in its lifecycle (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `Stop`, `Notification`, `SessionEnd`). Each hook runs `hue.sh set <state>`, which translates the state into a color + brightness from `hue.colors` and PUTs it to the Hue Bridge's CLIP v2 API.

```
Claude Code hook ──► hue.sh set working ──► HTTPS PUT ──► Hue Bridge ──► lamp
                          │
                          └── color/brightness from hue.colors
```

## Files

| File | Purpose |
| --- | --- |
| `hue.sh` | CLI: discover bridges, pair, list lights, set states. |
| `hue.env` | Bridge IP, application key, light IDs. **Not checked in.** |
| `hue.env.example` | Template for `hue.env`. |
| `hue.colors` | 16-color palette and state→color mappings. Edit to recolor. |
| `settings.snippet.json` | Hook block to paste into Claude Code's `settings.json`. |

## Setup

### 1. Find your bridge

```sh
./hue.sh discover
```

Prints the bridge's local IP. If it finds nothing, check the bridge is on the same network and try `https://discovery.meethue.com/` in a browser.

### 2. Pair (one-time)

Press the round link button on top of the bridge, then within 30 seconds:

```sh
./hue.sh pair <bridge-ip>
```

Copy the returned `username` value into `HUE_APP_KEY` in `hue.env`.

### 3. List your lights

```sh
./hue.sh lights
```

Prints `<v2-id>\t<name>` for each light. Pick the ones you want to control and put their IDs (comma-separated) into `HUE_LIGHT_IDS` in `hue.env`.

Your `hue.env` should now look like:

```sh
HUE_BRIDGE_IP=192.168.1.50
HUE_APP_KEY=abc123...
HUE_LIGHT_IDS=27c63af3-...,4d8e9f01-...
```

### 4. Test it

```sh
./hue.sh set working    # dim blue
./hue.sh set idle       # green
./hue.sh set attention  # red
./hue.sh set off        # off
```

### 5. Wire up Claude Code

Merge `settings.snippet.json` into one of:

- `~/.claude/settings.json` — user-level, fires for **every** project.
- `<project>/.claude/settings.json` — project-level, committed, only fires inside that project (and shared with teammates).
- `<project>/.claude/settings.local.json` — project-level, gitignored, only fires inside that project (just you).

Hooks from all three merge when you're inside a project, so a project-scoped hook only runs while Claude Code is working in that directory. Pick project scope if you only want the lamp reacting to one repo.

The snippet uses bare `hue.sh` for readability — replace it with the absolute path to your clone (e.g. `/home/you/huelaude/hue.sh`) before pasting, since hooks don't run from this directory.

The default mapping:

| Hook | State | What it means |
| --- | --- | --- |
| `SessionStart` | idle | Claude is ready. |
| `UserPromptSubmit` | working | You sent a prompt. |
| `PreToolUse` | working | Claude is about to call a tool — covers resuming after a permission prompt or `AskUserQuestion` answer, which don't fire `UserPromptSubmit`. |
| `Stop` | attention | Claude finished its turn — your move. |
| `Notification` | attention | Claude needs you (e.g. permission prompt). |
| `SessionEnd` | off | Session over. |

The default mapping treats both end-of-turn and permission prompts as "attention", so red always means *act now*. If you'd rather distinguish them, remap `Stop` to `idle` (green) and reserve red for permission-blocking notifications. The `PreToolUse → working` mapping causes a brief green flash between every tool call, including during permission prompts (red → green → red); drop it if you find that distracting, at the cost of the lamp staying red after you answer an `AskUserQuestion`.

## Customizing colors

Edit `hue.colors`. It defines two things:

**The palette** — 16 named colors as CIE 1931 xy chromaticity:

```sh
COLOR_RED="0.6750 0.3220"
COLOR_ORANGE="0.6109 0.3750"
# ...AMBER, YELLOW, LIME, GREEN, EMERALD, CYAN, SKY, BLUE,
#    INDIGO, PURPLE, MAGENTA, PINK, WHITE, WARM_WHITE
```

**State → color + brightness (0–100):**

```sh
STATE_WORKING="BLUE 15"
STATE_IDLE="GREEN 60"
STATE_ATTENTION="RED 90"
STATE_ON="WHITE 80"
```

To remap a state, change one line: `STATE_WORKING="PURPLE 20"`. To add a new color, add a `COLOR_FOO="x y"` line and reference it. To add a new state, add `STATE_BAR="..."` and call `hue.sh set bar` from a hook.

`off` is hard-coded (it just turns the light off and ignores color).

## Configuration via environment

Anything you can put in `hue.env` can be set in the environment instead. Useful overrides:

- `HUE_CONFIG=/path/to/other.env` — use a different env file.
- `HUE_COLORS=/path/to/other.colors` — use a different palette file.

## Troubleshooting

- **`$HUE_BRIDGE_IP not set`** — populate `hue.env`, or export the variables.
- **Light doesn't change** — verify the IDs from `hue.sh lights` match `HUE_LIGHT_IDS`. The v2 API uses UUID-style IDs, not the small integers from the v1 API.
- **Color looks wrong** — Hue lamps clamp xy values to their gamut; pastel-ish colors may shift. Adjust the xy values in `hue.colors`.
- **Hook fires but nothing happens** — run the same command manually (`./hue.sh set working`) to see the error. Hooks swallow stderr by default.

## License

[MIT](LICENSE) — free to use in open or closed-source projects; please retain the copyright notice.
