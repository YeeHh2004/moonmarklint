"""Audit the actual Mooncakes archive without reading credentials or uploading."""
from pathlib import Path
import hashlib, json, re, subprocess, zipfile
root = Path(__file__).resolve().parent.parent
subprocess.run(["moon", "package"], cwd=root, check=True)
version = re.search(r'^version\s*=\s*"([^"]+)"', (root / "moon.mod").read_text(), re.M)[1]
archive = root / f"_build/publish/YeeHh2004-moonmarklint-{version}.zip"
required = {
    "moon.mod", "moon.pkg", "pkg.generated.mbti", "LICENSE", "NOTICE", "README.md",
    "types.mbt", "syntax.mbt", "inline.mbt", "engine.mbt", "fixes.mbt", "registry.mbt",
    "rules_block.mbt", "rules_inline.mbt", "unicode.mbt", "docs/API.md",
    "docs/COMPATIBILITY.md", "docs/VALIDATION.md", "docs/DEVELOPMENT.md",
    "docs/SECURITY.md", "docs/SELECTION.md", "docs/PROPOSAL.zh-CN.md",
    "examples/basic/main.mbt", "examples/fix/main.mbt", "examples/custom/main.mbt",
}
with zipfile.ZipFile(archive) as package:
    assert package.testzip() is None
    names = set(package.namelist())
    assert required <= names, f"Missing files: {required - names}"
    for name in names:
        path = Path(name)
        assert not path.is_absolute() and ".." not in path.parts
        assert not any(part in {".git", ".moon", ".mooncakes", "node_modules", "_build", "dist"} for part in path.parts)
        assert path.name not in {"credentials.json", "package-lock.json", ".env"}
        assert not name.startswith(("web/", "scripts/", "tests/", "bridge/", "cli/", "examples/consumer/", ".github/"))
    assert 'license = "MIT"' in package.read("moon.mod").decode()
print(json.dumps({"files": len(names), "bytes": archive.stat().st_size, "sha256": hashlib.sha256(archive.read_bytes()).hexdigest()}, indent=2))
