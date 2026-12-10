"""Package one clean revision with the compiled engine and deterministic checksums."""
from pathlib import Path
import hashlib, json, subprocess, zipfile
root = Path(__file__).resolve().parent.parent
def git(*args): return subprocess.check_output(["git", *args], cwd=root).decode().strip()
assert not git("status", "--porcelain"), "Commit changes before packaging a release"
subprocess.run(["node", "scripts/build.mjs"], cwd=root, check=True)
info = json.loads((root / "web/build-info.json").read_text(encoding="utf-8"))
assert info["sourceCommit"] == git("rev-parse", "HEAD") and not info["dirty"]
assert info["engineSha256"] == hashlib.sha256((root / "web/moonmarklint.mjs").read_bytes()).hexdigest()
names = set(git("ls-files").splitlines())
names.update({"web/moonmarklint.mjs", "web/build-info.json", "web/LICENSE.txt", "web/THIRD-PARTY-NOTICES.txt"})
for name in names:
    path = Path(name)
    assert not path.is_absolute() and ".." not in path.parts
    assert not any(part in {".git", ".moon", ".mooncakes", "node_modules", "_build", "dist"} for part in path.parts)
    assert path.name not in {"credentials.json", ".env"}
data = {name: (root / name).read_bytes() for name in sorted(names)}
data["RELEASE.json"] = (json.dumps(info, ensure_ascii=False, indent=2) + "\n").encode()
data["FILES.sha256"] = "".join(f"{hashlib.sha256(content).hexdigest()}  {name}\n" for name, content in sorted(data.items())).encode()
version = info["version"]; out = root / "dist"; out.mkdir(exist_ok=True); archive = out / f"moonmarklint-{version}.zip"
with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as output:
    for name, content in sorted(data.items()):
        entry = zipfile.ZipInfo(f"moonmarklint-{version}/{name}", date_time=(1980, 1, 1, 0, 0, 0)); entry.compress_type = zipfile.ZIP_DEFLATED; entry.external_attr = 0o100644 << 16; output.writestr(entry, content)
with zipfile.ZipFile(archive) as package: assert package.testzip() is None
checksum = f"{hashlib.sha256(archive.read_bytes()).hexdigest()}  {archive.name}\n"; (out / "SHA256SUMS.txt").write_text(checksum, encoding="utf-8")
print(json.dumps({"archive": str(archive), "sourceCommit": info["sourceCommit"], "files": len(data)}, ensure_ascii=False)); print(checksum, end="")
