import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
GRINCH = "/Applications/Grinch.app/Contents/MacOS/Grinch"


class GrinchTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home, self.repo = self.root / "home", self.root / "repo"
        self.config = self.home / ".config/grinch"
        self.bin = self.home / ".local/bin"
        self.env = dict(os.environ, HOME=str(self.home), PATH=f"{self.bin}:{os.environ['PATH']}")
        shutil.copytree(ROOT / "scripts", self.repo / "scripts")
        shutil.copytree(ROOT / "grinch", self.repo / "grinch")
        # Mirrors a Mac where Default is a personal profile, so directory-based
        # routing would pick the wrong one.
        self.chrome = self.home / "Library/Application Support/Google/Chrome"
        self.write_profiles({"Default": "Your Chrome", "Profile 1": "datadoghq.com",
                             "Profile 2": "ddog-gov.com"})
        # Keep the installer's reload from signalling the real Grinch.
        self.bin.mkdir(parents=True)
        self.pkill_log = self.root / "pkill.log"
        (self.bin / "pkill").write_text(f'#!/bin/bash\nprintf "%s\\n" "$*" >> "{self.pkill_log}"\n')
        (self.bin / "pkill").chmod(0o755)

    def write_profiles(self, names):
        for directory in names:
            (self.chrome / directory).mkdir(parents=True, exist_ok=True)
        cache = {directory: {"name": name} for directory, name in names.items()}
        (self.chrome / "Local State").write_text(json.dumps({"profile": {"info_cache": cache}}))

    def command(self, args, expected=0, answer=None):
        result = subprocess.run(args, env=self.env, input=answer, text=True,
                                capture_output=True, timeout=15)
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
        return result.stdout

    def script(self, name, *args, expected=0, answer=None):
        return self.command(["bash", str(self.repo / "scripts" / name), *args], expected, answer)

    def install(self):
        self.script("install-grinch.sh", answer="y\n")

    def snapshot(self):
        return {str(p.relative_to(self.root)): (p.stat().st_mode, p.stat().st_mtime_ns,
                p.read_bytes() if p.is_file() else None) for p in self.root.rglob("*")}

    def test_dry_runs_write_nothing(self):
        before = self.snapshot()
        self.script("install-grinch.sh", "--dry-run")
        self.assertEqual(self.snapshot(), before)
        self.install()
        shutil.rmtree(self.repo / "grinch")
        before = self.snapshot()
        self.script("sync-grinch.sh", "--dry-run")
        self.script("sync-all.sh", "--dry-run")
        self.assertEqual(self.snapshot(), before)

    def test_install_and_config_only_sync(self):
        self.install()
        self.assertTrue(os.access(self.bin / "open-gov", os.X_OK))
        self.assertEqual(self.pkill_log.read_text(), "-HUP -x Grinch\n")
        self.assertEqual((self.bin / "open-gov").read_bytes(), (ROOT / "grinch/open-gov").read_bytes())
        (self.config / "grinch.js").write_text("module.exports = { default: null };\n")
        (self.config / "private.json").write_text("not configuration")
        self.script("sync-grinch.sh")
        self.assertEqual((self.config / "grinch.js").read_bytes(),
                         (self.repo / "grinch/grinch.js").read_bytes())
        self.assertFalse((self.repo / "grinch/private.json").exists())
        self.assertFalse((self.repo / "grinch/.ai-config-managed").exists())

    def test_missing_config_and_invalid_arguments(self):
        self.script("sync-grinch.sh", expected=1)
        self.script("install-grinch.sh", "--invalid", expected=2)
        self.script("sync-grinch.sh", "--dry-run", "extra", expected=2)
        self.script("install-grinch.sh", answer="n\n", expected=1)
        self.assertFalse(self.config.exists())
        self.install()
        (self.config / "grinch.js").unlink()
        self.script("sync-grinch.sh", expected=1)

    def test_competing_configs_and_symlinks(self):
        conflict = self.home / ".grinch.js"
        conflict.touch()
        before = self.snapshot()
        self.script("install-grinch.sh", "--dry-run", expected=1)
        self.assertEqual(self.snapshot(), before)
        conflict.unlink()
        self.install()
        (self.home / ".config/grinch.js").symlink_to(self.root / "missing")
        self.script("sync-grinch.sh", expected=1)
        (self.home / ".config/grinch.js").unlink()
        (self.config / "grinch.js").unlink()
        (self.config / "grinch.js").symlink_to(ROOT / "grinch/grinch.js")
        self.script("sync-grinch.sh", expected=1)

    def test_missing_profile_and_nonregular_targets(self):
        self.write_profiles({"Default": "Your Chrome", "Profile 1": "datadoghq.com"})
        self.script("install-grinch.sh", "--dry-run", expected=1)
        self.assertFalse(self.config.exists())
        self.write_profiles({"Profile 1": "datadoghq.com", "Profile 2": "ddog-gov.com",
                             "Profile 3": "ddog-gov.com"})
        self.script("install-grinch.sh", "--dry-run", expected=1)
        self.write_profiles({"Profile 1": "datadoghq.com", "Profile 2": "ddog-gov.com"})
        self.config.mkdir(parents=True)
        (self.config / "grinch.js").mkdir()
        self.script("install-grinch.sh", "--dry-run", expected=1)
        (self.config / "grinch.js").rmdir()
        (self.config / ".ai-config-managed").symlink_to(self.root / "missing")
        self.script("install-grinch.sh", "--dry-run", expected=1)

    def test_gov_launcher(self):
        self.install()
        mock = self.bin / "open"
        mock.write_text('#!/bin/bash\nprintf "%s\\n" "$@"\n')
        mock.chmod(0o755)
        url = "https://identity.example/login?a=1&b=two%20words"
        output = self.command([str(self.bin / "open-gov"), url])
        self.assertEqual(output.splitlines(), ["-na", "Google Chrome", "--args",
                         "--profile-directory=Profile 2", url])
        # Complex but valid URLs pass through unchanged
        for complex_url in [
            "https://user@xn--example-8va.com:8443/../../",
            "http://fed.dog:8080/a",
        ]:
            with self.subTest(url=complex_url):
                output = self.command([str(self.bin / "open-gov"), complex_url])
                self.assertEqual(output.splitlines(), ["-na", "Google Chrome", "--args",
                                 "--profile-directory=Profile 2", complex_url])
        for args in [[], ["--help"], ["file:///tmp/test"], ["https://"], ["https:///path"],
                     ["https://example.com/a b"], [url, url]]:
            self.command([str(self.bin / "open-gov"), *args], expected=2)
        self.write_profiles({"Profile 1": "datadoghq.com", "Profile 2": "renamed"})
        self.command([str(self.bin / "open-gov"), url], expected=1)
        self.write_profiles({"Profile 1": "datadoghq.com", "Profile 2": "ddog-gov.com"})
        (self.chrome / "Profile 2").rmdir()
        self.command([str(self.bin / "open-gov"), url], expected=1)

    def test_native_routes(self):
        self.install()
        self.command([GRINCH, "--validate"])
        gov = ["https://ddog-gov.com", "https://login.ddog-gov.com/a", "https://fed.dog",
               "https://vault.fed.dog/a", "https://FED.DOG/login", "http://fed.dog:8080/a",
               "https://console.amazonaws-us-gov.com",
               "https://us-gov-west-1.console.amazonaws-us-gov.com/ecs",
               "https://d-9067f50546.awsapps.com/start/#/?tab=accounts"]
        personal = ["https://github.com/LieseOnLife", "https://github.com/LieseOnLife/",
                    "https://github.com/LieseOnLife/ai_config/pull/18",
                    "https://github.com/lieseonlife/ai_config/issues?q=is%3Aopen",
                    "https://discord.com/channels/@me", "https://discord.gg/abc123",
                    "https://canary.discord.com/app", "https://cdn.discordapp.com/a.png",
                    "https://media.discordapp.net/a.png"]
        commercial = ["https://datadoghq.com", "https://prod.dog", "https://vault.prod.dog",
                      "https://staging.dog", "https://ddbuild.io", "https://ci.ddbuild.io",
                      "https://github.com/DataDog", "https://github.com/ddoghq/cloud-inventory/pull/130",
                      "https://github.com/LieseOnLifeX", "https://github.com/foo/LieseOnLife",
                      "https://api.github.com/repos/LieseOnLife/ai_config",
                      "https://datadoghq.atlassian.net/wiki", "https://example.com",
                      "https://notfed.dog", "https://fed.dog.example.com",
                      "https://ddog-gov.com.example.com", "https://example.com/?next=fed.dog",
                      "https://awsapps.com", "https://console.aws.amazon.com",
                      "https://amazonaws-us-gov.com.example.com",
                      "https://d-9067f50546.awsapps.com.example.com",
                      "https://notdiscord.com", "https://discord.com.example.com",
                      "https://example.com/?next=discord.gg"]
        for url in gov + personal + commercial:
            with self.subTest(url=url):
                output = self.command([GRINCH, "--test", url])
                fields = dict(line.split(":", 1) for line in output.splitlines() if ":" in line)
                self.assertEqual(fields["Browser"].strip(), "com.google.Chrome")
                profile = ("Profile 2" if url in gov else
                           "Default" if url in personal else "Profile 1")
                self.assertEqual(fields["Args"].strip(), f"--profile-directory={profile}")
                self.assertEqual(fields["Final"].strip(), url)


if __name__ == "__main__":
    unittest.main()
