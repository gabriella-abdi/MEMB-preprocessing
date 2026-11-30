#!/usr/bin/env python3
"""
meica_qc.py - batch QC for ME-ICA (meica.py v3/v4) runs.


Looks for the failure seen in sub-IA9601 ses-2: the optimal-combination / skull-strip
step builds the EPI "brain" mask (ocv_ss) outside the head, so EPI->T1 alignment fails,
the TE-dependence analysis collapses (Kappa ~ Rho, very few accepted components) and
the MNI outputs (*_afw) are a small, displaced, cropped slab.


For every folder named meica.* under the given root(s) it reports:
  EPI mask   ocv_ss volume, fraction of it lying on bright EPI tissue, fraction of the
             bright EPI brain it covers, distance of its centre of mass from the EPI brain's
  OC fit     minimum of ocv_uni (unifized optimal combination; should be >= ~0)
  Alignment  Dice from alignp.mepi (cm_olap / ncm_olap), size of the EPI->T1 transform,
             median T2* in the alignment base
  ME-ICA     components, accepted (DFe), rejected, max/median Kappa, largest component %var
  MNI output non-zero volume and centroid of volume 0 of *_medn_afw (or *_tsoc_afw)


Usage (on the analysis server):
  /usr/local/fsl/bin/python meica_qc.py /media/lin/Expansion/cerebellum/derivatives/meica
  /usr/local/fsl/bin/python meica_qc.py ROOT1 ROOT2 --out ~/meica_qc --png all


Outputs (in --out, default ./meica_qc_<date>):
  meica_qc.csv     one row per run, all metrics + flags
  meica_qc.txt     the console table
  png/             EPI-with-mask and MNI-coverage snapshots (default: flagged runs only)


Needs numpy + nibabel (FSL's python has both); matplotlib only for the snapshots.
Thresholds are heuristics set from the IA9601 ses-2 failure; check them against the
distribution across your runs and edit TH below if needed.
"""
import argparse
import csv
import datetime
import glob
import math
import os
import re
import sys


try:
    import numpy as np
    import nibabel as nib
except ImportError as err:
    sys.exit("meica_qc.py needs numpy and nibabel. Try running it with /usr/local/fsl/bin/python, "
             "or: pip install nibabel\n(%s)" % err)


# ----------------------------------------------------------------------------------
# Thresholds. Values in [] are what the failed run sub-IA9601 ses-2 showed.
# ----------------------------------------------------------------------------------
TH = {
    # hard flags -> FAIL
    "ocv_in_head_min": 0.60,     # share of ocv_ss mask on EPI tissue                 [0.25]
    "ocv_cover_min": 0.40,       # share of bright EPI brain covered by ocv_ss         [0.04]
    "ocv_ml_min": 800.0,         # ocv_ss volume, mL                                   [426]
    "ocv_offset_max_mm": 20.0,   # ocv_ss centre of mass to EPI-brain centre of mass   [83]
    "ocv_uni_min": -1000.0,      # minimum of ocv_uni                                  [-289012]
    "dice_min": 0.50,            # better of cm_olap / ncm_olap                        [0.36]
    "mni_ml_min": 1000.0,        # non-zero volume of *_afw volume 0, mL               [535]
    "mni_offset_max_mm": 15.0,   # *_afw centroid to MNI brain centre, mm              [~30]
    # soft flags -> WARN
    "dfe_min": 15,               # accepted BOLD components                            [8]
    "kappa_max_min": 50.0,       # highest component Kappa                             [42]
    "al_shift_max_mm": 30.0,     # translation in EPI->T1 matrix, mm                   [~80]
    "al_rot_max_deg": 10.0,      # rotation in EPI->T1 matrix, degrees                 [~15]
    "t2s_low": 20.0,             # median T2* in alignment base, ms                    [24.7]
    "t2s_high": 80.0,
}
HEAD_FRAC = 0.10     # EPI voxel counts as "tissue" if > HEAD_FRAC * 99th percentile of eBbase
BRIGHT_FRAC = 0.25   # EPI voxel counts as "bright brain" if > BRIGHT_FRAC * 99th percentile
MNI_CENTRE = np.array([0.0, -20.0, 12.0])  # approximate MNI brain centroid (RAS, mm)


