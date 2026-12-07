#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: package-pod.sh VERSION OUT_DIR" >&2
  exit 2
}

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

[[ $# -eq 2 ]] || usage
version="$1"
out_dir="$2"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "VERSION must use three numeric components"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$script_dir/.." && pwd)"
mkdir -p "$out_dir"
out_dir="$(cd "$out_dir" && pwd)"
archive="$out_dir/AppVersionKit-$version.zip"
checksum="$archive.sha256"
stage="$(mktemp -d "${TMPDIR:-/tmp}/appversionkit-pod.XXXXXXXX")"

cleanup() {
  rm -rf "$stage"
}
trap cleanup EXIT

cd "$root"
swift build --force-resolved-versions -c release
bin_dir="$(swift build --force-resolved-versions -c release --show-bin-path)"
plugin="$bin_dir/AppVersionMacros"
checker="$bin_dir/app-availability-check"
[[ -x "$checker" ]] || fail "availability checker executable is missing: $checker"
[[ -x "$plugin" ]] || fail "macro plugin executable is missing: $plugin"

plugin_arches="$(lipo -archs "$plugin")"
[[ "$plugin_arches" == *"arm64"* ]] || fail "macro plugin must contain arm64, found: $plugin_arches"

swift_syntax_license=".build/checkouts/swift-syntax/LICENSE.txt"

mkdir -p "$stage/Sources" "$stage/Plugins" "$stage/ThirdPartyNotices"
for source_dir in AppVersionKit AppVersionModel AppVersionRuntime; do
  cp -R "Sources/$source_dir" "$stage/Sources/$source_dir"
done
cp "$plugin" "$stage/Plugins/AppVersionMacros"
cp "$checker" "$stage/Plugins/app-availability-check"
chmod +x "$stage/Plugins/AppVersionMacros" "$stage/Plugins/app-availability-check"
cp "$swift_syntax_license" "$stage/ThirdPartyNotices/swift-syntax-LICENSE.txt"

rm -f "$archive" "$checksum"
(
  cd "$stage"
  zip -qry -y "$archive" Sources Plugins ThirdPartyNotices
)

sha256="$(shasum -a 256 "$archive" | awk '{print $1}')"
printf '%s  %s\n' "$sha256" "$(basename "$archive")" > "$checksum"
python3 - "$version" "$archive" "$sha256" "$out_dir/AppVersionKit.podspec.json" <<'PY_SPEC'
import json
import sys
from pathlib import Path
version, archive, digest, output = sys.argv[1:]
spec = json.loads(Path("AppVersionKit.podspec.template.json").read_text())
spec["version"] = version
spec["source"] = {"http": Path(archive).as_uri(), "sha256": digest}
Path(output).write_text(json.dumps(spec, indent=2, sort_keys=True) + "\n")
PY_SPEC

echo "Archive: $archive"
echo "SHA256: $sha256"
echo "Checksum: $checksum"
