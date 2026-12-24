#!/usr/bin/env bash
set -euo pipefail

# Update mise documentation
# This script fetches the latest docs from mise.jdx.dev and converts them to markdown

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REFS_DIR="${SCRIPT_DIR}/references"
TEMP_OUTPUT="${SCRIPT_DIR}/.temp-output"

# Pinned so reruns give the same output; bump on purpose.
CRAWL="@mdream/crawl@2.2.1"

echo "=== Updating mise Documentation ==="

# Clean up previous temp output
rm -rf "${TEMP_OUTPUT}"

# Fetch docs from mise.jdx.dev
# Focus on: dev-tools (tool management), configuration, and CLI reference
echo "Fetching docs from mise.jdx.dev..."

# Dev tools section (primary focus - tool management)
echo "Fetching dev-tools section..."
npx "${CRAWL}" \
  "https://mise.jdx.dev/dev-tools/**" \
  --skip-sitemap \
  --output "${TEMP_OUTPUT}" \
  --artifacts "markdown"

# Configuration section
echo "Fetching configuration section..."
npx "${CRAWL}" \
  "https://mise.jdx.dev/configuration.html" \
  "https://mise.jdx.dev/configuration/settings.html" \
  "https://mise.jdx.dev/configuration/environments.html" \
  --depth 0 \
  --skip-sitemap \
  --output "${TEMP_OUTPUT}" \
  --artifacts "markdown"

# CLI reference. Explicit pages only: depth 0 stops the crawler following links
# into the other ~40 commands. .html URLs give the *-html.md names SKILL.md links to.
echo "Fetching CLI reference..."
CLI_PAGES=(use install ls doctor which where exec activate trust outdated upgrade config config/ls settings)
CLI_URLS=()
for page in "${CLI_PAGES[@]}"; do
  CLI_URLS+=("https://mise.jdx.dev/cli/${page}.html")
done
npx "${CRAWL}" \
  "${CLI_URLS[@]}" \
  --depth 0 \
  --skip-sitemap \
  --output "${TEMP_OUTPUT}" \
  --artifacts "markdown"

# Getting started, core guides, and the trust/security model
echo "Fetching core guides..."
npx "${CRAWL}" \
  "https://mise.jdx.dev/getting-started.html" \
  "https://mise.jdx.dev/installing-mise.html" \
  "https://mise.jdx.dev/ide-integration.html" \
  "https://mise.jdx.dev/paranoid.html" \
  "https://mise.jdx.dev/security.html" \
  --depth 0 \
  --skip-sitemap \
  --output "${TEMP_OUTPUT}" \
  --artifacts "markdown"

# Depth-0 crawls skip mdream's boilerplate removal, so pages arrive with the whole
# site sidebar (~1000 lines) before the first H1. Drop everything above it.
echo "Stripping site navigation..."
while IFS= read -r -d '' page; do
  if grep -q '^Sidebar Navigation$' "${page}"; then
    awk 'found || /^# / { found = 1; print }' "${page}" > "${page}.stripped"
    mv "${page}.stripped" "${page}"
  fi
done < <(find "${TEMP_OUTPUT}" -name '*.md' -print0)

# Copy relevant docs to references directory
echo "Copying documentation to references/..."
# Start clean so pages dropped from the lists above don't linger
rm -rf "${REFS_DIR}/dev-tools" "${REFS_DIR}/configuration" "${REFS_DIR}/cli" "${REFS_DIR}/guides"
mkdir -p "${REFS_DIR}/dev-tools"
mkdir -p "${REFS_DIR}/configuration"
mkdir -p "${REFS_DIR}/cli"
mkdir -p "${REFS_DIR}/guides"

# Copy dev-tools docs
if [ -d "${TEMP_OUTPUT}/dev-tools" ]; then
  cp -v "${TEMP_OUTPUT}/dev-tools"/*.md "${REFS_DIR}/dev-tools/" 2>/dev/null || true

  # Copy backends subdirectory if it exists
  if [ -d "${TEMP_OUTPUT}/dev-tools/backends" ]; then
    mkdir -p "${REFS_DIR}/dev-tools/backends"
    cp -v "${TEMP_OUTPUT}/dev-tools/backends"/*.md "${REFS_DIR}/dev-tools/backends/" 2>/dev/null || true
  fi
fi

# Copy configuration docs (overview is top-level, the rest live in configuration/)
if [ -f "${TEMP_OUTPUT}/configuration-html.md" ]; then
  cp -v "${TEMP_OUTPUT}/configuration-html.md" "${REFS_DIR}/configuration/"
fi
if [ -d "${TEMP_OUTPUT}/configuration" ]; then
  cp -v "${TEMP_OUTPUT}/configuration"/*.md "${REFS_DIR}/configuration/" 2>/dev/null || true
fi

# Copy CLI docs
if [ -d "${TEMP_OUTPUT}/cli" ]; then
  cp -v "${TEMP_OUTPUT}/cli"/*.md "${REFS_DIR}/cli/" 2>/dev/null || true
  if [ -d "${TEMP_OUTPUT}/cli/config" ]; then
    mkdir -p "${REFS_DIR}/cli/config"
    cp -v "${TEMP_OUTPUT}/cli/config"/*.md "${REFS_DIR}/cli/config/" 2>/dev/null || true
  fi
fi

# Copy guide docs (top-level pages)
for guide in getting-started installing-mise ide-integration paranoid security; do
  if [ -f "${TEMP_OUTPUT}/${guide}-html.md" ]; then
    cp -v "${TEMP_OUTPUT}/${guide}-html.md" "${REFS_DIR}/guides/"
  fi
done

# Clean up temp output
rm -rf "${TEMP_OUTPUT}"

echo "=== Update complete ==="
echo "Documentation updated in: ${REFS_DIR}"
echo ""
echo "Key directories:"
for dir in "${REFS_DIR}"/*/; do
  if [ -d "$dir" ]; then
    count=$(find "$dir" -name "*.md" 2>/dev/null | wc -l)
    echo "  $(basename "$dir")/: $count files"
  fi
done
