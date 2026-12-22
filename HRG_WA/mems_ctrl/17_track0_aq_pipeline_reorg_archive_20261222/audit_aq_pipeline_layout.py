#!/usr/bin/env python3
"""audit_aq_pipeline_layout.py -- Read-only pre/post layout, clutter, and cds.lib verifier for aq_pipeline."""

import argparse
import json
import os
import re
import sys
from pathlib import Path


def dir_stats(p: Path):
    n_files = 0
    total_b = 0
    for root, _, files in os.walk(p):
        for fn in files:
            fp = Path(root) / fn
            try:
                if not fp.is_symlink():
                    total_b += fp.stat().st_size
                n_files += 1
            except OSError:
                pass
    return n_files, total_b


def is_oa_lib(d: Path) -> bool:
    return (d / "cdsinfo.tag").exists() or (d / "data.dm").exists() or (d / "tech.db").exists()


def check_cds_lib(cds_path: Path, base_dir: Path) -> dict:
    out = {"path": str(cds_path), "exists": cds_path.is_file(), "defines": [], "assigns": [], "broken_defines": []}
    if not cds_path.is_file():
        return out
    for ln in cds_path.read_text(encoding="utf-8", errors="ignore").splitlines():
        s = ln.strip()
        if not s or s.startswith("#") or s.startswith("--"):
            continue
        md = re.match(r"^DEFINE\s+(\S+)\s+(\S+)", s)
        if md:
            lib, raw_p = md.group(1), md.group(2)
            p_obj = Path(raw_p)
            resolved = p_obj if p_obj.is_absolute() else (base_dir / p_obj)
            # On Windows audit against Linux /mnt/data/anqi/aq_pipeline paths, remap prefix if applicable
            exists = resolved.exists()
            if not exists and raw_p.startswith("/mnt/data/anqi/aq_pipeline/"):
                rel = raw_p.split("/mnt/data/anqi/aq_pipeline/", 1)[1]
                # Find aq_pipeline root above base_dir
                aq_root = base_dir if base_dir.name == "aq_pipeline" else base_dir.parent
                exists = (aq_root / rel).exists()
            entry = {"lib": lib, "target": raw_p, "exists": exists}
            out["defines"].append(entry)
            if not exists:
                out["broken_defines"].append(entry)
        ma = re.match(r"^ASSIGN\s+(\S+)\s+COMBINE\s+(.+)$", s)
        if ma:
            out["assigns"].append({"group": ma.group(1), "members": ma.group(2).split()})
    return out


def audit_root(aq_root: Path) -> dict:
    aq_root = aq_root.resolve()
    mp = aq_root / "mypipe"
    tb255 = mp / "mypipe2255_tb"
    tb217 = mp / "mypipe2217_tb"

    tot_files, tot_b = dir_stats(aq_root)
    mp_files, mp_b = dir_stats(mp) if mp.is_dir() else (0, 0)

    ahdl_dirs = []
    ahdl_files = 0
    ahdl_b = 0
    for root, dirs, _ in os.walk(aq_root):
        keep = []
        for dn in dirs:
            dp = Path(root) / dn
            if dn.endswith(".ahdlSimDB"):
                nf, nb = dir_stats(dp)
                ahdl_dirs.append(str(dp.relative_to(aq_root)).replace("\\", "/"))
                ahdl_files += nf
                ahdl_b += nb
            else:
                keep.append(dn)
        dirs[:] = keep

    root_mds = sorted(p.name for p in aq_root.iterdir() if p.is_file() and p.suffix.lower() == ".md" and p.name.lower() != "readme.md")
    root_logs = sorted(p.name for p in aq_root.iterdir() if p.is_file() and ".log" in p.name.lower())
    mp_mds = sorted(p.name for p in mp.iterdir() if p.is_file() and p.suffix.lower() == ".md" and p.name.lower() != "readme.md") if mp.is_dir() else []
    mp_logs = sorted(p.name for p in mp.iterdir() if p.is_file() and ".log" in p.name.lower()) if mp.is_dir() else []

    sim_dir = mp / "simulation"
    sim_files, sim_b = dir_stats(sim_dir) if sim_dir.is_dir() else (0, 0)

    legacy_steps = sorted(p.name for p in tb255.glob("step*") if p.is_dir()) if tb255.is_dir() else []
    legacy_res = sorted(p.name for p in (tb255 / "results").glob("step*") if p.is_dir()) if (tb255 / "results").is_dir() else []

    # Active Step-16 dependency health check
    deps = {
        "tb_run_sh": (mp / "document" / "tb" / "tb_run.sh").is_file(),
        "run_skill_sh": (mp / "document" / "repoint" / "run_skill.sh").is_file(),
        "tb_deck_v3_py": (tb255 / "step02_stageM" / "tb_deck_v3.py").is_file(),
        "tb_netlist_audit_py": (mp / "document" / "tb" / "tb_netlist_audit.py").is_file(),
        "deck_2255_step15": (tb255 / "results" / "step15_signoff" / "deck_2255v1_step15.scs").is_file(),
        "deck_2217_step15": (tb255 / "results" / "step15_signoff" / "deck_2217_b1_step15.scs").is_file(),
        "power_map_2217": (tb217 / "profile" / "power_map_2217.json").is_file(),
    }

    cds_root = check_cds_lib(aq_root / "cds.lib", aq_root)
    cds_mp = check_cds_lib(mp / "cds.lib", mp)

    return {
        "aq_root": str(aq_root),
        "totals": {
            "aq_files": tot_files,
            "aq_size_MB": round(tot_b / (1024 * 1024), 2),
            "mypipe_files": mp_files,
            "mypipe_size_MB": round(mp_b / (1024 * 1024), 2),
        },
        "clutter": {
            "ahdlSimDB_dirs": len(ahdl_dirs),
            "ahdlSimDB_files": ahdl_files,
            "ahdlSimDB_MB": round(ahdl_b / (1024 * 1024), 2),
            "root_loose_md_count": len(root_mds),
            "root_loose_log_count": len(root_logs),
            "mypipe_loose_md_count": len(mp_mds),
            "mypipe_loose_log_count": len(mp_logs),
            "simulation_ihnl_files": sim_files,
            "simulation_ihnl_MB": round(sim_b / (1024 * 1024), 2),
        },
        "tb255_steps": legacy_steps,
        "tb255_results_steps": legacy_res,
        "step16_active_deps": deps,
        "step16_deps_all_ok": all(deps.values()),
        "cds_lib_root": cds_root,
        "cds_lib_mypipe": cds_mp,
    }


