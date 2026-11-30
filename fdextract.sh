#!/bin/bash

### Use this script to exact FD information 

# setting input directories for script
bids_dir="${1:-/media/usr5/Mass0/densend_test}"
subj="${2:-sub-001}"
ses="${3:-ses-00}"
task="${4:-movie}"
run_length="$5"

meica_work_dir="$bids_dir/derivatives/meica/$subj/$ses/$task/meica.${subj}_${ses}_task-${task}_echo-1_bold_disco"

cd "$meica_work_dir"

/usr/local/afni/abin/1d_tool.py \
    -infile motion.1D \
    -set_run_lengths "$run_length" \
    -show_censor_count \
    -censor_motion 0.5 \
    "${subj}_${ses}_${task}" \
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
#     {run_length}

### Run for all participants and sessions (need to specify what type of functional scans)
# chmod +x /path_to_script_folder/fdextract.sh

# for subj_fldr in /path_to_nifti_folder/*/; do
#     subj_id=$(basename "$subj_fldr")
#     for ses_fldr in $subj_fldr/*/; do
#         ses_id=$(basename "$ses_fldr")
#         # resting-state scan
#         /media/usr5/Mass0/galz/scripts/meica4/fdextract.sh \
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