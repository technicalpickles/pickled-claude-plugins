# `mise config ls` [​](#mise-config-ls)

- **Usage:** `mise config ls [FLAGS]`
- **Aliases:** `list`
- **Effect:** read-only
- **Source code:** [`src/cli/config/ls.rs`](https://github.com/jdx/mise/blob/main/src/cli/config/ls.rs)

List config files currently in use, from lowest to highest precedence

Later files override earlier ones. Global override files (`config.override.toml`) rank above all project config and are labeled `override`.

## Flags [​](#flags)

- **`--truncate`** — Truncate long terminal output to fit the available width

  **Default:** `true`
- **`-J --json`** — Output in JSON format
- **`--no-header`** — Do not print the table header
- **`--tracked-configs`** — List every config file mise has loaded, in any project

  mise remembers the config files it loads so `mise prune` keeps the versions they use.
- **`-h --help`** — Print help

## Examples [​](#examples)

List the loaded config files and the tools each one requests

```
mise config ls
Path                        Tools
~/.config/mise/config.toml  node, python
~/work/api/mise.toml        node, terraform
```

## Related documentation [​](#related-documentation)

- [Configuration](https://mise.jdx.dev/configuration.html).
- [`mise config [FLAGS] [SUBCOMMAND]`](https://mise.jdx.dev/cli/config.html).
- [Global flags and argument syntax](https://mise.jdx.dev/cli/#global-flags).

[Edit this page](https://github.com/jdx/mise/edit/main/docs/cli/config/ls.md)

Last updated:

Pager

[Previous pagemise config get](https://mise.jdx.dev/cli/config/get.html)

[Next pagemise config set](https://mise.jdx.dev/cli/config/set.html)

MIT License·Copyright © 2026· [![](https://github.com/jdx.png?size=96)jdx.dev](https://jdx.dev)