def main():
    ap = argparse.ArgumentParser(description="Audit aq_pipeline directory cleanliness, cds.lib, and Step-16 dependencies")
    ap.add_argument("--aq-root", default="/mnt/data/anqi/aq_pipeline", help="Path to aq_pipeline root")
    ap.add_argument("--out-json", default="", help="Optional JSON report output path")
    ap.add_argument("--strict-post-r1", action="store_true", help="Exit non-zero if R1 cleanliness gates fail")
    args = ap.parse_args()

    rep = audit_root(Path(args.aq_root))
    if args.out_json:
        p = Path(args.out_json)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(rep, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")

    print(f"AQ_PIPELINE AUDIT: {rep['aq_root']}")
    print(f"  Total   : {rep['totals']['aq_files']} files, {rep['totals']['aq_size_MB']} MB (mypipe: {rep['totals']['mypipe_files']} files, {rep['totals']['mypipe_size_MB']} MB)")
    print(f"  Clutter : ahdlSimDB={rep['clutter']['ahdlSimDB_dirs']} dirs ({rep['clutter']['ahdlSimDB_MB']} MB), "
          f"loose_md={rep['clutter']['root_loose_md_count']}+{rep['clutter']['mypipe_loose_md_count']}, "
          f"loose_log={rep['clutter']['root_loose_log_count']}+{rep['clutter']['mypipe_loose_log_count']}, "
          f"ihnl={rep['clutter']['simulation_ihnl_files']} files")
    print(f"  Step16  : deps_all_ok={rep['step16_deps_all_ok']} ({sum(rep['step16_active_deps'].values())}/{len(rep['step16_active_deps'])})")
    print(f"  cds.lib : root_broken={len(rep['cds_lib_root']['broken_defines'])}, root_groups={len(rep['cds_lib_root']['assigns'])} | "
          f"mypipe_broken={len(rep['cds_lib_mypipe']['broken_defines'])}, mypipe_groups={len(rep['cds_lib_mypipe']['assigns'])}")

    if args.strict_post_r1:
        ok = (
            rep["clutter"]["ahdlSimDB_dirs"] == 0
            and rep["clutter"]["root_loose_md_count"] == 0
            and rep["clutter"]["mypipe_loose_md_count"] == 0
            and rep["clutter"]["root_loose_log_count"] == 0
            and rep["clutter"]["mypipe_loose_log_count"] == 0
            and rep["step16_deps_all_ok"]
            and len(rep["cds_lib_root"]["broken_defines"]) == 0
            and len(rep["cds_lib_mypipe"]["broken_defines"]) == 0
            and len(rep["cds_lib_mypipe"]["assigns"]) >= 5
        )
        print(f"  STRICT_POST_R1: {'PASS' if ok else 'FAIL'}")
        return 0 if ok else 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
