# mise Reference Documentation

This directory contains documentation fetched from [mise.jdx.dev](https://mise.jdx.dev/).

Run `../update-docs.sh` to refresh the documentation. It rebuilds these directories from a fixed page list, so a rerun with unchanged upstream docs gives no diff.

## Directory Structure

### cli/
Command-line interface reference:
- `use-html.md` - Adding tools to config
- `doctor-html.md` - Diagnostic commands
- `activate-html.md` - Shell activation
- `which-html.md` - Path resolution
- `ls-html.md` - Listing installed tools
- `exec-html.md` - Running commands with mise context
- `trust-html.md` - Trusting config files
- `install-html.md` - Installing tools
- `outdated-html.md` - Checking for updates
- `upgrade-html.md` - Upgrading tools
- `where-html.md` - Where a tool is installed
- `config-html.md`, `config/ls-html.md` - Config files in effect
- `settings-html.md` - `mise settings` command

### dev-tools/
Tool management concepts (crawled from the `dev-tools/` section, so the set follows the site):
- `shims-html.md` - Shims vs PATH activation, "No version is set for shim"
- `versions-html.md` - Version requests and version files
- `tool-options-html.md` - Tool options
- `aliases-html.md` - Version aliases
- `mise-lock-html.md` - Lockfiles
- `backends/` - Individual backend docs (npm, cargo, pipx, etc.)

### configuration/
Configuration reference:
- `configuration-html.md` - mise.toml format and config hierarchy
- `settings-html.md` - mise settings
- `environments-html.md` - Environment management

### guides/
Getting started and tutorials:
- `getting-started-html.md` - Initial setup guide
- `installing-mise-html.md` - Installing mise
- `ide-integration-html.md` - Editors and IDEs
- `security-html.md` - Security controls, configuration trust
- `paranoid-html.md` - Paranoid mode
