#!/bin/sh
# Bolt installer for curl and wget users.
#
#   curl -fsSL https://bolt.motowilliams.com | sh
#
# Bolt is a PowerShell tool, so this script only checks that PowerShell 7 (pwsh)
# is installed and then runs the PowerShell installer (install.ps1) through it.
# The installer puts bolt.ps1 from the latest stable release in the current
# directory and asks two questions: save the settings schema (yes by default) and create
# a .build directory with a sample task (no by default). With no terminal to ask on it
# takes those defaults, so it works in CI and containers.
#
# Environment variables:
#   BOLT_INSTALL_URL  Where the PowerShell installer is fetched from. Defaults
#                     to https://bolt.motowilliams.com, which serves install.ps1
#                     to PowerShell clients. The raw GitHub URL also works:
#                     https://raw.githubusercontent.com/motowilliams/bolt/main/install.ps1

set -eu

BOLT_INSTALL_URL="${BOLT_INSTALL_URL:-https://bolt.motowilliams.com}"
export BOLT_INSTALL_URL

if ! command -v pwsh >/dev/null 2>&1; then
    {
        echo "Bolt requires PowerShell 7+ (pwsh), which was not found."
        echo "Install PowerShell, then run this command again:"
        echo "  https://learn.microsoft.com/powershell/scripting/install/installing-powershell"
    } >&2
    exit 1
fi

# The single quotes are deliberate: PowerShell expands $env:BOLT_INSTALL_URL, not sh.
# shellcheck disable=SC2016
set -- pwsh -NoProfile -Command 'irm $env:BOLT_INSTALL_URL | iex'
# The pipe carries this script; the user's answers come from the terminal.
if ( : </dev/tty ) 2>/dev/null; then
    exec "$@" </dev/tty
fi
exec "$@"
