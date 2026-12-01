# Session-wide UI tokens (`config.ui`)

`config.ui` is a small, session-wide colour vocabulary served by
`theos-sessiond`. Components read it through sessiond and apply only the tokens
they support. It is not a theme engine and it has no settings file of its own.

Use this guide to change the accent and foreground colours of the launcher, top
bar, and keyboard-layout OSD from one place, to override one component without
changing the others, and to diagnose a token that appears to be ignored.

The normative schema is
[`sessiond/schemas/config.ui.json`](../sessiond/schemas/config.ui.json). The
component contracts are in
[`docs/design/config-contracts.md`](design/config-contracts.md).

## 1. Token reference

All five tokens are optional strings. The schema default is the empty string,
which means “not set”; the consuming component then uses its own default.

| Token | Launcher | Top bar | OSD | Effect when set |
| --- | --- | --- | --- | --- |
| `accent` | `appearance.accent-color` | `style.accent` | `colors.primary` | Selection, focus, and highlight colour |
| `foreground` | `appearance.foreground-color` | `style.foreground` | `colors.foreground` | Normal text and icon colour |
| `muted` | — | — | `colors.secondary` | Secondary OSD text (the full layout name) |
| `background` | — | — | `colors.background` | OSD panel fill |
| `border` | — | — | `colors.border` | OSD one-pixel border |

What the consumers display:

- **Launcher** — `accent` is used for the selected application tile, focus
  rings, navigation highlights, and view headings. `foreground` is used for
  ordinary labels, icons, and inactive navigation.
- **Top bar** — `accent` colours the focused workspace marker, active workspace
  labels, and the fallback application glyph. `foreground` colours module text
  and icons.
- **OSD** — `accent` becomes the icon disc, ring, and built-in keyboard keys;
  `foreground` is the layout acronym; `muted` is the full layout name;
  `background` is the panel; `border` is the outline.

Defaults used when a token is unset:

| Component | Default when the token is empty |
| --- | --- |
| Launcher | accent `#7fc8ff`, foreground `#cccccc` |
| Top bar | accent `#d0d0d0`, foreground `#cccccc` |
| OSD | primary `#89B4FA`, foreground `#E6E8EF`, secondary `#A6ADC8`, background `#20232B`, border `#313543` |

The launcher’s panel background, corner radius, and border width still come from
`config.launcher`; the top bar’s bar background, tooltip colours, typography,
and module options still come from `config.quickshell_topbar`. `config.ui`
supplies only the tokens in the table above; each component consumes the subset
it documents.

## 2. Changing tokens

Read the effective value:

```sh
theosctl get config.ui.accent
# "" when unset

theosctl get config.ui.accent --json
# {"command":"get","path":"config.ui.accent","revision":17,"value":"#55ff55"}
```

Set a token and wait for it to reach disk:

```sh
theosctl set config.ui.accent string:#a6e3a1 --wait-durable
theosctl set config.ui.foreground string:#e6e8ef --wait-durable
```

`string:` is optional for bare text, but use it in scripts so a value that looks
like a number or a boolean is still stored as a string.

Remove the override so the token becomes unset again:

```sh
theosctl reset config.ui.accent --wait-durable
```

Watch changes from another terminal:

```sh
theosctl watch config.ui --json
```

`theosctl set` writes the daemon-owned override layer; it does not edit
`~/.config/theos/config.yaml`. The layers and revision rules are described in
[`sessiond/docs/cli.md`](../sessiond/docs/cli.md) and
[`sessiond/docs/dbus-daemon-guide.md`](../sessiond/docs/dbus-daemon-guide.md).

## 3. When a change becomes visible

| Component | Update path | Horizon |
| --- | --- | --- |
| Launcher | `config.ui` bridge (`theosctl watch` + `GetSnapshot`) | Immediate; no restart |
| Top bar | `config.ui` bridge (`theosctl watch` + `GetSnapshot`) | Immediate; no restart |
| OSD | One `GetSnapshot` when a process becomes the OSD server | Next OSD notification |

The two Quickshell components run a live bridge, so `theosctl set` repaints a
visible launcher or top bar without restarting Quickshell. The OSD is
transient: it reads tokens once per server start, then exits after the
notification fades. Changing a token does **not** repaint an overlay that is
already on screen; trigger the OSD again and the next server reads the new
value. No long-lived daemon needs to be restarted in either case.

Trigger the OSD directly:

```sh
~/.local/bin/osd keyboard-layout US "English (United States)"
```

Or use the Niri keybind (`Alt+Space` in the shipped configuration), which runs
the layout helper.

## 4. Resolution and precedence

Each component resolves a colour independently:

```text
distinct component-local value  >  config.ui token  >  component default
```

“Component-local value” means the component’s own configuration namespace, not
a second copy of `config.ui`:

- Launcher: `config.launcher.accent_color` / `config.launcher.foreground_color`
- Top bar: `config.quickshell_topbar.accent` / `config.quickshell_topbar.foreground`
- OSD: `colors.primary`, `colors.foreground`, `colors.secondary`,
  `colors.background`, `colors.border` in the OSD YAML file