COLUMNS = [
    "status", "subject", "session", "run", "flags", "notes",
    "ocv_ml", "ocv_in_head", "ocv_cover", "ocv_offset_mm", "ocv_uni_min",
    "dice_cm", "dice_ncm", "dice_used", "al_shift_mm", "al_rot_deg", "t2s_median_ms",
    "n_comp", "dfe", "n_rej", "n_ign", "vex", "kappa_max", "kappa_median", "rho_median", "var_max",
    "mni_ml", "mni_cx", "mni_cy", "mni_cz", "mni_offset_mm",
    "meica_dir", "afw_file",
]




# ----------------------------------------------------------------------------------
# helpers
# ----------------------------------------------------------------------------------
def first(paths):
    for p in paths:
        hits = sorted(glob.glob(p))
        if hits:
            return hits[0]
    return None




def numbers_1d(path):
    vals = []
    with open(path, errors="ignore") as fh:
        for line in fh:
            for tok in line.split("#")[0].split():
                try:
                    vals.append(float(tok))
                except ValueError:
                    pass
    return vals




def afni_attr(head_path, name):
    """Read a numeric attribute (e.g. BRICK_STATS) from an AFNI .HEAD file."""
    with open(head_path, errors="ignore") as fh:
        lines = fh.read().split("\n")
    for i, line in enumerate(lines):
        if re.match(r"\s*name\s*=\s*%s\s*$" % re.escape(name), line):
            n = int(lines[i + 1].split("=")[1])
            vals, j = [], i + 2
            while len(vals) < n and j < len(lines):
                vals += [float(x) for x in lines[j].split()]
                j += 1
            return vals[:n]
    return None




def fmt(v, nd=2):
    if v is None:
        return ""
    if isinstance(v, float):
        if math.isnan(v):
            return ""
        return ("%." + str(nd) + "f") % v
    return str(v)




def find_meica_dirs(roots):
    found = []
    skip = {"TED", "alignp.mepi", "memmaps"}
    for root in roots:
        for dirpath, dirnames, _ in os.walk(root):
            for d in dirnames:
                if d.startswith("meica."):
                    found.append(os.path.join(dirpath, d))
            dirnames[:] = [d for d in dirnames if not d.startswith("meica.") and d not in skip]
    return sorted(set(found))




# ----------------------------------------------------------------------------------
# metric blocks
# ----------------------------------------------------------------------------------
def epi_mask_metrics(mdir, r, notes):
    eb_p = os.path.join(mdir, "eBbase.nii.gz")
    oc_p = first([os.path.join(mdir, "ocv_ss.nii.gz"), os.path.join(mdir, "ocv_ss.nii")])
    if not (os.path.exists(eb_p) and oc_p):
        notes.append("no eBbase/ocv_ss")
        return None
    eb, oc = nib.load(eb_p), nib.load(oc_p)
    e = np.asanyarray(eb.dataobj, dtype=np.float32)
    if e.ndim == 4:
        e = e[..., 0]
    m = np.asanyarray(oc.dataobj)
    if m.ndim == 4:
        m = m[..., 0]
    m = m > 0
    if e.shape != m.shape:
        notes.append("eBbase/ocv_ss grids differ")
        return None
    zooms = np.array(oc.header.get_zooms()[:3], dtype=float)
    r["ocv_ml"] = float(m.sum() * zooms.prod() / 1000.0)
    if m.sum() == 0:
        notes.append("ocv_ss empty")
        return {"e": e, "m": m, "img": eb}
    p99 = float(np.percentile(e, 99))
    tissue = e > HEAD_FRAC * p99
    bright = e > BRIGHT_FRAC * p99
    r["ocv_in_head"] = float((m & tissue).sum() / m.sum())
    r["ocv_cover"] = float((m & bright).sum() / max(bright.sum(), 1))
    com = np.argwhere(m).mean(0)
    brain_com = np.argwhere(bright).mean(0) if bright.any() else (np.array(m.shape) - 1) / 2.0
    r["ocv_offset_mm"] = float(np.linalg.norm((com - brain_com) * zooms))
    return {"e": e, "m": m, "img": eb}




def oc_fit_metrics(mdir, r, notes):
    head = os.path.join(mdir, "ocv_uni+orig.HEAD")
    if os.path.exists(head):
        st = afni_attr(head, "BRICK_STATS")
        if st:
            r["ocv_uni_min"] = st[0]
    else:
        notes.append("no ocv_uni HEAD")




