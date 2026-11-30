#!/bin/bash

###MEMB Pre-Processing Pipeline###

# 1. Create BIDS scaffolding and organize dicom files 
cd /media/usr0/galz

raw_dir="/media/usr0/galz/dataset"

mkdir -p BIDS/{derivatives,sourcedata/{dicom,nifti}}

dicom_dir="/media/usr0/galz/BIDS/sourcedata/dicom"
nifti_dir="/media/usr0/galz/BIDS/sourcedata/nifti"

for fldr in "$raw_dir"/*; do
	fldr_name=$(basename "$fldr")
	subj_id=${fldr_name:0:4}
	ses=${fldr_name#*-}
	ses=${ses:0:1}

	mkdir -p "$dicom_dir/sub-$subj_id/ses-0$ses"
	mkdir -p "$nifti_dir/sub-$subj_id/ses-0$ses"/{anat,func,fmap}

	dicom_sub_ses_dir="$dicom_dir/sub-$subj_id/ses-0$ses"
	nifti_sub_ses_dir="$nifti_dir/sub-$subj_id/ses-0$ses"

	mv "$fldr/*" "$dicom_sub_ses_dir/"

	mkdir -p "$nifti_sub_ses_dir/fmap"
done


# 2. Convert DICOM to NIFTI

for subj in "$dicom_dir"/*; do
	# Extract subject ID (basename)
	subj_id=$(basename "$subj")
	echo "Processing: $subj_id"

	for ses in ses-01 ses-02; do

		# Define input and output paths
		input="$dicom_dir"/"$subj_id"/"$ses"

		output_anat="$nifti_dir/$subj_id/$ses/anat"
		output_func="$nifti_dir/$subj_id/$ses/func"
		output_fmap="$nifti_dir/$subj_id/$ses/fmap"
		
		# Convert anatomical scans
		/usr/local/mricrogl/MRIcroGL/Resources/dcm2niix -f "${subj_id}_${ses}_T1w" -p y -z y -o "$output_anat" "$input"/*BRAVO*/
		
		# Convert functional scans
		/usr/local/mricrogl/MRIcroGL/Resources/dcm2niix -f "${subj_id}_${ses}_task-rest_echo-%e_bold" -p y -z y -o "$output_func" "$input"/*REST*/

		# Convert fieldmap AP scans
		/usr/local/mricrogl/MRIcroGL/Resources/dcm2niix -f "${subj_id}_${ses}_dir-AP_epi" -p y -z y -o "$output_fmap" "$input"/*SE_*/

		# Convert fieldmap PA scans
		/usr/local/mricrogl/MRIcroGL/Resources/dcm2niix -f "${subj_id}_${ses}_dir-PA_epi" -p y -z y -o "$output_fmap" "$input"/*Reverse*/

	done
done



### Remove .bvec & .bval files from func folder (may not be necessary)
folder="/media/usr0/galz/BIDS/sourcedata/nifti"

for subj in $folder; do
    for ses in $subj; do
        find /media/usr4/mass4/gaby/cerebellum/sourcedata/nifti -type f \( -name "*.bvec" -o -name "*.bval" \) -delete
    done
done


### 3. Create README.md file

cd /media/usr0/galz/BIDS/sourcedata/nifti # path/to/folder
nano README.md

# Type your text (e.g., dataset description, acquisition info)
# then save and exit (Ctrl+O, Enter, then Ctrl+X)

