#!/bin/bash
set -x

# --------------------------------------------------------------------
# Paths you need
# --------------------------------------------------------------------
PATH_SCRIPTS=~/Projects/Neuromuscular_Insight_Lab/admin/stanford_spinal_cord_workshop/corticospinal_fmri_demo/codes

T2W=~/Projects/Neuromuscular_Insight_Lab/admin/stanford_spinal_cord_workshop/corticospinal_fmri_demo/BIDS/sourcedata/sub-NSPilot043/ses-spinalcord/anat/sub-NSPilot043_ses-spinalcord_T2w.nii.gz
FMRI=~/Projects/Neuromuscular_Insight_Lab/admin/stanford_spinal_cord_workshop/corticospinal_fmri_demo/BIDS/sourcedata/sub-NSPilot043/ses-spinalcord/func/sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold.nii.gz

WORKDIR=/home/mkaptan/Projects/Neuromuscular_Insight_Lab/admin/stanford_spinal_cord_workshop/corticospinal_fmri_demo/BIDS/derivatives/sub-NSPilot043
QC_DIR=/home/mkaptan/Projects/Neuromuscular_Insight_Lab/admin/stanford_spinal_cord_workshop/corticospinal_fmri_demo/BIDS/derivatives/qc



mkdir -p ${WORKDIR}/ses-spinalcord/anat/
mkdir -p ${WORKDIR}/ses-spinalcord/func

# ====================================================================
# 1) T2w preprocessing: SC seg + registration to PAM50
# ====================================================================
cd ${WORKDIR}/ses-spinalcord/anat/
cp ${T2W} .
echo  ${WORKDIR}/ses-spinalcord/anat/

# Spinal cord segmentation on T2w
sct_deepseg \
   spinalcord \
  -i sub-NSPilot043_ses-spinalcord_T2w.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_T2w_label-SC_seg.nii.gz \
  -qc ${QC_DIR}

# Vertebral labeling 
sct_label_vertebrae \
  -i sub-NSPilot043_ses-spinalcord_T2w.nii.gz \
  -s sub-NSPilot043_ses-spinalcord_T2w_label-SC_seg.nii.gz  \
  -c t2  \
  -qc ${QC_DIR}

#rootlet
sct_deepseg rootlets \
  -i sub-NSPilot043_ses-spinalcord_T2w.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_T2w_label-rootlets_dseg.nii.gz \
  -qc ${QC_DIR}


# Register T2w to PAM50 template
sct_register_to_template \
  -i sub-NSPilot043_ses-spinalcord_T2w.nii.gz \
  -s sub-NSPilot043_ses-spinalcord_T2w_label-SC_seg.nii.gz \
  -lrootlet sub-NSPilot043_ses-spinalcord_T2w_label-rootlets_dseg.nii.gz \
  -c t2
   -qc ${QC_DIR}
# -> creates warp_template2anat.nii.gz and warp_anat2template.nii.gz in this folder

# ====================================================================
# 2) fMRI preprocessing
# ====================================================================
cd ${WORKDIR}/ses-spinalcord/func
cp ${FMRI} .

# --------------------------------------------------------------------
# 2.1 Remove first 2 dummy volumes
# --------------------------------------------------------------------

number_of_volumes=$(fslval sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold dim4)
tr=$(fslval sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold pixdim4)

echo "Number of volumes BEFORE removing dummies:"
fslval sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold dim4

if [[ $number_of_volumes=="354" ]]; then
    fslroi sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold \
       sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold \
       2 -1
       echo "Number of volumes AFTER removing dummies:"
       fslval sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold dim4
            
fi

# --------------------------------------------------------------------
# 2.2 Mean image + SC mask (EPI segmentation)
# --------------------------------------------------------------------
sct_maths \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold.nii.gz \
  -mean t \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mean.nii.gz

sct_deepseg \
   sc_epi \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mean.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mean_label-SC_seg.nii.gz

# Dilated mask in-plane
sct_maths \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mean_label-SC_seg.nii.gz \
  -dilate 8 \
  -shape disk \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mean_mask.nii.gz \
  -dim 2

# Optional TSNR
sct_fmri_compute_tsnr \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_tsnr.nii.gz

