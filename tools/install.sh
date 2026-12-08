#!/bin/zsh
# Install an already-built app. Never terminates apps or changes security settings.
set -euo pipefail
repo_dir=${0:A:h:h}
source_app="$repo_dir/build/Exeunt.app"
destination_dir="/Applications"
dry_run=0
while (( $# )); do
  case "$1" in
    --app) source_app="$2"; shift 2 ;;
    --destination) destination_dir="$2"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    *) print -u2 "Usage: tools/install.sh [--app /path/Exeunt.app] [--destination /Applications] [--dry-run]"; exit 2 ;;
  esac
done
[[ -d "$source_app" ]] || { print -u2 "App not found: $source_app. Run python3 tools/build.py first."; exit 1; }
/usr/bin/codesign --verify --deep --strict "$source_app"
/usr/bin/plutil -lint "$source_app/Contents/Info.plist"
if [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$source_app/Contents/Info.plist")" != "uk.co.onibaku.exeunt" ]]; then
  print -u2 "This is not an Exeunt bundle."; exit 1
fi
print "Source: $source_app"
print "Destination: $destination_dir/Exeunt.app"
(( dry_run )) && exit 0
if [[ -e "$destination_dir/Exeunt.app" ]]; then
  print -u2 "Exeunt already exists. Quit Exeunt, then replace it in Finder (keep a backup)."
  print -u2 "macOS may require a fresh Accessibility grant after replacement."
  exit 1
fi
mkdir -p "$destination_dir"
/usr/bin/ditto "$source_app" "$destination_dir/Exeunt.app"
/usr/bin/codesign --verify --deep --strict "$destination_dir/Exeunt.app"
print "Installed. Open Exeunt in Finder and allow Accessibility when macOS asks."
