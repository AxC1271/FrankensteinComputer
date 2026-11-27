import argparse
import sys
from pathlib import Path


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("bin", type=Path)
    ap.add_argument("out", type=Path, nargs="?")
    ap.add_argument("--ram-bytes", type=lambda s: int(s, 0), default=65536)
    ap.add_argument("--banks", action="store_true")
    args = ap.parse_args()

    if args.ram_bytes % 8:
        sys.exit("ERROR: --ram-bytes must be a multiple of 8")
    data = args.bin.read_bytes()
    if len(data) > args.ram_bytes:
        sys.exit(f"ERROR: binary is {len(data)} bytes, RAM is {args.ram_bytes} bytes")

    data = data.ljust(args.ram_bytes, b"\0")   # .bss and unused RAM read as zero
    words = [int.from_bytes(data[i:i + 4], "little") for i in range(0, args.ram_bytes, 4)]

    out = args.out or args.bin.with_suffix(".hex")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("".join(f"{w:08x}\n" for w in words))
    written = [out.name]

    if args.banks:
        for name, bank in (("even", words[0::2]), ("odd", words[1::2])):
            p = out.with_name(f"{out.stem}_{name}{out.suffix}")
            p.write_text("".join(f"{w:08x}\n" for w in bank))
            written.append(p.name)

    print(f"Wrote {', '.join(written)} ({len(words)} words, {args.ram_bytes // 1024} KB RAM)")


if __name__ == "__main__":
    main()