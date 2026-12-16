"""Check the actual disk assembly script using temporary files only."""
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path


class RootfsAssembly(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.boot = self.dir / "boot"
        self.boot.write_bytes(b"boot")
        self.root = self.dir / "rootfs"
        self.image = self.dir / "disk"
        self.stub("ptgen", 'echo "512 512 1024 16777216"')

    def stub(self, name, body):
        path = self.dir / name
        path.write_text("#!/bin/sh -e\n" + body + "\n")
        path.chmod(0o755)

    def assemble(self):
        return subprocess.run(
            ["sh", "target/linux/amlogic/image/gen_aml_emmc_img.sh",
             self.image, self.boot, self.root, "1", "16"],
            env=dict(os.environ, PATH=f"{self.dir}:{os.environ['PATH']}", LC_ALL="C"),
            capture_output=True, text=True)

    def test_corrected_copy_and_fatal_errors(self):
        self.root.write_bytes(b"original")
        self.stub("e2fsck", """
case "$1" in
    -fp) printf corrected > "$2"; exit 1 ;;
    -fn) test "$(cat "$2")" = corrected ;;
    *) exit 8 ;;
esac""")
        result = self.assemble()
        self.assertEqual(result.returncode, 0, result.stderr)
        with self.image.open("rb") as disk:
            disk.seek(1024)
            self.assertEqual(disk.read(9), b"corrected")
        for failure in ("-fp", "-fn"):
            self.stub("e2fsck", f'if [ "$1" = {failure} ]; then exit 4; fi')
            self.assertEqual(self.assemble().returncode, 4)
        self.assertEqual(self.root.read_bytes(), b"original")
        self.assertFalse(list(self.dir.glob("disk.rootfs.*")))

    @unittest.skipUnless(shutil.which("mke2fs") and shutil.which("e2fsck"),
                         "needs e2fsprogs on Linux")
    def test_real_inode_padding(self):
        # Single ext4 block group with a 4 KiB bitmap and only 1024 inodes.
        subprocess.run(["mke2fs", "-q", "-F", "-t", "ext4", "-b", "4096", "-N", "1024",
                        "-O", "^metadata_csum", self.root, "16M"], check=True)
        with self.root.open("r+b") as fs:
            fs.seek(4096 + 4)  # first group descriptor, bg_inode_bitmap_lo
            bitmap = struct.unpack("<I", fs.read(4))[0]
            fs.seek(bitmap * 4096 + 4095)
            fs.write(b"\x00")
        before = subprocess.run(["e2fsck", "-fn", self.root], capture_output=True,
                                env=dict(os.environ, LC_ALL="C"))
        self.assertEqual(before.returncode, 4, before.stdout)
        self.assertIn(b"Padding at end of inode bitmap", before.stdout)
        result = self.assemble()
        self.assertEqual(result.returncode, 0, result.stderr)
        clean = self.dir / "extracted"
        with self.image.open("rb") as disk, clean.open("wb") as dst:
            disk.seek(1024)
            shutil.copyfileobj(disk, dst)
        subprocess.run(["e2fsck", "-fn", clean], check=True)
