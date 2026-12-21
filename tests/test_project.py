import gzip
import hashlib
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

from scripts.configure import configure


class ProjectTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)

    def test_configure(self):
        tree = self.tmp / "openwrt"
        configure(tree, "10.0.0.5", "10.0.0.1")
        self.assertFalse((tree / ".config").exists())
        init = (tree / "files/etc/uci-defaults/99-onecloud-init").read_text()
        self.assertNotIn("__LAN_", init)
        self.assertIn("10.0.0.5", init)
        for rel in (
            "files/etc/sysctl.d/99-onecloud.conf",
            "files/usr/libexec/platform/packet-steering.sh",
            "files/etc/uci-defaults/zz-onecloud-openclash",
        ):
            self.assertTrue((tree / rel).is_file())

    def test_config_after_feeds(self):
        for case in ("ok", "missing", "wrong_commit", "double_gzip"):
            cwd = self.tmp / case
            cwd.mkdir()
            for item in ("scripts", "files", "target", "patches"):
                (cwd / item).symlink_to(Path(item).resolve())
            (cwd / "config").mkdir()
            core = gzip.compress(b"test core")
            (cwd / "core.gz").write_bytes(core)
            versions = Path("config/versions.env").read_text()
            (cwd / "config/versions.env").write_text(
                versions + f"\nMIHOMO_SHA256={hashlib.sha256(core).hexdigest()}\n")
            shutil.copy("config/onecloud.config", cwd / "config")
            tools = cwd / "bin"
            tools.mkdir()
            tree = cwd / "openwrt"
            (tree / "scripts").mkdir(parents=True)
            (tree / "target/linux/generic").mkdir(parents=True)
            stubs = {
                tools / "curl": 'cp core.gz openwrt/meta.gz',
                tools / "git": """
if [ "$2" = OpenClash ]; then
    . ../config/versions.env
    if [ "$CASE" = wrong_commit ]; then echo stale; else echo "$OPENCLASH_COMMIT"; fi
    exit
fi
if [ "$1" = clone ] && [ "$7" = OpenClash ]; then
    . ../config/versions.env
    test "$5" = "$OPENCLASH_TAG"
    mkdir -p OpenClash/luci-app-openclash
    echo "PKG_VERSION:=${OPENCLASH_TAG#v}" > OpenClash/luci-app-openclash/Makefile
    exit
fi
. config/versions.env
if [ "$1" = clone ]; then
    echo "LINUX_VERSION-6.12 = .${KERNEL_VERSION##*.}" > openwrt/target/linux/generic/kernel-6.12
else
    echo "$IMMORTAL_COMMIT"
fi
""",
                tree / "scripts/feeds": """
test ! -e .config
plugin=feeds/luci/applications/luci-app-openclash
case "$*" in
    "update -a") mkdir -p "$plugin"; echo old > "$plugin/Makefile" ;;
    "update -i luci") grep '^PKG_VERSION:=' "$plugin/Makefile" > indexed ;;
    "install -a") cmp indexed "$plugin/Makefile"; echo stale > .config ;;
    *) exit 1 ;;
esac
""",
                tools / "make": """
test "$1" = defconfig
cmp ../config/onecloud.config .config
# Simulate the OpenClash dependencies checked by build.sh.
echo CONFIG_PACKAGE_kmod-tun=y >> .config
echo CONFIG_PACKAGE_kmod-nft-tproxy=y >> .config
if [ "$CASE" = missing ]; then : > .config; fi
if [ "$CASE" = double_gzip ]; then echo CONFIG_TARGET_IMAGES_GZIP=y >> .config; fi
""",
            }
            for path, body in stubs.items():
                path.write_text("#!/bin/sh -e\n" + body)
                path.chmod(0o755)
            env = dict(PATH=f"{tools}:{os.environ['PATH']}", CASE=case)
            run = subprocess.run(["bash", "scripts/build.sh", "prepare"], cwd=cwd,
                                 env=env, capture_output=True, text=True)
            if case == "wrong_commit":
                self.assertNotEqual(run.returncode, 0)
                self.assertIn("Unexpected OpenClash commit", run.stderr)
                self.assertFalse((tree / "indexed").exists())
            elif case == "double_gzip":
                self.assertNotEqual(run.returncode, 0)
                self.assertIn("Unexpected image compression", run.stderr)
            elif case == "missing":
                self.assertNotEqual(run.returncode, 0)
                self.assertIn("CONFIG_CCACHE=y", run.stderr)
                self.assertIn("CONFIG_PACKAGE_bash=y", run.stderr)
                self.assertIn("CONFIG_PACKAGE_autocore=y", run.stderr)
                self.assertIn("CONFIG_PACKAGE_kmod-tcp-bbr=y", run.stderr)
                self.assertIn("CONFIG_PACKAGE_ethtool=y", run.stderr)
                self.assertIn("CONFIG_PACKAGE_luci-app-openclash=y", run.stderr)
            else:
                self.assertEqual(run.returncode, 0, run.stderr)
                self.assertEqual((tree / "files/etc/openclash/core/clash_meta").read_bytes(), b"test core")
                init = (tree / "files/etc/uci-defaults/99-onecloud-init").read_text()
                self.assertIn('network.lan.ipaddr=192.168.1.250"', init)
                self.assertIn('network.lan.gateway=192.168.1.1"', init)
                self.assertIn('network.lan.dns=223.5.5.5"', init)
                self.assertIn('network.lan.dns=119.29.29.29"', init)

    def test_compile_summary(self):
        for name in ("config", "LICENSE", "NOTICE"):
            (self.tmp / name).symlink_to(Path(name).resolve())
        tree = self.tmp / "openwrt"
        tree.mkdir()
        shutil.copy("config/onecloud.config", tree / ".config")
        (tree / "feeds.conf.default").touch()
        stubs = {
            "bin/nproc": "echo 4",
            "bin/git": "echo project",
            "bin/make": 'echo "$*" >> calls',
            "openwrt/scripts/diffconfig.sh": "cat .config",
            "openwrt/staging_dir/host/bin/ccache": """
test "$CCACHE_DIR" = "$PWD/.ccache"
echo "$1" >> calls
if [ "$1" = --show-stats ]; then echo 'Hits 75%'; fi
""",
            "scripts/pack-emmc-burn.sh": """
. config/versions.env
mkdir -p "$1" "$2"
for pkg in autocore ethtool kmod-tcp-bbr luci-app-openclash; do
    echo "$pkg - ${OPENCLASH_TAG#v}-r1" >> "$1/test.manifest"
done
for ext in img.gz burn.img.xz; do echo test > "$2/immortalwrt-onecloud-emmc.$ext"; done
""",
        }
        for name, body in stubs.items():
            path = self.tmp / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("#!/bin/sh -e\n" + body)
            path.chmod(0o755)
        summary = self.tmp / "summary"
        env = dict(PATH=f"{self.tmp}/bin:{os.environ['PATH']}", GITHUB_STEP_SUMMARY=str(summary))
        run = subprocess.run(["bash", Path("scripts/build.sh").resolve(), "compile"],
                             cwd=self.tmp, env=env, capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual((tree / "calls").read_text().splitlines(),
                         ["download -j8", "-j4", "--show-stats", "--zero-stats"])
        for value in ("Download took", "Compilation and image generation", "Hits 75%", "packaging"):
            self.assertIn(value, summary.read_text())

    def test_bad_inputs(self):
        for ip in ("10.0.0.1", "10.0.0.255", "10.0.0.0", "10.0.1.2", "$(false)", "bad"):
            with self.assertRaises(ValueError):
                configure(self.tmp, ip, "10.0.0.1")
        self.assertFalse((self.tmp / "files").exists())

    def test_reject_images(self):
        path = self.tmp / "image"
        raw = bytearray(512)
        for sig, kind in [(0, 12), (0xaa55, 11), (0xaa55, 12)]:
            struct.pack_into("<H", raw, 510, sig)
            struct.pack_into("<4xB3xII", raw, 446, kind, 8192, 131072)
            path.write_bytes(raw)
            result = subprocess.run(["python3", "scripts/split-image.py", path, self.tmp],
                                    capture_output=True)
            self.assertIn(b"ValueError", result.stderr)

    def test_init(self):
        fake = self.tmp / "uci"
        fake.write_text("""#!/bin/sh
echo "$*" >> "$LOG"
case "$*" in
    '-q show firewall') echo "firewall.@zone[2].name='lan'" ;;
    '-q get firewall.@zone[2]') echo zone ;;
    '-q show network') echo "network.@device[0].name='br-lan'" ;;
    'commit network') exit "$FAIL" ;;
esac
""")
        fake.chmod(0o755)
        fake_passwd = self.tmp / "passwd"
        fake_passwd.write_text("#!/bin/sh\necho \"passwd $*\" >> \"$PASS_LOG\"\ncat >> \"$PASS_LOG\"\n")
        fake_passwd.chmod(0o755)
        fake_sleep = self.tmp / "sleep"
        fake_sleep.write_text("#!/bin/sh\nexit 0\n")
        fake_sleep.chmod(0o755)
        shadow = self.tmp / "shadow"
        init_script = Path("files/etc/uci-defaults/99-onecloud-init").read_text().replace(
            "/etc/shadow", str(shadow)
        )
        log = self.tmp / "log"
        pass_log = self.tmp / "pass.log"
        for fail in ("0", "1"):
            log.write_text("")
            pass_log.write_text("")
            shadow.write_text("root:::0:99999:7:::\n")
            result = subprocess.run(["sh", "-c", init_script],
                                    env=dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin",
                                             LOG=str(log), PASS_LOG=str(pass_log), FAIL=fail))
            self.assertEqual(result.returncode, int(fail))
            recorded = log.read_text()
            self.assertIn("delete network.@device[0]", recorded)
            self.assertIn("set network.globals.packet_steering=1", recorded)
            self.assertIn("set network.globals.steering_flows=4096", recorded)
            self.assertIn("set firewall.@defaults[0].fullcone=0", recorded)
            self.assertIn("set firewall.@zone[2].masq=1", recorded)
            self.assertIn("set dhcp.@dnsmasq[0].dns_redirect=0", recorded)
            if fail == "0":
                self.assertEqual(pass_log.read_text(), "passwd root\npassword\npassword\n")
        pass_log.write_text("")
        shadow.write_text("root:$5$salt$hash:0:99999:7:::\n")
        result = subprocess.run(["sh", "-c", init_script],
                                env=dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin",
                                         LOG=str(log), PASS_LOG=str(pass_log), FAIL="0"))
        self.assertEqual(result.returncode, 0)
        self.assertEqual(pass_log.read_text(), "")

    def test_packet_steering(self):
        rxq = self.tmp / "sys/class/net/eth0/queues/rx-0"
        rxq.mkdir(parents=True)
        (rxq / "rps_cpus").write_text("1\n")
        (rxq / "rps_flow_cnt").write_text("0\n")
        affinity = self.tmp / "proc/irq/42/smp_affinity_list"
        affinity.parent.mkdir(parents=True)
        affinity.write_text("0-3\n")
        (self.tmp / "proc/interrupts").write_text(" 42: 10 0 0 0 GIC-0 40 Level eth0\n")
        mocks = """
uci() { echo "${FLOWS-4096}"; }
ethtool() { echo "$*"; return "${ETHTOOL_STATUS-0}"; }
logger() { echo "$*" >&2; }
"""
        script = mocks + Path("files/usr/libexec/platform/packet-steering.sh").read_text().replace(
            "/sys/class/net", str(self.tmp / "sys/class/net")
        ).replace("/proc/", str(self.tmp / "proc") + "/")

        def run(mode="1", **env):
            return subprocess.run(["sh", "-c", script, "test", mode], env=env,
                                  capture_output=True, text=True, check=True)

        res = run()
        self.assertEqual(affinity.read_text().strip(), "3")
        self.assertEqual((rxq / "rps_cpus").read_text().strip(), "6")
        self.assertEqual((rxq / "rps_flow_cnt").read_text().strip(), "4096")
        self.assertEqual(res.stdout.splitlines(), ["-K eth0 rx-gro-list off"])
        for flows, expected in (("0", "0"), ("", "0"), ("invalid", "0"), ("2048", "2048")):
            run(FLOWS=flows)
            self.assertEqual((rxq / "rps_flow_cnt").read_text().strip(), expected)
            self.assertEqual((rxq / "rps_cpus").read_text().strip(), "6")
        res = run("0")
        self.assertEqual(res.stdout.splitlines(), ["-K eth0 rx-gro-list off"])
        self.assertEqual((rxq / "rps_cpus").read_text().strip(), "0")
        self.assertEqual((rxq / "rps_flow_cnt").read_text().strip(), "0")

        self.assertEqual(affinity.read_text().strip(), "3")

        # An interface reload may assign a different IRQ, or eth0 may not be up yet.
        interrupts = self.tmp / "proc/interrupts"
        interrupts.write_text(" 42: 0 0 0 0 GIC-0 41 Level eth0-phy\n")
        affinity.write_text("0-3\n")
        run()
        self.assertEqual(affinity.read_text().strip(), "0-3")
        self.assertEqual((rxq / "rps_cpus").read_text().strip(), "6")
        new_irq = self.tmp / "proc/irq/51/smp_affinity_list"
        new_irq.parent.mkdir(parents=True)
        new_irq.write_text("0-3\n")
        interrupts.write_text(interrupts.read_text() + " 51: 0 1 2 3 GIC-0 40 Level eth0\n")
        # A driver rejecting the feature must not block IRQ or RPS setup.
        (rxq / "rps_cpus").write_text("0\n")
        res = run(ETHTOOL_STATUS="1")
        self.assertIn("rx-gro-list", res.stderr)
        self.assertEqual((rxq / "rps_cpus").read_text().strip(), "6")
        self.assertEqual(new_irq.read_text().strip(), "3")
        self.assertEqual(affinity.read_text().strip(), "0-3")

    def test_openclash_defaults(self):
        fake_uci = self.tmp / "uci"
        fake_uci.write_text('#!/bin/sh\n[ "$*" = "-q batch" ] && cat\n')
        fake_uci.chmod(0o755)
        env = dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin")
        oc_cfg = self.tmp / "openclash"
        oc_cfg.touch()
        oc_script = Path("files/etc/uci-defaults/zz-onecloud-openclash").read_text().replace(
            "/etc/config/openclash", str(oc_cfg)
        )
        res = subprocess.run(["sh", "-c", oc_script], env=env, capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)
        oc_log = res.stdout
        for key in ("operation_mode", "en_mode"):
            self.assertIn(f"set openclash.config.{key}='redir-host'", oc_log)
        self.assertIn("set openclash.config.enable_redirect_dns='2'", oc_log)
        self.assertIn("set openclash.config.enable_meta_sniffer='1'", oc_log)
        self.assertIn("set openclash.config.enable_meta_sniffer_pure_ip='1'", oc_log)
        self.assertNotIn("set openclash.config.enable_meta_sniffer_custom=", oc_log)
        self.assertIn("set openclash.config.skip_proxy_address='1'", oc_log)
        self.assertIn("commit openclash", oc_log)

    def run_disk(self, name, *args, mounted=False, missing=False, command_fail="",
                 device_type="MMC", root_size="14754528",
                 boot_start="221184", root_start="745472", disk_size="15500000"):
        # Only mocked commands are on PATH. Never open real block devices.
        tools = self.tmp / "bin"
        tools.mkdir(exist_ok=True)
        for tool in ("awk", "cat", "ls", "wc", "rmdir", "mkdir", "mktemp", "readlink"):
            path = tools / tool
            if not path.exists():
                path.symlink_to(shutil.which(tool))
        sys = self.tmp / "sys/class/block/mmcblk1"
        for f, val in {"device/cid": "abc", "device/type": device_type, "dev": "179:32",
                       "ro": "0", "size": disk_size, "mmcblk1p1/start": boot_start,
                       "mmcblk1p1/size": "524288", "mmcblk1p2/start": root_start,
                       "mmcblk1p2/size": root_size}.items():
            (sys / f).parent.mkdir(parents=True, exist_ok=True)
            (sys / f).write_text(val)
        (sys / "holders").mkdir(exist_ok=True)
        (self.tmp / "mountinfo").write_text("1 1 179:32 / /mnt\n" if mounted else "2 1 0:5 / /tmp rw - tmpfs tmpfs rw\n")
        (self.tmp / "swaps").touch()
        lib = Path("files/usr/lib/onecloud-disk.sh").read_text()
        script = Path("files/usr/sbin", name).read_text()
        mocks = """
detect_root() { DISK_NAME=sda; ROOT_DEV=/dev/sda2; ROOT_NAME=sda2; BOOT_NAME=sda1; }
df() { echo 'root 510000 12345'; }
mount() {
  if [[ $* == *source ]]; then
    echo a > "$work/source/boot.scr"
    echo a > "$work/source/uImage"
    if [[ $MISSING == 0 ]]; then echo a > "$work/source/dtb"; fi
  fi
}
umount() { return 1; }
sync() { return 0; }
tar() { return 0; }
record() { echo "$1" >> "$LOG"; [[ $FAIL != "$1" ]]; }
dd() { record dd; }
mkfs.fat() { record mkfs.fat; }
mkfs.ext4() { record mkfs.ext4; }
parted() { record parted; }
resize2fs() { record resize2fs; }
"""
        body = script.replace(". /usr/lib/onecloud-disk.sh", lib + mocks)
        body = (body.replace("/sys/class/block", str(self.tmp / "sys/class/block"))
                .replace("/proc/self/mountinfo", str(self.tmp / "mountinfo"))
                .replace("/proc/swaps", str(self.tmp / "swaps"))
                .replace("/tmp/onecloud-", str(self.tmp / "onecloud-"))
                .replace("-b $", "-n $"))
        return subprocess.run(["/bin/bash", "-c", body, "test", *args], capture_output=True,
                              text=True, env={"PATH": str(tools), "LOG": str(self.tmp / "writes"),
                                              "MISSING": str(int(missing)), "FAIL": command_fail})

    def test_check_never_writes(self):
        for mode in ("--check", "--dry-run"):
            result = self.run_disk("install-to-emmc", mode, "--yes")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Target:", result.stdout)
        self.assertFalse((self.tmp / "writes").exists())
        self.assertTrue(list(self.tmp.glob("onecloud-*/source/dtb")))

    def test_uboot_partition_layout(self):
        # Both MBR copies in the pinned hzyitc eMMC.burn.img use these LBAs.
        layout = dict(boot_start="32768", root_start="557056", root_size="14712832",
                      disk_size="15269888")
        result = self.run_disk("install-to-emmc", "--check", **layout)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("7356416 KiB root partition", result.stdout)
        self.assertFalse((self.tmp / "writes").exists())
        result = self.run_disk("install-to-emmc", "--yes", command_fail="mkfs.fat", **layout)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.tmp / "writes").read_text(), "mkfs.fat\n")

    def test_refuse_mixed_or_oversize_layout(self):
        for opts in (dict(boot_start="32768"), dict(root_start="557056"),
                     dict(root_size="15500000")):
            result = self.run_disk("install-to-emmc", "--yes", **opts)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("eMMC sectors:", result.stdout)
        self.assertFalse((self.tmp / "writes").exists())

    def test_refuse_mounted_or_incomplete(self):
        for options, message in [({"mounted": True}, "Mounted target"), ({"missing": True}, "Missing dtb")]:
            result = self.run_disk("install-to-emmc", "--yes", **options)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(message, result.stderr)
        self.assertFalse((self.tmp / "writes").exists())

    def test_reject_wrong_device(self):
        result = self.run_disk("install-to-emmc", "--yes", device_type="SD")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Expected writable internal MMC", result.stderr)
        self.assertFalse((self.tmp / "writes").exists())

    def test_reject_insufficient_capacity(self):
        result = self.run_disk("install-to-emmc", "--yes", root_size="200000")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Insufficient destination space", result.stderr)
        self.assertFalse((self.tmp / "writes").exists())

    def test_resize_failures(self):
        disk = self.tmp / "sys/class/block/sda"
        root = disk.parent / "sda2"
        disk.mkdir(parents=True)
        root.mkdir()
        (root / "start").write_text("2000")
        (root / "size").write_text("1024000")
        for total, cmd in [(2000000, "parted"), (1026000, "resize2fs")]:
            (disk / "size").write_text(str(total))
            result = self.run_disk("expand-rootfs", command_fail=cmd)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("resize failed", result.stderr)
            self.assertNotIn("Root filesystem:", result.stdout)
