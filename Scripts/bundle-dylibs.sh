#!/usr/bin/env bash
# Copies every Homebrew / /usr/local dylib the app executable needs (transitively) into the app's
# Frameworks folder and rewrites install names to @rpath, so the app runs on Macs without Homebrew.
# Usage: Scripts/bundle-dylibs.sh <path/to/Gramgram executable> <path/to/Frameworks>
set -euo pipefail

EXE="${1:?executable path}"
FW="${2:?Frameworks dir}"
BREW="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"
mkdir -p "$FW"

is_external() { [[ "$1" == /opt/homebrew/* || "$1" == /usr/local/* ]]; }

# Finds a library by name inside Homebrew when a dependency is referenced through @rpath.
resolve_rpath_ref() {
  local name="$1" hit
  for dir in "$BREW"/lib "$BREW"/opt/*/lib; do
    if [[ -f "$dir/$name" ]]; then echo "$dir/$name"; return 0; fi
  done
  return 1
}

queue=("$EXE")
while ((${#queue[@]})); do
  cur="${queue[0]}"
  queue=("${queue[@]:1}")
  while IFS= read -r ref; do
    src=""
    if is_external "$ref" && [[ -f "$ref" ]]; then
      src="$ref"
    elif [[ "$ref" == @rpath/* ]]; then
      name="${ref#@rpath/}"
      [[ -f "$FW/$name" ]] && continue
      src="$(resolve_rpath_ref "$name" || true)"
    fi
    [[ -z "$src" ]] && continue
    name="$(basename "$src")"
    if [[ ! -f "$FW/$name" ]]; then
      echo "==> Bundling $name"
      cp -L "$src" "$FW/$name"
      chmod u+w "$FW/$name"
      install_name_tool -id "@rpath/$name" "$FW/$name" 2>/dev/null || true
      queue+=("$FW/$name")
    fi
    if [[ "$ref" != "@rpath/$name" ]]; then
      install_name_tool -change "$ref" "@rpath/$name" "$cur" 2>/dev/null || true
    fi
  done < <(otool -L "$cur" | tail -n +2 | awk '{print $1}')
done

# Install names changed, so every bundled library must be signed again.
for lib in "$FW"/*.dylib; do
  [[ -f "$lib" ]] && codesign --force --sign - "$lib" >/dev/null 2>&1 || true
done

# Fail loudly if anything still points outside the bundle.
leaks=0
for f in "$EXE" "$FW"/*.dylib; do
  [[ -f "$f" ]] || continue
  if otool -L "$f" | tail -n +2 | awk '{print $1}' | grep -E '^(/opt/homebrew|/usr/local)/' ; then
    echo "::error::$f still links outside the app bundle" >&2
    leaks=1
  fi
done
exit $leaks
