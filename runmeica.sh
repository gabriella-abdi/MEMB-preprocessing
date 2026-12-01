#!/bin/bash

### run disco.sh first for distortion correction ###

# usage check 
if [[ $# -lt 4 ]]; then
    echo "Usage: $0 <bids_dir> <sub-XXX> <ses-XX> <task> [run]" >&2
    exit 2
fi

# setting input directories for script
bids_dir="$1"
subj="$2"
ses="$3"
task="$4"
run="${5:-}"    # optional: run number (e.g. 1). Leave off if filenames have no run-N

if [[ -n "$run" ]]; then run_part="_run-${run}"; else run_part=""; fi
stem="${subj}_${ses}_task-${task}${run_part}"

# naming necessary folder paths
fmap_dir="$bids_dir/sourcedata/nifti/$subj/$ses/fmap"
func_dir="$bids_dir/sourcedata/nifti/$subj/$ses/func"
anat_dir="$bids_dir/sourcedata/nifti/$subj/$ses/anat"
der_dir="$bids_dir/derivatives"
topup_dir="$der_dir/topup/$subj/$ses"
meica_dir="$der_dir/meica/$subj/$ses/$task$run_part"
mkdir -p "$meica_dir"

# activate meica 
source /usr/local/activate_meica

# path to AFNI
source /usr/local/meica4/me-ica-4.0.1/meica-afni-runtime/activate_meica_afni
export PATH=$PATH:/usr/local/afni/abin
# which @auto_tlrc
# which @global_parse
# which 3dinfo

### meica run code
# cd /path/to/results
cd "$meica_dir"
meica.py \
    -d "$topup_dir/${stem}_echo-1_bold_disco.nii.gz" \
    "$topup_dir/${stem}_echo-2_bold_disco.nii.gz" \
    "$topup_dir/${stem}_echo-3_bold_disco.nii.gz" \
    -a "$anat_dir/${subj}_${ses}_T1w.nii.gz" \
    -b 10s \
    --tpattern bids \
    --MNI \
    --native  \
    --prefix "${stem}" \
    -j 10 \
    --OVERWRITE_NOWAIT

# Usage:

# chmod +x /path_to_script_folder/testmeica.sh

### Run for one scan 

# /path_to_script_folder/testmeica.sh \
#     /path_to_bids_folder \
#     {subj_id} \
#     {ses_id} \
#     {task} \
#     {run}     (optional; omit if files have no run-N)

### Run runmeica.sh for all participants and session task-rest 

# reruns code if for the session if it doesn't create all the output files (rerun max 5 times)
# chmod +x /path_to_script_folder/runmeica.sh
# for subj_fldr in /path_to_nifti_folder/*/; do
#     subj_id=$(basename "$subj_fldr")
#     for ses_fldr in $subj_fldr/*/; do
#         ses_id=$(basename "$ses_fldr")
        
#         # resting-state scan
#         outfile_rest="/path_to_meica_folder/$subj_id/$ses_id/${subj_id}_${ses_id}_task-rest_t2s_nat.nii.gz"

#         retries=0
#         max_retries=5

#         while [[ ! -f "$outfile_rest" && $retries -lt $max_retries ]]; do
#             /path_to_script_folder/runmeica.sh \
#                 /path_to_bids_folder \
#                 "$subj_id" \
#                 "$ses_id"\
#                 rest

#             ((retries++))
#         done        
        
#         # movie-watching scan
#         outfile_moviie="/path_to_meica_folder/$subj_id/$ses_id/${subj_id}_${ses_id}_task-movie_t2s_nat.nii.gz"

#         retries=0
#         max_retries=5

#         while [[ ! -f "$outfile_movie" && $retries -lt $max_retries ]]; do
#             /path_to_script_folder/runmeica.sh \
#                 /path_to_bids_folder \
#                 "$subj_id" \
#                 "$ses_id"\
#                 movie

#             ((retries++))
#         done


#     done
# done