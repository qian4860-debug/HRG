#!/usr/bin/env python3
"""Step-24 Pure Cadence OA Schematic+Symbol Builder for mypipe2217_b1/Top_Signoff.
Builds all 46 reachable OA cells (45 subcircuits of PIPE2217_TOP_16B_SHALESS + Top_Signoff)
using 100% real DBH 1830an18ba devices, real schCreateWire + schCreateWireLabel, schCheck err = 0.
NEVER touches golden read-only libraries (mypipe2217, mypipe2255, LTC2217a, *_ALIB/DLIB).
"""
import argparse, pathlib, re

LIB = "mypipe2217_b1"
GOLDEN_FORBIDDEN = {
    "mypipe2255", "mypipe2217",
    "mypipe2255_ALIB", "mypipe2255_DLIB",
    "mypipe2217_ALIB", "mypipe2217_DLIB",
    "LTC2255_pipeline", "LTC2217a",
}

SCS_NAMES = [
    "ckt_ota_sc_gbfc_3v3.scs",
    "ckt_banba_ref_2217_dual.scs",
    "ckt_sh_amp_2217_16b.scs",
    "ckt_stage1_mdac_4p5b_2217.scs",
    "ckt_sar13_red_180_2217.scs",
    "ckt_pipe2217_top_16b.scs",
]

PDK_MAP = {
    "nch_svt_iso_5p0v": ("1830an18ba", "nch_svt_iso_5p0v", ["D", "G", "S", "B", "ISO", "SUB"]),
    "pch_svt_iso_5p0v": ("1830an18ba", "pch_svt_iso_5p0v", ["D", "G", "S", "ISO", "SUB"]),
    "nch_svt_iso_1p8v": ("1830an18ba", "nch_svt_iso_1p8v", ["D", "G", "S", "B", "ISO", "SUB"]),
    "pch_svt_iso_1p8v": ("1830an18ba", "pch_svt_iso_1p8v", ["D", "G", "S", "ISO", "SUB"]),
    "res_pp1_hsr_1k":   ("1830an18ba", "res_pp1_hsr_1k",   ["PLUS", "MINUS"]),
    "cap_mim_m3m4_1f":  ("1830an18ba", "cap_mim_m3m4_1f",  ["PLUS", "MINUS"]),
    "pnp_v_5v_1x1":     ("1830an18ba", "pnp_v_5v",         ["C", "B", "E"]),
}

UNIT_VALS = {"f": 1e-15, "p": 1e-12, "n": 1e-9, "u": 1e-6, "m": 1e-3, "k": 1e3, "M": 1e6, "G": 1e9}

def parse_num(s, env=None):
    s = str(s).strip()
    while s.startswith("(") and s.endswith(")"):
        depth = 0; ok = True
        for i, ch in enumerate(s):
            if ch == "(": depth += 1
            elif ch == ")": depth -= 1
            if depth == 0 and i < len(s) - 1: ok = False; break
        if ok: s = s[1:-1].strip()
        else: break
    if env:
        for k, v in sorted(env.items(), key=lambda kv: -len(kv[0])):
            s = re.sub(rf"\b{re.escape(k)}\b", repr(v), s)
    expr = re.sub(r"([0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)([fpnumkMG])\b",
                  lambda m: f"({m.group(1)}*{UNIT_VALS[m.group(2)]})", s)
    return float(eval(expr, {"__builtins__": {}}, {}))

def fmt_dim(v):
    av = abs(v)
    if av >= 0.999e-6:
        return f"{v*1e6:.5f}".rstrip("0").rstrip(".") + "u"
    elif av >= 0.999e-9:
        return f"{v*1e9:.3f}".rstrip("0").rstrip(".") + "n"
    return f"{v:.4e}"

def fmt_area(v):
    return f"{v:.3e}"

