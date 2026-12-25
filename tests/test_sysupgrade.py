"""Exercise the firmware hooks on disposable files. Never open real block devices."""
import gzip
import hashlib
import io
import shutil
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path


class SysupgradeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.image = self.base / "firmware.bin"
        self.payload = {
            "boot.scr": bytes.fromhex("27051956") + b"script",
            "uImage": bytes.fromhex("27051956") + b"kernel",
            "dtb": bytes.fromhex("d00dfeed") + b"\x002thunder,onecloud\x00amlogic,meson8b\x00",
            "rootfs.gz": gzip.compress(bytes(1080) + bytes.fromhex("53ef") + bytes(1024 * 1024 - 1082)),
        }
        self.pack()
        self.sys = self.base / "sys/class/block/mmcblk1"
        for part in ("", "p1", "p2"):
            node = self.sys.parent / ("mmcblk1" + part)
            (node / "holders").mkdir(parents=True)
            (node / "dev").write_text("179:" + (part[-1:] or "0"))
            (node / "ro").write_text("0")
            if part:
                (node / "partition").write_text(part[-1])
                (self.sys / node.name).symlink_to(node)
        for key, value in {"device/type": "MMC", "device/cid": "a"*32, "removable": "0",
                           "size": "15500000", "mmcblk1p1/start": "32768",
                           "mmcblk1p1/size": "524288", "mmcblk1p2/start": "557056",
                           "mmcblk1p2/size": "14000000"}.items():
            path = self.sys / key
            path.parent.mkdir(exist_ok=True)
            path.write_text(value)
        self.write("tmp/sysinfo/board_name", "thunder,onecloud")
        self.write("proc/self/mountinfo", "1 2 179:2 / / rw - ext4 /dev/root rw\n"
                   "2 3 0:1 / /tmp rw - tmpfs tmpfs rw\n")
        self.write("proc/swaps", "Filename\n")
        self.write("proc/meminfo", "MemAvailable: 800000 kB\n")
        for name in ("mmcblk1", "mmcblk1p1", "mmcblk1p2"):
            self.write("dev/" + name, "untouched")

        lib = Path("files/usr/lib/onecloud-disk.sh").read_text()
        script = Path("files/lib/upgrade/platform.sh").read_text()
        script = script.replace(". /usr/lib/onecloud-disk.sh", lib)
        (self.base / "var/run").mkdir(parents=True)
        for prefix in ("/tmp/", "/var/run/", "/sys/", "/proc/", "/dev/mmc", "/dev/$node"):
            script = script.replace(prefix, str(self.base) + prefix)
        self.script = script.replace(" -b ", " -f ")
        self.mocks = """
ONECLOUD_ROOT_BYTES=1048576
df() {
    echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'
    echo "tmpfs 512000 0 ${FREE_KIB-512000} 0% /tmp"
}
mount() {
    if [ "$2" = vfat ] && [ "$3" = "$PWD/dev/mmcblk1p1" ]; then
        for file in boot.scr uImage dtb; do echo old > "$4/$file"; done
        if [ -n "$BAD_BOOT" ]; then
            rm "$4/$BAD_BOOT"
            mkdir "$4/$BAD_BOOT"
        fi
    elif [ "$2" = ext4 ]; then
        mkdir -p "$4/sbin" "$4/lib/upgrade" "$4/etc/uci-defaults"
        touch "$4/sbin/init" "$4/etc/uci-defaults/99-onecloud-init"
        chmod +x "$4/sbin/init"
        echo platform > "$4/lib/upgrade/platform.sh"
    fi
}
umount() { :; }
sync() { :; }
e2fsck() { :; }
resize2fs() { :; }
dd() {
    case "$1" in
        of=*) [ "${1#of=}" = "$PWD/dev/mmcblk1p2" ] || exit 23
              [ "$2" = bs=1M ] && [ "$4" = count=1 ] || exit 24
              head -c 1048576 > "${1#of=}" ;;
        *) command dd "$@" ;;
    esac
}
"""

    def pack(self, corrupt=False, reverse=False):
        sums = "".join(f"{hashlib.sha256(data).hexdigest()}  {name}\n"
                       for name, data in self.payload.items())
        with tarfile.open(self.image, "w", format=tarfile.USTAR_FORMAT) as archive:
            members = {"CONTROL": sums.encode(), **self.payload}
            for name in reversed(members) if reverse else members:
                data = members[name]
                member = tarfile.TarInfo("sysupgrade-thunder_onecloud/" + name)
                if corrupt and name == "uImage":
                    data += b"bad"
                member.size = len(data)
                archive.addfile(member, io.BytesIO(data))

    def write(self, name, data):
        path = self.base / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(data)

    def shell(self, command='platform_check_image "$PWD/firmware.bin"', code=0):
        shell = ["busybox", "ash"] if shutil.which("busybox") else ["bash"]
        result = subprocess.run([*shell, "-c", self.script + self.mocks + command],
                                cwd=self.base, text=True, capture_output=True)
        self.assertEqual(result.returncode, code, result.stderr)

    def test_validation(self):
        self.shell()
        self.pack(reverse=True)
        self.shell()
        self.pack(corrupt=True)
        self.shell(code=74)
        self.payload["dtb"] = bytes.fromhex("d00dfeed") + b"foreign"
        self.pack()
        self.shell(code=74)
        self.image.write_bytes(b"raw disk image")
        self.shell(code=74)

    def test_fast_preflight(self):
        # platform_check_image must not run full decompression synchronously under procd.
        self.shell('onecloud_check_root() { exit 1; }\nplatform_check_image "$PWD/firmware.bin"')
        self.pack(corrupt=True)
        self.shell(code=74)
        self.payload["rootfs.gz"] = gzip.compress(b"short")
        self.pack()
        self.shell(code=74)
        self.payload["rootfs.gz"] = b"not-gzip" + bytes(20)
        self.pack()
        self.shell(code=74)

    def test_geometry(self):
        (self.sys / "mmcblk1p1/start").write_text("221184")
        self.shell(code=74)
        (self.sys / "mmcblk1p2/start").write_text("745472")
        self.shell()
        self.write("proc/self/mountinfo", "1 2 179:2 / / rw - ext4 /dev/root rw\n"
                   "2 3 0:1 / /tmp rw - tmpfs tmpfs rw\n3 2 179:1 / /boot rw - vfat boot rw\n")
        self.shell(code=74)
        self.write("proc/self/mountinfo", "1 2 8:2 / / rw - ext4 /dev/sda2 rw\n")
        self.shell(code=74)

    def flash(self, extra="", code=0):
        self.shell('platform_pre_upgrade "$PWD/firmware.bin"\n'
                   'echo "1 2 0:1 / / rw - tmpfs tmpfs rw" > proc/self/mountinfo\n'
                   + extra + '\nplatform_do_upgrade "$PWD/firmware.bin"\nexit 0', code)

    def test_flash_and_restore(self):
        with tarfile.open(self.base / "backup.tgz", "w:gz"):
            pass
        self.flash('UPGRADE_BACKUP="$PWD/backup.tgz"')
        work = self.base / "tmp/onecloud-upgrade"
        self.assertEqual((work / "root/sysupgrade.tgz").read_bytes(),
                         (self.base / "backup.tgz").read_bytes())
        self.write("shadow", "root:existing:0:0:99999:7:::\n")
        for path in Path("files/etc/uci-defaults").glob("*onecloud*"):
            script = path.read_text().replace("/sysupgrade.tgz", str(work / "root/sysupgrade.tgz"))
            script = script.replace("/etc/config/openclash", str(self.image))
            script = script.replace("/etc/shadow", str(self.base / "shadow"))
            subprocess.run(["sh", "-c", "passwd() { exit 43; }\nuci() { exit 42; }\n" + script], check=True)
        self.assertEqual((work / "boot/uImage").read_bytes(), self.payload["uImage"])
        self.assertEqual((self.base / "dev/mmcblk1p2").read_bytes(),
                         gzip.decompress(self.payload["rootfs.gz"]))
        self.assertEqual((self.base / "dev/mmcblk1").read_text(), "untouched")

    def test_clean_flash(self):
        self.flash("UPGRADE_BACKUP=")
        root = self.base / "tmp/onecloud-upgrade/root"
        self.assertTrue((root / "etc/uci-defaults/99-onecloud-init").exists())
        self.assertFalse((root / "sysupgrade.tgz").exists())

    def test_changed_identity(self):
        self.flash('echo bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb > sys/class/block/mmcblk1/device/cid', 1)
        self.assertEqual((self.base / "dev/mmcblk1p2").read_text(), "untouched")

    def test_bad_crc_with_matching_checksums(self):
        data = bytearray(self.payload["rootfs.gz"])
        data[-8] ^= 1
        self.payload["rootfs.gz"] = data
        self.pack()
        self.shell(code=0)
        self.flash(code=1)
        self.assertEqual((self.base / "dev/mmcblk1p2").read_text(), "untouched")

    def test_multimember_gzip_forged_isize(self):
        # Two concatenated streams: last ISIZE equals 1 MiB, total decompressed size > 1 MiB.
        part = gzip.compress(bytes(1080) + bytes.fromhex("53ef") + bytes(1024 * 1024 - 1082))
        self.payload["rootfs.gz"] = part + part
        self.pack()
        self.shell(code=0)
        self.flash(code=1)
        self.assertEqual((self.base / "dev/mmcblk1p2").read_text(), "untouched")

    def test_space(self):
        self.shell('FREE_KIB=1 platform_check_image "$PWD/firmware.bin"', 74)
        self.shell('FREE_KIB=1 platform_pre_upgrade "$PWD/firmware.bin"', 1)
        self.write("proc/meminfo", "MemAvailable: 100 kB\n")
        self.shell(code=74)
        self.assertFalse((self.base / "tmp/onecloud-upgrade").exists())

    def test_oversized_image(self):
        self.payload["rootfs.gz"] = gzip.compress(gzip.decompress(self.payload["rootfs.gz"]) + b"x")
        self.pack()
        self.shell(code=74)

    def test_short_image(self):
        self.payload["rootfs.gz"] = gzip.compress(gzip.decompress(self.payload["rootfs.gz"])[:-1])
        self.pack()
        self.shell(code=74)
        self.flash(code=1)
        self.assertEqual((self.base / "dev/mmcblk1p2").read_text(), "untouched")

    def test_invalid_boot_target(self):
        self.flash("BAD_BOOT=uImage", 1)
        self.assertEqual((self.base / "dev/mmcblk1p2").read_text(), "untouched")

    def test_failed_boot_replacement(self):
        self.flash("mv() { :; }", 1)

    def test_write_failure(self):
        self.flash('dd() { case "$1" in of=*) return 1;; *) command dd "$@";; esac; }', 1)
        self.assertEqual((self.base / "tmp/onecloud-upgrade/boot/uImage").read_text(), "old\n")
