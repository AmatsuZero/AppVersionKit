#!/bin/bash
# Run from a checkout of AppVersionKit on macOS with Xcode selected.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/appversionkit-consumer.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
derived="${APPVERSIONKIT_DERIVED_DATA:-$scratch/demo}"
xcodebuild -project Demo/AppVersionDemo.xcodeproj -scheme AppVersionDemo \
    -configuration Debug -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$derived" -scmProvider system -skipMacroValidation build -quiet
products="$derived/Build/Products"
modules="$products/Debug-iphonesimulator"
plugin="$(find "$products" -type f -name AppVersionMacros -perm -111 -print | head -1)"
test -n "$plugin"
arch="$(uname -m)"
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
args=(-typecheck -target "$arch-apple-ios15.1-simulator" -sdk "$sdk" -I "$modules"
      -load-plugin-executable "$plugin#AppVersionMacros" Tests/CompilerFixtures/Availability.swift)
xcrun --sdk iphonesimulator swiftc "${args[@]}" -Xfrontend -dump-macro-expansions 2>"$scratch/expanded"
grep -q 'AppVersionKit.AppVersionRuntime.isAvailable' "$scratch/expanded"

check_diagnostic() {
    local flag="$1" pattern="$2"
    if xcrun --sdk iphonesimulator swiftc "${args[@]}" -D "$flag" >"$scratch/diagnostics" 2>&1; then
        echo "Unexpected compilation success for $flag" >&2; exit 1
    fi
    if ! grep -Eq "$pattern" "$scratch/diagnostics"; then cat "$scratch/diagnostics" >&2; exit 1; fi
    if [[ "$flag" == UNGUARDED_CALL ]]; then
        grep -q "'osSecond' is only available in iOS 17" "$scratch/diagnostics"
    fi
    echo "PASS $flag"
}
check_diagnostic UNGUARDED_CALL "'osFirst' is only available in iOS 17"
check_diagnostic INVALID_TYPE 'body.*cannot be attached|can only be applied|not supported on this declaration'
check_diagnostic INVALID_CLASS_GATE '@AppAvailableClass requires a class declaration'
check_diagnostic INVALID_INIT 'not supported on this declaration'
check_diagnostic INVALID_ACCESSOR 'not supported on this declaration|cannot be attached'
check_diagnostic INVALID_SUBSCRIPT 'not supported on this declaration|cannot be attached'
check_diagnostic EMPTY_IMPLEMENTATION 'requires an implementation body|requirement.*body|protocol.*body'
check_diagnostic CONFLICT 'body macro|body macros'

swift build -c release --product AppVersionKit
bin="$(swift build -c release --show-bin-path)"
xcrun swiftc -O -parse-as-library -I "$bin" -I "$bin/Modules" -L "$bin" -lAppVersionKit \
    -load-plugin-executable "$bin/AppVersionMacros#AppVersionMacros" Tests/CompilerFixtures/BundleConsumer.swift -o "$scratch/probe"
python3 - "$scratch" <<'PY'
from pathlib import Path
import os, plistlib, resource, signal, subprocess, sys
scratch = Path(sys.argv[1])
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
cases = [("2.0.0", "assert", "42"), ("2.0.0", "skip", "[7]"),
         ("1.9.9", "skip", "[]"), ("1.9.9", "assert", None),
         (None, "skip", None), ("3.2", "skip", None), (12, "skip", None),
         ("2.0.0", "cache", "2.0.0"),
         ("2.0.0", "class", "created 7"), ("1.9.9", "class", None), ("3.0.0", "class", None),
         ("2.9.9", "inherited", "created 7"), ("1.9.9", "inherited", None),
         ("2.0.0", "implicit", "created"), ("1.9.9", "implicit", None),
         ("2.0.0", "inheritedInit", "created"), ("1.9.9", "inheritedInit", None),
         ("2.0.0", "secondInstance", "created twice"), ("1.9.9", "secondInstance", None),
         ("2.0.0", "decode", "7"), ("1.9.9", "decode", None),
         (None, "flags", "false"), (None, "closedFlagClass", None)]
build_cases = [
    ("1.10.9", "9999", "build", "false"), ("1.11.0", "1199", "build", "false"),
    ("1.11.0", "1200", "build", "true"), ("1.11.0", "1200.1", "build", "true"),
    ("1.11.0", None, "build", "false"), ("1.11.0", "invalid", "build", "false"),
    ("1.11.1", None, "build", "true"),
    ("1.11.1", "1", "build", "true"), ("2.0.0", "9999", "build", "false"),
    ("1.11.0", "1199", "buildClass", None), ("1.11.0", "1200", "buildClass", "created"),
    ("1.11.1", "1", "buildClass", "created"),
]
fixtures = [(version, None, mode, expected) for version, mode, expected in cases] + build_cases
for index, (version, build, mode, expected) in enumerate(fixtures):
    bundle = scratch / f"Fixture{index}.app/Contents"
    binary = bundle / "MacOS/Probe"
    binary.parent.mkdir(parents=True)
    os.link(scratch / "probe", binary)
    info = {"CFBundleExecutable": "Probe", "CFBundleIdentifier": f"local.avk.fixture{index}",
            "CFBundlePackageType": "APPL"}
    if version is not None:
        info["CFBundleShortVersionString"] = version
    if build is not None:
        info["CFBundleVersion"] = build
    (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
    result = subprocess.run([binary, mode], capture_output=True, text=True)
    # Some macOS releases reject malformed metadata while initializing the main
    # CFBundle, before Foundation can return the dictionary to Swift.
    if (isinstance(version, int) and result.returncode == -signal.SIGABRT
            and "NSInvalidArgumentException" in result.stderr
            and "_CFBundleInitializeMainBundleInfoDictionary" in result.stderr):
        print("PASS non-string marketing version rejected in CoreFoundation before SDK access")
        continue
    if expected is None:
        assert not result.stdout, (mode, version, result.stdout)
        assert result.returncode in (-signal.SIGTRAP, -signal.SIGILL), (mode, version, result)
    else:
        assert (result.returncode, result.stdout.strip()) == (0, expected), (mode, version, result)
    print(f"PASS Bundle {version!r}, build {build!r}, {mode}: {result.returncode}")
PY
