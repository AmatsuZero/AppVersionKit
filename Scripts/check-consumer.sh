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
    -derivedDataPath "$derived" -scmProvider system -skipMacroValidation -skipPackagePluginValidation build -quiet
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
cases = [("2.0.0", "assert", "42", None), ("2.0.0", "skip", "[7]", None),
         ("1.9.9", "skip", "[]", "function appendValue"), ("1.9.9", "assert", None, "function protectedValue"),
         (None, "skip", None, None), ("3.2", "skip", None, None), (12, "skip", None, None),
         ("2.0.0", "cache", "2.0.0", None),
         ("2.0.0", "class", "created 7", None), ("1.9.9", "class", None, "type Feature"), ("3.0.0", "class", None, "type Feature"),
         ("2.9.9", "inherited", "created 7", None), ("1.9.9", "inherited", None, "type Feature"),
         ("2.0.0", "implicit", "created", None), ("1.9.9", "implicit", None, "type ImplicitFeature"),
         ("2.0.0", "inheritedInit", "created", None), ("1.9.9", "inheritedInit", None, "type InheritedInitializer"),
         ("2.0.0", "secondInstance", "created twice", None), ("1.9.9", "secondInstance", None, "type ImplicitFeature"),
         ("2.0.0", "decode", "7", None), ("1.9.9", "decode", None, "type Record"),
         (None, "flags", "false", None), (None, "closedFlagClass", None, "type Checkout")]
cases += [
    ("1.11.0", "static", None, "function StaticPayment.start"), ("1.15.0", "static", "42", None),
    ("3.0.0", "static", None, "function StaticPayment.start"),
    ("1.11.0", "classMethod", None, "function StaticPayment.quote"), ("1.15.0", "classMethod", "7", None),
    ("1.11.0", "guardedStatic", "fallback", None), ("1.15.0", "guardedStatic", "42", None),
    ("1.11.0", "explicitStatic", None, "function StaticPayment.extra"), ("1.15.0", "explicitStatic", "", "function extra"),
    ("1.11.0", "extensionStatic", "9", None), ("1.11.0", "conditionalStatic", None, "function StaticPayment.platform"),
]
build_cases = [
    ("1.10.9", "9999", "build", "false", "function markAvailable"), ("1.11.0", "1199", "build", "false", "function markAvailable"),
    ("1.11.0", "1200", "build", "true", None), ("1.11.0", "1200.1", "build", "true", None),
    ("1.11.0", None, "build", "false", "function markAvailable"), ("1.11.0", "invalid", "build", "false", "function markAvailable"),
    ("1.11.1", None, "build", "true", None),
    ("1.11.1", "1", "build", "true", None), ("2.0.0", "9999", "build", "false", "function markAvailable"),
    ("1.11.0", "1199", "buildClass", None, "type BuildGatedFeature"), ("1.11.0", "1200", "buildClass", "created", None),
    ("1.11.1", "1", "buildClass", "created", None),
]
fixtures = [(version, None, mode, expected, event) for version, mode, expected, event in cases] + build_cases
for index, (version, build, mode, expected, event) in enumerate(fixtures):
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
    if event is None:
        assert "AVK_EVENT " not in result.stderr, (mode, version, result.stderr)
    else:
        assert f"AVK_EVENT {event} " in result.stderr, (mode, version, result.stderr)
        assert "BundleConsumer.swift:" in result.stderr, (mode, version, result.stderr)
    print(f"PASS Bundle {version!r}, build {build!r}, {mode}: {result.returncode}")
PY
