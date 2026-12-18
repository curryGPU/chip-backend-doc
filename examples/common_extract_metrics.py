#!/usr/bin/env python3
"""从 ORFS 的 logs/reports/results 提取各阶段核心指标，输出轻量化 JSON 与文本摘要。"""
import argparse
import json
import os
import re
from pathlib import Path


def read_text(path: Path) -> str:
    if not path.exists():
        return ""
    return path.read_text(encoding="utf-8", errors="ignore")


def parse_metrics_json(path: Path) -> dict:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}


def parse_stat_rpt(text: str) -> dict:
    out = {}
    m = re.search(r"Number of cells:\s+(\d+)", text)
    if m:
        out["cells"] = int(m.group(1))
    m = re.search(r"Chip area for module [^:]+:\s+([\d.]+)", text)
    if m:
        out["chip_area_um2"] = float(m.group(1))
    return out


def parse_elapsed(log_text: str):
    # ORFS logs often contain "Elapsed time: 0:12.34" or "elapsed time"
    matches = re.findall(r"Elapsed time:\s*(\d+):([\d.]+)", log_text)
    if matches:
        mins, secs = matches[-1]
        return round(int(mins) * 60 + float(secs), 2)
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--work-home", required=True)
    ap.add_argument("--platform", required=True)
    ap.add_argument("--design", required=True)
    ap.add_argument("--variant", default="base")
    ap.add_argument("--out-json", required=True)
    ap.add_argument("--out-txt", required=True)
    args = ap.parse_args()

    wh = Path(args.work_home)
    log_dir = wh / "logs" / args.platform / args.design / args.variant
    rpt_dir = wh / "reports" / args.platform / args.design / args.variant

    # Collect per-stage ORFS metadata JSONs
    stage_jsons = {}
    for jf in sorted(log_dir.glob("*.json")):
        stage_jsons[jf.stem] = parse_metrics_json(jf)

    synth_stat = parse_stat_rpt(read_text(rpt_dir / "synth_stat.txt"))
    drc_txt = read_text(rpt_dir / "5_route_drc.rpt")
    drc_count = len(re.findall(r"^violation type:", drc_txt, re.M))

    summary = {
        "platform": args.platform,
        "design": args.design,
        "variant": args.variant,
        "synth_stat": synth_stat,
        "drc_violations": drc_count,
        "stages": stage_jsons,
    }

    Path(args.out_json).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out_json).write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")

    # Build human-readable summary
    lines = [
        f"=== ORFS Metrics Summary: {args.platform}/{args.design} ({args.variant}) ===",
        f"Synth stat: {synth_stat}",
        f"Detailed Route DRC violations: {drc_count}",
        "",
    ]
    for st, data in stage_jsons.items():
        if not data:
            continue
        lines.append(f"[{st}]")
        for k in sorted(data.keys()):
            if any(x in k for x in [
                "wns", "tns", "worst_slack", "area", "util", "count",
                "wirelength", "overflow", "total_power", "leakage",
                "skew", "macro", "stdcell", "drc", "antenna", "worst_ir", "average_ir"
            ]):
                lines.append(f"  {k}: {data[k]}")
    Path(args.out_txt).write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Wrote {args.out_json} and {args.out_txt}")


if __name__ == "__main__":
    main()
