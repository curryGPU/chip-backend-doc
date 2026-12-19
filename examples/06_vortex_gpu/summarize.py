#!/usr/bin/env python3
"""Clean Vortex netlist for OpenSTA, generate dummy SRAM LEF, and summarize 4-rung results."""
import argparse
import re
from pathlib import Path


def clean_and_lef(mapped_path: Path, sta_path: Path, lef_path: Path) -> None:
    src = mapped_path.read_text()
    signed_n = 0

    def _sub_signed(m: re.Match) -> str:
        nonlocal signed_n
        signed_n += 1
        return m.group(1) + " "

    src = re.sub(
        r"(?m)^([ \t]*(?:wire|reg|input|output|inout))[ \t]+signed[ \t]+",
        _sub_signed,
        src,
    )

    out, pos, bb_n = [], 0, 0
    pat = re.compile(r"\b(VX_sp_ram_asic|VX_dp_ram_asic)\s*#\s*\(")
    for m in pat.finditer(src):
        if m.start() < pos:
            continue
        depth, i = 1, m.end()
        while depth:
            ch = src[i]
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            i += 1
        out.append(src[pos : m.start()] + m.group(1))
        pos = i
        bb_n += 1
    out.append(src[pos:])
    cleaned = "".join(out)
    sta_path.write_text(cleaned)

    lef = [
        "VERSION 5.8 ;",
        'BUSBITCHARS "[]" ;',
        'DIVIDERCHAR "/" ;',
        "",
    ]
    for mod in ["VX_sp_ram_asic", "VX_dp_ram_asic"]:
        widths: dict[str, int] = {}
        for m in re.finditer(
            rf"^\s*{mod}\s+\S+\s*\((.*?)\n\s*\);", cleaned, re.M | re.S
        ):
            for pm in re.finditer(r"\.(\w+)\(([^)]+)\)", m.group(1)):
                name, expr = pm.group(1), pm.group(2).strip()
                w = len(expr[1:-1].split(",")) if expr.startswith("{") else 1
                widths[name] = max(widths.get(name, 0), w)
        lef += [
            f"MACRO {mod}",
            "  CLASS BLOCK ;",
            "  ORIGIN 0 0 ;",
            "  SIZE 50 BY 50 ;",
        ]
        for pname, w in sorted(widths.items()):
            direction = "OUTPUT" if pname == "rdata" else "INPUT"
            if w == 1:
                use = "    USE CLOCK ;\n" if pname == "clk" else ""
                lef.append(
                    f"  PIN {pname}\n    DIRECTION {direction} ;\n{use}  END {pname}"
                )
            else:
                for idx in range(w):
                    lef.append(
                        f"  PIN {pname}[{idx}]\n    DIRECTION {direction} ;\n  END {pname}[{idx}]"
                    )
        lef.append(f"END {mod}\n")
    lef.append("END LIBRARY\n")
    lef_path.write_text("\n".join(lef))
    print(
        f"Cleaned netlist: stripped {bb_n} blackbox param lists, {signed_n} signed qualifiers"
    )


def parse_stat(p: Path) -> tuple[int, int, float, float]:
    txt = p.read_text()
    cells = 0
    area = 0.0
    dffs = 0
    seq_area = 0.0
    sec = (
        txt.split("=== design hierarchy ===")[-1]
        if "=== design hierarchy ===" in txt
        else txt
    )
    for line in sec.splitlines():
        mc = re.match(
            r"^\s+(\d+)\s+([0-9.E+\-]+)(?:\s+(?:[\d\-]+)\s+(?:[0-9.E+\-]+))?\s+cells$",
            line,
        )
        if mc:
            cells = int(mc.group(1))
        md = re.match(
            r"^\s+(\d+)\s+([0-9.E+\-]+)(?:\s+(?:[\d\-]+)\s+(?:[0-9.E+\-]+))?\s+(DFF\w*)$",
            line,
        )
        if md:
            dffs += int(md.group(1))
    ma = re.search(r"Chip area for (?:top )?module '[^']+':\s+([0-9.]+)", sec)
    if ma:
        area = float(ma.group(1))
    ms = re.search(r"of which used for sequential elements:\s+([0-9.]+)", sec)
    if ms:
        seq_area = float(ms.group(1))
    return cells, dffs, area, seq_area


def parse_rss_mb(time_path: Path | None) -> float:
    if not time_path or not time_path.exists():
        return 0.0
    m = re.search(
        r"Maximum resident set size \(kbytes\):\s+(\d+)", time_path.read_text()
    )
    return int(m.group(1)) / 1024.0 if m else 0.0


def parse_wall(time_path: Path | None) -> str:
    if not time_path or not time_path.exists():
        return "see timings.txt"
    m = re.search(r"Elapsed \(wall clock\) time .*?:\s+(\S+)", time_path.read_text())
    return m.group(1) if m else "n/a"