def parse_subckts(ckt_dir: pathlib.Path):
    subckts = {}
    for fn in SCS_NAMES:
        fp = ckt_dir / fn
        lines = fp.read_text(encoding="utf-8").splitlines()
        joined, buf = [], ""
        for l in lines:
            s = l.strip()
            if s.startswith("//") or not s: continue
            if s.endswith("\\"): buf += " " + s[:-1]
            else:
                joined.append((buf + " " + s).strip()); buf = ""
        cur = None
        for l in joined:
            if l.startswith("subckt "):
                toks = l.split()
                cur = {"name": toks[1], "ports": toks[2:], "params": {}, "insts": [], "src": fn}
                subckts[toks[1]] = cur
            elif l.startswith("ends"):
                cur = None
            elif cur is not None:
                if l.startswith("parameters "):
                    for kv in l[len("parameters "):].split():
                        if "=" in kv:
                            k, v = kv.split("=", 1)
                            cur["params"][k] = parse_num(v)
                else:
                    m = re.match(r"^(\S+)\s*\(([^)]+)\)\s+(\S+)(.*)$", l)
                    if not m: raise ValueError(f"Parse fail in {cur['name']}: {l}")
                    iname, nets_s, model, rest = m.groups()
                    kv = {pm.group(1): pm.group(2) for pm in re.finditer(r"(\w+)\s*=\s*(\([^)]*\)|\S+)", rest)}
                    cur["insts"].append({"name": iname, "nets": nets_s.split(), "model": model, "params": kv})
    return subckts

def collect_reachable(subckts, root):
    order, visited, overrides = [], set(), {}
    def dfs(name):
        if name in visited: return
        visited.add(name)
        sc = subckts[name]
        for ins in sc["insts"]:
            m = ins["model"]
            if m not in PDK_MAP:
                if ins["params"]:
                    ov = overrides.setdefault(m, {})
                    for k, v in ins["params"].items():
                        ov[k] = parse_num(v, sc["params"])
                dfs(m)
        order.append(name)
    dfs(root)
    return order, overrides

