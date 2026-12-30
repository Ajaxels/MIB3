# MIB 2026.12

Released on 31.12.2026. Download it from the [MIB website](https://mib.helsinki.fi/downloads.html).

## Highlights

- **BigData image processing**: image filters, arithmetics, morphological operations, white balance,
  normalization, resizing and thresholding work on datasets too large for the memory
- **DeepMIB, StarDist**: a new network for round and oval objects, such as nuclei, round cells or vesicles
- **Alignment by hand**: align slices or color channels directly in the image view
- **Animation editor**: design movies of the 3D viewer on a timeline
- **Object classes**: give class names, such as a cell type, to the objects of models with more than 255 materials
- **Stitching of Thermo Fisher Maps projects**
- **Sharpness and noise**: a new tool to measure and compare the quality of images

## When you update from 2026.10

- **MATLAB version**: *Update* does not delete old files. Delete the folder `mib/plugins/FileProcessing`
  after the update, its tools are now part of MIB
- **Image converter** moved from *Plugins* to *Ribbon → Home → I/O Tools*, and **Multi Rename Tool** to
  *Ribbon → Tools → Files → Rename files*
- **IMOD models (`*.mod`)** exported with earlier versions are upside down in IMOD: export them again
- **STL files saved from the 3D viewer** now have the size and position of the objects in the units
  of the pixel size; earlier they were in pixels, without the position
- **Alignment**: *Color channels, multi points*, *Three landmark points* and *Automatic feature-based*
  (version 1) were removed. Use *Manual*, *Color channels, manual*, *Landmarks, multi points* or
  *Automatic feature-based v2* instead
- **DeepMIB**: *Image downsampling* replaces *Downsample factor for images* on the Predict tab. Earlier
  networks and config files keep their factor

## Images and file formats

- **MRC files (IMOD, SerialEM)** open faster and with less memory, also in the *Virtual* mode, where a
  stack larger than the memory is browsed slice by slice; float16, RGB and 4-bit files can be opened.
  Saving works for 16-bit images and for models with more than 255 materials, and keeps the bounding box.
  See [Dataset types](../dataset-types/index.md#virtual)
- **IMOD contour models (`*.mod`)** can be loaded as a model, and slices skipped during tracing can be
  filled in. Export is much faster for models with many objects.
  See [Load model](../../user-interface/ribbon/model/index.md#imod-contours)
- **Load part of dataset** works for MRC files and is fixed for multi-page TIF, NRRD, HDF5 and `.mibImg` files
- **Image converter**:
    - volumes and large TIF images are converted in parts, which needs much less memory
    - faster conversion to OME-Zarr, and an interrupted conversion can be resumed
    - the intensity range of 32-bit images is asked for once and used for all files
    - See [Image converter](../../user-interface/ribbon/home/home-imageconverter.md)
- **OME-Zarr pyramids**: all levels line up with the full-resolution image, also in other viewers. The new
  strategy *Anisotropy-preserving + isotropic level* adds the level where the voxels are isotropic
- **Directory contents**: double-click `MapsProject.xml` to open the tiles of a Thermo Fisher Maps project as a stack
- **Amira Mesh**: RLE-compressed files are read and written faster

## Dataset tools

- **Alignment**:
    - *Manual*: drag, turn or scale the slices in the image view, or match them by points.
      See [Manual](../../user-interface/ribbon/dataset/dataset-alignment.md#manual)
    - *Color channels, manual*: one correction per channel for the whole stack.
      See [Color channels, manual](../../user-interface/ribbon/dataset/dataset-alignment.md#color-channels-manual)
    - *Automatic feature-based v2* can search for features only in a selected area, the selection or the mask
- **Stitching**:
    - tile sets of Thermo Fisher Maps projects, one at a time or as a stack of sections.
      See [Maps projects](../../user-interface/ribbon/dataset/dataset-stitch.md#thermo-fisher-maps-projects)
    - tiles that are far from their expected position are found
    - the inspector handles mosaics of Z-stacks, is much faster for large mosaics, and a tile at a wrong
      angle can be turned by hand
- **Interval slicing**: *Random start* and *Random selection* pick slices randomly.
  See [Interval slicing](../../user-interface/ribbon/dataset/dataset-slice.md#interval-slicing)
- **Resize dataset**: *max pooling* and *min pooling* keep thin structures, such as membranes in a
  probability map; resizing can be cancelled

## Image tools

- **Sharpness and noise**: measures resolution and noise of selected areas, detects astigmatism and gives focus
  scores. See [Sharpness and noise](../../user-interface/ribbon/image/image-tools-sharpness.md)

## BigData datasets

- **Image tools** write the result to a new OME-Zarr store or to a Standard dataset in memory:
  [Image filters](../../user-interface/ribbon/image/image-filters.md#bigdata-datasets),
  [Image Arithmetics](../../user-interface/ribbon/image/image-tools-arithmetic.md#bigdata-datasets),
  [MorphOps](../../user-interface/ribbon/image/image-morphops.md#bigdata-datasets),
  [White balance](../../user-interface/ribbon/image/image-tools-whitebalance.md#bigdata-datasets),
  [Normalize layers](../../user-interface/ribbon/image/normalize.md#bigdata-datasets) and
  [Resize dataset](../../user-interface/ribbon/dataset/dataset-resample.md#bigdata-datasets).
  [Global thresholding](../../user-interface/ribbon/tools/tools-globalthres.md#bigdata-datasets)
  and the Edge filters write to the mask or selection
- **Quantification** of the model or mask at a chosen resolution level.
  See [Quantification](../../user-interface/ribbon/mask/mask-stats.md#material)
- **Crop** can be larger than the memory, uses several processor cores and can be resumed.
  See [Crop dataset](../../user-interface/ribbon/dataset/dataset-crop.md#bigdata-datasets)
- **Instance models** with up to 16383 or 1073741823 objects
- **Locks** protect the image and the model against accidental changes; a loaded model opens locked.
  See [BigData datasets](../dataset-types/index.md#bigdata)
- **Chunk dataset**: a downsampled level can be chunked, and the model of the chunks is fused back into it

## DeepMIB

- **StarDist**: fine-tune the pretrained `2D_versatile_fluo` model or train a new network; no Python is needed.
  See [StarDist](../../deepmib/deepmib-instance.md#stardist)
- **Evaluation of 2D Instance predictions**: precision, recall, F1 and panoptic quality.
  See [Evaluating the predictions](../../deepmib/deepmib-instance.md#evaluating-the-predictions)
- **OME-Zarr images** larger than the memory can be predicted, and an interrupted prediction can be resumed
- **DeepLab v3+** networks made with earlier versions can be converted to the new format.
  See [Network filename](../../deepmib/deepmib-networks.md#network-filename)
- **Training** can be limited in time with *MaxTime*
- **Prediction** of small images in the *Blocked-image* mode is faster with *Batch size for prediction* above 1

## Segmentation and models

- **Object classes**: objects are colored by class, *Quantification* can measure the objects of one class, and
  the classes can be converted to a model with one material per class.
  See [Object classes](../../user-interface/ribbon/model/object-classes.md)
- **Segment-anything model, SAM-2**: six micro-sam2 models trained on light and electron microscopy images.
  *Automatic everything* finds small objects in large images, works with BigData and can be limited to ROIs.
  See [Automatic everything](../../user-interface/panels/segm/segm-sam.md#automatic-everything)
- **Graphcut, 3D volume mode**: *use local window* keeps the segmentation of large volumes fast, *parallel*
  uses several processor cores.
  See [Local window](../../user-interface/ribbon/tools/tools-graphcut.md#local-window)
- **Restrict to ROI**: a new checkbox of the
  [Selection panel](../../user-interface/panels/selection_imview/selection.md#additional-controls)
  limits the tools to the selected ROI or to all ROIs
- **Close model**: a new entry of the context menu in the Datasets panel closes the model and keeps the image open
- **Load model** needs much less memory for large datasets
- **Annotations** can be recalculated when they are loaded into a cropped or resampled dataset; PSI files
  (`*.psi`) can be loaded

## 3D viewer

- **Animation editor** replaces the *Animation* tab of *3D Controls*; old animation paths can be loaded.
  See [Animation editor](../../user-interface/ribbon/home/home-mib3Dviewer-animation.md)
- **Make movie**: *Spin* and *Animation* modes.
  See [Make movie](../../user-interface/ribbon/home/home-makevideo.md#movies-of-the-3d-viewer)
- Several materials or surfaces can be shown or hidden at once from the context menu of the tables
- A model with up to 255 objects is rendered with the exact color of every object
- The points of the *Alpha curve* are moved by dragging them with the left mouse button

## Image view and preferences

- **Mask display**: the *Max pooling* setting keeps thin lines of the mask visible at every zoom level.
  See [Masks](../../user-interface/ribbon/home/home-preferences.md#masks)
- **Snapshot**: outlines and labels of the ROIs can be added
- **Preferences**: the new *Fine-tuning* category adjusts, for example, the zoom step of the ++q++ and ++w++ keys.
  See [Fine-tuning](../../user-interface/ribbon/home/home-preferences.md#fine-tuning)

## Fixes

- Time-lapse files with a single Z-section, such as Airyscan CZI files, were opened as black images
- Switching to the BigData mode closed an unsaved dataset without a warning
- Import image from MATLAB failed when no metadata variable was selected
- Alignment: the *Color channel* list offered only the first channel
- Alignment, *Single landmark point*: a drift of less than half a pixel per slice was ignored
- Alignment: shifts rejected with *Quit alignment* were applied by the next *Continue*
- Stitching: the pixel size was lost when *Optimize positions* was pressed before *Stitch*
- Stitching: *Estimate overlap* failed for tiles of different sizes, and *Filename pattern* misread
  numbers with three or more digits
- Resize dataset: the selection and mask of a dataset with an instance model were not resized
- Load model: `.model` files of time series; the mask and selection are kept for models with 63 or 16383 materials
- Quantification: *Correlation* of 2D objects used wrong color channels when some channels were hidden
- Image converter: AmiraMesh volumes, pyramidal TIF files and HDF5 files without an XML header
- DeepMIB: the first training after opening DeepMIB ran without augmentation, and changed augmentation
  settings were used one training late (all workflows except *2D Instance*)
- DeepMIB: errors in training of 2.5D Semantic networks and in the *Legacy* prediction with overlapping tiles
- DeepMIB, *2D Patch-wise*: score maps of large images did not match the labels when overlapping tiles were used
- DeepMIB: score files and stacks predicted with *Downsample factor for images*
- DeepMIB: *Export network*
- DeepMIB: opening a network could select another architecture or encoder than the one saved in it
- DeepMIB: saving a config could stop responding when its directories were on different network servers
- MATLAB crashed at exit after ZARR files were opened in some sessions
- The installation directory of MIB on macOS is detected correctly

---

*Back to [MIB](../../index.md) | [Getting started](../index.md) | [Release notes](index.md)*