"""
    # README

    The README is usually the starting point for researchers using your data
    and serves as a guidepost for users of your data. A clear and informative
    README makes your data much more usable.

    In general you can include information in the README that is not captured by some other
    files in the BIDS dataset (dataset_description.json, events.tsv, ...).

    It can also be useful to also include information that might already be
    present in another file of the dataset but might be important for users to be aware of
    before preprocessing or analyzing the data.

    If the README gets too long you have the possibility to create a `/doc` folder
    and add it to the `.bidsignore` file to make sure it is ignored by the BIDS validator.

    ## Details related to access to the data

    -   [ ] Data user agreement

    If the dataset requires a data user agreement, link to the relevant information.

    -   [ ] Contact person

    Indicate the name and contact details (email and ORCID) of the person responsible for additional information.

    -   [ ] Practical information to access the data

    If there is any special information related to access rights or
    how to download the data make sure to include it.
    For example, if the dataset was curated using datalad,
    make sure to include the relevant section
    from the [datalad handbook](http://handbook.datalad.org/en/latest/basics/101-180-FAQ.html#how-can-i-help-others-get-started-with-a-shared-dataset)

    ## Overview

    -   [ ] Project name (if relevant)
    -   [ ] Year(s) that the project ran

    If no `scans.tsv` is included, this could at least cover when the data acquisition
    starter and ended. Local time of day is particularly relevant to subject state.

    -   [ ] Brief overview of the tasks in the experiment

    A paragraph giving an overview of the experiment. This should include the
    goals or purpose and a discussion about how the experiment tries to achieve
    these goals.

    -   [ ] Description of the contents of the dataset

    An easy thing to add is the output of the bids-validator that describes what type of
    data and the number of subject one can expect to find in the dataset.

    -   [ ] Independent variables

    A brief discussion of condition variables (sometimes called contrasts
    or independent variables) that were varied across the experiment.

    -   [ ] Dependent variables

    A brief discussion of the response variables (sometimes called the
    dependent variables) that were measured and or calculated to assess
    the effects of varying the condition variables. This might also include
    questionnaires administered to assess behavioral aspects of the experiment.

    -   [ ] Control variables

    A brief discussion of the control variables --- that is what aspects
    were explicitly controlled in this experiment. The control variables might
    include subject pool, environmental conditions, set up, or other things
    that were explicitly controlled.

    -   [ ] Quality assessment of the data

    Provide a short summary of the quality of the data ideally with descriptive statistics if relevant
    and with a link to more comprehensive description (like with MRIQC) if possible.

    ## Methods

    ### Subjects

    A brief sentence about the subject pool in this experiment.

    Remember that `Control` or `Patient` status should be defined in the `participants.tsv`
    using a group column.

    -   [ ] Information about the recruitment procedure
    -   [ ] Subject inclusion criteria (if relevant)
    -   [ ] Subject exclusion criteria (if relevant)

    ### Apparatus

    A summary of the equipment and environment setup for the
    experiment. For example, was the experiment performed in a shielded room
    with the subject seated in a fixed position.

    ### Initial setup

    A summary of what setup was performed when a subject arrived.

    ### Task organization

    How the tasks were organized for a session.
    This is particularly important because BIDS datasets usually have task data
    separated into different files.

    -   [ ] Was task order counter-balanced?
    -   [ ] What other activities were interspersed between tasks?
    -   [ ] In what order were the tasks and other activities performed?

    ### Task details

    As much detail as possible about the task and the events that were recorded.

    ### Additional data acquired

    A brief indication of data other than the
    imaging data that was acquired as part of this experiment. In addition
    to data from other modalities and behavioral data, this might include
    questionnaires and surveys, swabs, and clinical information. Indicate
    the availability of this data.

    This is especially relevant if the data are not included
    in a [`phenotype` folder](https://bids-specification.readthedocs.io/en/stable/03-modality-agnostic-files.html#phenotypic-and-assessment-data).

    ### Experimental location

    This should include any additional information regarding the
    the geographical location and facility that cannot be included
    in the relevant json files.

    ### Missing data

    Mention something if some participants are missing some aspects of the data.
    This can take the form of a processing log and/or abnormalities about the dataset.

    Some examples:

    -   A brain lesion or defect only present in one participant

    -   Some experimental conditions missing on a given run for a participant because
        of some technical issue.

    -   Any noticeable feature of the data for certain participants

    -   Differences (even slight) in protocol for certain participants.

    ### Notes

    Any additional information or pointers to information that
    might be helpful to users of the dataset. Include qualitative information
    related to how the data acquisition went.
"""

### 4. Create dataset_description.json file 

cat > /media/usr0/galz/BIDS/sourcedata/nifti/dataset_description.json <<EOF # change path
{
  "Name": "Innovating Precision Psychiatry: Mapping Menstrual Cycle Dependent Neural Dynamics in ADHD and Autism (DENSEND)",
  "BIDSVersion": "1.8.0",
  "DatasetType": "raw",
}
EOF


# cat > /path/to/folder/dataset_description.json <<EOF
# {
#   "Name": "",
#   "BIDSVersion": "1.10.0",
#   "HEDVersion": "8.2.0",
#   "DatasetType": "raw",
#   "License": "",
#   "Authors": [
#       "",
#       "",
#       ""
#   ],
#   "Acknowledgements": "",
#   "HowToAcknowledge": "",
#   "Funding": [
#       "",
#       "",
#       ""
#   ],
#   "EthicsApprovals": [
#       ""
#   ],
#   "ReferencesAndLinks": [
#       "",
#       "",
#       ""
#   ],
#   "DatasetDOI": "doi:"
# }
# EOF


### 5. BIDS VALIDATOR 
sudo docker run --rm -ti \
-v /path/to/folder:/data:ro \
bids/validator:latest /data

