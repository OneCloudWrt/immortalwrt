"""Validate inputs and generate the build overlay without Shell interpolation."""
import argparse
import ipaddress
import shutil
from pathlib import Path


def configure(tree, profile, lan_ip, gateway):
    ip, gw = map(ipaddress.IPv4Address, (lan_ip, gateway))
    net = ipaddress.IPv4Network(f"{ip}/24", strict=False)
    if ip == gw or any(addr not in net.hosts() or addr.is_multicast or
                       addr.is_loopback or addr.is_reserved or addr.is_unspecified
                       for addr in (ip, gw)):
        raise ValueError("LAN IP and gateway must be distinct unicast hosts in one /24")
    config = Path("config/base.config").read_text()
    if profile == "openclash":
        config += "\n" + Path("config/openclash.config").read_text()
    elif profile != "lite":
        raise ValueError("Unknown profile")
    shutil.copytree("target/linux/amlogic", tree / "target/linux/amlogic")
    shutil.copytree("files", tree / "files", dirs_exist_ok=True)
    init = tree / "files/etc/uci-defaults/99-onecloud-init"
    init.write_text(init.read_text().replace("__LAN_IP__", str(ip))
                    .replace("__LAN_GW__", str(gw)))
    (tree / "onecloud.config").write_text(config)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tree", type=Path)
    parser.add_argument("profile", choices=("lite", "openclash"))
    parser.add_argument("lan_ip")
    parser.add_argument("gateway")
    configure(**vars(parser.parse_args()))
