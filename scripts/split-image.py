"""Check the expected MBR layout and extract partitions without mounting them."""
import struct
import sys
from pathlib import Path


def extract(image, dest):
    with image.open("rb") as src:
        mbr = src.read(512)
        if mbr[510:] != b"\x55\xaa" or any(mbr[478:510]):
            raise ValueError("Expected two MBR partitions")
        end = 512
        for index, (name, kind, mib) in enumerate([("boot", 0x0C, 64), ("rootfs", 0x83, 128)]):
            typ, start, count = struct.unpack_from("<4xB3xII", mbr, 446 + index * 16)
            start *= 512
            size = count * 512
            if typ != kind or start < end or size != mib * 1024**2:
                raise ValueError(f"Unexpected {name} partition geometry")
            end = start + size
            if end > image.stat().st_size:
                raise ValueError(f"Truncated {name} partition")
            src.seek(start)
            with (dest / name).open("wb") as dst:
                for _ in range(mib):
                    chunk = src.read(1024**2)
                    if len(chunk) != 1024**2:
                        raise ValueError("Short partition read")
                    dst.write(chunk)


if __name__ == "__main__":
    extract(Path(sys.argv[1]), Path(sys.argv[2]))
