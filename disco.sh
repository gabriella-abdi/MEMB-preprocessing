#!/bin/bash
### Apply Distortion Correction
set -euo pipefail

# setting input directories for script
bids_dir="${1:-/media/usr5/Mass0/densend_test}"
subj="${2:-sub-001}"
ses="${3:-ses-00}"
task="${4:-movie}"
fmap_dir="$bids_dir/sourcedata/nifti/$subj/$ses/fmap"
func_dir="$bids_dir/sourcedata/nifti/$subj/$ses/func"
anat_dir="$bids_dir/sourcedata/nifti/$subj/$ses/anat"
der_dir="$bids_dir/derivatives"
topup_dir="$der_dir/topup/$subj/$ses"
mkdir -p "$topup_dir"


### Checking if images are 3D or 4D
dim4=$(fslinfo "$fmap_dir/${subj}_${ses}_dir-AP_epi.nii.gz" | awk '/^dim4/ {print $2}')

# if fmap 3D, copy fmap into topup folder
if [[ "$dim4" -eq 1 ]]; then
    # copy AP fmap
    cp "$fmap_dir/${subj}_${ses}_dir-AP_epi.nii.gz" "$topup_dir/${subj}_${ses}_dir-AP_epi.nii.gz"
    # copy PA fmap
    cp "$fmap_dir/${subj}_${ses}_dir-PA_epi.nii.gz" "$topup_dir/${subj}_${ses}_dir-PA_epi.nii.gz"
fi

# if fmap 4D, make fmap 3D and put in topup folder
if [[ "$dim4" -gt 1 ]]; then
    # make AP 3D
    mrmath "$fmap_dir/${subj}_${ses}_dir-AP_epi.nii.gz" mean "$topup_dir/${subj}_${ses}_dir-AP_epi.nii.gz" -axis 3
    # make PA 3D
    mrmath "$fmap_dir/${subj}_${ses}_dir-PA_epi.nii.gz" mean "$topup_dir/${subj}_${ses}_dir-PA_epi.nii.gz" -axis 3

fi    

# if eddy_config_ni doesn't exist, run make_topup_config.sh script
if [[ ! -f "$topup_dir/eddy_config_ni" ]]; then
    # run make_topup_config.sh script
    chmod +x /media/usr4/mass4/gaby/scripts/meica4/make_topup_config.sh

    /media/usr4/mass4/gaby/scripts/meica4/make_topup_config.sh \
        "$fmap_dir/${subj}_${ses}_dir-AP_epi.json" \
        "$fmap_dir/${subj}_${ses}_dir-PA_epi.json" \
        "$topup_dir/eddy_config_ni"
fi

# concatenate AP and PA images
mrcat \
"$topup_dir/${subj}_${ses}_dir-AP_epi.nii.gz" \
"$topup_dir/${subj}_${ses}_dir-PA_epi.nii.gz" \
-axis 3 \
"$topup_dir/${subj}_${ses}_dir-APPA_epi.nii.gz"

# estimate distortion
topup \
    --imain="$topup_dir/${subj}_${ses}_dir-APPA_epi.nii.gz" \
    --datain="$topup_dir/eddy_config_ni" \
    --out="$topup_dir/sefmap_topup" \
    --fout="$topup_dir/sefmap" \
    --iout="$topup_dir/sefmap_unwarped"

# if distortion correction has not been completed for echo 1, then complete distortion correction for echo 1
if [[ ! -f "$topup_dir/${subj}_${ses}_task-${task}_echo-1_bold_disco.nii.gz" ]]; then
    applytopup \
        --imain="$func_dir/${subj}_${ses}_task-${task}_echo-1_bold.nii.gz" \
        --method=jac \
        --datain="$topup_dir/eddy_config_ni" \
        --inindex=1 \
        --topup="$topup_dir/sefmap_topup" \
        --out="$topup_dir/${subj}_${ses}_task-${task}_echo-1_bold_disco"

    ### copy json file to topup folder and update file name
    cp "$func_dir/${subj}_${ses}_task-${task}_echo-1_bold.json" "$topup_dir/${subj}_${ses}_task-${task}_echo-1_bold_disco.json"
fi

# if distortion correction has not been completed for echo 2, then complete distortion correction for echo 2
if [[ ! -f "$topup_dir/${subj}_${ses}_task-${task}_echo-2_bold_disco.nii.gz" ]]; then
    applytopup \
        --imain="$func_dir/${subj}_${ses}_task-${task}_echo-2_bold.nii.gz" \
        --method=jac \
        --datain="$topup_dir/eddy_config_ni" \
        --inindex=1 \
        --topup="$topup_dir/sefmap_topup" \
        --out="$topup_dir/${subj}_${ses}_task-${task}_echo-2_bold_disco"

    ### copy json file to topup folder and update file name
    cp "$func_dir/${subj}_${ses}_task-${task}_echo-2_bold.json" "$topup_dir/${subj}_${ses}_task-${task}_echo-2_bold_disco.json"
fi

# if distortion correction has not been completed for echo 3, then complete distortion correction for echo 3
if [[ ! -f "$topup_dir/${subj}_${ses}_task-${task}_echo-3_bold_disco.nii.gz" ]]; then
    applytopup \
        --imain="$func_dir/${subj}_${ses}_task-${task}_echo-3_bold.nii.gz" \
        --method=jac \
        --datain="$topup_dir/eddy_config_ni" \
        --inindex=1 \
        --topup="$topup_dir/sefmap_topup" \
        --out="$topup_dir/${subj}_${ses}_task-${task}_echo-3_bold_disco"

    ### copy json file to topup folder and update file name
    cp "$func_dir/${subj}_${ses}_task-${task}_echo-3_bold.json" "$topup_dir/${subj}_${ses}_task-${task}_echo-3_bold_disco.json"
fi



# Usage:

# chmod +x /path_to_script_folder/disco.sh

### Run for one scan

# /path_to_script_folder/disco.sh \
#     /path_to_bids \
#     sub-001 \
#     ses-00 \
#     movie

### Run for all subjects and sessions

# for subj_fldr in /path_to_nifti_fldr/*/; do
#     subj_id=$(basename "$subj_fldr")
#     for ses_fldr in $subj_fldr/*/; do
#         ses_id=$(basename "$ses_fldr")
#         # resting-state scans
#         /path_to_script_folder/disco.sh \
#             /path_to_bids \
#             "$subj_id" \
#             "$ses_id" \
#             rest
#         # movie-watching scans
#         /path_to_script_folder/disco.sh \
#             /path_to_bids \
#             "$subj_id" \
#             "$ses_id" \
#             movie
#     done
# done