# --------------------------------------------------------------------
# 2.3 2D slice-wise motion correction (2-step)
# --------------------------------------------------------------------
# Step 1: reference = mid-volume
mid_volume=$((number_of_volumes / 2))

fslroi sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold \
       sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc1_ref \
       ${mid_volume} 1

#moco

${PATH_SCRIPTS}/2D_slicewise_motion_correction.sh -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold.nii.gz -r sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc1_ref.nii.gz -m sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mean_mask.nii.gz -o mc1

# Mean + mask for mc1
sct_maths \
  -i mc1.nii.gz \
  -mean t \
  -o mc1_mean.nii.gz

sct_deepseg \
   sc_epi \
  -i mc1_mean.nii.gz \
  -o mc1_mean_label-SC_seg.nii.gz

sct_maths \
  -i mc1_mean_label-SC_seg.nii.gz \
  -dilate 8 \
  -shape disk \
  -o mc1_mask.nii.gz \
  -dim 2

# Step 2: motion correction with mc1_mean as reference
${PATH_SCRIPTS}/2D_slicewise_motion_correction.sh -i mc1.nii.gz -r mc1_mean.nii.gz -m mc1_mask.nii.gz -o mc2

# Rename final motion-corrected data + mean
mv mc2.nii.gz sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2.nii.gz

#compute tSNR
sct_fmri_compute_tsnr \
    -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2.nii.gz \
    -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_tsnr.nii.gz


sct_maths \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2.nii.gz \
  -mean t \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz

# SC segmentation on mc2 mean
sct_deepseg \
  sc_epi \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg.nii.gz

# ====================================================================
# 3) Registration of fMRI to PAM50 via T2w, then smoothing
# ====================================================================

# 3.1 Register fMRI mean (mc2) to PAM50 using T2w warps as init
cd ${WORKDIR}/func

sct_register_multimodal \
  -i ${SCT_DIR}/data/PAM50/template/PAM50_t2.nii.gz \
  -iseg ${SCT_DIR}/data/PAM50/template/PAM50_cord.nii.gz \
  -d sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz \
  -dseg sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg.nii.gz \
  -initwarp ../anat/warp_template2anat.nii.gz \
  -initwarpinv ../anat/warp_anat2template.nii.gz \
  -param step=1,type=seg,algo=centermass:step=2,type=seg,algo=bsplinesyn,metric=MeanSquares,slicewise=1,iter=3:step=3,type=im,algo=syn,metric=CC,iter=1,slicewise=1

# This creates warp_PAM50_t22sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz
sct_warp_template \
    -d sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz \
    -w warp_PAM50_t22sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz


# 3.2 Warp 4D fMRI (mc2 + STC) into PAM50 space
sct_apply_transfo \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2.nii.gz \
  -d ${SCT_DIR}/data/PAM50/template/PAM50_t2.nii.gz \
  -w warp_PAM50_t22sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template.nii.gz \
  -x spline \


# 3D crop to spinal cord FOV (keeps all timepoints)
fslroi \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template.nii.gz \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template.nii.gz \
  32 75 34 75 691 263

# 3.3 Warp segmentation to template to build mask and apply it
sct_apply_transfo \
  -i sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg.nii.gz \
  -d ${SCT_DIR}/data/PAM50/template/PAM50_t2.nii.gz \
  -w warp_PAM50_t22sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean.nii.gz \
  -o sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg2template.nii.gz \
  -x nn \

fslroi \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg2template.nii.gz \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg2template.nii.gz \
  32 75 34 75 691 263

# Dilate to get a smooth mask
fslmaths \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc2_mean_label-SC_seg2template.nii.gz \
  -kernel 2 -dilD -dilD -dilD -dilD -dilD \
  temp_mask

# Apply mask to 4D data
fslmaths \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template.nii.gz \
  -mul temp_mask \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template.nii.gz

rm temp_mask.nii.gz

# 3.4 Final smoothing in template space (2x2x5 mm FWHM)
fslmaths \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template.nii.gz \
  -s 0.85,0.84,2.124 \
  sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template_smooth225.nii.gz

echo "FINAL 4D FILE (fMRI → PAM50 template → smoothed):"
echo "${WORKDIR}/func/sub-NSPilot043_ses-spinalcord_task-ForceAbs_bold_mc22template_smooth225.nii.gz"
