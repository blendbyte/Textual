#!/usr/bin/env python3
"""Run the v7 transcript reopen test on macOS with a local signing identity.

Example:
    python3 Tests/TranscriptHistory/run.py --team TEAMID --identity 'Apple Development'
The test builds a temporary, separately identified app and uses loopback IRC.
"""
import argparse
import os
from pathlib import Path
import plistlib
import socket
import subprocess
import tempfile
from threading import Thread


BUNDLE_ID = "local.textual.transcript-test"
TESTS = Path(__file__).resolve().parent
ROOT = TESTS.parents[1]


def replace_once(path, before, after):
    source = path.read_text()
    if source.count(before) != 1:
        raise RuntimeError(f"Test build hook no longer matches {path}")
    path.write_text(source.replace(before, after))


def prepare_checkout(target, team):
    subprocess.run(["rsync", "-a", "--exclude=.git", "--exclude=build/",
                    "--exclude=Build Results/", "--exclude=.tmp", "--exclude=xcuserdata/",
                    f"{ROOT}/", f"{target}/"], check=True)
    # The version-generation build phase needs one Git commit.
    subprocess.run(["git", "init", "-q", target], check=True)
    subprocess.run(["git", "-C", target, "-c", "user.name=Textual test",
                    "-c", "user.email=test@localhost", "commit", "-qm", "Test fixture",
                    "--allow-empty"], check=True)
    group = f"{team}.{BUNDLE_ID}"
    settings = target / "Configurations/Build/Standard Release/Textual.xcconfig"
    replace_once(settings, "TEXTUAL_BUNDLE_IDENTIFIER = com.codeux.apps.textual",
                 f"TEXTUAL_BUNDLE_IDENTIFIER = {BUNDLE_ID}")
    replace_once(settings, "8482Q6EPL6.com.codeux.apps.textual", group)
    for file in target.rglob("*.entitlements"):
        entitlements = plistlib.loads(file.read_bytes())
        if "com.apple.security.application-groups" in entitlements:
            entitlements["com.apple.security.application-groups"] = [group]
            file.write_bytes(plistlib.dumps(entitlements))
    # XPC helpers have their own defaults and sandbox containers.
    prefix = "com.codeux.app-utilities.Textual-"
    for directory, pattern in [("Sources/App/Classes", "*.m"), ("XPC Services", "project.pbxproj")]:
        for file in (target / directory).rglob(pattern):
            source = file.read_text()
            if prefix in source:
                file.write_text(source.replace(prefix, BUNDLE_ID + "."))
    # Exercise normal launch, world, XPC, menu and WebKit paths in a test-only
    # host. Keep migration and the single-instance prompt out of this fixture.
    main = target / "Sources/App/Classes/Others/main.m"
    replace_once(main, "[TXApplication checkForOtherCopiesOfTextualRunning] == NO", "NO")
    controller = target / "Sources/App/Classes/Controllers/TXMasterController.m"
    replace_once(controller, "[TPCSandboxMigration migrateResources];", "/* Fresh test profile. */")
    replace_once(controller, "NS_ASSUME_NONNULL_BEGIN",
                 '#include "../../../../Tests/TranscriptHistory/Reopen.m"\n\nNS_ASSUME_NONNULL_BEGIN')
    replace_once(controller, "- (void)applicationDidFinishLaunching\n{",
                 "- (void)applicationDidFinishLaunching\n{\n"
                 "    dispatch_async(dispatch_get_main_queue(), ^{ RunTranscriptProbe(self); });")


def serve(listener):
    connection, _ = listener.accept()
    with connection, connection.makefile("rb") as lines:
        nick = "Runner"

        def send(line):
            connection.sendall((line + "\r\n").encode())

        for raw in lines:
            line = raw.decode().rstrip()
            if line.startswith("CAP LS"):
                send(":fixture CAP * LS :")
            elif line.startswith("NICK "):
                nick = line.split()[1]
            elif line.startswith("USER "):
                send(f":fixture 001 {nick} :Welcome")
                send(f":fixture 005 {nick} CASEMAPPING=rfc1459 :are supported")
                send(f":fixture 376 {nick} :End of MOTD")
            elif line.startswith("PING "):
                send("PONG " + line[5:])
            elif line.startswith("PRIVMSG TestControl :"):
                phase = line.partition(" :")[2]
                tokens = {"initial": ["old", "repeat", "repeat"],
                          "reopen": ["reopen"], "manual": ["manual"]}[phase]
                for token in tokens:
                    send(f":ReplayPeer!user@localhost PRIVMSG {nick} :txprobe-{token}")


def run_fixture(executable):
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        Thread(target=serve, args=(listener,), daemon=True).start()
        env = dict(os.environ, TEXTUAL_TEST_PORT=str(listener.getsockname()[1]))
        run = subprocess.run([executable], env=env, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, timeout=240)
        print(run.stdout, end="", flush=True)
        run.check_returncode()
        if "PASS END TO END" not in run.stdout.splitlines():
            raise RuntimeError("The test app exited before completing the reopen checks")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--team", required=True)
    parser.add_argument("--identity", default="Apple Development")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="TextualTranscriptTest-") as temp:
        work = Path(temp)
        target = work / "source"
        prepare_checkout(target, args.team)
        signing = work / "Signing.xcconfig"
        signing.write_text("CODE_SIGN_STYLE = Manual\n")
        subprocess.run([
            "xcodebuild", "-workspace", "Textual.xcworkspace",
            "-scheme", "Textual (Standard Release)", "-configuration", "Release",
            "-destination", "generic/platform=macOS", "-derivedDataPath", work / "DerivedData",
            f"ARCHS={os.uname().machine}", "TEXTUAL_BUILT_WITH_LICENSE_MANAGER=0",
            f"CODE_SIGN_IDENTITY={args.identity}", f"DEVELOPMENT_TEAM={args.team}",
            "PROVISIONING_PROFILE_SPECIFIER=", "build"
        ], cwd=target, env=dict(os.environ, XCODE_XCCONFIG_FILE=str(signing)), check=True)
        run_fixture(target / "Build Results/Release/Textual.app/Contents/MacOS/Textual")


if __name__ == "__main__":
    main()
