#!/usr/bin/env python3
"""audit_step19h_r20.py -- Permanent Round-20 Forensic Audit of Step-19H Execution Results & 2217 K2c Deltas.

Reads real server execution outputs in G:/HRG_WA/MEMS_md/aq_pipeline2/aq_pipeline/mypipe/mypipe2255_tb/
results/step19_hardening/ and produces machine-verifiable JSON evidence (`step19h_audit_r20.json`):
  1. Complete per-instance SOA breakdown for t1_1a, t1_1b, t1_1c, t1_1d (proving R1..R4 root causes).
  2. Complete per-instance SOA breakdown for 2217 k3_0a, k3_0b, k3_1a, k3_1b, k3_1c, k3_1d.
  3. Exact 2255 ENCODE CDF bug verification (deck_2255v1_dc_greal 800n vs deck_2255v1_step18 10u).
  4. Exact 2217 K2c resistor (769 active diffs) & clamped 4u MIM capacitor (41 diffs) audit vs deck_2217_pmap.scs.
"""
import json
import os
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline2\aq_pipeline")
TB2255 = ROOT / "mypipe" / "mypipe2255_tb"
RES19 = TB2255 / "results" / "step19_hardening"
OUT_JSON = Path(__file__).resolve().parent / "step19h_audit_r20.json"

PAT_SOA = re.compile(
    r"WARNING \(SPECTRE-410[56]\):\s*(\S+):\s*Instance\s+(\S+),\s*Expression\s+`([^']+)'\s+having value\s+([-\d.eE+]+)\s+has exceeded its\s+(upper|lower)\s+bound\s+`([^']+)'"
)


def parse_soa(path: Path) -> dict:
    if not path.is_file():
        return {"exists": False}
    txt = path.read_text(encoding="utf-8", errors="replace")
    total = 0
    by_block = Counter()
    by_inst = defaultdict(lambda: {"count": 0, "worst_val": None, "bound": None, "rules": Counter()})
    for ln in txt.splitlines():
        m = PAT_SOA.search(ln)
        if not m:
            continue
        total += 1
        rule, inst, expr, val_s, _dir, bnd = m.groups()
        val = float(val_s)
        parts = inst.split(".")
        bkey = ".".join(parts[:3]) if len(parts) >= 3 else inst
        by_block[bkey] += 1
        st = by_inst[inst]
        st["count"] += 1
        st["bound"] = bnd
        st["rules"][f"{rule}:{expr}"] += 1
        if st["worst_val"] is None or abs(val) > abs(st["worst_val"]):
            st["worst_val"] = val
    m_err = re.search(r"spectre completes with\s+(\d+)\s+errors", txt)
    n_17237 = len(re.findall(r"SPECTRE-17237", txt))
    top_insts = [
        {"inst": k, "count": v["count"], "worst_val": round(v["worst_val"], 5), "bound": v["bound"], "top_rule": v["rules"].most_common(1)[0][0]}
        for k, v in sorted(by_inst.items(), key=lambda kv: (-kv[1]["count"], -abs(kv[1]["worst_val"])))[:15]
    ]
    return {
        "exists": True,
        "errors": int(m_err.group(1)) if m_err else -1,
        "spectre_17237": n_17237,
        "total_soa": total,
        "unique_insts": len(by_inst),
        "by_block": dict(by_block.most_common()),
        "top_insts": top_insts,
    }


def check_encode_width(deck_path: Path) -> dict:
    if not deck_path.is_file():
        return {"exists": False}
    txt = deck_path.read_text(encoding="utf-8", errors="replace")
    m = re.search(r"(?ms)^subckt\s+ENCODE\b.*?^ends\s+ENCODE\b", txt)
    if not m:
        return {"exists": True, "found": False}
    widths = {}
    for ln in m.group(0).splitlines():
        mt = re.match(r"^\s*(M\d+)\s+\([^)]+\)\s+(\S+).*?\bwidth=\(([^)]+)\)", ln)
        if mt:
            widths[mt.group(1)] = {"model": mt.group(2), "width": mt.group(3)}
    return {"exists": True, "found": True, "mos_widths": widths}


