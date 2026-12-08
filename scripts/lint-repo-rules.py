import json
import os
import re
import subprocess
import sys
from pathlib import Path

import tree_sitter_yaml
from tree_sitter import Language, Parser


EXCLUDED_SWIFT_PREFIXES = (".agents/", "scripts/")
YAML_PARSER = Parser(Language(tree_sitter_yaml.language()))


def resolve_swift():
    configured = os.environ.get("DEVELOPER_DIR")
    candidates = [configured] if configured else []
    candidates.extend(["/Applications/Xcode.app/Contents/Developer", "/Applications/Xcode-beta.app/Contents/Developer"])
    if not configured:
        swift = Path(subprocess.check_output(["xcrun", "--find", "swift"], text=True).strip())
        if (swift.parent.parent / "lib/swift/host/SwiftParser.swiftmodule").exists():
            return swift, os.environ.copy()
    for developer_dir in candidates:
        if not developer_dir or not Path(developer_dir).is_dir():
            continue
        env = os.environ.copy()
        env["DEVELOPER_DIR"] = developer_dir
        swift = Path(subprocess.check_output(["xcrun", "--find", "swift"], text=True, env=env).strip())
        if (swift.parent.parent / "lib/swift/host/SwiftParser.swiftmodule").exists():
            return swift, env
    swift = Path(subprocess.check_output(["xcrun", "--find", "swift"], text=True).strip())
    return swift, os.environ.copy()


def is_production_swift(path):
    if not path.endswith(".swift") or path.startswith(EXCLUDED_SWIFT_PREFIXES):
        return False
    parts = Path(path).parts
    if parts[0] in {"AppTests", "UITests"}:
        return False
    if parts[0] == "Packages" and "Tests" in parts:
        return False
    return parts[0] in {"App", "Widget", "Packages"}


def scan_swift_rules(paths):
    if not paths:
        return {}
    swift, env = resolve_swift()
    host = swift.parent.parent / "lib/swift/host"
    scanner = Path(__file__).with_name("lint-swift-rules.swift").resolve()
    output = subprocess.check_output([
        str(swift), "-I", str(host), "-L", str(host), "-Xlinker", "-rpath", "-Xlinker", str(host),
        str(scanner), *paths,
    ], env=env)
    return json.loads(output)


def yaml_mapping_values(source_bytes):
    root = YAML_PARSER.parse(source_bytes).root_node
    if root.has_error:
        raise ValueError("could not parse project.yml")
    values = {}

    def walk(node, prefix):
        if node.type == "block_mapping_pair":
            key_node = node.child_by_field_name("key")
            val_node = node.child_by_field_name("value")
            if key_node is not None:
                key = key_node.text.decode("utf-8").strip().strip("'\"")
                full_key = f"{prefix}.{key}" if prefix else key
                if val_node is not None:
                    if val_node.type in {"flow_node", "plain_scalar", "double_quote_scalar", "single_quote_scalar"}:
                        values[full_key] = val_node.text.decode("utf-8").strip().strip("'\"")
                    for child in val_node.named_children:
                        walk(child, full_key)
                return
        for child in node.named_children:
            walk(child, prefix)

    walk(root, "")
    return values


def check_manifests(root, paths):
    project_yml = root / "project.yml"
    if project_yml.is_file():
        values = yaml_mapping_values(project_yml.read_bytes())
        target_ios = values.get("options.deploymentTarget.iOS", "")
        if target_ios != "18.0":
            yield f"project.yml: deploymentTarget.iOS must be '18.0' (got {target_ios!r})"
        swift_ver = values.get("settings.base.SWIFT_VERSION", "")
        if swift_ver != "6.0":
            yield f"project.yml: SWIFT_VERSION must be '6.0' (got {swift_ver!r})"
        strict = values.get("settings.base.SWIFT_STRICT_CONCURRENCY", "")
        if strict != "complete":
            yield f"project.yml: SWIFT_STRICT_CONCURRENCY must be 'complete' (got {strict!r})"

    for rel in sorted(p for p in paths if re.fullmatch(r"Packages/[^/]+/Package\.swift", p)):
        text = (root / rel).read_text(encoding="utf-8")
        first_line = text.splitlines()[0] if text else ""
        if not re.fullmatch(r"// swift-tools-version: 6\.[0-9]+", first_line):
            yield f"{rel}:1: must start with swift-tools-version 6.x"
        if ".iOS(.v18)" not in text:
            yield f"{rel}: must declare .iOS(.v18) platform baseline"


def check_sensitive_paths(paths):
    for rel in paths:
        p = Path(rel)
        if ".secrets" in p.parts and not rel.endswith(".example"):
            yield f"{rel}: secret files must never be committed"
        if "Fixtures/raw" in rel:
            yield f"{rel}: raw fixtures must never be committed"


def violations(root, paths):
    yield from check_sensitive_paths(paths)
    yield from check_manifests(root, paths)
    prod_swift = sorted(p for p in paths if is_production_swift(p))
    findings = scan_swift_rules([str(root / p) for p in prod_swift])
    for full_path, items in sorted(findings.items()):
        rel = os.path.relpath(full_path, root)
        for item in items:
            yield f"{rel}:{item['line']}: [{item['rule']}] {item['message']}"


def main():
    root = Path.cwd().resolve()
    files = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"])
    paths = sorted({
        path for path in os.fsdecode(files).split("\0")
        if path and (root / path).is_file()
    })
    failed = False
    for message in violations(root, paths):
        print(message, file=sys.stderr)
        failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
