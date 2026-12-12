#!/bin/bash
# Gets a Mac ready to build Inglenook: checks Xcode, installs XcodeGen, keeps your signing
# team between runs, and creates Inglenook.xcodeproj.
#
#   scripts/setup-mac.sh                 create the project and open it in Xcode
#   scripts/setup-mac.sh --team ID       save your Apple team ID first
#   scripts/setup-mac.sh --no-open       create the project only (CI uses this)
#
# It writes two things, both ignored by git: Inglenook.xcodeproj and Config/Local.xcconfig.
# It sends nothing anywhere. Homebrew downloads XcodeGen if it is missing.
set -eu

cd "$(dirname "$0")/.."

open_project=yes
team=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-open) open_project=no ;;
    --team)
      shift
      team="${1:-}"
      [ -n "$team" ] || { echo "--team needs an ID, for example --team ABCDE12345" >&2; exit 2; }
      ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$(uname -s)" != "Darwin" ]; then
  echo "This script is for a Mac. On Linux, 'swift test' runs the core tests." >&2
  exit 1
fi

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode isn't installed or hasn't been opened yet." >&2
  echo "Install Xcode from the App Store, open it once to finish its setup, then run this again." >&2
  exit 1
fi
xcode_version="$(xcodebuild -version | sed -n 's/^Xcode \([0-9][0-9]*\).*/\1/p')"
echo "Found $(xcodebuild -version | head -1)."
if [ -n "$xcode_version" ] && [ "$xcode_version" -lt 26 ]; then
  echo "Inglenook needs Xcode 26 or later. Xcode 27 is needed to run it on an iPhone with iOS 27." >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then
    echo "Installing XcodeGen with Homebrew."
    brew install xcodegen
  else
    echo "XcodeGen is missing, and so is Homebrew, which installs it." >&2
    echo "Install Homebrew from https://brew.sh, then run this again." >&2
    exit 1
  fi
fi

# Xcode stores the team you pick in the project file, and XcodeGen rewrites that file.
# So before rewriting it, copy the team into Config/Local.xcconfig, which survives.
local_config="Config/Local.xcconfig"
project_file="Inglenook.xcodeproj/project.pbxproj"
if [ -z "$team" ] && [ ! -f "$local_config" ] && [ -f "$project_file" ]; then
  team="$(sed -n 's/.*DEVELOPMENT_TEAM = "\{0,1\}\([A-Z0-9]\{10\}\)"\{0,1\};.*/\1/p' "$project_file" | head -1)"
  [ -z "$team" ] || echo "Found the team you picked in Xcode: $team."
fi
if [ -n "$team" ]; then
  printf '// Written by scripts/setup-mac.sh. Not committed.\nDEVELOPMENT_TEAM = %s\n' "$team" > "$local_config"
  echo "Saved your team to $local_config."
fi

xcodegen

if [ ! -f "$local_config" ]; then
  echo
  echo "No signing team saved yet. In Xcode: select the Inglenook project, then for the targets"
  echo "Inglenook and InglenookWidget open Signing & Capabilities and pick your team."
  echo "Run this script again afterwards and it will remember the team."
fi

if [ "$open_project" = yes ]; then
  open Inglenook.xcodeproj
fi
