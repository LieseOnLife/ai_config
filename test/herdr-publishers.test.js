import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readlinkSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const source = fileURLToPath(new URL("..", import.meta.url));
const cases = [
  ["omp", "ts", ".omp/agent/extensions", "omp/agent/extensions"],
  ["pi", "ts", ".pi/agent/extensions", "pi/extensions"],
  ["claude", "js", ".claude/hooks", "claude/hooks"],
  ["codex", "js", ".codex/hooks", "codex/hooks"],
];

function command(args, home, repo, input = "") {
  const result = spawnSync(args[0], args.slice(1), { cwd: repo, input, encoding: "utf8", env: { ...process.env, HOME: home } });
  assert.equal(result.status, 0, `${args.join(" ")}: ${result.stdout}\n${result.stderr}`);
  return result;
}

for (const [agent, ext, liveDir, backupDir] of cases) {
  test(`${agent} installer migrates only identical publishers and sync leaves them out`, () => {
    const tmp = mkdtempSync(path.join(tmpdir(), "ai-config-publishers-"));
    const home = path.join(tmp, "home"), repo = path.join(tmp, "ai_config");
    const scripts = path.join(repo, "scripts");
    const publisher = path.join(home, "repos/herdr-workstreams/publishers", agent, `herdr-glance.${ext}`);
    const live = path.join(home, liveDir, `herdr-glance.${ext}`);
    const backup = path.join(repo, backupDir, `herdr-glance.${ext}`);
    try {
      mkdirSync(scripts, { recursive: true });
      mkdirSync(path.dirname(publisher), { recursive: true });
      mkdirSync(path.dirname(live), { recursive: true });
      mkdirSync(path.dirname(backup), { recursive: true });
      mkdirSync(path.join(repo, "codex/skills"), { recursive: true });
      writeFileSync(path.join(repo, "codex/skills-from-pi.txt"), "");
      for (const script of [`install-${agent}.sh`, `sync-${agent}.sh`, "herdr-glance-link.sh"]) {
        copyFileSync(path.join(source, "scripts", script), path.join(scripts, script));
      }
      command(["git", "init", "-q"], home, repo);
      writeFileSync(publisher, "publisher source\n");
      writeFileSync(live, "publisher source\n");
      const install = ["bash", path.join(scripts, `install-${agent}.sh`)];
      command([...install, "--dry-run"], home, repo);
      assert.equal(lstatSync(live).isSymbolicLink(), false);
      command(install, home, repo, "y\n");
      assert.equal(readlinkSync(live), publisher);
      command(["bash", path.join(scripts, `sync-${agent}.sh`)], home, repo);
      assert.equal(existsSync(backup), false);
      rmSync(live);
      writeFileSync(live, "custom publisher\n");
      command(install, home, repo, "y\n");
      assert.equal(readFileSync(live, "utf8"), "custom publisher\n");
      command(["bash", path.join(scripts, `sync-${agent}.sh`)], home, repo);
      assert.equal(existsSync(backup), false);
      rmSync(live);
      symlinkSync(path.join(tmp, "other"), live);
      command(install, home, repo, "y\n");
      assert.equal(readlinkSync(live), path.join(tmp, "other"));
      rmSync(live);
      rmSync(publisher);
      const missing = command(install, home, repo, "y\n");
      assert.match(missing.stderr, /Glance publisher missing/);
      assert.equal(existsSync(live), false);
      writeFileSync(publisher, "publisher source\n");
      command(install, home, repo, "y\n");
      assert.equal(readlinkSync(live), publisher);
    } finally { rmSync(tmp, { recursive: true, force: true }); }
  });
}