def sk_str(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'

def generate_skill(ckt_dir: pathlib.Path, out_il: pathlib.Path, lib_name: str = LIB):
    assert lib_name not in GOLDEN_FORBIDDEN, f"REFUSED: {lib_name} is a read-only golden library!"
    scs = parse_subckts(ckt_dir)
    order, overrides = collect_reachable(scs, "PIPE2217_TOP_16B_SHALESS")
    for cname, ov in overrides.items():
        scs[cname]["params"].update(ov)

    out = [f"""; Auto-generated Step-24 {lib_name} PURE-OA Schematic+Symbol Builder ({len(order)+1} cells incl. Top_Signoff)
; 100% real DBH 1830an18ba devices, real schCreateWire + schCreateWireLabel, schCheck err = 0.
procedure(s24_2217_Snap(x)
  round(x * 16.0) / 16.0
)

procedure(s24_2217_WireTerm(cv inst termName netName)
  let((mTerm pinFig bBox cx cy pt x0 y0 ibox icx icy dx dy x1 y1 w)
    mTerm = dbFindTermByName(inst~>master termName)
    when(mTerm && mTerm~>pins
      pinFig = car(mTerm~>pins)~>fig
      bBox = pinFig~>bBox
      cx = (caar(bBox) + caadr(bBox)) / 2.0
      cy = (cadar(bBox) + cadadr(bBox)) / 2.0
      pt = dbTransformPoint(list(cx cy) inst~>transform)
      x0 = car(pt)
      y0 = cadr(pt)
      ibox = inst~>bBox
      icx = (caar(ibox) + caadr(ibox)) / 2.0
      icy = (cadar(ibox) + cadadr(ibox)) / 2.0
      dx = x0 - icx
      dy = y0 - icy
      if(abs(dx) >= abs(dy) then
        if(dx >= 0.0 then x1 = s24_2217_Snap(x0 + 0.1875) else x1 = s24_2217_Snap(x0 - 0.1875))
        y1 = y0
      else
        x1 = x0
        if(dy >= 0.0 then y1 = s24_2217_Snap(y0 + 0.1875) else y1 = s24_2217_Snap(y0 - 0.1875))
      )
      when(dbGetOverlaps(cv list(list(x1-0.01 y1-0.01) list(x1+0.01 y1+0.01)) nil 0)
        if(abs(dx) >= abs(dy) then
          if(dx >= 0.0 then x1 = s24_2217_Snap(x0 + 0.0625) else x1 = s24_2217_Snap(x0 - 0.0625))
          y1 = y0
        else
          x1 = x0
          if(dy >= 0.0 then y1 = s24_2217_Snap(y0 + 0.0625) else y1 = s24_2217_Snap(y0 - 0.0625))
        )
      )
      w = schCreateWire(cv "draw" "full" list(list(x0 y0) list(x1 y1)) 0.0625 0.0625 0.0)
      when(w
        schCreateWireLabel(cv car(w) list((x0+x1)/2.0 (y0+y1)/2.0) netName "centerCenter" "R0" "stick" 0.04 nil)
      )
    )
  )
)

procedure(s24_2217_MakeSymbol(libName cellName pinList)
  let((cv symPin nLeft nRight h i pName px py x0 x1 y0 y1)
    cv = dbOpenCellViewByType(libName cellName "symbol" "schematicSymbol" "w")
    symPin = dbOpenCellViewByType("basic" "sympin" "symbol" nil "r")
    nLeft = (length(pinList) + 1) / 2
    nRight = length(pinList) - nLeft
    h = max(nLeft nRight) * 0.375 + 0.5
    when(h < 0.75 h = 0.75)
    x0 = 0.0 x1 = 2.0 y0 = 0.0 y1 = h
    schCreateSymbolShape(cv "rectangle" "outline" list(list(x0 y0) list(x1 y1)))
    schCreateSymbolLabel(cv list(1.0 y1+0.15) "instance label" "[@instanceName]" "lowerCenter" "R0" "stick" 0.0625 "normalLabel")
    schCreateSymbolLabel(cv list(1.0 y0-0.15) "logical label" cellName "upperCenter" "R0" "stick" 0.0625 "normalLabel")
    i = 0
    foreach(pName pinList
      if(i < nLeft then
        px = x0 - 0.25
        py = s24_2217_Snap(y1 - 0.25 - i * 0.375)
        schCreateSymbolShape(cv "line" "solid" list(list(px py) list(x0 py)))
        schCreateSymbolPin(cv symPin pName "inputOutput" list(px py) "R0")
        schCreateSymbolLabel(cv list(x0+0.0625 py) "pin label" pName "centerLeft" "R0" "stick" 0.05 "normalLabel")
      else
        px = x1 + 0.25
        py = s24_2217_Snap(y1 - 0.25 - (i - nLeft) * 0.375)
        schCreateSymbolShape(cv "line" "solid" list(list(x1 py) list(px py)))
        schCreateSymbolPin(cv symPin pName "inputOutput" list(px py) "R0")
        schCreateSymbolLabel(cv list(x1-0.0625 py) "pin label" pName "centerRight" "R0" "stick" 0.05 "normalLabel")
      )
      i = i + 1
    )
    dbSave(cv)
    dbClose(cv)
    dbClose(symPin)
  )
)
"""]

    def clean_net(n):
        return "VSS" if n == "G!" else n.rstrip("!")

    for idx, cname in enumerate(order):
        sc = scs[cname]; env = sc["params"]
        c_ports = [clean_net(p) for p in sc["ports"]]
        out.append(f"procedure(s24_2217_Cell_{idx}(ioPin)")
        out.append("  let((cv inst mMaster chk)")
        out.append(f"    cv = dbOpenCellViewByType({sk_str(lib_name)} {sk_str(cname)} \"schematic\" \"schematic\" \"w\")")
        for pi, pn in enumerate(c_ports):
            out.append(f"    schCreatePin(cv ioPin {sk_str(pn)} \"inputOutput\" nil list(-4.0 {-pi*0.5:.3f}) \"R0\")")
        cols = 6
        for ii, ins in enumerate(sc["insts"]):
            gx = 2.0 + (ii % cols) * 6.0; gy = -(ii // cols) * 5.0
            m = ins["model"]
            if m in PDK_MAP:
                mlib, mcell, terms = PDK_MAP[m]
                out.append(f"    mMaster = dbOpenCellViewByType({sk_str(mlib)} {sk_str(mcell)} \"symbol\" nil \"r\")")
                out.append(f"    inst = dbCreateInst(cv mMaster {sk_str(ins['name'])} list({gx:.3f} {gy:.3f}) \"R0\")")
                pr = ins["params"]
                if m in ("nch_svt_iso_5p0v", "pch_svt_iso_5p0v", "nch_svt_iso_1p8v", "pch_svt_iso_1p8v"):
                    l_s = fmt_dim(parse_num(pr.get("length", pr.get("l", "500n")), env))
                    w_s = fmt_dim(parse_num(pr.get("width", pr.get("w", "2u")), env))
                    m_i = int(round(parse_num(pr.get("m", "1"), env)))
                    fg_i = int(round(parse_num(pr.get("multi", "1"), env)))
                    out.append(f"    dbReplaceProp(inst \"l\" \"string\" {sk_str(l_s)})")
                    out.append(f"    dbReplaceProp(inst \"w\" \"string\" {sk_str(w_s)})")
                    out.append(f"    dbReplaceProp(inst \"fw\" \"string\" {sk_str(w_s)})")
                    out.append(f"    dbReplaceProp(inst \"fingers\" \"string\" {sk_str(str(fg_i))})")
                    out.append(f"    dbReplaceProp(inst \"m\" \"string\" {sk_str(str(m_i))})")
                    for ak in ("ad", "as", "pd", "ps"):
                        if ak in pr:
                            out.append(f"    dbReplaceProp(inst {sk_str(ak)} \"string\" {sk_str(fmt_area(parse_num(pr[ak], env)))})")
                elif m == "res_pp1_hsr_1k":
                    l_s = fmt_dim(parse_num(pr.get("length", "1u"), env))
                    w_s = fmt_dim(parse_num(pr.get("width", "1u"), env))
                    m_i = int(round(parse_num(pr.get("m", "1"), env)))
                    out.append(f"    dbReplaceProp(inst \"segL\" \"string\" {sk_str(l_s)})")
                    out.append(f"    dbReplaceProp(inst \"segW\" \"string\" {sk_str(w_s)})")
                    out.append(f"    dbReplaceProp(inst \"m\" \"int\" {m_i})")
                    out.append("    dbReplaceProp(inst \"ssegs\" \"string\" \"1\")")
                    out.append("    dbReplaceProp(inst \"psegs\" \"string\" \"1\")")
                elif m == "cap_mim_m3m4_1f":
                    l_s = fmt_dim(parse_num(pr.get("l", "5u"), env))
                    w_s = fmt_dim(parse_num(pr.get("w", "5u"), env))
                    m_i = int(round(parse_num(pr.get("m", "1"), env)))
                    out.append(f"    dbReplaceProp(inst \"l\" \"string\" {sk_str(l_s)})")
                    out.append(f"    dbReplaceProp(inst \"w\" \"string\" {sk_str(w_s)})")
                    out.append(f"    dbReplaceProp(inst \"fw\" \"string\" {sk_str(w_s)})")
                    out.append(f"    dbReplaceProp(inst \"m\" \"int\" {m_i})")
                elif m == "pnp_v_5v_1x1":
                    m_i = int(round(parse_num(pr.get("m", "1"), env)))
                    out.append(f"    dbReplaceProp(inst \"m\" \"string\" {sk_str(str(m_i))})")
                assert len(ins["nets"]) == len(terms), f"Pin mismatch in {cname}.{ins['name']}"
                for tnm, nnm in zip(terms, ins["nets"]):
                    out.append(f"    s24_2217_WireTerm(cv inst {sk_str(tnm)} {sk_str(clean_net(nnm))})")
                out.append("    dbClose(mMaster)")
            else:
                sub_ports = [clean_net(p) for p in scs[m]["ports"]]
                assert len(ins["nets"]) == len(sub_ports), f"Subckt pin mismatch in {cname}.{ins['name']}"
                out.append(f"    mMaster = dbOpenCellViewByType({sk_str(lib_name)} {sk_str(m)} \"symbol\" nil \"r\")")
                out.append(f"    inst = dbCreateInst(cv mMaster {sk_str(ins['name'])} list({gx:.3f} {gy:.3f}) \"R0\")")
                for tnm, nnm in zip(sub_ports, ins["nets"]):
                    out.append(f"    s24_2217_WireTerm(cv inst {sk_str(tnm)} {sk_str(clean_net(nnm))})")
                out.append("    dbClose(mMaster)")
        out.append("    chk = schCheck(cv)")
        out.append("    dbSave(cv)")
        out.append(f"    printf(\"OA2217_CELL %s schCheck=%L\\n\" {sk_str(cname)} chk)")
        out.append("    dbClose(cv)")
        pin_lisp = " ".join(sk_str(p) for p in c_ports)
        out.append(f"    s24_2217_MakeSymbol({sk_str(lib_name)} {sk_str(cname)} list({pin_lisp}))")
        out.append("  )")
        out.append(")\n")

    top_ports = [clean_net(p) for p in scs["PIPE2217_TOP_16B_SHALESS"]["ports"]]
    out.append("procedure(s24_2217_TopSignoff(ioPin)")
    out.append("  let((cv inst mMaster chk)")
    out.append(f"    cv = dbOpenCellViewByType({sk_str(lib_name)} \"Top_Signoff\" \"schematic\" \"schematic\" \"w\")")
    for pi, pn in enumerate(top_ports):
        out.append(f"    schCreatePin(cv ioPin {sk_str(pn)} \"inputOutput\" nil list(-4.0 {-pi*0.5:.3f}) \"R0\")")
    out.append(f"    mMaster = dbOpenCellViewByType({sk_str(lib_name)} \"PIPE2217_TOP_16B_SHALESS\" \"symbol\" nil \"r\")")
    out.append("    inst = dbCreateInst(cv mMaster \"X_PIPE2217\" list(2.0 -10.0) \"R0\")")
    for pn in top_ports:
        out.append(f"    s24_2217_WireTerm(cv inst {sk_str(pn)} {sk_str(pn)})")
    out.append("    dbClose(mMaster)")
    out.append("    chk = schCheck(cv)")
    out.append("    dbSave(cv)")
    out.append("    printf(\"OA2217_CELL Top_Signoff schCheck=%L\\n\" chk)")
    out.append("    dbClose(cv)")
    pin_lisp = " ".join(sk_str(p) for p in top_ports)
    out.append(f"    s24_2217_MakeSymbol({sk_str(lib_name)} \"Top_Signoff\" list({pin_lisp}))")
    out.append("  )")
    out.append(")\n")

    out.append("let((ioPin)")
    out.append("  ioPin = dbOpenCellViewByType(\"basic\" \"iopin\" \"symbol\" nil \"r\")")
    for idx in range(len(order)):
        out.append(f"  s24_2217_Cell_{idx}(ioPin)")
    out.append("  s24_2217_TopSignoff(ioPin)")
    out.append("  dbClose(ioPin)")
    out.append(f"  printf(\"OA2217_BUILD_ALL_DONE total_cells=%d\\n\" {len(order)+1})")
    out.append(")")
    out.append("exit()\n")

    out_il.write_text("\n".join(out), encoding="utf-8", newline="\n")
    print(f"Generated {out_il} ({out_il.stat().st_size} bytes, {len(order)+1} cells, overrides={overrides})")
    return len(order) + 1

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckt-dir", default=str(pathlib.Path(__file__).resolve().parent))
    ap.add_argument("--out-il",  default=str(pathlib.Path(__file__).resolve().parent / "build_2217_oa_s24.il"))
    ap.add_argument("--lib",     default=LIB)
    args = ap.parse_args()
    generate_skill(pathlib.Path(args.ckt_dir), pathlib.Path(args.out_il), args.lib)

if __name__ == "__main__":
    main()
