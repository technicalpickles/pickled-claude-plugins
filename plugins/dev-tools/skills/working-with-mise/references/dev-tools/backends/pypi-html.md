pypi backend [​](#pypi-backend)

The `pypi` backend installs Python command-line applications from PyPI or a Git repository, each into its own virtual environment with its own dependencies. It installs with uv, or with pipx when uv is not available. Keep your application's libraries, such as NumPy and requests, in a project environment managed with uv or pip.

`pipx:` is another name for this backend: `pipx:black` and `pypi:black` install the same package. See [compatibility with `pipx:`](#compatibility-with-pipx).

## Requirements [​](#requirements)

Install uv, or pipx. Add Python as well: pipx needs one to run, and installs from a [dependency graph](#dependency-locking) need an installed interpreter rather than one uv downloads. Without one, mise installs from the version alone unless you pass `--locked`, which fails instead. When `uv`, `pipx` or `python` is in your config, mise installs it before your Python tools. The [`with`](#with), [`expose`](#expose) and [`dependency_prereleases`](https://mise.jdx.dev/dev-tools/backends/pypi.html#dependency-prereleases) options need uv.

## Usage [​](#usage)

Install uv, Python and Black in the current project:

sh

```
mise use python@3.14 uv pypi:black
mise exec -- black --version
```

This writes the following to `mise.toml`. Add `-g` to `mise use` for your global config.

```
[tools]
python = "3.14"
uv = "latest"
"pypi:black" = "latest"
```

When `mise.lock` records a tool's full dependency graph (see [dependency locking](#dependency-locking)), mise installs it with `uv sync --frozen`. Otherwise the lockfile records only the tool's version, a *version-only* install, and mise runs `uv tool install`, or `pipx install` when uv is not available. To choose pipx yourself, see [using pipx instead of uv](#using-pipx).

## Package sources [​](#supported-pipx-syntax)

Use `pypi:black` for the PyPI distribution or `pypi:psf/black` for its GitHub repository. Their releases and installation requirements can differ.

| Source | Example |
| --- | --- |
| PyPI, latest version | `pypi:black` |
| PyPI, specific version | `pypi:black@24.3.0` |
| GitHub, latest release | `pypi:psf/black` |
| GitHub, specific release | `pypi:psf/black@24.3.0` |
| Git repository | `pypi:git+https://github.com/psf/black.git` |
| Git branch | `pypi:git+https://github.com/psf/black.git@main` |
| Git subdirectory | `pypi:git+https://github.com/o/repo#subdirectory=cli` |

Other forms, including direct HTTPS archive URLs, are not supported.

A Git URL over `http(s)` on a host other than github.com, gitlab.com or bitbucket.org needs [trust](https://mise.jdx.dev/security.html#what-needs-trust) in a project's config, because git fetches it with your credential helper and `~/.netrc` logins for that host.

For GitHub sources, `latest` selects the newest GitHub release, and installs from the default branch only when the repository has no releases. For other Git URLs, `latest` resolves the default branch's HEAD to a commit. You can request any branch, tag or commit explicitly.

### Monorepo subdirectories [​](#git-subdirectory)

For a package in a subdirectory of a Git repository, add the same `#subdirectory=` fragment that pip and uv accept. The `.git` suffix is optional, and the fragment also works with the GitHub shorthand:

sh

```
mise use 'pypi:git+https://github.com/runpantheon/ltui#subdirectory=ltui@main'
mise use 'pypi:runpantheon/ltui#subdirectory=jtui@main'
```

Quote the argument so the shell does not treat `#` specially. The fragment is part of the tool name, so each subdirectory is a separate tool, and the version still goes after `@`. Other fragment keys pass through unchanged, except that mise reads `[...]` in a tool name as tool options; use the [`extras`](#extras) option instead of `#egg=pkg[extra]`.

Versions come from the whole repository, so `latest` selects the newest release even if the subdirectory did not exist at that tag. Pin a branch or commit when a repository's releases predate the subdirectory. With [`extras`](#extras), mise guesses the distribution name from the subdirectory; set [`package_name`](https://mise.jdx.dev/dev-tools/backends/pypi.html#package-name) if the name differs.

## Dependency locking [​](#dependency-locking)

With uv 0.12.10 or newer, `mise lock` records each tool's full dependency graph, including wheel hashes and Python and platform markers, and `mise install --locked` replays it without resolving again. Create a lockfile, or upgrade a version-only one, then install:

sh

```
mise lock --upgrade
mise install --locked
```

Commit `mise.lock` together with each tool's sidecar directory, which holds the native `pyproject.toml` and `uv.lock`; see [dependency graphs](https://mise.jdx.dev/dev-tools/mise-lock.html#dependency-graphs). Existing lockfiles keep version-only installs until you upgrade them.

`mise lock` does not install uv. When it has to generate a graph and cannot find uv, what happens depends on your config. If uv is configured as a tool but is not installed, `mise lock` fails and leaves the lockfile as it is; run `mise install uv` first. If uv is not configured as a tool and is not on your `PATH` either, `mise lock` warns and records the version only. A `depends = ["uv"]` entry on another tool does not count as configuring uv: it only orders installs. A graph that is already recorded and still valid is reused without uv.

### Updating dependencies [​](#updating-dependencies)

Ordinary `mise lock` reuses the recorded graph. To refresh a tool's dependencies when its own version has not changed:

sh

```
mise lock --bump pypi:black
```

With a [minimum release age](#minimum-release-age), uv writes the cutoff it resolved under into `uv.lock` (`exclude-newer`). When `--bump` selects the same packages again, mise keeps the graph with the cutoff it has, so `mise.lock` and the sidecar change only when a dependency does.

You can also inspect or edit a sidecar with uv. For a tool locked to Black 24.10.0 in the default sidecar layout:

sh

```
uv tree --project .mise/locks/pypi-black/24.10.0
uv lock --project .mise/locks/pypi-black/24.10.0 --upgrade-package click
mise lock
```

Run `mise lock` after editing a sidecar to accept its new digest before you use `mise install --locked`.

### Requirements and limitations [​](#requirements-and-limitations)

A dependency graph needs a published wheel for every dependency on the target Python and platform. `mise lock` and locked installs never build source distributions; a plain `mise install` falls back to a version-only uv install when it cannot produce a wheel-only graph.

Git sources and pipx installs always use version-only locking, and pipx cannot replay a uv graph. `uvx_args` and `pipx_args` cannot be locked: a plain `mise install` falls back to version-only, and `mise lock` rejects them. Use [`with`](#with), [`expose`](#expose) and [`dependency_prereleases`](https://mise.jdx.dev/dev-tools/backends/pypi.html#dependency-prereleases) instead, which are locked with the tool, and configure [Python](#choosing-python) and the [registry URL](#registry-url) directly.

`mise lock` can resolve a graph from package metadata without first installing the selected interpreter. It resolves against the selected Python when mise has it installed, whether or not it is on `PATH`; for a per-tool `python` that is not installed yet, uv may download that version for the resolution unless [`offline`](https://mise.jdx.dev/configuration/settings.html#offline) is set. Installs from a graph use the selected mise Python and do not download another. A locked install from a lockfile in format 2 or later fails if the tool's graph is missing; run `mise lock` to create it.

The graph covers the Python range that every locked requirement supports, starting at Python 3.8, and keeps every published wheel target, so sidecars can be large. Locked installs reuse uv's artifact cache. Different graphs and Python interpreters get separate installs; `mise ls` still shows the package version.

## Private indexes [​](#private-indexes)

To use another index for every tool, set [`pypi.registry_url`](https://mise.jdx.dev/dev-tools/backends/pypi.html#pypi.registry_url): mise lists versions from it and passes its simple index to uv and pip for installs. The per-tool [`registry_url`](#registry-url) option changes version listing and dependency locking for one tool; its version-only installs also need the index in `uvx_args` or `pipx_args`. Simple-only indexes must provide `data-requires-python` metadata on the selected release's wheel links. Keep registry credentials in the installer's environment or credential provider: a URL containing credentials or a query string cannot be recorded in the lockfile. When `uvx_args` or `pipx_args` do carry credentials in a URL, the lockfile records those options with the credentials removed.

When the index authenticates through a keyring, write the URL with a username and no password, and set [`pypi.keyring_provider`](https://mise.jdx.dev/dev-tools/backends/pypi.html#pypi.keyring_provider) to `subprocess` so mise's own version listing and locking read the password from `keyring get` as uv does:

```
[settings.pypi]
keyring_provider = "subprocess"
registry_url = "https://VssSessionToken@pkgs.dev.azure.com/org/project/_packaging/feed/pypi/simple/{}/"
```

When the index is a mirror that needs a login on every read, and the login should come from a keychain or a helper instead of a file, give its host an HTTP Basic entry in global config:

\~/.config/mise/config.toml

```
[settings.pypi]
registry_url = "https://artifacts.example.com/api/pypi/pypi/simple/{}/"

[settings.http.credentials."artifacts.example.com"]
command = "my-token-helper"   # prints `user:password`
scheme = "basic"
```

mise sends it with its own version listing, and gives it to uv as the user name and password of the index URL, in uv's environment only, for installs and for `mise lock`. An index in a tool's [`indexes`](#indexes-and-sources) option gets it as `UV_INDEX_<NAME>_USERNAME` and `UV_INDEX_<NAME>_PASSWORD`. uv can only be given HTTP Basic, so a `bearer` credential reaches mise's own requests but not uv; see [`http.credentials`](https://mise.jdx.dev/configuration/settings.html#http.credentials).

## Minimum release age [​](#minimum-release-age)

[`minimum_release_age`](https://mise.jdx.dev/configuration/settings.html#minimum_release_age) filters the tool's dependencies when mise resolves a graph, not when it replays one. For version-only installs, mise passes uv's `--exclude-newer` flag (uv 0.2.22 or newer) or, through pipx, pip's `--uploaded-prior-to` flag.

Upload times are optional in the index protocol, and many self-hosted registries do not publish them. mise allows a release it cannot date, so when the tool's own release has no upload time, `mise lock` exempts that package from the cutoff it passes to uv (`--exclude-newer-package <name>=false`). A dated release and the tool's dependencies keep the cutoff, and uv holds back a dependency without an upload time. When the graph cannot be locked for that reason, mise warns and keeps a version-only entry; set `minimum_release_age = "0s"` for the tool to lock the graph.

## Choosing Python [​](#choosing-python)

Configure the interpreter in mise:

```
[tools]
python = "3.14"
uv = "0.12.10"
"pypi:black" = "latest"
```

Graph-locked installs use the Python configured in mise, or the first one on `PATH` when mise manages none. For uv version-only installs, mise passes `--python <mise python>` to `uv tool install` when mise manages Python, so the tool's environment does not depend on a Python uv downloaded itself; pass your own `--python` in [`uvx_args`](https://mise.jdx.dev/dev-tools/backends/pypi.html#uvx-args) to choose another. pipx uses its own default interpreter; pass `--python` in [`pipx_args`](https://mise.jdx.dev/dev-tools/backends/pypi.html#pipx-args) to choose one.

To make one tool independent of the default Python, set its `python` option to a numeric CPython minor or exact patch. mise resolves and installs that runtime as a private dependency of the tool; it does not add Python to the shell's active tools. The selected runtime is recorded as an ordinary `python` entry in the same lockfile scope, so commit the refreshed lockfile before using locked installs.

```
[tools]
"pypi:black" = { version = "latest", python = "3.12" }
"pypi:ruff" = { version = "latest", python = "3.12.12" }
```

The selector applies to both uv and pipx installs and also narrows a dependency graph to the Python versions the selected runtime can satisfy. It cannot be combined with `--python` or `-p` in `uvx_args` or `pipx_args`.

## Python upgrades [​](#python-upgrades)

When [`mise upgrade`](https://mise.jdx.dev/cli/upgrade.html) upgrades `python`, mise reinstalls every installed PyPI tool automatically. On Unix, tools installed without a dependency graph reach mise's Python through its minor-version path (for example `.../python/3.14/bin/python`), so patch upgrades keep working without a reinstall. Graph-locked installs, and minor-version changes made some other way, need a manual reinstall:

sh

```
mise install --force pypi:black
mise exec -- black --version
```

Check which Python is active before reinstalling: a tool's environment and its native extensions stop working when their interpreter is removed or changed.

## Using pipx instead of uv [​](#using-pipx)

To install a tool with pipx, add Python and pipx and turn uv off for the tool:

```
[tools]
python = "3.14"
pipx = "latest"
"pypi:black" = { version = "latest", uvx = false }
```

To use pipx for every Python tool, set [`pypi.uvx = false`](https://mise.jdx.dev/dev-tools/backends/pypi.html#pypi.uvx). pipx installs are version-only, and `with`, `expose` and `dependency_prereleases` need uv. If a registry short name sets one of these (`ansible` sets `expose`), clear it with an empty value. An explicit identifier such as `pypi:ansible` does not carry the registry's options, so this applies only to the short name:

```
[tools]
ansible = { version = "latest", uvx = false, expose = [], pipx_args = "--include-deps" }
```

### Permissions pipx requires [​](#permissions-pipx-requires)

On Linux and macOS, pipx can refuse to use a directory that group or other users can write to, including any parent of the install directory. Ubuntu's default umask of `002` creates such directories. mise runs pipx with group and other write access added to your umask, and removes that access from the tool's own install directory. It does not change directories that other tools share, so if pipx rejects one of them, remove the access yourself, for example:

bash

```
chmod g-w,o-w ~/.local/share/mise ~/.local/share/mise/installs
```

When an install fails, mise lists the parent directories that group or others can write to.

### Compatibility with `pipx:` [​](#compatibility-with-pipx)

The `pipx:` prefix still works, and existing configurations do not need to change. However, `pypi:black` and `pipx:black` are different tools to mise: switching the prefix installs a separate copy and adds a separate lockfile entry. mise keeps an explicit `pipx:` name in output and lockfiles.

The option names `uvx` and `uvx_args` control installs with uv; they do not mean mise runs the `uvx` command.

## Tool options [​](#tool-options)

Set these on the tool's entry in `[tools]`, or inline, as in `'pypi:psf/black[extras=jupyter]@latest'`. Options every backend accepts are described under [tool options](https://mise.jdx.dev/dev-tools/tool-options.html).

| Option | Installer |
| --- | --- |
| `registry_url` | uv and pipx |
| `registry_index` | dependency locking |
| `install_env` | uv and pipx |
| `extras` | uv and pipx |
| `package_name` | uv and pipx |
| `with` | uv |
| `expose` | uv 0.8.5 or later |
| `dependency_prereleases` | uv |
| `indexes` | uv, dependency graph |
| `sources` | uv, dependency graph |
| `python` | uv and pipx |
| `uvx_args` | uv, version-only installs |
| `uvx` | chooses pipx when `false` |
| `pipx_args` | pipx |

### `registry_url` [​](#registry-url)

Set the registry URL used to list this tool's versions. Include a `{}` placeholder for the package name. This overrides the [`pypi.registry_url`](https://mise.jdx.dev/dev-tools/backends/pypi.html#pypi.registry_url) setting for this tool.

```
[tools]
"pypi:my-tool" = { version = "latest", registry_url = "https://packages.example.com/pypi/{}/json" }
```

Dependency locking also derives the index uv resolves from this URL, and by default that index replaces PyPI: every dependency of the tool has to come from the registry, as it does on a full PyPI mirror. A registry that hosts only its own packages cannot satisfy that, so set [`registry_index`](#registry-index) to let the rest come from PyPI. For version-only installs, set the install index separately in `uvx_args` or `pipx_args`. For example, with pipx:

```
[tools."pypi:my-tool"]
version = "latest"
uvx = false
registry_url = "https://packages.example.com/pypi/{}/json"
pipx_args = "--pip-args='--index-url https://packages.example.com/pypi/simple'"
```

### `registry_index` [​](#registry-index)

Choose how dependency locking uses this tool's [`registry_url`](#registry-url).

- `default` (the default): the registry replaces PyPI, so the tool and all of its dependencies must come from it. This is right for full PyPI mirrors and for air-gapped setups. A dependency the registry lacks is never fetched from elsewhere: mise warns and leaves the tool's lock entry as it is, including any graph it already has.
- `priority`: the registry is searched first and PyPI second, which suits a registry that hosts only its own packages (Gitea, Forgejo, pypiserver, a static index).

```
[tools]
"pypi:my-tool" = { version = "latest", registry_url = "https://gitea.example/api/packages/org/pypi/simple/{}/", registry_index = "priority" }
```

Each project comes only from the first index that hosts it. A package the registry hosts, starting with the tool itself, is never taken from PyPI, even when PyPI has a package of the same name, and not even when the registry lacks the pinned version. Only a project the registry answers 404 for falls through to PyPI. That also means a registry that hides a package on purpose, say a mirror that blocks it, no longer keeps that package out of the lock, so use `priority` only with a registry that is not meant to be the sole source. The index searched second is [`pypi.registry_url`](https://mise.jdx.dev/dev-tools/backends/pypi.html#pypi.registry_url), which is PyPI unless you changed it. While locking in this mode, mise ignores `UV_EXTRA_INDEX_URL` and `UV_INDEX_URL` from the environment and `install_env`, so no other index is searched in between. The option affects locking only; it is not recorded in the lockfile, which pins every package to the index it came from.

### `install_env` [​](#install-env)

Set environment variables for the installer. mise still sets the tool directory, the bin directory and the configured package index variables after applying `install_env`. For uv, for example:

```
[tools]
"pypi:black" = { version = "latest", install_env = { UV_COMPILE_BYTECODE = "1" } }
```

### `extras` [​](#extras)

Install optional dependencies (Python package extras), as a comma-separated string or an array. Extras also work with Git sources:

```
[tools]
"pypi:harlequin" = { version = "latest", extras = ["postgres", "s3"] }
"pypi:psf/black" = { version = "latest", extras = "jupyter" }
```

Inline, use mise's `key=value` option syntax:

sh

```
mise use 'pypi:psf/black[extras=jupyter]@latest'
```

### `package_name` [​](#package-name)

Set the Python distribution name when a Git repository's name differs from it. mise needs it to build the requirement that selects `extras` from a Git source:

```
[tools]
"pypi:owner/repository" = { version = "latest", package_name = "distribution", extras = ["feature"] }
```

### `with` [​](#with)

Install additional Python requirements into the tool's environment. This option needs uv and is locked with the tool.

```
[tools]
"pypi:azure-cli" = { version = "latest", with = ["pip"] }
```

A requirement pinned to an exact version narrows the locked Python range to the versions that release supports: its own `requires-python` raises the range's floor, so the tool may need a newer interpreter than it declares on its own. Guard the pin with an interpreter marker, such as `"legacy==1.0.0; python_version < '3.12'"`, to keep the wider range when the requirement is only needed on some versions. mise leaves such a pin out of the range calculation.

### `expose` [​](#expose)

Install additional Python requirements and put their executables on `PATH` as well. This option needs uv 0.8.5 or newer and is locked with the tool.

```
[tools]
"pypi:ansible" = { version = "latest", expose = ["ansible-core"] }
```

### `dependency_prereleases` [​](#dependency-prereleases)

Set uv's prerelease policy for dependencies: `disallow`, `allow`, `if-necessary` or `explicit`. This option needs uv and applies both when locking a graph and in version-only installs.

```
[tools]
"pypi:azure-cli" = { version = "latest", dependency_prereleases = "allow" }
```

### `indexes` and `sources` [​](#indexes-and-sources)

Pin individual packages to a package index, as uv's [`tool.uv.index`](https://docs.astral.sh/uv/concepts/indexes/#defining-an-index) and [`tool.uv.sources`](https://docs.astral.sh/uv/concepts/indexes/#pinning-a-package-to-an-index) do. `registry_url` replaces the index for the whole dependency graph; these options send only the named packages to a private index, so a public dependency is never looked up there.

- `indexes` is an array of `{ name, url, explicit, exclude-newer }` tables. Names are unique and use ASCII letters, digits, dashes and underscores. `explicit = true` makes uv use the index only for packages pinned to it. `exclude-newer = false` exempts the index from [`minimum_release_age`](#minimum-release-age), as uv's [per-index `exclude-newer`](https://docs.astral.sh/uv/concepts/indexes/#configuring-exclude-newer-for-an-index) does. Use it for an index that serves no upload times, such as a PEP 503 HTML index like GitLab's: uv treats every release from it as newer than the cutoff, so the graph cannot resolve. Only `false` is accepted; set time-based cutoffs with `minimum_release_age`.
- `sources` is a table of `package = { index = "name" }`. A package must be the tool itself or one of its [`with`](#with) or [`expose`](#expose) requirements, and `index` must name an entry of `indexes`. A tool pinned to its own index has its `requires-python` read from that index, never the registry. An index that needs credentials may refuse that read, which uv does with its own `UV_INDEX_*` variables; set `python` then to pick the interpreter.

```
[tools."pypi:zensical"]
version = "0.1.1"
with = ["my-zensical-theme==1.2.3"]
indexes = [{ name = "private", url = "https://pypi.example.com/simple/", explicit = true }]
sources = { my-zensical-theme = { index = "private" } }
```

uv reads these from the project file of the tool's dependency graph, so they need uv and a graph: `mise lock` writes it, and `mise install` creates it when the lockfile is enabled. A tool that sets them is never installed version-only, and cannot be combined with `uvx = false`, `uvx_args` or `pipx_args`. Index URLs cannot contain credentials or a query string, because the lockfile records them. Provide credentials through uv's [environment variables](https://docs.astral.sh/uv/concepts/indexes/#providing-credentials), such as `UV_INDEX_PRIVATE_USERNAME` and `UV_INDEX_PRIVATE_PASSWORD` for an index named `private`; set them in `install_env` or the environment. A Basic entry in [`http.credentials`](https://mise.jdx.dev/configuration/settings.html#http.credentials) for the index's host sets them for you.

mise does not read the Python requirement of a pinned `with` package from the registry, since that would send its name there. When the package supports a narrower range of Python than the tool, set [`python`](#choosing-python) so the graph resolves for it.

### `uvx_args` [​](#uvx-args)

Additional arguments for `uv tool install` in version-only installs. They cannot be used with dependency graphs; prefer [`with`](#with), [`expose`](#expose) and [`dependency_prereleases`](https://mise.jdx.dev/dev-tools/backends/pypi.html#dependency-prereleases) when they cover what you need.

```
[tools]
"pypi:ansible-core" = { version = "latest", uvx_args = "--resolution lowest" }
```

### `uvx` [​](#uvx)

Set to `false` to install this tool with pipx instead of uv. This also turns off dependency graph locking, and pipx must be installed. See [using pipx instead of uv](#using-pipx).

### `pipx_args` [​](#pipx-args)

Additional arguments for `pipx install`. They apply only to pipx installs and cannot be used with dependency graphs.

```
[tools]
ansible = { version = "latest", uvx = false, expose = [], pipx_args = "--include-deps" }
```

## Settings [​](#settings)

Set these under `[settings]` in a config file, with [`mise settings set`](https://mise.jdx.dev/cli/settings/set.html), or with a setting's environment variable where it has one. See [which value wins](https://mise.jdx.dev/configuration/settings.html#which-value-wins) when a setting is set in more than one place.

### `pypi.keyring_provider`[Permalink to pypi.keyring\_provider](#pypi.keyring_provider)

Read a `pypi:` index password from a `keyring` command when the index URL names a user but no password.

- Type: `string`
- Default: unset
- Environment variable: `MISE_PYPI_KEYRING_PROVIDER`
- Choices:
  - `disabled`
  - `subprocess`

Set to `subprocess` to have mise run `keyring get <index-url> <username>` when [`pypi.registry_url`](#pypi.registry_url) (or a tool's `registry_url`) contains a username but no password, such as an Azure Artifacts feed written as `https://VssSessionToken@pkgs.dev.azure.com/.../simple/{}/`. The printed password is sent as HTTP Basic credentials when mise lists versions and locks. This is the same value and lookup uv's `keyring-provider = "subprocess"` uses, so `mise lock` reaches the index the way `mise install` does through uv. mise also sets `UV_KEYRING_PROVIDER=subprocess` for the `uv lock` it runs, which ignores `uv.toml`. The `keyring` executable must be on `PATH`; if it is missing or has no entry, the request goes out without credentials. The password is never written to the lockfile or the version cache. See [Private indexes](https://mise.jdx.dev/dev-tools/backends/pypi.html#private-indexes).

### `pypi.registry_url`[Permalink to pypi.registry\_url](#pypi.registry_url)

Package index URL that `pypi:` tools list versions from, with `{}` in place of the package name.

- Type: `string`
- Default: `"https://pypi.org/pypi/{}/json"`
- Environment variable: `MISE_PYPI_REGISTRY_URL`

Use a JSON API URL such as the default, or a simple index such as `https://pypi.org/simple/{}/`. A simple index is asked for its PEP 691 JSON form and falls back to PEP 503 HTML. [`minimum_release_age`](https://mise.jdx.dev/configuration/settings.html#minimum_release_age) works when the index supplies PEP 700 `upload-time`; HTML responses have no timestamps. The URL must start with `http://` or `https://` and contain `{}`. mise also derives the index's simple URL from it and passes that to installs, as `UV_INDEX` for uv or `PIP_INDEX_URL` for pipx. A tool's [`registry_url`](https://mise.jdx.dev/dev-tools/backends/pypi.html#registry-url) option overrides it for that tool's version list and dependency locking. `pipx.registry_url` is an older name for this setting. See [Private indexes](https://mise.jdx.dev/dev-tools/backends/pypi.html#private-indexes).

### `pypi.uvx`[Permalink to pypi.uvx](#pypi.uvx)

Install `pypi:` tools with uv when uv is available, and with pipx otherwise.

- Type: `boolean`
- Default: `true`
- Environment variable: `MISE_PYPI_UVX`

Set to `false` to install every `pypi:` tool with pipx. The uv-only tool options `with`, `expose` and `dependency_prereleases`, and dependency-graph locking, are then unavailable. One tool can opt out with the tool option `uvx = false`, but `uvx = true` cannot turn uv back on while this is `false`. `pipx.uvx` is an older name for this setting. See [Using pipx instead of uv](https://mise.jdx.dev/dev-tools/backends/pypi.html#using-pipx).

## Troubleshooting [​](#troubleshooting)

| Message | What to do |
| --- | --- |
| `<tool> has no uv dependency graph; run mise lock` | The lockfile has no graph for the tool. Run `mise lock`, then install again. |
| `semantic options (with, expose, dependency_prereleases, indexes, and sources) require uv` | Add `uv` to `[tools]`, and make sure neither `uvx = false` nor `pypi.uvx = false` is set. |
| `pipx is required to install <tool> but was not found` | Add `pipx` to `[tools]`, or `uv` unless the tool sets `uvx = false`. |
| `Another account can change <path>` | Remove the write access; see [permissions pipx requires](#permissions-pipx-requires). |
| A tool stops working after a Python change | Reinstall it; see [Python upgrades](#python-upgrades). |

Implementation: [`src/backend/pipx.rs`](https://github.com/jdx/mise/blob/main/src/backend/pipx.rs).

[Edit this page](https://github.com/jdx/mise/edit/main/docs/dev-tools/backends/pypi.md)

Last updated:

Pager

[Previous pageMan pages, completions, and skills](https://mise.jdx.dev/dev-tools/packslip-resources.html)

[Next pages3](https://mise.jdx.dev/dev-tools/backends/s3.html)

MIT License·Copyright © 2026· [![](https://github.com/jdx.png?size=96)jdx.dev](https://jdx.dev)