Two inheritance rules exist because sessiond materialises schema defaults in
every snapshot, and because the shipped OSD example spells out its defaults:

- **Launcher and top bar:** an app-namespace value equal to that app’s built-in
  default is treated as “inherit”. A distinct value wins over the global token.
  For example, setting `config.quickshell_topbar.accent` to `#ff5555` wins, but
  setting it to its own default `#d0d0d0` falls back to `config.ui.accent`.
- **OSD:** a local `colors.*` value equal to the built-in default is treated as
  unset. To give the OSD a colour that differs from the global token, use a
  value that is not its default (for example `#ffffff` for `colors.primary`).

Additional rules:

- The OSD ignores a `ui:` block in its YAML file. Session-wide tokens have
  exactly one source: sessiond.
- The launcher and top bar use global tokens only in `sessiond` mode. In
  `manual` mode their local file is the only source, and no `config.ui` bridge
  is started. The selector is `configuration.source` in the component’s
  `config.yaml`.
- If sessiond is unavailable, a client keeps its last known-good snapshot or
  uses built-in defaults; it never promotes manual values in `sessiond` mode.
  The OSD falls back to local colours and defaults after a bounded 500 ms read.

## 5. Recipes

### Change the accent everywhere

```sh
theosctl set config.ui.accent string:#55ff55 --wait-durable
```

The launcher and top bar repaint immediately. Trigger the OSD to see the new
colour there.

### Keep one top-bar accent while the rest follows the session

```sh
theosctl set config.ui.accent string:#55ff55 --wait-durable
theosctl set config.quickshell_topbar.accent string:#ff5555 --wait-durable
```

The launcher and OSD use `#55ff55`; the top bar uses `#ff5555`. Removing the
top-bar override restores inheritance:

```sh
theosctl reset config.quickshell_topbar.accent --wait-durable
```

The same pattern works for the launcher with
`config.launcher.accent_color`.

### Give only the OSD a distinct icon colour

Edit `~/.config/osd/config.yaml`:

```yaml
colors:
  primary: "#ffffff"
```

A value equal to the OSD default (`#89B4FA`) would be treated as unset, so pick
a different colour. Other OSD colours continue to follow their tokens.

### Change foreground text everywhere

```sh
theosctl set config.ui.foreground string:#e6e8ef --wait-durable
```

The OSD also uses `muted` for its secondary line; set that separately if the
full layout name needs to match:

```sh
theosctl set config.ui.muted string:#a6adc8 --wait-durable
```

### Restore the shipped look

```sh
for token in accent foreground muted background border; do
    theosctl reset "config.ui.$token" --wait-durable
done
```

Then trigger the OSD once so its next server reads the unset tokens.

## 6. Accepted values

- `theosctl` validates the schema, not the colour syntax: any string up to 64
  characters is accepted. A typo can therefore be stored successfully.
- Use a valid Qt/CSS colour for the launcher and top bar, preferably
  `#RRGGBB` (for example `#55ff55`).
- The OSD accepts `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, and the words `none`
  or `transparent`. An invalid OSD token warns on stderr and falls back to the
  local colour or default.
- An empty string means “unset”. Prefer `theosctl reset` over setting `""`
  because reset removes the override cleanly.

## 7. Troubleshooting

| Symptom | Likely cause | Check or fix |
| --- | --- | --- |
| `theosctl get` still shows `""` | The write failed or targeted another path | Read the command’s stderr and exit code; paths are case-sensitive snake_case |
| Launcher ignores the token | Selector is `manual`, or an app override wins, or the app value equals its default | Check `configuration.source` in `~/.config/quickshell/launcher/config.yaml`; run `theosctl reset config.launcher.accent_color` |
| Top bar ignores the token | Same as above, or the bar is using built-in defaults because sessiond is unavailable | Check `qs ipc -c topbar call topbar status`; reset `config.quickshell_topbar.accent` |
| OSD keeps its old colour | An overlay is already visible, or the local value differs from the default | Trigger the OSD again; inspect `~/.config/osd/config.yaml` |
| OSD warns about a colour | The token is not a supported hex form | Use `#RRGGBB`; the warning names the fallback |
| Nothing changes and `theosctl status` fails | sessiond is not running or not installed | `systemctl --user status theos-sessiond`; see [`sessiond/README.md`](../sessiond/README.md) |

Inspect the raw snapshot:

```sh
busctl --user --json=short call org.theos.Session1 \
  /org/theos/Session1/Manager org.theos.Session1.Manager \
  GetSnapshot as 1 config.ui
```

Inspect one bridge’s reported state:

```sh
qs ipc -c topbar call topbar config
qs ipc -c launcher call launcher config
```

## 8. Related documentation

- [Developer guide: sessiond and system workflow](developer-guide.md)
- [Configuration contracts](design/config-contracts.md)
- [IPC and feedback contracts](design/ipc-and-feedback-contracts.md)
- [`osd/README.md`](../osd/README.md) — OSD colour precedence and lifecycle
- [`sessiond/docs/cli.md`](../sessiond/docs/cli.md) — complete `theosctl` manual
