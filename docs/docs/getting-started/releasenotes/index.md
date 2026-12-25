# Current Release Notes

This page lists the current and potentially beta-version release notes for **Microscopy Image Browser (MIB)**, detailing new features, improvements, and fixes across versions.<br> 
For the latest updates, visit [MIB website](https://mib.helsinki.fi/downloads.html) or check the [Current release notes](index.md).
For the downloads visit [MIB website](https://mib.helsinki.fi/downloads.html) for the development history click [here](release-notes-history.md).

<!-- mib.helsinki.fi/downloads.html shows this block as the "GitHub nightly version" notes: it reads the
     built docs/html copy of this page from GitHub master and picks the collapsible block whose title
     starts with "NEXT RELEASE". Keep that title prefix while the block exists; renaming it at a release
     hides the box on the website. -->

???+ info "NEXT RELEASE (in development)"
    - **Alignment, Manual**: align the slices by hand in the image view, one pair at a time, with
      translation, rigid, similarity or affine moves. The mouse drags the next slice over the current
      one, right clicks pin anchor points, and ++shift++ + click snaps a structure onto its match by
      local correlation, also after the slice was turned or scaled by hand. All later slices follow,
      and the alignment is applied in one go at the end; until then it can be cancelled without
      changing the dataset. Also works on BigData datasets, writing the result to a new store.
      The same way, the new **Color channels, manual** mode aligns the color channels to a
      reference channel, with one correction per channel for the whole stack; it replaces the
      annotation-based *Color channels, multi points*. *Three landmark points* and *Automatic
      feature-based* (version 1) were removed: use *Manual*, *Landmarks, multi points* or
      *Automatic feature-based v2* instead.
      See [Alignment](../../user-interface/ribbon/dataset/dataset-alignment.md#manual) and
      [Color channels, manual](../../user-interface/ribbon/dataset/dataset-alignment.md#color-channels-manual)
    - **Alignment, Automatic feature-based v2**: *Subarea* limits the search for features to a
      manually specified area, the selection or the mask, while the whole image is transformed;
      *Preview* shows the points found inside the same area.
      See [Alignment](../../user-interface/ribbon/dataset/dataset-alignment.md#options-panel)
    - **3D viewer, Animation editor**: a new window for designing movies of the 3D viewer on a
      timeline. The camera flies between keyframes along an arc around the dataset, with turns
      inserted anywhere; at the same time the settings of *3D Controls* (colormap, slices,
      transparency of materials and surfaces, renderer and more) can change at chosen moments,
      recorded with the *Record* button. Animations are saved as files; old animation paths can be
      loaded. It replaces the *Animation* tab of *3D Controls*.
      See [Animation editor](../../user-interface/ribbon/home/home-mib3Dviewer-animation.md)
    - **MRC files (IMOD, SerialEM)**: a new reader opens MRC files faster and with less memory, and
      also opens them in the **Virtual** mode, so a stack larger than RAM can be browsed slice by slice.
      **Load part of dataset** now works for MRC files and reads only the selected part. Floating
      point MRC files ask how to convert the intensities, as other floating point formats do, int16
      stacks keep their values shifted to the positive range, and float16, RGB and 4-bit MRC files
      can be opened. Saving to MRC needs much less memory, can be cancelled, and now also works for
      16-bit images and for models with more than 255 materials. Saved MRC files keep the bounding
      box of the dataset, so a cropped volume opens in MIB at its original position.
    - **Import of IMOD contour models (`*.mod`)**: contours drawn in IMOD can be loaded as a model, also
      when the open image is a cropped or binned copy of the volume used in IMOD. Slices that were
      skipped during tracing can be filled by interpolation, and a model that is outside of the
      open image can be shifted to the current view.
      See [Load model](../../user-interface/ribbon/model/index.md#imod-contours)
    - **Export of models as IMOD contours (`*.mod`)**: many times faster for models with many
      separate objects, and can be cancelled. Exported models are no longer upside down in IMOD;
      export again the `*.mod` files made with earlier versions. When a material is empty, the following materials
      now keep their own names and colours in IMOD. The export dialog no longer offers
      *Show detected points in the selection layer*.
      See [Dataset types](../dataset-types/index.md#virtual)
    - **Mask display, Max pooling**: a new *Downsampling* setting keeps thin mask lines, such as the
      Stereology grid, visible at every zoom level. Set it in
      [Preferences → Colors and styles → Masks](../../user-interface/ribbon/home/home-preferences.md#masks)
      or in the [Stereology](../../user-interface/ribbon/tools/tools-stereology.md) tool
    - **3D viewer, Alpha curve**: points of the curve are now moved by dragging them with the left mouse
      button; selecting a point with the right mouse button first is no longer needed.
      See [3D viewer](../../user-interface/ribbon/home/home-mib3Dviewer.md)
    - **Make movie of the 3D viewer**: *Spin* and *Animation* modes; the spin is set by its number of
      frames. See [Make movie](../../user-interface/ribbon/home/home-makevideo.md#movies-of-the-3d-viewer)
    - **OME-Zarr pyramids**: every coarser level is now exactly half the size of the level above, so
      all levels line up with the full-resolution image, also in other OME-Zarr viewers. The same
      data gives the same pyramid whether it is converted to BigData, saved as OME-Zarr, or written
      by the Image converter. Pyramids written by earlier versions can differ slightly at the coarser
      levels when the image width or height is an odd number.
    - **OME-Zarr pyramids with an isotropic level**: the new downsampling strategy
      **Anisotropy-preserving + isotropic level** adds the level where the XY voxel equals the Z voxel,
      for example 30 × 30 × 30 nm for a 5 × 5 × 30 nm stack. It is available in **Export to Zarr3**,
      **Convert to BigData** and the Image converter.
    - **Image converter, OME-Zarr output**:
        - a **Downsample strategy** setting
        - faster; with **Parallel processing** the workers share the conversion
        - an interrupted or cancelled conversion can be resumed with the same settings
        - TIF images too large for the memory are converted in parts
        - volumes such as MRC, AmiraMesh, NRRD, HDF5 and multi-page TIF are read a few slices at a
          time, which needs much less memory
        - the intensity range of 32-bit images is asked for once and used for all files; 32-bit
          labels are no longer converted to 16-bit
        - the memory needed is checked before the conversion starts
        - a failed conversion is reported as failed, and MIB warns when an incomplete dataset is opened
        - the output directory must be empty or hold a previous Zarr dataset
    - **DeepMIB, StarDist**: a new architecture of the 2D Instance workflow for round and oval objects
      such as nuclei, round cells or vesicles, also when they are packed densely. Fine-tune the
      pretrained `2D_versatile_fluo` model (downloaded on first use) or train a new network; no
      Python is needed, also in the standalone version. Includes a test of whether the objects suit
      StarDist and tuning of the detection thresholds after training.
      See [2D Instance Segmentation](../../deepmib/deepmib-instance.md#stardist)
    - **DeepMIB, evaluation of 2D Instance predictions**: *Evaluate segmentation* matches the
      predicted objects with the ground-truth objects and reports precision, recall, F1 and panoptic
      quality over a range of IoU thresholds, per image and for the whole set; export to MATLAB,
      Excel or CSV. See [Evaluating the predictions](../../deepmib/deepmib-instance.md#evaluating-the-predictions)
    - **DeepMIB, OME-Zarr images**: OME-Zarr images (v2 and v3) are predicted from disk without being
      loaded into memory: they are read slab by slab at a chosen pyramid level, so images larger than
      the memory can be predicted; an interrupted prediction can be resumed. The *Zarr3 (BigData model)*
      output, now available for any type of images, opens with a ZARR image as an editable BigData
      model; the score maps can be written as a BigData image (*Zarr3 (BigData)*), and *Model files*
      has a *Do not generate* option
    - **DeepMIB, DeepLab v3+**: networks made with earlier versions of MIB can be converted to the new format
      when they are opened, used for prediction or trained further.
      See [Network filename](../../deepmib/deepmib-networks.md#network-filename)
    - **DeepMIB**: faster prediction of small images and slices in the *Blocked-image* mode, when
      *Batch size for prediction* is larger than 1
    - **DeepMIB**: the training accuracy counts only the labelled pixels, so it is also shown when augmentation leaves
      unlabelled areas at the borders of patches; the augmentations in use are printed in the command window
      at the start of training
    - **DeepMIB, Image downsampling**: replaces *Downsample factor for images* on the Predict tab. Images can be
      resized by a factor or to a given size before prediction, and the results have the original size.
      Earlier networks and config files keep their factor
    - **DeepMIB**: training can be limited in time (*MaxTime*); the progress window shows the time to go
      to whichever limit comes first
    - **BigData instance model**: new 16383- and 1073741823-material models for BigData datasets,
      one index per object; a BigData model can be converted to another of these types, into a new
      model store. The Instance editor works with models that use very high object numbers
    - **Object classes**: the objects of a model with more than 255 materials can get class names,
      such as a cell type: one object at a time with ++f2++, a range of indices, or all objects under
      the selection or mask. The materials table and the status bar show the class after the index.
      Objects are colored by their class, optionally with a different shade for each object.
      Quantification can measure the objects of one class, and the exported results have a column
      with the class of each object. The classes can be converted to a model with one material per
      class, and are saved with the model.
      See [Object classes](../../user-interface/ribbon/model/object-classes.md)
    - **Close model**: new entry of the buffer context menu in the Datasets panel; closes the model and
      keeps the dataset open, ++ctrl+z++ brings the model back
    - **Chunk dataset**: a downsampled pyramid level of a BigData or OME-Zarr dataset can be chunked;
      a model segmented on these tiles is fused back into the matching level of the BigData model
    - **Stitching**: the inspector handles mosaics of Z-stacks; the *Fix Z* table lists the section
      or slice boundaries, each opened in the Fix Z boundary view
    - **Stitching, Thermo Fisher Maps projects**: tile sets of a Maps project can be stitched, one at a
      time or a whole group as a stack of sections, using the seams measured in Maps.
      See [Stitching](../../user-interface/ribbon/dataset/dataset-stitch.md#thermo-fisher-maps-projects)
    - **Directory contents, Thermo Fisher Maps projects**: double-clicking `MapsProject.xml` opens the
      tiles of the chosen tile sets as a stack, one tile per slice, without stitching. An `.xml` that
      is neither a Maps project nor an HDF5 header gives a clear message
    - **Stitching, Measure overlaps**: tiles that are far from their expected position are now found;
      overlaps that could not be measured are repeated in a wider area
    - **Stitching**: correcting a seam in the inspector is much faster for large mosaics and stacks of sections
    - **Stitching Inspector**: after a *Rigid*, *Similarity* or *Affine* solve, the pair view shows the
      second tile turned as in the mosaic and the seam score rates it that way; a fix keeps the rotation.
      A tile at a wrong angle can be turned by hand about a pinned point, as in the Manual mode of the
      Alignment tool, with or without scaling. The seam table marks the seam on screen
    - **Stitching, Filename pattern**: tile names may use lower-case letters, such as `tile_x01_y02`,
      and need a `Z` number only when there are several layers
    - **Interval slicing**: the new *Random start* checkbox starts the slicing from a randomly picked slice;
      the new *Random selection* mode keeps a given number of randomly picked slices. *Random seed* repeats the same choice.
      See [Interval slicing](../../user-interface/ribbon/dataset/dataset-slice.md#interval-slicing)
    - **Quantification**: MIB shortcuts, such as ++a++ and ++s++, also work while the quantification window is active
    - **Resize dataset** can be cancelled; downloads show their progress
    - **Resize dataset**: *max pooling* and *min pooling* methods for images and labels keep thin
      structures, such as membranes in a probability map, when the dataset is made smaller
    - **Sharpness and noise**: a new tool in *Image tools* that measures the resolution and noise of selected
      areas, detects astigmatism and gives focus scores; results of different images collect in one
      table for comparison.
      See [Sharpness and noise](../../user-interface/ribbon/image/image-tools-sharpness.md)
    - **BigData image processing**: the image tools now work on BigData datasets too large for the
      memory, reading them from disk:
        - [Image filters](../../user-interface/ribbon/image/image-filters.md#bigdata-datasets),
          [Image Arithmetics](../../user-interface/ribbon/image/image-tools-arithmetic.md#bigdata-datasets),
          [MorphOps](../../user-interface/ribbon/image/image-morphops.md#bigdata-datasets),
          [White balance](../../user-interface/ribbon/image/image-tools-whitebalance.md#bigdata-datasets)
          and [Normalize layers](../../user-interface/ribbon/image/normalize.md#bigdata-datasets)
          write the result to a new OME-Zarr store or to a Standard dataset in memory; Image filters
          and Image Arithmetics can also overwrite the image on disk
        - [Resize dataset](../../user-interface/ribbon/dataset/dataset-resample.md#bigdata-datasets)
          resamples the image, from any pyramid level, into a new OME-Zarr store or a Standard dataset
          in memory
        - [Global thresholding](../../user-interface/ribbon/tools/tools-globalthres.md#bigdata-datasets)
          and the Edge filters write into the mask or selection
        - Image filters can be limited to the ROIs and can run on parallel workers; the pool is
          started and stopped from *Home ribbon -> Preferences -> Parallel pool*
        - a cancelled run to a new store can be kept and resumed later
    - **Quantification of BigData datasets**: objects of the model or mask of a BigData dataset can
      be measured with **Quantify** (Mask and Model ribbon tabs). The **Level** dropdown selects the resolution level to
      measure; a coarser level is faster and needs less memory. Values are given in the pixels of the
      chosen level, while object positions are given in full-resolution pixels, so jumping to an
      object, annotations and cropping of objects work at any level. Objects selected in the table
      are highlighted at the chosen level.
      See [Quantification](../../user-interface/ribbon/mask/mask-stats.md#material)
    - **Crop of BigData datasets**:
        - with *Output type* **BigData**, the crop is read and written piece by piece, so it can be
          larger than the memory of the computer
        - the new **parallel processing** checkbox uses several processor cores, which is faster for
          large crops
        - a crop stopped with *Cancel* can be kept and finished later with *Resume*
        - a model with up to 16383 objects keeps the numbers of its objects
        - with *Output type* **Standard**, MIB first checks that the crop fits into the free memory;
          if it does not, a message says how much memory is needed and nothing is cropped
      See [Crop dataset](../../user-interface/ribbon/dataset/dataset-crop.md#bigdata-datasets)
    - **BigData locks**: the image and the labels of a BigData dataset can be locked against
      accidental changes; a loaded model opens locked by default.
      See [BigData datasets](../dataset-types/index.md#bigdata)
    - **Restrict to ROI**: a new checkbox of the
      [Selection panel](../../user-interface/panels/selection_imview/selection.md#additional-controls)
      limits the ROI-aware tools to the selected ROI, or to all ROIs
    - **Selection in Standard datasets**: moving a 3D selection to the model or mask and clearing it
      take time and undo memory according to the size of the selection, not of the whole volume
    - **Snapshot**: outlines and labels of the ROIs can be added to the snapshot
    - **Image converter**: moved from *Plugins → File Processing* to *Ribbon → Home → I/O Tools*.
      In Batch processing it is now listed in the *Ribbon → Home* section; saved protocols that
      use it still run.
      See [Image converter](../../user-interface/ribbon/home/home-imageconverter.md)
    - **Rename files**: the Multi Rename Tool moved from *Plugins → File Processing* to the new
      *Files* section of the Tools tab, as *Ribbon → Tools → Files → Rename files*.
      *Rename selected file* in the context menu of the Directory Contents panel opens it with
      the selected files when several files are selected.
      See [Rename files](../../user-interface/ribbon/tools/tools-renamefiles.md)
    - **Preferences, Fine-tuning**: a new category for small adjustments of existing actions, such
      as the zoom step of the ++q++ / ++w++ keys.
      See [Fine-tuning](../../user-interface/ribbon/home/home-preferences.md#fine-tuning)
    - **Amira Mesh, RLE compression**: reading and writing RLE-compressed AM files is faster
    - **BigData model creation**: when a new model is created for a BigData dataset, the chunk size, shard
      size and compression of its store can be set; they start from the settings of the image
    - **Annotations**: saved annotation files (`.ann`) keep the bounding box and pixel size of their
      dataset. When such a file is loaded into a cropped or resampled dataset, you can recalculate the
      annotation coordinates for the open dataset instead of importing them as pixels. Annotations
      can also be loaded from PSI format ASCII files (`*.psi`)
    - **Volume rendering**:
        - the context menu of the material table has **Show selected material(s)** and **Hide selected
          material(s)**, and that of the surface table **Show surface** and **Hide surface**, to switch
          several rows at once
        - a model with up to 255 objects is rendered with the exact color of every object; models with
          more objects still cycle the colors
    - **Graphcut, 3D volume mode**:
        - **use local window**: every segmentation looks only at a box around the centre of the
          view, so segmenting object after object in a large volume stays fast; objects segmented
          earlier stay in the mask.
          See [Local window](../../user-interface/ribbon/tools/tools-graphcut.md#local-window)
        - **parallel**: the supervoxels and the graph are calculated on several CPU cores, for both
          SLIC and Watershed; with 12 cores about 5 times faster for SLIC and 8 times for Watershed
    - **Segment-anything model, SAM-2**:
        - six micro-sam2 models trained on microscopy images can be selected as the backbone: four
          for cells in light microscopy (tiny to large) and two for mitochondria and nuclei in
          electron microscopy.
          See [SAM-2 models](../../user-interface/panels/segm/segm-sam.md#general-information-and-references)
        - **Automatic everything** segments large images at the current zoom, so small objects are no
          longer lost on large volume-EM slices; it works with BigData, can be limited to ROIs,
          adds objects to an existing model with *add* or replaces them with *replace*, and can be
          cancelled. See [Automatic everything](../../user-interface/panels/segm/segm-sam.md#automatic-everything)
        - changed settings of the automatic mode are used at once, without restarting MIB
    - **Fixes**:
        - Stitching: the pixel size was lost when *Optimize positions* was pressed before *Stitch*
        - Load model: needs much less memory for large datasets. A 255-material model that does not fit
          in the memory can be opened with 63 materials, and loading can be cancelled
        - Opening an image and creating a new model need less memory for large datasets
        - Load model: the mask and the selection are kept when a model with 63 or 16383 materials is loaded
        - Load model: models of time series in the `.model` format
        - Resize dataset: the Selection and Mask layers of a dataset with an instance model follow the
          new size, which previously caused an error when the resized image was displayed
        - MATLAB no longer crashes at exit after ZARR files were opened in a session that also used
          Computer Vision Toolbox features
        - Image converter: OME-Zarr conversion of AmiraMesh volumes
        - Image converter: conversion of HDF5 files without an XML header
        - Image converter: conversion of pyramidal TIF files
        - *Load part of dataset* for multi-page TIF, NRRD, HDF5 and `.mibImg` files
        - Stitching: *Estimate overlap* failed when the tiles had different sizes
        - Stitching, *Filename pattern*: tile numbers with three or more digits were read incorrectly
        - DeepMIB: *Export network*
        - DeepMIB: the first training after opening DeepMIB ran without augmentation, although it was switched on,
          and changed augmentation settings were used one training late. This concerned all workflows except
          *2D Instance*
        - DeepMIB, 2.5D Semantic with Z2C networks: training with validation images stopped with an error when
          the augmentation was off
        - DeepMIB, 2.5D Semantic, *Z2C + U-net*: training with augmentation or with the *valid* padding stopped
          with an error, as did prediction with the *valid* padding
        - DeepMIB, 2.5D Semantic, *Z2C + U-net +Encoder*: training with the *valid* padding stopped with an error
        - DeepMIB, *Legacy* prediction with overlapping tiles stopped with an error for large overlaps, for 3D networks also for small ones
        - DeepMIB, 2D Patch-wise: score maps of large images were without the first class and did not match the labels when
          overlapping tiles were used
        - DeepMIB: *Cancel* in the question about missing validation images did not stop the training properly
        - DeepMIB: saving a config could stop responding when its directories were on different network
          servers; directories in another folder at the root of the same drive were not restored
        - DeepMIB: with *Downsample factor for images*, the first image was downsampled differently from the others
        - DeepMIB: with *Downsample factor for images*, score files did not keep the classes separate, and a stack
          predicted with a 2D network was reduced to one slice
        - DeepMIB: opening a network could select another architecture or encoder than the one saved in it, for
          example SOLOv2 for a StarDist network
        - DeepMIB, 2D Patch-wise: prediction of patches in subfolders failed when score files were generated
        - Quantify: *Correlation* of 2D objects used the wrong color channels when some
          channels of the image were hidden
        - the installation directory of MIB on macOS is detected correctly
        - time-lapse files with a single Z-section, for example Airyscan CZI files, were opened as
          black (all-zero) images
        - switching to BigData mode with an unsaved dataset open, for example one of the *Examples*,
          closed the dataset without a warning instead of offering to convert it
        - Alignment: the *Color channel* list offered only the first channel
        - Alignment, *Single landmark point*: a slow drift of less than half a pixel per slice was
          ignored, so the slices were not shifted
        - Alignment: after *Quit alignment* at the confirmation of the detected shifts, the next
          *Continue* applied those shifts without asking
        - Import image from MATLAB failed when no metadata variable was selected

???+ info "RELEASE 2026.09 / 03.06.2025 (MIB3 release)"
    - Release

*Back to [MIB](../../index.md) | [Getting started](../index.md)*