def align_metrics(mdir, r, notes):
    ap = os.path.join(mdir, "alignp.mepi")
    for key, fn in (("dice_cm", "cm_olap.txt"), ("dice_ncm", "ncm_olap.txt")):
        p = os.path.join(ap, fn)
        if os.path.exists(p):
            v = numbers_1d(p)
            if v:
                r[key] = v[0]
    dices = [r[k] for k in ("dice_cm", "dice_ncm") if r.get(k) is not None]
    if dices:
        r["dice_used"] = max(dices)
    else:
        notes.append("no alignp Dice")
    matp = first([os.path.join(ap, "mepi_al_mat.aff12.1D"), os.path.join(mdir, "*_al_mat.aff12.1D")])
    if matp:
        v = numbers_1d(matp)
        if len(v) >= 12:
            M = np.array(v[:12]).reshape(3, 4)
            r["al_shift_mm"] = float(np.linalg.norm(M[:, 3]))
            U, _, Vt = np.linalg.svd(M[:, :3])
            R = U @ Vt
            r["al_rot_deg"] = float(np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2.0, -1, 1))))
    gw = os.path.join(ap, "graywt_thr.1D")
    if os.path.exists(gw):
        v = numbers_1d(gw)
        if len(v) >= 2:
            r["t2s_median_ms"] = v[1]




def ctab_metrics(mdir, rundir, r, notes):
    p = first([os.path.join(mdir, "TED", "comp_table.txt"), os.path.join(rundir, "*_ctab.txt")])
    if not p:
        notes.append("no comp table")
        return


    def count_ids(line):
        toks = line.split()
        if len(toks) < 2 or toks[1].startswith("#"):
            return 0
        return len([t for t in toks[1].split(",") if t.strip() != ""])


    rows = []
    with open(p, errors="ignore") as fh:
        for line in fh:
            s = line.strip()
            if s.startswith("#ACC"):
                r["dfe"] = count_ids(s)
            elif s.startswith("#REJ"):
                r["n_rej"] = count_ids(s)
            elif s.startswith("#IGN"):
                r["n_ign"] = count_ids(s)
            elif s.startswith("##"):
                vals = s.lstrip("#").split()
                try:
                    r["vex"] = float(vals[0])
                    r["n_comp"] = int(float(vals[1]))
                except (ValueError, IndexError):
                    pass
            elif s and not s.startswith("#"):
                try:
                    rows.append([float(x) for x in s.split()[:5]])
                except ValueError:
                    pass
    if rows:
        a = np.array([row for row in rows if len(row) >= 4])
        if a.size:
            r["kappa_max"] = float(a[:, 1].max())
            r["kappa_median"] = float(np.median(a[:, 1]))
            r["rho_median"] = float(np.median(a[:, 2]))
            r["var_max"] = float(a[:, 3].max())
            if r.get("n_comp") is None:
                r["n_comp"] = len(a)




def mni_metrics(rundir, r, notes):
    p = first([os.path.join(rundir, "*_medn_afw.nii.gz"), os.path.join(rundir, "*_tsoc_afw.nii.gz")])
    if not p:
        notes.append("no *_afw output")
        return None
    r["afw_file"] = os.path.basename(p)
    img = nib.load(p)
    v0 = np.asanyarray(img.dataobj[..., 0]) if len(img.shape) == 4 else np.asanyarray(img.dataobj)
    m = v0 != 0
    zooms = np.array(img.header.get_zooms()[:3], dtype=float)
    r["mni_ml"] = float(m.sum() * zooms.prod() / 1000.0)
    if m.sum():
        c = img.affine @ np.r_[np.argwhere(m).mean(0), 1.0]
        r["mni_cx"], r["mni_cy"], r["mni_cz"] = (float(x) for x in c[:3])
        r["mni_offset_mm"] = float(np.linalg.norm(c[:3] - MNI_CENTRE))
    return {"v0": v0, "img": img}




