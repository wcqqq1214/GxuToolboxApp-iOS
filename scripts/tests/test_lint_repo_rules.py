import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


LINT = Path(__file__).resolve().parents[1] / "lint-repo-rules.py"


class RepoRulesLintTests(unittest.TestCase):
    def write_clean_repo(self, root):
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        (root / "project.yml").write_text(
            "options:\n  deploymentTarget:\n    iOS: '18.0'\nsettings:\n  base:\n    SWIFT_VERSION: '6.0'\n    SWIFT_STRICT_CONCURRENCY: complete\n",
            encoding="utf-8",
        )
        pkg = root / "Packages/Demo"
        (pkg / "Sources/Demo").mkdir(parents=True)
        (pkg / "Tests/DemoTests").mkdir(parents=True)
        (pkg / "Package.swift").write_text(
            "// swift-tools-version: 6.0\nlet p = Package(platforms: [.iOS(.v18)])\n",
            encoding="utf-8",
        )
        (pkg / "Sources/Demo/CleanView.swift").write_text(
            'import SwiftUI\n'
            'struct CleanView: View {\n'
            '    @Namespace private var ns\n'
            '    let literal = ".glassEffect(.regular) ObservableObject UIScreen.main"\n'
            '    var body: some View {\n'
            '        VStack {\n'
            '            Text(literal).foregroundStyle(.primary)\n'
            '            GlassGroup { GlassButton("One", systemImage: "star") {} }\n'
            '            GlassGroup { HStack { GlassButton("A", systemImage: "star") {}.gxuGlassID("a", in: ns); GlassButton("B", systemImage: "heart") {}.gxuGlassID("b", in: ns) } }\n'
            '        }\n'
            '    }\n'
            '}\n',
            encoding="utf-8",
        )
        (pkg / "Tests/DemoTests/DemoTests.swift").write_text(
            "func helper() { print(\"allowed in tests\") }\n",
            encoding="utf-8",
        )
        (root / "Packages/GxuDesign/Sources/GxuDesign").mkdir(parents=True)
        (root / "Packages/GxuDesign/Sources/GxuDesign/Glass.swift").write_text(
            "func wrap() { _ = GlassEffectContainer(spacing: 8) { EmptyView() } }\n",
            encoding="utf-8",
        )
        (root / ".secrets").mkdir()
        (root / ".secrets/account.env.example").write_text("USER=\n", encoding="utf-8")

    def run_lint(self, root):
        return subprocess.run([sys.executable, str(LINT)], cwd=root, capture_output=True, text=True)

    def test_clean_repo_passes_and_string_literals_do_not_trigger(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.write_clean_repo(root)
            res = self.run_lint(root)
            self.assertEqual(res.returncode, 0, res.stderr)

    def test_violations_are_reported_with_file_and_line(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.write_clean_repo(root)
            bad = root / "Packages/Demo/Sources/Demo/BadView.swift"
            bad.write_text(
                "import SwiftUI\n"
                "final class VM: ObservableObject {\n"
                "    @Published var x = 0\n"
                "}\n"
                "struct BadView: View {\n"
                "    @StateObject private var vm = VM()\n"
                "    var body: some View {\n"
                "        NavigationView {\n"
                "            Text(\"hi\")\n"
                "                .foregroundColor(.red)\n"
                "                .cornerRadius(8)\n"
                "                .glassEffect(.regular, in: Capsule())\n"
                "                .toolbarBackground(.hidden)\n"
                "                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))\n"
                "            GlassGroup { HStack { GlassButton(\"A\", systemImage: \"star\") {}; GlassButton(\"B\", systemImage: \"heart\") {} } }\n"
                "        }\n"
                "        .onAppear { print(UIScreen.main.bounds) }\n"
                "    }\n"
                "}\n",
                encoding="utf-8",
            )
            (root / ".secrets/account.env").write_text("SECRET=1\n", encoding="utf-8")
            (root / "Packages/Demo/Package.swift").write_text(
                "// swift-tools-version: 5.9\nlet p = Package(platforms: [.iOS(.v17)])\n",
                encoding="utf-8",
            )
            res = self.run_lint(root)
            self.assertEqual(res.returncode, 1)
            err = res.stderr
            self.assertIn("BadView.swift:2: [modern-swiftui]", err)
            self.assertIn("BadView.swift:12: [glass-encapsulation]", err)
            self.assertIn("BadView.swift:13: [no-toolbar-background]", err)
            self.assertIn("BadView.swift:14: [list-row-insets]", err)
            self.assertIn("BadView.swift:15: [glass-group-id]", err)
            self.assertIn("BadView.swift:17: [no-bare-print]", err)
            self.assertIn(".secrets/account.env: secret files must never be committed", err)
            self.assertIn("Packages/Demo/Package.swift:1: must start with swift-tools-version 6.x", err)
            self.assertIn("Packages/Demo/Package.swift: must declare .iOS(.v18) platform baseline", err)


if __name__ == "__main__":
    unittest.main()
