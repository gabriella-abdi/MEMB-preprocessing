#!/bin/bash

### Use this script to exact FD information 

set -euo pipefail

# usage check 
if [[ $# -lt 5 ]]; then
    echo "Usage: $0 <bids_dir> <sub-XXX> <ses-XX> <task> <run_length> [run]" >&2
    exit 2
fi

# setting input directories for script
bids_dir="$1"
subj="$2"
ses="$3"
task="$4"
run_length="$5"
run="${6:-}"    # optional: run number (e.g. 1). Leave off if filenames have no run-N

# filename stem; must match runmeica.sh
if [[ -n "$run" ]]; then run_part="_run-${run}"; else run_part=""; fi
stem="${subj}_${ses}_task_${task}${run_part}"
 
# naming necessary folder paths
meica_work_dir="$bids_dir/derivatives/meica/$subj/$ses/${task}${run_part}/meica.${stem}_echo-1_bold_disco"

cd "$meica_work_dir"

/usr/local/afni/abin/1d_tool.py \
    -infile motion.1D \
    -set_run_lengths "$run_length" \
    -show_censor_count \
    -censor_motion 0.5 \
    "${stem}" \
    -censor_prev_TR \
    -overwrite 

# Usage:

### run length (eg. 485)= (1)total number of TRs in the og run - (2)the TRs removed for during preprocessing

## to find (1) the total number of TRs do the following on the nifti file
## 3dinfo -nt /path/to/nifti
## ex. 493

## to find (2) the TRs removed during preprocessing 
## (2a) 3dinfo -tr /path/to/nifti

## (2b) TRs removed = seconds removed / TR
## ex. 7.69 (ie. 8) = 10/1.3

## run length = 493 - 8 = 485


# chmod +x /path_to_script_folder/fdextract.sh

### Run for one scan
# /path_to_script_folder/fdextract.sh \
#     /path_to_bids_folder \
#     {subj_id} \
#     {ses_id} \
#     {task_id} \
#     {run_length} \
#     {run}     (optional; omit if files have no run-N)

### Run for all participants and sessions (need to specify what type of functional scans)
# chmod +x /path_to_script_folder/fdextract.sh

# for subj_fldr in /path_to_nifti_folder/*/; do
#     subj_id=$(basename "$subj_fldr")
#     for ses_fldr in $subj_fldr/*/; do
#         ses_id=$(basename "$ses_fldr")
#         # resting-state scan
#         /path_to_script_folder/fdextract.sh \
#             /media/lin/Expansion/DENSEND \
#             "$subj_id" \
#             "$ses_id" \
#             rest \
#             {run_length}
#         # movie-watching scan
#         /path_to_script_folder/fdextract.sh \
#             /path_to_bids \
#             "$subj_id" \
#             "$ses_id" \
#             movie \
#             {run_length}

#     done 
# done 