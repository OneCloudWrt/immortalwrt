import hashlib
import json
import os
import shutil
import struct
import subprocess
import tarfile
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
            "files/etc/uci-defaults/zz-onecloud-momo",
            "files/etc/init.d/onecloud-watchdog",
            "files/etc/uci-defaults/98-onecloud-watchdog",
        ):
            self.assertTrue((tree / rel).is_file())

    def test_imagebuilder_only(self):
        for name in ("files", "LICENSE", "NOTICE"):
            (self.tmp / name).symlink_to(Path(name).resolve())
        shutil.copytree("config", self.tmp / "config")
        scripts = self.tmp / "scripts"
        scripts.mkdir()
        shutil.copy("scripts/configure.py", scripts)
        tools = self.tmp / "bin"
        tools.mkdir()
        ib = self.tmp / "builder"
        (ib / "packages").mkdir(parents=True)
        (ib / "packages/kernel-6.12.103~test-r1.apk").write_bytes(b"kernel")
        (ib / ".config").write_text(
            "CONFIG_SIGNATURE_CHECK=y\nCONFIG_USE_APK=y\n"
            "CONFIG_TARGET_amlogic_meson8b_DEVICE_thunder-onecloud=y\n"
            "CONFIG_TARGET_ROOTFS_EXT4FS=y\n")
        (ib / "repositories").write_text("https://example.invalid/luci/packages.adb\n")
        metadata = "IMMORTAL_TAG=v25.12.2\nIMMORTAL_COMMIT=" + "a" * 40 + "\nKERNEL_VERSION=6.12.103\n"
        (ib / "versions.env").write_text(metadata)
        apk = ib / "staging_dir/host/bin/apk"
        apk.parent.mkdir(parents=True)
        apk.write_text("""#!/bin/sh -e
if [ "$1" = mkpkg ]; then
    shift
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --files) test -x "$2/usr/bin/sing-box"; test -s "$2/usr/share/licenses/sing-box/LICENSE" ;;
            --output) echo 'test apk' > "$2" ;;
        esac
        shift 2
    done
    exit 0
fi
test "$1" = adbsign
test "$3" = --sign
test -s "$4"
grep -qx 'test apk' "$5"
echo signed > "$5"
""")
        apk.chmod(0o755)
        fakeroot = apk.with_name("fakeroot")
        fakeroot.write_text('#!/bin/sh\nexec "$@"\n')
        fakeroot.chmod(0o755)
        (ib / "Makefile").write_text("""
_check_keys:
\t@mkdir -p keys
\t@echo key > keys/local-private-key.pem
image manifest:
\t@test "$(PROFILE)" = thunder-onecloud
\t@echo index > packages/packages.adb
\t@echo "$(MESSAGE)"
\t@test "$(words $(filter %.apk,$(PACKAGES)))" = 4
\t@for apk in $(filter %.apk,$(PACKAGES)); do grep -qx signed "$$apk" || exit 1; done
\t@for pkg in $(filter-out -% %.apk sing-box,$(PACKAGES)); do echo "$$pkg - 1"; done > test.manifest
\t@echo "momo - 1" >> test.manifest
\t@echo "luci-i18n-momo-zh-cn - 1" >> test.manifest
\t@echo "luci-app-momo - $$VERSION" >> test.manifest
\t@echo "sing-box - $$CORE" >> test.manifest
\t@echo "kernel - $$KERNEL~test-r1" >> test.manifest
ifeq ($(MAKECMDGOALS),image)
\t@test "$(ROOTFS_PARTSIZE)" = 128
\t@test -x "$(FILES)/etc/uci-defaults/zz-onecloud-momo"
\t@grep -q '192.168.1.250' "$(FILES)/etc/uci-defaults/99-onecloud-init"
\t@mkdir -p bin/targets/amlogic/meson8b
\t@cp test.manifest bin/targets/amlogic/meson8b/
else
\t@test -z "$(FILES)"
\t@cat test.manifest
endif
""")
        archive = self.tmp / "imagebuilder.tar.zst"

        def pack():
            subprocess.run(["tar", "-cf", "builder.tar", "builder"], cwd=self.tmp, check=True)
            subprocess.run(["zstd", "-fq", "builder.tar", "-o", archive], cwd=self.tmp, check=True)

        pack()
        plugin = self.tmp / "plugin.tar.gz"
        packages = {"momo": "1", "luci-app-momo": "1", "luci-i18n-momo-zh-cn": "1"}
        (self.tmp / "index.json").write_text(json.dumps({"packages": packages}))
        with tarfile.open(plugin, "w:gz") as bundle:
            bundle.add(self.tmp / "index.json", "index.json")
            for name in packages:
                apk_file = self.tmp / f"{name}-1.apk"
                apk_file.write_bytes(b"test apk")
                bundle.add(apk_file, apk_file.name)
        valid_plugin = plugin.read_bytes()
        pins = dict(line.split("=", 1) for line in (self.tmp / "config/versions.env").read_text().splitlines()
                    if line and not line.startswith("#"))
        core_version = pins["SING_BOX_VERSION"]
        core = self.tmp / "core.tar.gz"
        with tarfile.open(core, "w:gz") as bundle:
            for name in ("sing-box", "LICENSE"):
                bundle.add(apk, f"sing-box-{core_version}-linux-armv7-musl/{name}")
        stubs = {
            "bin/git": 'test "$1" = rev-parse; echo project',
            "bin/gh": """
test "$1 $2 $3" = 'run download 123'
test "$4 $5 $6 $7 $8" = '--repo OneCloudWrt/imagebuilder --name imagebuilder --dir'
cp imagebuilder.tar.zst "$9/"
""",
            "bin/curl": """
case "$4" in
    */sing-box-*-linux-armv7-musl.tar.gz) cp core.tar.gz "$6" ;;
    */imagebuilder.tar.zst) cp imagebuilder.tar.zst "$6" ;;
    */momo_arm_cortex-a5_vfpv4-openwrt-25.12.tar.gz) cp plugin.tar.gz "$6" ;;
    *) exit 1 ;;
esac""",
            "scripts/pack-emmc-burn.sh": """
for ext in img.gz burn.img.xz sysupgrade.tar; do echo test > "$2/immortalwrt-onecloud-emmc.$ext"; done
""",
        }
        for name, body in stubs.items():
            path = self.tmp / name
            path.write_text("#!/bin/sh -e\n" + body)
            path.chmod(0o755)
        versions = self.tmp / "config/versions.env"
        version = next(line.split("=v")[1] for line in versions.read_text().splitlines()
                       if line.startswith("MOMO_TAG="))

        def run(*args, kernel="6.12.103", message="ok", plugin=version, core=core_version + "-r1", local=""):
            return subprocess.run(["bash", Path("scripts/build.sh").resolve(), *args], cwd=self.tmp,
                                  env=dict(PATH=f"{tools}:{os.environ['PATH']}", VERSION=plugin,
                                           KERNEL=kernel, MESSAGE=message, CORE=core, IB_ARCHIVE=local),
                                  capture_output=True, text=True)

        with versions.open("a") as f:
            f.write("\nIB_TAG=test\nIB_SHA256=\n")
        self.assertIn("Set IB_TAG", run().stderr)
        with versions.open("a") as f:
            for key, name in (("IB", archive), ("MOMO", plugin), ("SING_BOX", core)):
                f.write(f"{key}_SHA256={hashlib.sha256(name.read_bytes()).hexdigest()}\n")
        self.assertNotEqual(run("--check-packages", local=plugin).returncode, 0)
        self.assertEqual(run("--check-packages", local=archive).returncode, 0)
        valid_core = core.read_bytes()
        core.write_bytes(b"corrupt")
        self.assertNotEqual(run("--check-packages").returncode, 0)
        core.write_bytes(valid_core)
        plugin.write_bytes(b"corrupt")
        self.assertNotEqual(run().returncode, 0)
        self.assertFalse((self.tmp / "out").exists())
        plugin.write_bytes(valid_plugin)
        self.assertNotEqual(run(message="ERROR: broken APK index").returncode, 0)
        self.assertFalse((self.tmp / "out").exists())
        self.assertIn("Expected sing-box", run("--check-packages", core="1.12.25-r1").stderr)
        result = run("--check-packages")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Expected Momo", run("--check-packages", plugin="0.1").stderr)
        self.assertFalse((self.tmp / "out").exists())
        with versions.open("a") as f:
            f.write("IB_TAG=run-123\n")
        result = run()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        info = json.loads((self.tmp / "out/build-info.json").read_text())
        self.assertEqual(info["sing_box"], core_version + "-r1")
        self.assertEqual(info["momo"], version)
        self.assertTrue((self.tmp / "out/sha256sums.txt").is_file())
        self.assertIn(metadata, (self.tmp / "out/versions.env").read_text())
        self.assertTrue((self.tmp / "out/onecloud-v25.12.2-local.img.gz").is_file())
        shutil.rmtree(self.tmp / "out")
        self.assertIn("Expected kernel", run(kernel="6.12.104").stderr)
        self.assertIn("Expected kernel", run("--check-packages", kernel="6.12.103~other").stderr)

        self.assertFalse((self.tmp / "out").exists())
        (ib / "versions.env").write_text(metadata.replace("v25.12.2", "$(touch injected)"))
        pack()
        with versions.open("a") as f:
            f.write(f"IB_SHA256={hashlib.sha256(archive.read_bytes()).hexdigest()}\n")
        self.assertIn("Invalid ImageBuilder", run().stderr)
        self.assertFalse((self.tmp / "injected").exists())

        (ib / "versions.env").write_text(metadata)
        (ib / "repositories").write_text("")
        pack()
        with versions.open("a") as f:
            f.write(f"IB_SHA256={hashlib.sha256(archive.read_bytes()).hexdigest()}\n")
        self.assertIn("Missing APK repositories", run().stderr)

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
    'get firewall.@zone[2].network') echo "${NETWORKS:-lan}" ;;
    'commit firewall') [ "$FAIL" != "firewall" ] ;;
    '-q show network') echo "network.@device[0].name='br-lan'" ;;
    '-q get network.globals.ula_prefix') echo "fd00::/48" ;;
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
        initd = self.tmp / "init.d"
        initd.mkdir()
        svc_log = self.tmp / "svc.log"
        script_path = initd / "odhcpd"
        script_path.write_text('#!/bin/sh\necho "odhcpd $*" >> "$SVC_LOG"\n')
        script_path.chmod(0o755)
        shadow = self.tmp / "shadow"
        init_script = Path("files/etc/uci-defaults/99-onecloud-init").read_text().replace(
            "/etc/shadow", str(shadow)
        ).replace("/etc/init.d/", f"{initd}/")
        backup = self.tmp / "sysupgrade.tgz"
        init_script = init_script.replace("/sysupgrade.tgz", str(backup))
        log = self.tmp / "log"
        pass_log = self.tmp / "pass.log"
        for fail in ("0", "1", "firewall"):
            log.write_text("")
            pass_log.write_text("")
            svc_log.write_text("")
            shadow.write_text("root:::0:99999:7:::\n")
            result = subprocess.run(["sh", "-c", init_script],
                                    env=dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin",
                                             LOG=str(log), PASS_LOG=str(pass_log),
                                             SVC_LOG=str(svc_log), FAIL=fail))
            self.assertEqual(result.returncode, int(fail != "0"))
            recorded = log.read_text()
            self.assertIn("delete network.@device[0]", recorded)
            self.assertIn("set network.globals.packet_steering=1", recorded)
            self.assertIn("set network.globals.steering_flows=4096", recorded)
            self.assertIn("delete network.globals.ula_prefix", recorded)
            self.assertIn("set firewall.@defaults[0].fullcone=0", recorded)
            self.assertIn("set firewall.@zone[2].masq=1", recorded)
            self.assertIn("set dhcp.@dnsmasq[0].dns_redirect=0", recorded)
            if fail == "firewall":
                self.assertNotIn("commit network", recorded)
            if fail == "0":
                self.assertIn("set network.lan6.device=@lan", recorded)
                self.assertIn("set network.lan6.proto=dhcpv6", recorded)
                self.assertIn("set network.lan6.reqprefix=no", recorded)
                self.assertIn("set network.lan6.peerdns=0", recorded)
                self.assertIn("add_list firewall.@zone[2].network=lan6", recorded)
                drop = recorded.index("set firewall.lan6_drop=rule")
                for rule in ("lan6_dhcp", "lan6_icmp"):
                    self.assertIn(f"set firewall.{rule}=rule", recorded[:drop])
                    self.assertIn(f"set firewall.{rule}.target=ACCEPT", recorded)
                self.assertIn("set firewall.lan6_drop.family=ipv6", recorded)
                self.assertIn("set firewall.lan6_drop.target=DROP", recorded)
                self.assertEqual(pass_log.read_text(), "passwd root\npassword\npassword\n")
                self.assertEqual(svc_log.read_text().splitlines(), ["odhcpd disable"])
        log.write_text("")
        pass_log.write_text("")
        shadow.write_text("root:$5$salt$hash:0:99999:7:::\n")
        result = subprocess.run(["sh", "-c", init_script],
                                env=dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin",
                                         LOG=str(log), PASS_LOG=str(pass_log),
                                         SVC_LOG=str(svc_log), FAIL="0", NETWORKS="lan lan6"))
        self.assertNotIn("add_list firewall.@zone[2].network=lan6", log.read_text())
        self.assertEqual(result.returncode, 0)
        self.assertEqual(pass_log.read_text(), "")

        backup.touch()
        log.write_text("")
        svc_log.write_text("")
        shadow.write_text("root:::0:99999:7:::\n")
        subprocess.run(["sh", "-c", init_script], check=True,
                       env=dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin",
                                LOG=str(log), PASS_LOG=str(pass_log),
                                SVC_LOG=str(svc_log)))
        self.assertEqual(pass_log.read_text(), "passwd root\npassword\npassword\n")
        self.assertEqual(log.read_text(), "")
        self.assertEqual(svc_log.read_text(), "")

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

    def test_momo_defaults(self):
        script = Path("files/etc/uci-defaults/zz-onecloud-momo")
        uci = self.tmp / "uci"
        uci.write_text('#!/bin/sh\necho "$*"\n[ "$*" != "$FAIL" ]\n')
        uci.chmod(0o755)
        env = dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin")
        result = subprocess.run(["sh", script], env=env, capture_output=True, text=True, check=True)
        for setting in ("momo.config.enabled=0",
                        "momo.procd.rlimit_nofile_soft=65535",
                        "momo.procd.rlimit_nofile_hard=65535",
                        "momo.proxy.bypass_china_mainland_ip=1",
                        "momo.proxy.router_proxy=0", "momo.proxy.lan_proxy=1",
                        "momo.proxy.tcp_mode=redirect", "momo.proxy.udp_mode=tproxy",
                        "momo.proxy.ipv4_dns_hijack=1", "momo.proxy.ipv6_dns_hijack=0",
                        "momo.proxy.ipv4_proxy=1", "momo.proxy.ipv6_proxy=0"):
            self.assertIn(f"set {setting}", result.stdout.splitlines())
        self.assertEqual(result.stdout.splitlines()[-1], "commit momo")
        env["FAIL"] = "set momo.proxy.udp_mode=tproxy"
        result = subprocess.run(["sh", script], env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("commit momo", result.stdout)

    def test_watchdog_service(self):
        init_script = Path("files/etc/init.d/onecloud-watchdog")
        uci_script = Path("files/etc/uci-defaults/98-onecloud-watchdog")
        self.assertTrue(os.access(init_script, os.X_OK))
        self.assertTrue(os.access(uci_script, os.X_OK))
        ubus_log = self.tmp / "ubus.log"
        mock_ubus = self.tmp / "ubus"
        mock_ubus.write_text('#!/bin/sh\necho "$*" >> "$UBUS_LOG"\n')
        mock_ubus.chmod(0o755)
        body = "\n".join(line for line in init_script.read_text().splitlines()
                         if not line.startswith("#!"))
        subprocess.run(["sh", "-c", body + "\nstart"],
                       env=dict(os.environ, PATH=f"{self.tmp}:/usr/bin:/bin",
                                UBUS_LOG=str(ubus_log)),
                       capture_output=True, text=True, check=True)
        self.assertEqual(ubus_log.read_text().splitlines(),
                         ['call system watchdog {"frequency":1}'])
        mock_svc = self.tmp / "onecloud-watchdog"
        mock_svc.write_text('#!/bin/sh\necho "svc $*"\n')
        mock_svc.chmod(0o755)
        res = subprocess.run(["sh", "-c", uci_script.read_text().replace(
            "/etc/init.d/onecloud-watchdog", str(mock_svc))],
            capture_output=True, text=True, check=True)
        self.assertEqual(res.stdout.splitlines(), ["svc enable", "svc start"])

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
        for f, val in {"device/cid": "a"*32, "removable": "0", "device/type": device_type, "dev": "179:32",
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
                .replace("-b /dev/mmcblk1 ", "-n /dev/mmcblk1 ").replace("-b $", "-n $"))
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