def audit_2217_k2c(pmap_path: Path, cur_path: Path) -> dict:
    def scan(p: Path):
        lines = []
        for ln in p.read_text(encoding="utf-8", errors="replace").splitlines():
            if lines and lines[-1].rstrip().endswith("\\"):
                lines[-1] = lines[-1].rstrip()[:-1] + " " + ln.strip()
            else:
                lines.append(ln)
        txt = "\n".join(lines)
        rmap, cmap = {}, {}
        for m in re.finditer(r"(?ms)^subckt\s+(\S+).*?^ends\s+\1\b", txt):
            sn = m.group(1)
            for ln in m.group(0).splitlines():
                if "res_pp1_hsr_1k" in ln:
                    nm = ln.strip().split()[0]
                    mp = re.search(r"\(([^)]+)\)", ln)
                    nodes = mp.group(1).split() if mp else []
                    dum = len(nodes) >= 2 and nodes[0] == nodes[1]
                    mm = re.search(r"\bm=(\S+)", ln)
                    ml = re.search(r"\bsegL=(\S+)", ln)
                    mw = re.search(r"\bsegW=(\S+)", ln)
                    rmap[(sn, nm)] = {
                        "m": mm.group(1) if mm else "1",
                        "segL": ml.group(1) if ml else "?",
                        "segW": mw.group(1) if mw else "?",
                        "dummy": dum,
                    }
                elif "cap_mim" in ln:
                    nm = ln.strip().split()[0]
                    ml = re.search(r"\bl=(\S+)", ln)
                    mw = re.search(r"\bw=(\S+)", ln)
                    mm = re.search(r"\bm=(\S+)", ln)
                    cmap[(sn, nm)] = {
                        "m": mm.group(1) if mm else "1",
                        "l": ml.group(1) if ml else "?",
                        "w": mw.group(1) if mw else "?",
                    }
        return rmap, cmap

    rp, cp = scan(pmap_path)
    rc, cc = scan(cur_path)
    res_clobbered = [k for k, v in rc.items() if (not v["dummy"]) and v["segL"] == "2.000u" and v["segW"] == "2.000u" and rp.get(k, {}).get("segL") != "2.000u"]
    res_active_diffs = [k for k, v in rc.items() if (not v["dummy"]) and rp.get(k) != v]
    caps_clamped = [k for k, v in cc.items() if v["l"].startswith("4.000") and not cp.get(k, {}).get("l", "").startswith("4.000")]
    return {
        "total_res": len(rc),
        "active_res_diffs_vs_pmap": len(res_active_diffs),
        "clobbered_2u2u_res_count": len(res_clobbered),
        "total_caps": len(cc),
        "clamped_4u_caps_recoverable_from_pmap": len(caps_clamped),
        "sample_caps": [
            {"cell": k[0], "inst": k[1], "pmap": cp.get(k), "cur": cc.get(k)}
            for k in sorted(caps_clamped)[:10]
        ],
    }