def summarize(work: Path, out: Path) -> None:
    rows = []
    for label, stat_p, time_p in [
        ("VX_pending_size (SIZE=16)", work / "r1_pending/stat.rpt", work / "r1_pending/time.txt"),
        ("VX_multiplier (32x32, LAT=1)", work / "r2_mul/stat.rpt", work / "r2_mul/time.txt"),
        ("VX_tcu_fedp_tfr (TFR FP16)", work / "r3_tcu/reports/nangate45/VX_tcu_fedp_tfr/base/synth_stat.txt", work / "r3_tcu/time.txt"),
        ("VX_core_top (RV32IM 1c/4w/4t)", work / "r4_core/stat_lib.rpt", work / "r4_core/time.txt"),
    ]:
        c, d, a, sa = parse_stat(stat_p)
        rows.append((label, c, d, a, sa, parse_wall(time_p), parse_rss_mb(time_p)))

    lines = [
        "=== Vortex GPU 4-Rung Ladder Summary (Nangate45, Yosys read_slang) ===",
        f"{'Design':32s} {'Cells':>9s} {'DFFs':>8s} {'Area(um2)':>12s} {'Seq%':>7s} {'Wall':>12s} {'PeakMB':>8s}",
    ]
    for label, c, d, a, sa, wt, rss in rows:
        pct = (sa / a * 100.0) if a > 0 else 0.0
        lines.append(f"{label:32s} {c:9d} {d:8d} {a:12.1f} {pct:6.1f}% {wt:>12s} {rss:8.1f}")
    (out / "ladder_summary.txt").write_text("\n".join(lines) + "\n")

    core_txt = (work / "r4_core/stat_lib.rpt").read_text()
    mods = []
    cur, cells, dffs = None, 0, 0
    for line in core_txt.splitlines():
        m = re.match(r"^=== (.+) ===$", line)
        if m:
            cur, cells, dffs = m.group(1), 0, 0
            continue
        if cur is None or cur == "design hierarchy":
            continue
        mc = re.match(
            r"^\s+(\d+)\s+([0-9.E+\-]+)(?:\s+(?:[\d\-]+)\s+(?:[0-9.E+\-]+))?\s+cells$",
            line,
        )
        if mc:
            cells = int(mc.group(1))
        md = re.match(
            r"^\s+(\d+)\s+[0-9.E+\-]+(?:\s+(?:[\d\-]+)\s+(?:[0-9.E+\-]+))?\s+DFF_X\d+$",
            line,
        )
        if md:
            dffs += int(md.group(1))
        ma = re.match(r"^\s+Chip area for (?:top )?module '[^']+':\s+([0-9.]+)", line)
        if ma:
            mods.append((float(ma.group(1)), cells, dffs, cur))
            cur = None
    mods.sort(reverse=True)
    summary = ["=== VX_core_top Submodule Breakdown (inclusive area, Nangate45) ==="]
    for a, c, d, name in mods[:25]:
        short = name.replace("$VX_core_top.core.", " | ").replace("$VX_core_top.", " | ")
        summary.append(f"  {a:10.1f} um2 | {c:7d} cells | {d:6d} DFFs | {short}")

    sram_rpt = out / "core_sram_area.rpt"
    if sram_rpt.exists():
        srams = []
        total_bits = 0
        for line in sram_rpt.read_text().splitlines():
            ms = re.match(
                r"^\s*(\d+)\s+x\s+(\d+)\s+est\s+([0-9.]+)\s+tiled\s+([0-9.]+)\s+.*?\s+(\S+)\s*$",
                line,
            )
            if ms:
                depth, width = int(ms.group(1)), int(ms.group(2))
                total_bits += depth * width
                srams.append((ms.group(5), depth, width, float(ms.group(3)), float(ms.group(4))))
        summary.append(
            f"\n=== SRAM Blackbox Inventory ({len(srams)} macros, {total_bits} bits = {total_bits/8192:.2f} KiB, from sram_cost.py) ==="
        )
        for inst, depth, width, est, tiled in srams:
            summary.append(
                f"  {inst:22s} {depth:4d} x {width:3d}  ({depth*width/8192:4.2f} KiB)  est={est:7.1f} um2  tiled={tiled:7.1f} um2"
            )
    (out / "core_stat_summary.txt").write_text("\n".join(summary) + "\n")


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p_clean = sub.add_parser("clean")
    p_clean.add_argument("mapped", type=Path)
    p_clean.add_argument("sta", type=Path)
    p_clean.add_argument("lef", type=Path)
    p_sum = sub.add_parser("summary")
    p_sum.add_argument("work", type=Path)
    p_sum.add_argument("out", type=Path)
    args = ap.parse_args()
    if args.cmd == "clean":
        clean_and_lef(args.mapped, args.sta, args.lef)
    else:
        summarize(args.work, args.out)


if __name__ == "__main__":
    main()
