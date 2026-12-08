#!/usr/bin/env python3
"""Install a staged or published Pod into a clean copy of the iOS Demo."""
import argparse
import functools
import http.server
import json
import os
import shutil
import subprocess
import tempfile
import threading
from contextlib import ExitStack
from pathlib import Path


def run(*args, cwd, env=None):
    subprocess.run(args, cwd=cwd, env=env, check=True)


def local_specs(work, archive, spec_file, stack):
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(archive.parent))
    server = stack.enter_context(http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    stack.callback(server.shutdown)
    spec = json.loads(spec_file.read_text())
    spec["source"]["http"] = f"http://127.0.0.1:{server.server_port}/{archive.name}"
    repo = work / "specs"
    dest = repo / "AppVersionKit" / spec["version"] / "AppVersionKit.podspec.json"
    dest.parent.mkdir(parents=True)
    dest.write_text(json.dumps(spec))
    run("git", "init", "-q", cwd=repo)
    run("git", "add", ".", cwd=repo)
    run("git", "-c", "user.name=Pod Consumer", "-c", "user.email=test@localhost",
        "commit", "-qm", "Candidate spec", cwd=repo)
    return repo.as_uri()


def check_installed_checker(demo):
    checker = demo / "Pods/AppVersionKit/Plugins/app-availability-check"
    source = "AppVersionDemo/DemoFeatures.swift"
    args = [str(checker), "--build", "1", source]
    for options, feature_b_level, expected_code in [
        ([], "error", 1),
        (["--severity", "warning"], "warning", 0),
    ]:
        below_min = subprocess.run([*args, *options, "--version", "1.9.9"], cwd=demo, capture_output=True, text=True)
        if (below_min.returncode != expected_code or ": warning: featureA() requires" not in below_min.stdout
                or f": {feature_b_level}: featureB() requires" not in below_min.stdout):
            raise SystemExit(f"Unexpected checker result ({below_min.returncode}): {below_min.stdout}{below_min.stderr}")
    run(*args, "--version", "2.5.0", cwd=demo)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--archive", type=Path, help="Test this ZIP and its adjacent generated podspec")
    source.add_argument("--specs-repo", help="Install the published version from this CocoaPods Specs repo")
    parser.add_argument("--version", required=True)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--result", required=True, type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    result = args.result.resolve()
    with tempfile.TemporaryDirectory(prefix="avk-pod-") as temp, ExitStack() as stack:
        work = Path(temp)
        demo = work / "Demo"
        shutil.copytree(root / "Demo", demo, ignore=shutil.ignore_patterns("xcuserdata", "project.xcworkspace"))
        shutil.copytree(root / "Tests/PodConsumer", demo, dirs_exist_ok=True)
        specs = args.specs_repo
        if args.archive:
            archive = args.archive.resolve(strict=True)
            specs = local_specs(work, archive, archive.with_name("AppVersionKit.podspec.json"), stack)
        env = dict(os.environ, AVK_VERSION=args.version, AVK_SPECS_SOURCE=specs,
                   CP_HOME_DIR=str(work / "home"), CP_REPOS_DIR=str(work / "home/repos"),
                   CP_CACHE_DIR=str(work / "cache"), COCOAPODS_DISABLE_STATS="true")
        run("ruby", "configure.rb", cwd=demo, env=env)
        gemfile = work / "Gemfile"
        gemfile.write_text("source 'https://rubygems.org'\n"
                           "gem 'cocoapods-appversionkit', path: ENV.fetch('AVK_PLUGIN_ROOT')\n")
        env.update(BUNDLE_GEMFILE=str(gemfile), BUNDLE_FROZEN="false", AVK_PLUGIN_ROOT=str(root))
        run("bundle", "lock", "--local", cwd=demo, env=env)
        install = ["bundle", "exec", "pod", "install"]
        run(*install, cwd=demo, env=env)
        project_file = demo / "AppVersionDemo.xcodeproj/project.pbxproj"
        installed = project_file.read_bytes()
        run(*install, cwd=demo, env=env)
        if project_file.read_bytes() != installed:
            raise SystemExit("Repeated Pod installation changed the Xcode project")
        build = ["xcodebuild", "build", "-workspace", "AppVersionDemo.xcworkspace", "-scheme", "AppVersionDemo",
                 "-destination", f"platform=iOS Simulator,id={args.simulator}", "-derivedDataPath", str(work / "derived"),
                 "ENABLE_USER_SCRIPT_SANDBOXING=YES", "MARKETING_VERSION=1.9.9", "-quiet"]
        blocked = subprocess.run(build, cwd=demo, env=env, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True)
        if (not blocked.returncode or ": error: featureB() requires" not in blocked.stdout
                or ": warning: featureA() requires" not in blocked.stdout):
            raise SystemExit(f"Expected call-site diagnostics from the app target:\n{blocked.stdout}")
        run(*build, "APP_AVAILABILITY_SEVERITY=warning", cwd=demo, env=env)
        check_installed_checker(demo)
        run("xcodebuild", "test", "-workspace", "AppVersionDemo.xcworkspace", "-scheme", "AppVersionDemo",
            "-destination", f"platform=iOS Simulator,id={args.simulator}", "-parallel-testing-enabled", "NO",
            "-derivedDataPath", str(work / "derived"), "-resultBundlePath", str(result), "-quiet", cwd=demo, env=env)
        summary = json.loads(subprocess.check_output(
            ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(result)]))
        if summary["passedTests"] < 7 or summary["failedTests"] or summary["skippedTests"]:
            raise SystemExit(f"Incomplete CocoaPods verification: {summary}")
        podfile = demo / "Podfile"
        podfile.write_text(podfile.read_text().replace("plugin 'cocoapods-appversionkit'\n", ""))
        run(*install, cwd=demo, env=env)
        if b"[CP-User] Check AppVersionKit availability" in project_file.read_bytes():
            raise SystemExit("Removing the Podfile plugin left a stale build phase")
        print(f"AppVersionKit {args.version}: {summary['passedTests']} CocoaPods tests passed", flush=True)


if __name__ == "__main__":
    main()
