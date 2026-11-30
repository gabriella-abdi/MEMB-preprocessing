#!/usr/bin/env bash

ap_json="$1"
pa_json="$2"
outfile="${3:-eddy_config_ni}"

get_topup_vector() {
    local ped="$1"

    case "$ped" in
        i)  echo "1 0 0" ;;
        i-) echo "-1 0 0" ;;
        j)  echo "0 1 0" ;;
        j-) echo "0 -1 0" ;;
        k)  echo "0 0 1" ;;
        k-) echo "0 0 -1" ;;
        *)
            echo "ERROR: Unknown PhaseEncodingDirection: $ped" >&2
            exit 1
            ;;
    esac
}

ap_ped=$(grep '"PhaseEncodingDirection"' "$ap_json" | cut -d'"' -f4)
pa_ped=$(grep '"PhaseEncodingDirection"' "$pa_json" | cut -d'"' -f4)

ap_trt=$(grep '"TotalReadoutTime"' "$ap_json" | awk '{print $2}' | tr -d ',')
pa_trt=$(grep '"TotalReadoutTime"' "$pa_json" | awk '{print $2}' | tr -d ',')

if [[ "$ap_trt" != "$pa_trt" ]]; then
    echo "WARNING: AP and PA TotalReadoutTime differ:"
    echo "  AP = $ap_trt"
    echo "  PA = $pa_trt"
fi

ap_vec=$(get_topup_vector "$ap_ped")
pa_vec=$(get_topup_vector "$pa_ped")

{
    echo "$ap_vec $ap_trt"
    echo "$pa_vec $pa_trt"
} > "$outfile"

echo "Created: $outfile"
cat "$outfile"

# Usage (this is called within the disco.sh script):

# chmod +x /path_to_script_folder/make_topup_config.sh

# /path_to_script_folder/make_topup_config.sh \
#     "$fmap_dir/${subj}_${ses}_dir-AP_epi.json" \
#     "$fmap_dir/${subj}_${ses}_dir-PA_epi.json" \
#     "$topup_dir/eddy_config_ni"