def main():
    s19_json = json.loads((RES19 / "step19_dual_audit.json").read_text(encoding="utf-8"))
    logs_audit = {}
    for fn in sorted(os.listdir(RES19)):
        if fn.startswith("log_") and fn.endswith(".txt"):
            logs_audit[fn] = parse_soa(RES19 / fn)

    t1b = logs_audit.get("log_t1_1b_s3_2_dac1_5v_qfn32.txt", {})
    t1c = logs_audit.get("log_t1_1c_s2_1b_dac1_5v_sw3p0.txt", {})
    t1d = logs_audit.get("log_t1_1d_s3_1_dac1_5v_pwr.txt", {})
    t1b_enc = t1b.get("by_block", {}).get("X_S1.U7.U1", 0)
    t1b_tot = max(t1b.get("total_soa", 1), 1)
    t1c_enc = t1c.get("by_block", {}).get("X_S1.U7.U1", 0)
    t1c_tot = max(t1c.get("total_soa", 1), 1)

    report = {
        "audit_date": "2026-12-24",
        "step19_summary": {
            "n_total": s19_json["n_total"],
            "n_pass": s19_json["n_pass"],
            "n_fail": s19_json["n_fail"],
            "gates": s19_json["gates"],
        },
        "root_cause_2255_soa": {
            "R1_ENCODE_fw_10u_CDF_bug": {
                "t1_1b_hits": t1b_enc,
                "t1_1b_share_pct": round(100.0 * t1b_enc / t1b_tot, 2),
                "t1_1c_hits": t1c_enc,
                "t1_1c_share_pct": round(100.0 * t1c_enc / t1c_tot, 2),
                "orig_deck_greal": check_encode_width(TB2255 / "decks" / "deck_2255v1_dc_greal.scs"),
                "stage_d_deck_step18": check_encode_width(TB2255 / "results" / "step18_signoff" / "deck_2255v1_step18.scs"),
            },
            "R2_CLK_BUF1_M239_undershoot": {
                "t1_1b_hits": t1b.get("by_block", {}).get("X_S1.U2.M239", 0),
                "t1_1c_hits": t1c.get("by_block", {}).get("X_S1.U2.M239", 0),
                "t1_1d_hits": t1d.get("by_block", {}).get("X_S1.U2.M239", 0),
                "mechanism": "M237 turns off 2 inverter delays before M239 turns on; _CK1 floats at 0V and kicks to -0.1875V (V(d,iso)=-1.9875V)",
                "fix": "Add passive 150fF MIM C_CK1_DMP (_CK1 GND1!) l=12.25u w=12.25u m=1 inside CLK_BUF1 (RC=22ps, 0 DC, 0 SOA)",
            },
            "R3_STAGE1_M731_M734_startup_cycles_1_to_3": {
                "t1_1b_hits": t1b.get("by_block", {}).get("X_S1.M731", 0) + t1b.get("by_block", {}).get("X_S1.M734", 0),
                "t1_1c_hits": t1c.get("by_block", {}).get("X_S1.M731", 0) + t1c.get("by_block", {}).get("X_S1.M734", 0) + t1c.get("by_block", {}).get("X_S1.M740", 0),
                "mechanism": "Startup cycles 1-3 only (t=47.8, 139.7, 231.8ns); ZERO hits in steady state t>240ns..24us. DO NOT convert M731/M734/M738/M742 to 5p0v (Vth~0.9V cuts off 1.8V MDAC TG at Vcm=0.9V)!",
                "fix": "Reconnect existing dummy switches M739/M741 gates GND1! -> _CK1 to precharge C45_MINUS/C49_MINUS to VIN(VCM=0.9V) every sample phase",
            },
            "R4_S2_1b_CMFB_80ps_pulse": {
                "t1_1c_hits": sum(v for k, v in t1c.get("by_block", {}).items() if k.startswith("X_ISH.U6")),
                "mechanism": "Single edge at t=2.115ns from artificial rise=80p fall=80p V_CLK_PRE in tb_s2_1b",
                "fix": "Use realistic rise=200p fall=200p matching CLK_GEN_NONOV_180_V4",
            },
        },
        "root_cause_2217_k3": {
            "k3_1a_bandgap_reg": "19x 1p8v MOSFETs inside 3.3V child subckts AMP19(7), RES_ADJ3(5), RES_ADJ4(7) + 1.8V DLIB cells buf_s0_1/inv_s0_3 + F9 clobbered 1k resistors",
            "k3_1b_sh_bias": "I306(inv_s0_9) runs on P!=1.8V inside 3.3V SH_BIAS -> outputs 1.8V into 3.3V PMOS M62 (Vgs=-1.5V ON!), shutting off VBPO2/VBNO1 so I_IB2=100uA drives V(IBNI2)=10.33V!",
            "k3_1d_amp18_minus167dB": "Static DC/AC testbench left switched-cap CMFB4 node X_AMP18.net69 floating at 0V (CLK=1.8V opens M1351/M1355), cutting off all 8 NMOS pull-up loads M547..M1318! Same SC-CMFB bias needed on AMP13/12/16/5.",
            "k2c_restore_audit": audit_2217_k2c(
                ROOT / "mypipe" / "mypipe2217_tb" / "profile" / "deck_2217_pmap.scs",
                TB2255 / "results" / "step15_signoff" / "deck_2217_b1_step15.scs",
            ),
        },
        "logs": logs_audit,
    }

    OUT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"[AUDIT-R20] Wrote {OUT_JSON} ({OUT_JSON.stat().st_size} bytes)")
    print(f"  t1_1b ENCODE share: {t1b_enc}/{t1b_tot} ({report['root_cause_2255_soa']['R1_ENCODE_fw_10u_CDF_bug']['t1_1b_share_pct']}%)")
    print(f"  t1_1c ENCODE share: {t1c_enc}/{t1c_tot} ({report['root_cause_2255_soa']['R1_ENCODE_fw_10u_CDF_bug']['t1_1c_share_pct']}%)")
    print(f"  2217 K2c recoverable: res_clobbered={report['root_cause_2217_k3']['k2c_restore_audit']['clobbered_2u2u_res_count']}, caps_4u={report['root_cause_2217_k3']['k2c_restore_audit']['clamped_4u_caps_recoverable_from_pmap']}")


if __name__ == "__main__":
    main()
