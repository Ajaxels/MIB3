# Segment Anything Model

!!! info "BigData mode"
    All modes work with **BigData** datasets. **Interactive**, **Interactive 3D** and **Landmarks**
    need an existing model. **Automatic everything** needs a model for objects (16383 or
    1073741823), offers to create one, and works in the XY orientation.

---

## Overview

![SAM Tool](images/PanelsSegmentationToolsSAM.png){align=left}

Uses Segment-anything model (SAM1 or SAM2) for object segmentation with one or few mouse clicks.

- [:fontawesome-brands-youtube:{.red-color} Tutorial (SAM-2)](https://youtu.be/o9k8mBgItiA)
- [:fontawesome-brands-youtube:{.red-color} Tutorial (SAM-1)](https://youtu.be/J3pivV4udGU)


<div class="clear-float"></div>

## General information and references
Developed by [Meta AI Research, FAIR](https://ai.facebook.com/research), SAM segments objects or entire images with minimal clicks.  

- SAM-1: [https://segment-anything.com](https://segment-anything.com)  
- SAM-2 \[*recommended*\]: [https://ai.meta.com/sam2/](https://ai.meta.com/sam2/), faster than SAM-1; can also work in 3D

Implemented in MIB via an external Python interpreter. See [Requirements and installation](https://mib.helsinki.fi/downloads_systemreq_sam2.html).

!!! warning
    GPU is recommended (30-60x faster than CPU).

??? info "SAM-1 Models in MIB"
    
    <div class="h4-like">Original SAM-1 models:</div>

    - **vit_b (0.4Gb)**: fastest (x1), less precise.
    - **vit_l (1.2Gb)**: moderate speed (~x1.4 slower), better predictions.
    - **vit_h (2.5Gb)**: slowest (x2.0 slower), best predictions.
    !!! abstract "Reference"
        *Reference*: Kirillov et al., *Segment Anything*, [arXiv:2304.02643](https://doi.org/10.48550/arXiv.2304.02643).

    <div class="h4-like">Microscopy extensions:</div>
    
    - **vit_b Electron Microscopy (0.4Gb)**: fast, for EM datasets.
    - **vit_b Light Microscopy (0.4Gb)**: fast, for LM datasets.
    - **vit_h Electron Microscopy (2.5Gb)**: best results, for EM.
    - **vit_h Light Microscopy (2.5Gb)**: best results, for LM.
    - **vit_b for EM Generalist (0.4Gb)**: pretrained for mitochondria in EM.
    - **vit_b for EM Boundaries (0.4Gb)**: pretrained for membrane organelles in EM.  
    !!! abstract "Reference"    
        Archit et al., *Segment Anything for Microscopy*, [bioRxiv](https://www.biorxiv.org/content/10.1101/2023.08.21.554208v1).

??? info "SAM-2 Models in MIB"

    <div class="h4-like">Original SAM-2.1 models:</div>
    - **sam2.1_hiera_tiny (0.15Gb)**  
    - **sam2.1_hiera_small (0.18Gb)**  
    - **sam2.1_hiera_base_plus (0.32Gb)**  
    - **sam2.1_hiera_large (0.90Gb)**

    <div class="h4-like">Original SAM-2.0 models:</div>
    - **sam2_hiera_tiny (0.15Gb)**  
    - **sam2_hiera_small (0.18Gb)**  
    - **sam2_hiera_base_plus (0.32Gb)**  
    - **sam2_hiera_large (0.90Gb)**  
    !!! abstract "Reference"
        Ravi et al., *SAM 2: Segment Anything in Images and Videos*, [arXiv:2408.00714](https://arxiv.org/abs/2408.00714).

    <div class="h4-like">Microscopy extensions (micro-sam2):</div>

    - **micro-sam2 hvit_t_cells (0.15Gb)**: fastest, for cells in light microscopy.
    - **micro-sam2 hvit_s_cells (0.18Gb)**: for cells in light microscopy.
    - **micro-sam2 hvit_b_cells (0.32Gb)**: for cells in light microscopy.
    - **micro-sam2 hvit_l_cells (0.90Gb)**: best results, for cells in light microscopy.
    - **micro-sam2 hvit_s_em_mito (0.18Gb)**: for mitochondria in electron microscopy.
    - **micro-sam2 hvit_s_em_nuclei (0.18Gb)**: for nuclei in electron microscopy.
    !!! abstract "Reference"
        Computational Cell Analytics, *micro-sam*, [GitHub](https://github.com/computational-cell-analytics/micro-sam), preprint [doi:10.64898/2026.11.12.766082](https://doi.org/10.64898/2026.11.12.766082).

## Requirements and installation instructions
SAM requires installation:

- SAM-1: [https://mib.helsinki.fi/downloads_systemreq_sam.html](https://mib.helsinki.fi/downloads_systemreq_sam.html)  
- SAM-2: [https://mib.helsinki.fi/downloads_systemreq_sam2.html](https://mib.helsinki.fi/downloads_systemreq_sam2.html)

!!! info Download links and configuration

    SAM networks are automatically downloaded, connected, and initialized in MIB.<br>
    Customize via `sam_links.json` (SAM-1) or `sam2_links.json` (SAM-2) in the `MIB/Resources` subfolder, or specify a new location in SAM settings available 
    within the SAM panel.
    ![SAM Tool](images/PanelsSegmentationSAM-jsonlocation.png){align=left}

## How to use

<div class="h3-like">SAM segmentation in MIB has 4 options</div>

### Interactive

[:fontawesome-brands-youtube:{.red-color} SAM-2, Interactive](https://www.youtube.com/watch?v=o9k8mBgItiA&t=1630s)

Default mode, segments the visible image area:  

- <span class="widget widget-dropdown">Destination</span>: choose *selection*, *mask*, or *model* for results.
- <span class="widget widget-dropdown">Mode</span>:  
    - <span class="widget widget-dropdown">Replace</span>: replace destination layer objects with new results.
    - <span class="widget widget-dropdown">Add</span>: add results to the destination layer.
    - <span class="widget widget-dropdown">Subtract</span>: subtract results from the destination layer.
    - <span class="widget widget-dropdown">Add, +next material</span>: add to the selected material and create a new one 
      (for 65535+ models, *model* or *selection* only).
- <mouse class="left"></mouse>: specify a point on an object to segment.  
    - <span class="widget widget-button">Shift</span> + <mouse class="left"></mouse>: expand the object (positive seed).
    - <span class="widget widget-button">Ctrl</span> + <mouse class="left"></mouse>: constrain the object from the clicked area (negative seed).
- <span class="widget widget-dropdown">Dataset: 3D, Stack</span>: perform 3D segmentation by clicking on one slice, scrolling, and using 
<span class="widget widget-button">Shift</span> + <mouse class="left"></mouse>. Interpolates seeds (positive/negative clicks) across slices.  
!!! warning
    - **Note 1**: Not available for SAM1.  
    - **Note 2**: It is recommended to use the **Interactive 3D** mode instead as it is faster and more intelligent

### Interactive 3D

[:fontawesome-brands-youtube:{.red-color} SAM-2, Interactive 3D](https://www.youtube.com/watch?v=o9k8mBgItiA&t=2108s)

Best for 3D segmentation:

- <span class="widget widget-dropdown">Mode</span>: same as above.
- <mouse class="left"></mouse>: start an object.
- ++shift++ + <mouse class="left"></mouse>:  expand the object (positive seed).
- ++ctrl++ + <mouse class="left"></mouse>: constrain the object from the clicked area (negative seed).
- Scroll to another slice, use ++shift++ + <mouse class="left"></mouse> to segment between slices.  
!!! warning
    - **Note**: Only the image area visible in the [Image Document](../../image-document/index.md) panel is processed. 


### Landmarks

[:fontawesome-brands-youtube:{.red-color} SAM-2, Landmarks](https://www.youtube.com/watch?v=o9k8mBgItiA&t=2277s)

Process full images using annotations:

- <span class="widget widget-dropdown">Dataset</span>: select stack portion.
- <span class="widget widget-dropdown">Destination</span> and <span class="widget widget-dropdown">Mode</span>: define layer and mode (see [Interactive](#interactive)).
- Use <mouse class="left"></mouse>to add annotations:

  - **Value=1** for object, positive seed;
  - **Value=0** for background, negative seed).  

??? tips

    - Use <span class="widget widget-dropdown">Annotations</span> -> <span class="widget widget-checkbox">Focus on Value</span> to prioritize value.
    - Uncheck <span class="widget widget-checkbox">Show prompt</span> to skip the dialog.
    - ++ctrl++ + <mouse class="left"></mouse>: remove the closest annotation.
    - Access the list with ![](images/icons_annotations.png){.inline-image}. 
    - Press <span class="widget widget-button">Segment</span> to segment.
    - Use <span class="widget widget-button">Clear annotations</span> to remove landmarks after successive segmentation

### Automatic everything

[:fontawesome-brands-youtube:{.red-color} SAM-2, Automatic everything](https://www.youtube.com/watch?v=o9k8mBgItiA&t=2433s)

Finds all objects in the image and gives each object its own number in the model.

- Zoom the image until the objects you want are clearly visible: the image is segmented at this
  zoom. Zoom in for small objects, zoom out for large ones.
- <span class="widget widget-dropdown">Dataset</span>: segment the current slice, the stack or the
  whole dataset.
- <span class="widget widget-dropdown">Mode</span>:
    - <span class="widget widget-dropdown">replace</span>: the objects already in the model are
      replaced by the new objects in the processed area.
    - <span class="widget widget-dropdown">add</span>: the new objects are added only where the model
      is empty; the existing segmentation is kept.
- To segment only part of the image, draw a ROI in the [ROI panel](../roi/index.md) and check
  <span class="widget widget-checkbox">Restrict to ROI</span>.
- Press <span class="widget widget-button">Segment</span>. Check the zoom and the area in the
  dialog that opens, then press <span class="widget widget-button">Segment</span> in the dialog.
  When the dataset has no model, choose in the dialog how many objects the new model can hold.

!!! warning
    - The result always goes to the model. An existing model must be a model for objects (65535 or
      4294967295; for BigData 16383 or 1073741823); convert it with
      **Menu → Models → Convert type**.
    - The numbering of the objects starts again on every slice. When
      <span class="widget widget-checkbox">3D objects</span> is checked in the Segmentation panel,
      the numbers continue through the volume instead. On BigData the numbering starts again only
      when <span class="widget widget-dropdown">replace</span> is used without a ROI.
    - Undo works only after segmenting one slice of a dataset that is not BigData.
    - When you cancel, the slices finished before are kept. On BigData the part of the current
      slice processed before the cancel is kept as well.

## SAM settings
Press <img src="images/icons_settings.jpg"> to open settings. 

![Segment anything model settings](images/PanelsSegmentationSAM-settings.png){.on-glb align=left width="300"}

<div class="h4-like">Key parameters:</div> 

- <span class="widget widget-dropdown">Backbone</span>: choose a pretrained backbone (see [General information](#general-information-and-references)).
- <span class="widget widget-dropdown">Execution environment</span>: select *cuda* (GPU) or CPU (slower).
- <span class="widget widget-checkbox">Show the progress bar in the interactive mode</span>: toggle progress bar.
- <span class="widget widget-dropdown">PATH to segment-anything installation</span>: set the unzipped package location 
<br>(use <span class="widget widget-checkbox">Check to select path</span> for a dialog).
- <span class="widget widget-edit">min_mask_region_area</span>: drop mask regions smaller than this area, in pixels of the segmented image (`0` = keep everything).

!!! tip "Stray specks next to the segmented object"

    Both models return a continuous field of mask scores and binarize it at a fixed
    cutoff, so a structure elsewhere in the view that scores just above the cutoff is
    kept with the same weight as the object you clicked on. It shows up as one or two
    small blobs some distance away from the real object.

    Those blobs are far smaller than the object, so setting
    <span class="widget widget-edit">min_mask_region_area</span> to a few hundred
    pixels removes them without touching the object itself. Raising it too far will
    also discard the smaller parts of a genuinely multi-part object.

    The area counts pixels of the image the model was given. In the interactive
    methods that is the currently shown block, and for BigData datasets it is the
    block at the displayed pyramid level - so a value tuned at one zoom level does
    not carry over to another.

---

## Presets
Use the following key shortcuts to define and restore presets

- ++shift+1++, ++shift+2++, ++shift+3++ - store preset 1, 2, or 3 correspondingly
- ++1++, ++2++, ++3++ - restore preset 1, 2, or 3 correspondingly

---

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Panels](../index.md) | [Segmentation](index.md)*