# ----------------------------------------------------------------------------------
# flags
# ----------------------------------------------------------------------------------
def judge(r, notes):
    hard, soft = [], []


    def lt(key, th, label, bucket):
        v = r.get(key)
        if v is not None and v < th:
            bucket.append(label)


    def gt(key, th, label, bucket):
        v = r.get(key)
        if v is not None and v > th:
            bucket.append(label)


    lt("ocv_in_head", TH["ocv_in_head_min"], "EPI-mask-off-head", hard)
    lt("ocv_cover", TH["ocv_cover_min"], "EPI-mask-misses-brain", hard)
    lt("ocv_ml", TH["ocv_ml_min"], "EPI-mask-small", hard)
    gt("ocv_offset_mm", TH["ocv_offset_max_mm"], "EPI-mask-off-centre", hard)
    lt("ocv_uni_min", TH["ocv_uni_min"], "OC-extreme-negative", hard)
    lt("dice_used", TH["dice_min"], "EPI-T1-align-fail", hard)
    lt("mni_ml", TH["mni_ml_min"], "MNI-coverage-low", hard)
    gt("mni_offset_mm", TH["mni_offset_max_mm"], "MNI-displaced", hard)


    lt("dfe", TH["dfe_min"], "few-accepted", soft)
    lt("kappa_max", TH["kappa_max_min"], "low-kappa", soft)
    gt("al_shift_mm", TH["al_shift_max_mm"], "big-align-shift", soft)
    gt("al_rot_deg", TH["al_rot_max_deg"], "big-align-rotation", soft)
    v = r.get("t2s_median_ms")
    if v is not None and not (TH["t2s_low"] <= v <= TH["t2s_high"]):
        soft.append("odd-T2*")


    key_missing = any(n in notes for n in ("no eBbase/ocv_ss", "no comp table", "no *_afw output"))
    if hard:
        status = "FAIL"
    elif key_missing:
        status = "INCOMPLETE"
    elif soft:
        status = "WARN"
    else:
        status = "PASS"
    return status, hard + soft




# ----------------------------------------------------------------------------------
# snapshot
# ----------------------------------------------------------------------------------
def snapshot(path, title, epi, mni):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        return False
    if epi is None and mni is None:
        return False
    fig, ax = plt.subplots(2, 5, figsize=(16, 7))
    for a in ax.ravel():
        a.axis("off")
    if epi is not None:
        e, m = epi["e"], epi["m"]
        left = "R" if nib.aff2axcodes(epi["img"].affine)[0] == "L" else "L"
        vmax = np.percentile(e, 99.5) or 1
        for a, k in zip(ax[0], np.linspace(e.shape[2] * 0.15, e.shape[2] * 0.8, 5).astype(int)):
            a.imshow(e[:, :, k].T, origin="lower", cmap="gray", vmin=0, vmax=vmax)
            if m[:, :, k].any():
                a.contour(m[:, :, k].T.astype(float), levels=[0.5], colors="red", linewidths=1.2)
            a.plot((e.shape[0] - 1) / 2, (e.shape[1] - 1) / 2, "c+", ms=10, mew=1.5)
            a.set_title("EPI k=%d  (red: ocv_ss, +: FOV centre)" % k, fontsize=8)
            a.text(1, e.shape[1] - 3, left, color="yellow", fontsize=9, va="top")
    if mni is not None:
        v0, img = mni["v0"], mni["img"]
        inv = np.linalg.inv(img.affine)
        left = "R" if nib.aff2axcodes(img.affine)[0] == "L" else "L"
        nzv = v0[v0 != 0]
        vmax = np.percentile(nzv, 98) if nzv.size else 1
        for a, z in zip(ax[1], (-30, -10, 10, 30, 50)):
            k = int(round((inv @ np.r_[0, 0, z, 1.0])[2]))
            if 0 <= k < v0.shape[2]:
                a.imshow(v0[:, :, k].T, origin="lower", cmap="gray", vmin=0, vmax=vmax)
                a.set_title("MNI output, z=%d mm" % z, fontsize=8)
                a.text(1, v0.shape[1] - 3, left, color="yellow", fontsize=9, va="top")
    fig.suptitle(title, fontsize=10)
    plt.tight_layout(rect=(0, 0, 1, 0.93))
    plt.savefig(path, dpi=75)
    plt.close(fig)
    return True




