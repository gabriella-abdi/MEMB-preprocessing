#!/bin/bash
# 2026-11-25, Lyanne created this code

### Apply Distortion Correction (FSL topup) to multi-echo BOLD

#   1. applytopup --inindex is the row of eddy_config_ni whose phase-encoding vector matches the 
#      BOLD JSON's PhaseEncodingDirection
#   2. Aborts if the two fieldmaps are not opposite along one axis, if the BOLD axis differs from the fieldmap axis, or if echoes disagree.
#   3. eddy_config_ni is rebuilt every run and validated.
#   4. topup is skipped when its outputs exist and were made from an identical eddy_config_ni.

#   Needs FSL + MRtrix on PATH (run from a login shell: bash -l).

# usage check 
set -euo pipefail

if [[ $# -lt 4 ]]; then
    echo "Usage: $0 <bids_dir> <sub-XXX> <ses-XX> <task [run]>" >&2
    exit 2
fi

# setting up input directories for script
bids_dir="$1"
subj="$2"
ses="$3"
task="$4"
run="${5:-}"      # optional 5th argument: run number (leave off if files have no run-N)
if [[ -n "$run" ]]; then run_part="_run-${run}"; else run_part=""; fi
FORCE="${FORCE:-0}"
TOPUP_CONFIG="${TOPUP_CONFIG:-}"

# naming necessary folder paths
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fmap_dir="$bids_dir/sourcedata/nifti/$subj/$ses/fmap"
func_dir="$bids_dir/sourcedata/nifti/$subj/$ses/func"
der_dir="$bids_dir/derivatives"
topup_dir="$der_dir/topup/$subj/$ses"
tag="[disco $subj $ses $task]"

# small helpers
die()  { echo "$tag ERROR: $*" >&2; exit 1; }
warn() { echo "$tag WARNING: $*" >&2; }
log()  { echo "$tag $*"; }

# read one field from a JSON sidecar (empty string if absent)
json_get() { jq -r --arg k "$2" '.[$k] // empty' "$1"; }

# BIDS PhaseEncodingDirection -> topup vector
ped2vec() {
    case "$1" in
        i)  echo "1 0 0" ;;  i-) echo "-1 0 0" ;;
        j)  echo "0 1 0" ;;  j-) echo "0 -1 0" ;;
        k)  echo "0 0 1" ;;  k-) echo "0 0 -1" ;;
        *)  return 1 ;;
    esac
}

### inputs and checks
ap_nii="$fmap_dir/${subj}_${ses}_dir-AP_epi.nii.gz";  ap_json="${ap_nii%.nii.gz}.json"
pa_nii="$fmap_dir/${subj}_${ses}_dir-PA_epi.nii.gz";  pa_json="${pa_nii%.nii.gz}.json"
for f in "$ap_nii" "$ap_json" "$pa_nii" "$pa_json"; do
    [[ -f "$f" ]] || die "missing fieldmap file $f"
done

prefix="${subj}_${ses}_task-${task}"
shopt -s nullglob
if [[ -n "$run" ]]; then
    echo_files=( "$func_dir/${prefix}_run-${run}_echo-"*_bold.nii.gz )
else
    # no run given: take files with no run-N, plus every run-N
    echo_files=( "$func_dir/${prefix}_echo-"*_bold.nii.gz
                 "$func_dir/${prefix}_run-"*_echo-*_bold.nii.gz )
