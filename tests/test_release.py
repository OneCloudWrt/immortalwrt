import json
import os
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path


class ReleaseTests(unittest.TestCase):
    def test_release_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "out"
            out.mkdir()
            tag = "v25.12.2-r42.1"
            images = [f"onecloud-{tag}.{ext}" for ext in ("burn.img.xz", "img.gz", "sysupgrade.tar")]
            for ext in ("burn.img.xz", "img.gz", "sysupgrade.tar", "txt"):
                (out / f"immortalwrt-onecloud-emmc.{ext}").write_text(ext)
            (out / "build-info.json").write_text(json.dumps(dict(
                tag=tag, kernel="6.12.103", openclash="test", mihomo="vtest",
                lan_ip="10.0.0.5", gateway="10.0.0.1")))

            # Run the final packaging block with disposable images.
            build = Path("scripts/build.sh").read_text()
            package = build[build.rindex("(\n    cd out\n"):]
            subprocess.run(["bash", "-ec", package], cwd=tmp, check=True,
                           env=dict(os.environ, tag=tag), capture_output=True)
            sums = out / "sha256sums.txt"
            self.assertEqual([line.split()[1] for line in sums.read_text().splitlines()], images)

            workflow = Path(".github/workflows/build.yml").read_text()
            publish = textwrap.dedent(workflow.split("working-directory: out")[1].split("run: |")[1])
            env = dict(TAG=tag, RUNNER_TEMP=tmp, GITHUB_SERVER_URL="https://github.com",
                       GH_REPO="owner/repo", GITHUB_SHA="abc", GITHUB_RUN_ID="42",
                       PATH=os.environ["PATH"])

            def release():
                mock = 'gh() { printf "%s\\n" "$@" > args; }\n'
                return subprocess.run(["bash", "-eo", "pipefail", "-c", mock + publish],
                                      env=env, cwd=out, capture_output=True, text=True)

            result = release()
            self.assertEqual(result.returncode, 0, result.stderr)
            args = (out / "args").read_text().splitlines()
            self.assertEqual(args[:args.index("--target")],
                             ["release", "create", tag, *images, sums.name])
            notes = Path(args[args.index("--notes-file") + 1]).read_text()
            for value in (tag, "10.0.0.5", "10.0.0.1", "6.12.103", "OpenClash test", "预装 mihomo vtest"):
                self.assertIn(value, notes)

            (out / "args").unlink()
            (out / images[0]).write_text("corrupt")
            self.assertNotEqual(release().returncode, 0)
            (out / images[0]).unlink()
            sums.write_text(sums.read_text().splitlines(keepends=True)[1])
            self.assertNotEqual(release().returncode, 0)
            self.assertFalse((out / "args").exists())