# ----------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description="Batch QC of ME-ICA outputs.")
    ap.add_argument("roots", nargs="+", help="folder(s) to search for meica.* run folders")
    ap.add_argument("--out", default="meica_qc_" + datetime.date.today().strftime("%Y%m%d"))
    ap.add_argument("--png", choices=["flagged", "all", "none"], default="flagged")
    args = ap.parse_args()


    mdirs = find_meica_dirs(args.roots)
    if not mdirs:
        sys.exit("No meica.* folders found under: %s" % ", ".join(args.roots))
    os.makedirs(args.out, exist_ok=True)
    if args.png != "none":
        os.makedirs(os.path.join(args.out, "png"), exist_ok=True)
    print("Found %d ME-ICA run folders\n" % len(mdirs))


    results = []
    for i, mdir in enumerate(mdirs, 1):
        rundir = os.path.dirname(mdir)
        sub = re.search(r"sub-[A-Za-z0-9]+", mdir)
        ses = re.search(r"ses-[A-Za-z0-9]+", mdir)
        r = {c: None for c in COLUMNS}
        r.update(subject=sub.group(0) if sub else "?", session=ses.group(0) if ses else "",
                 run=os.path.basename(rundir), meica_dir=mdir)
        notes, epi, mni = [], None, None
        try:
            epi = epi_mask_metrics(mdir, r, notes)
            oc_fit_metrics(mdir, r, notes)
            align_metrics(mdir, r, notes)
            ctab_metrics(mdir, rundir, r, notes)
            mni = mni_metrics(rundir, r, notes)
        except Exception as err:  # keep going on a broken run
            notes.append("error: %s" % err)
        r["status"], flags = judge(r, notes)
        r["flags"] = ";".join(flags)
        r["notes"] = ";".join(notes)
        results.append(r)
        print("[%3d/%d] %-10s %-14s %-6s %s" % (i, len(mdirs), r["status"], r["subject"], r["session"], r["flags"]))


        if args.png == "all" or (args.png == "flagged" and r["status"] != "PASS"):
            tag = "_".join(x for x in (r["subject"], r["session"], r["run"]) if x)
            title = "%s  %s | ocv %s mL, in-head %s, Dice %s, DFe %s, MNI %s mL\n%s" % (
                r["status"], tag, fmt(r["ocv_ml"], 0), fmt(r["ocv_in_head"]), fmt(r["dice_used"]),
                fmt(r["dfe"]), fmt(r["mni_ml"], 0), (r["flags"] or "no flags").replace(";", ", "))
            snapshot(os.path.join(args.out, "png", "%s_%s.png" % (r["status"], tag)), title, epi, mni)


    order = {"FAIL": 0, "INCOMPLETE": 1, "WARN": 2, "PASS": 3}
    results.sort(key=lambda x: (order[x["status"]], x["subject"], x["session"] or ""))


    with open(os.path.join(args.out, "meica_qc.csv"), "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=COLUMNS)
        w.writeheader()
        for r in results:
            w.writerow({k: fmt(v, 4) if isinstance(v, float) else ("" if v is None else v) for k, v in r.items()})


    hdr = "%-10s %-14s %-6s %7s %7s %6s %7s %10s %6s %4s %6s %7s %7s  %s" % (
        "status", "subject", "ses", "ocv_mL", "inHead", "cover", "offset", "ocvUniMin",
        "Dice", "DFe", "kMax", "mni_mL", "mniOff", "flags")
    lines = [hdr, "-" * len(hdr)]
    for r in results:
        lines.append("%-10s %-14s %-6s %7s %7s %6s %7s %10s %6s %4s %6s %7s %7s  %s" % (
            r["status"], r["subject"], r["session"] or "", fmt(r["ocv_ml"], 0), fmt(r["ocv_in_head"]),
            fmt(r["ocv_cover"]), fmt(r["ocv_offset_mm"], 1), fmt(r["ocv_uni_min"], 0), fmt(r["dice_used"]),
            fmt(r["dfe"]), fmt(r["kappa_max"], 0), fmt(r["mni_ml"], 0), fmt(r["mni_offset_mm"], 1),
            r["flags"] + (("  [" + r["notes"] + "]") if r["notes"] else "")))
    counts = {s: sum(1 for r in results if r["status"] == s) for s in order}
    lines += ["", "Summary: " + ", ".join("%s %d" % (s, n) for s, n in counts.items())]


    def dist(key):
        v = np.array([r[key] for r in results if r.get(key) is not None], dtype=float)
        if v.size == 0:
            return "%-14s n/a" % key
        q = np.percentile(v, [0, 25, 50, 75, 100])
        return "%-14s n=%-4d min %9.2f  q25 %9.2f  median %9.2f  q75 %9.2f  max %9.2f" % ((key, v.size) + tuple(q))


    lines += ["", "Distributions across runs (use these to sanity-check the thresholds in TH):"]
    lines += [dist(k) for k in ("ocv_ml", "ocv_in_head", "ocv_cover", "ocv_offset_mm", "ocv_uni_min",
                                "dice_used", "al_shift_mm", "al_rot_deg", "t2s_median_ms", "dfe",
                                "kappa_max", "var_max", "mni_ml", "mni_offset_mm")]
    report = "\n".join(lines)
    with open(os.path.join(args.out, "meica_qc.txt"), "w") as fh:
        fh.write(report + "\n")
    print("\n" + report)
    print("\nWrote %s/meica_qc.csv, meica_qc.txt%s" % (args.out, ", png/" if args.png != "none" else ""))




if __name__ == "__main__":
    main()