fi
other_files=( "$func_dir/${prefix}_"*echo-*_bold.nii.gz )
shopt -u nullglob
if [[ ${#echo_files[@]} -eq 0 ]]; then
    msg="no BOLD echoes found for task-${task}${run:+ run-$run} in $func_dir"
    if [[ ${#other_files[@]} -gt 0 ]]; then
        msg+=$'\n'"  but these task-${task} files exist (check the run argument):"
        for f in "${other_files[@]}"; do msg+=$'\n'"    $(basename "$f")"; done
    fi
    die "$msg"
fi
log "found ${#echo_files[@]} echo files"

# checking fieldmap encode direction from the json files!
ap_ped="$(json_get "$ap_json" PhaseEncodingDirection)"
pa_ped="$(json_get "$pa_json" PhaseEncodingDirection)"
[[ -n "$ap_ped" && -n "$pa_ped" ]] || die "PhaseEncodingDirection missing from a fieldmap JSON"
# the two fieldmaps must share one axis and have opposite signs
[[ "${ap_ped:0:1}" == "${pa_ped:0:1}" && "$ap_ped" != "$pa_ped" ]] \
    || die "fieldmaps are not a reversed pair: AP=$ap_ped PA=$pa_ped (topup needs opposite directions)"

bold_ped=""; bold_trt=""
for nii in "${echo_files[@]}"; do
    js="${nii%.nii.gz}.json"
    [[ -f "$js" ]] || die "missing JSON for $nii"
    p="$(json_get "$js" PhaseEncodingDirection)"
    [[ -n "$p" ]] || die "PhaseEncodingDirection missing from $js"
    if [[ -z "$bold_ped" ]]; then
        bold_ped="$p"; bold_trt="$(json_get "$js" TotalReadoutTime)"
    elif [[ "$p" != "$bold_ped" ]]; then
        die "echoes disagree on PhaseEncodingDirection ($bold_ped vs $p in $js)"
    fi
done
[[ "${bold_ped:0:1}" == "${ap_ped:0:1}" ]] \
    || die "BOLD phase-encoding axis ($bold_ped) differs from the fieldmap axis ($ap_ped)"
log "PhaseEncodingDirection: AP fmap=$ap_ped  PA fmap=$pa_ped  BOLD=$bold_ped"

mkdir -p "$topup_dir"

### fieldmaps to 3D (produce top up files)
for d in AP PA; do
    src="$fmap_dir/${subj}_${ses}_dir-${d}_epi.nii.gz"
    dst="$topup_dir/${subj}_${ses}_dir-${d}_epi.nii.gz"
    n4="$(fslval "$src" dim4 | tr -d ' ')"
    if [[ "$n4" -gt 1 ]]; then
        mrmath "$src" mean "$dst" -axis 3 -force -quiet
    else
        cp "$src" "$dst"
    fi
done

### acquisition parameters
# rebuilt every run; row 1 = AP fieldmap, row 2 = PA fieldmap (same order as the mrcat below)
cfg="$topup_dir/eddy_config_ni"
bash "$script_dir/make_topup_config.sh" "$ap_json" "$pa_json" "$cfg" > /dev/null
ap_vec="$(ped2vec "$ap_ped")" || die "unknown PhaseEncodingDirection $ap_ped"
pa_vec="$(ped2vec "$pa_ped")" || die "unknown PhaseEncodingDirection $pa_ped"
[[ "$(awk 'NF' "$cfg" | wc -l)" -eq 2 ]] || die "$cfg should have 2 rows"
[[ "$(awk 'NR==1{print $1,$2,$3}' "$cfg")" == "$ap_vec" ]] || die "$cfg row 1 does not match AP ($ap_vec)"
[[ "$(awk 'NR==2{print $1,$2,$3}' "$cfg")" == "$pa_vec" ]] || die "$cfg row 2 does not match PA ($pa_vec)"
awk 'NR<=2 && ($4=="" || $4<=0){exit 1}' "$cfg" || die "$cfg has a missing or non-positive readout time"

# the row whose vector matches the BOLD is the one applytopup must use
bold_vec="$(ped2vec "$bold_ped")" || die "unknown PhaseEncodingDirection $bold_ped"
inindex="$(awk -v v="$bold_vec" '($1" "$2" "$3)==v {print NR; exit}' "$cfg")"
[[ -n "$inindex" ]] || die "no row of $cfg matches the BOLD direction $bold_ped ($bold_vec)"
row_trt="$(awk -v r="$inindex" 'NR==r{print $4}' "$cfg")"
log "applytopup --inindex=$inindex  (row: $(sed -n "${inindex}p" "$cfg"))"
if [[ -n "$bold_trt" ]]; then
    awk -v a="$bold_trt" -v b="$row_trt" 'BEGIN{d=(a-b)/b; if (d<0) d=-d; exit !(d>0.05)}' \
        && warn "BOLD TotalReadoutTime ($bold_trt) differs >5% from fieldmap row ($row_trt)"
fi

### topup (field estimation)
appa="$topup_dir/${subj}_${ses}_dir-APPA_epi.nii.gz"
cfg_used="$topup_dir/eddy_config_ni.topup_used"
if [[ -f "$topup_dir/sefmap_topup_fieldcoef.nii.gz" && -f "$cfg_used" ]] \
   && cmp -s "$cfg" "$cfg_used" && [[ "$FORCE" != 1 ]]; then
    log "topup outputs exist for this eddy_config_ni - skipping field estimation"
else
    mrcat "$topup_dir/${subj}_${ses}_dir-AP_epi.nii.gz" \
          "$topup_dir/${subj}_${ses}_dir-PA_epi.nii.gz" \
          -axis 3 "$appa" -force -quiet
    topup_opts=()
    [[ -n "$TOPUP_CONFIG" ]] && topup_opts+=( "--config=$TOPUP_CONFIG" )
    log "running topup ${topup_opts[*]:-(default parameters)}"
    topup --imain="$appa" --datain="$cfg" "${topup_opts[@]}" \
          --out="$topup_dir/sefmap_topup" \
          --fout="$topup_dir/sefmap" \
          --iout="$topup_dir/sefmap_unwarped"
    cp "$cfg" "$cfg_used"
fi

### applytopup per echo
params="inindex=$inindex bold_ped=$bold_ped row=$(sed -n "${inindex}p" "$cfg" | tr ' ' '_') method=jac"
for nii in "${echo_files[@]}"; do
    base="$(basename "${nii%.nii.gz}")"            # sub-X_ses-Y_task-Z_echo-N_bold
    out="$topup_dir/${base}_disco"
    prov="$out.disco_params"
    if [[ -f "$out.nii.gz" && -f "$prov" && "$FORCE" != 1 ]] && grep -qxF "$params" "$prov"; then
        log "$base: already corrected with $params - skipping"
        continue
    fi
    [[ -f "$out.nii.gz" && ! -f "$prov" ]] && log "$base: replacing v1 output (made with hard-coded --inindex=1)"
    applytopup --imain="$nii" --method=jac --datain="$cfg" --inindex="$inindex" \
               --topup="$topup_dir/sefmap_topup" --out="$out"
    cp "${nii%.nii.gz}.json" "$out.json"
    echo "$params" > "$prov"
    log "$base: done"
done
log "finished"


# Usage:

# chmod +x /path_to_script_folder/disco.sh

# FORCE=1 disco.sh ...     # redo applytopup even if provenance matches

### Run for one scan

# /path_to_script_folder/disco.sh \
#     /path_to_bids \
#     sub-001 \
#     ses-00 \
#     movie \
#     1

### Run disco.sh on all subjects and sessions in parallel (uses up to 25% of cores) 
# bids=/path_to_bids
# disco=/path_to_script_folder/disco.sh

# export OMP_NUM_THREADS=1        # keep each job to one core
# disco_logs="$bids/derivatives/topup/disco_logs"
# mkdir -p $disco_logs

# # list "subject session" pairs
# for s in "$bids"/sourcedata/nifti/sub-*/ses-*/; do
#     echo "$(basename "$(dirname "$s")") $(basename "$s")"
# done |
# parallel -j 25% --colsep ' ' --joblog $disco_logs/disco_joblog.txt --results $disco_logs \
#     "$disco $bids {1} {2} rest || true; $disco $bids {1} {2} movie || true"


