# Model Ribbon Tab

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md)*

---

## Overview

Actions that can be applied to the *Labels* layer. The *Labels layer* is one of three main segmentation layers
(*Labels*, *Selection*, *Mask*) which can be used in combination with other layers.
See more about segmentation layers in the [Data layers section](../../../getting-started/image-layers.md).

![Model Ribbon Tab](images/menuModel.png){.on-glb align=left}

<div class="clear-float"></div>

---

## Convert Section

### Convert type

![Model Ribbon Tab](images/menuModel-convert.png){align=left}

Convert the model to a different type; the current type is indicated in the ribbon.
The Labels, Selection and Mask layers are backed up before the conversion, so it can be undone with
++ctrl+z++, which brings back the previous model type together with its materials and colors.

<div class="h4-like">Types of models in MIB</div>

- **63 materials** (*default*): Stores Labels, Selection, and Mask layers in a single memory container, 
reducing memory requirements with some performance costs and limiting materials to 63.
- **255 materials**: Allows up to 255 materials, requiring additional memory for Selection and Mask layers (doubles memory usage).
- **16383 materials**: An instance model for up to 16383 objects. As with 63 materials, the Labels, Selection and Mask layers share one memory container, so it needs about half the memory of 65535 materials. The Segmentation panel changes as for 65535 materials. This is the instance model available for [BigData](../../../getting-started/dataset-types/index.md) datasets.
- **65535 materials**: Allows up to 65535 materials, requiring ~1.25× more memory than 255 materials. The [Segmentation panel](../../panels/segm/index.md) appearance changes in this mode.  
  [:fontawesome-brands-youtube:{.red-color} Short demonstration](https://youtu.be/r3lpmWyvrJU)
- **1073741823 materials**: [BigData](../../../getting-started/dataset-types/index.md) only. An instance model for up to 1073741823 objects; the Labels, Selection and Mask layers share one container, so the model store takes twice the disk space of 16383 materials. A Standard model converts to 4294967295 materials instead.
- **4294967295 materials**: Allows up to 4294967295 materials, requiring twice the memory of 65535 materials.

!!! note "BigData"
    A BigData model converts between **63**, **16383** and **1073741823 materials**. The model is
    copied into a new model store, which you choose; the old store stays on disk unchanged, so you
    can go back to it by loading it again. Each material becomes one object with the same number
    and colour, and objects keep their numbers and colours.

    When you convert to a smaller type, every object with a number above the largest number of the
    new type gets that largest number, so all these objects become one. MIB warns you before the
    conversion when this happens. Use **Compact** in the
    [Instance editor](model-instance-editor.md) first to renumber the objects from 1, which can
    make them fit.

<div class="h4-like">Indexed objects</div>

Detects objects in all materials and generates a new model where each object has a unique index:

- **2D objects conn4**: 2D connected objects, 4-connectivity.
- **2D objects conn8**: 2D connected objects, 8-connectivity.
- **3D objects conn4**: 3D connected objects, 4-connectivity.
- **3D objects conn8**: 3D connected objects, 8-connectivity.

??? example "Example: standard model converted to indexed objects"

    ![Indexed Objects Example](images/menuModelsConvertIndexedObjects.png){.on-glb align=left}

??? info "How to work with models having more than 255 materials"

    ![Segmentation Panel 65535](images/panelsSegmentation_65535materials.png){.on-glb align=left width="300"}
    Materials should be named with numbers representing the current working material index
    (e.g., 11555 means that when selection is added to the model, it will be assigned to index 11555).

    Select materials by:

    - Right-clicking the segmentation table and choosing *Rename...* or by pressing ++f2++
    - Hovering over an object in the Image View panel and pressing ++ctrl+f++.

    The <span class="widget widget-button">+</span> (*Add a new material to the model*) button
    of the [Segmentation panel](../../panels/segm/index.md) scans the model for the highest index
    currently in use and switches the working material to the next free one. It does not
    create anything until you paint, so pressing it twice in a row offers the same index.

    Objects can get a class name, such as a cell type, shown after the index in the table:
    see [Object classes](object-classes.md).

<div class="h4-like">Stitch 2D instances to 3D</div>

Links a stack of **independently segmented 2D instances** into consistent 3D objects. Unlike the
*Indexed objects* options above - which turn a *semantic* model into indexed objects by
connected-component analysis - this expects a model whose slices are **already** per-slice 2D
instances, typically the raw output of a 2D instance-segmentation prediction where the *same* object
carries a *different* index on each slice.

Objects that overlap between neighbouring slices are merged into a single 3D instance with one index
through the whole stack. A settings dialog decides what counts as an overlap and how the leftovers
are cleaned up.

[See details](instance-stitching.md)

<div class="clear-float"></div>

---

## Import Section

### New model

![Create a new model and select the appropriate type](images/menuModelNewModel.png){align=left}

Allocates space for a new model. Use this to start a new model or delete the existing one.<br>
Alternatively, use the <span class="widget widget-button">New</span> button in the [Segmentation Panel](../../panels/segm/index.md).<br>
<br>
For model types see [Convert type](#convert-type) above.<br>
<br>
For a [BigData](../../panels/datasets/index.md) dataset, you choose where to keep the model and then confirm its storage settings (chunk size, shard size, compression), which start from the settings of the image. Keep them when the model is on a network drive: a store without shards is very slow there.

<div class="clear-float"></div>

---

### Load model

Loads a model from disk. By default, MIB reads models in MATLAB format (`.model`), but other formats are supported.

<div class="h4-like">Compatible model formats</div>

- [x] **AM, Amira Mesh**: Amira Mesh label field for models from [Amira](http://www.vsg3d.com/amira/overview).
- [x] **NRRD, Nearly Raw Raster Data**: Compatible with [3D Slicer](https://www.slicer.org).
- [x] **MRC, Medical Research Council format**: Compatible with [IMOD](http://bio3d.colorado.edu/imod). Can load multiple MRC files, each encoding an object, and merge them into a single model.
- [x] **MOD, IMOD contours**: Contour models made in [IMOD](http://bio3d.colorado.edu/imod), see [below](#imod-contours).
- [x] **PNG, PNG format**: Saves models as 2D slices in Portable Network Graphic format.
- [x] **TIF, TIF format**: Saves models as 2D slices or 3D volumes in Tag Image File format.

!!! tip
    Almost any standard image format can be loaded as a model using the *All files (*.*)* filter in the Open model dialog.

Alternatively, use the <span class="widget widget-button">Load</span> button in the [Segmentation Panel](../../panels/segm/index.md).

!!! note
    Models can also be opened by drag-and-dropping model files into the [Image Document](../../image-document/index.md).

!!! note
    When a loaded model carries no material names of its own (format-dependent - some formats, like
    Zarr, may or may not embed names), materials are auto-named `mat1`, `mat2`, … For models with more
    than 255 materials, plain numeric names are used instead, since the number *is* the material index
    - see the note on working with such models in [Convert type](#convert-type) above.

<div class="h4-like" id="imod-contours">IMOD contours (*.mod)</div>

Open the image first, then load the `*.mod` file. The image can be the whole volume that was used in IMOD,
a cropped part of it, or a binned copy. MIB uses the voxel size and the bounding box of the image to find
the right place for the contours, so do not change them before loading the model.

Each IMOD object becomes a material with the same name and color:

- Closed contours are filled. A contour inside another contour of the same object makes a hole.
- Open contours become lines.
- Scattered points become [annotations](../../panels/segm/segm-annotations.md). Points that have a size
  are also drawn as spheres.

Where two objects overlap, the smaller one stays on top, for example a nucleus inside a cell.

When a structure was traced only on some of the slices, for example on every 10th, MIB asks whether to fill
the gaps. Enter the longest gap to fill, or 0 to load only the contours that are in the file. Do not use a
number much larger than the distance between the traced slices: a long gap can connect two different
structures that lie above each other.

MIB may ask in which program the image was cropped. Select *IMOD* or *MIB*: the answer decides the vertical
position of the contours.

When none of the contours are on the open image, MIB offers to shift them. To use this, show the place where
the model should be before you load it: MIB suggests a shift that moves the contours into the shown area, and
you can change the numbers. If the model is still not in the right place, load it again with another shift.

!!! warning
    Models that were exported as `*.mod` from earlier versions of MIB are upside down, both in IMOD and when
    they are loaded back to MIB. Export them again from the original model.

---

### Import

![Import model from the main MATLAB workspace](images/menuModelImportModel2.png){align=left}

Imports a model from an external source. 

The **Import** dropdown contains:

<div class="clear-float"></div>

#### Import model from MATLAB

![Import model from the main MATLAB workspace](images/menuModelImportModel.png){.on-glb align=left width="300"}

Imports a model from the main MATLAB workspace.
Provide a variable name with a matrix matching the dataset dimensions `[height, width, depth]` of `uint8` class, or a structure with the fields below.
When the model size differs from the dataset, MIB asks how to fit it, the same way as when loading a model from a file.

<div class="clear-float"></div>

<div class="h4-like">Fields of the MIB model structure</div>

- **.model**: Matrix `[height, width, depth, time]` of `uint8` class.
- **.modelMaterialNames** *(optional)*: Cell array with material names.
- **.modelMaterialColors** *(optional)*: Matrix with colors (0-1) `[materialIndex, R G B]`.
- **.BoundingBox** *(optional)*: Bounding box of the model `[xmin xmax ymin ymax zmin zmax]`; places the model by its coordinates when its size differs from the dataset.
- **.labelText** *(optional)*: Cell array with annotation labels.
- **.labelPosition** *(optional)*: Matrix with annotation positions `[annotationIndex, x y z]`.

---

#### Import model from another MIB dataset

![Import model from the main MATLAB workspace](images/menuModelImportModel3.png){.on-glb align=left width="300"}

Copies the model from another currently open MIB dataset into the active dataset.

<div class="clear-float"></div>

---

#### Import model from Zarr2/3

Imports a segmentation model from an OME-Zarr v2 or v3 store. A Zarr store is a **folder**
(not a single file), so this option opens a folder browser instead of the file dialog used
by [Load model](#load-model) and the other [Import](#import) options above.

Both **Zarr v3** (`.zarr3`) and **Zarr v2** (`.zarr2`) are read by the native `zarr-matlab`
library, with no Python required. See
[Preferences → Zarr library](../home/home-preferences.md#zarr-library) if you want to read them
through `zarr-python` instead.

<div class="h4-like">Material names and colours</div>

Material names/colours are resolved from the store's metadata, in this order:

1. MIB's own `mibMaterials` attribute (the same one written by [Export model to Zarr3](#export)).
2. The OME-NGFF `image-label` convention (`colors` / `properties`).
3. If neither is present, materials are auto-named `mat1`, `mat2`, … with random colours.

!!! note
    For a **BigData** dataset, importing a Zarr model attaches the store **by reference** instead
    of loading it into memory (see [BigData datasets](../../panels/datasets/index.md)).

    Whether it is editable depends on **who wrote the store**, not on its zarr format. A store MIB
    created itself - in either format - is a fully editable, disk-backed model, because it holds
    MIB's packed bytes and is stamped with a marker attribute that says so.

    A store written by **another tool** is attached **read-only**: its values are that tool's own
    label indices, laid out in its own axis order, and writing MIB's packed bytes back into it would
    corrupt them. You can view and browse such a model at any zoom level. To segment on the same
    dataset, create a new model instead - MIB writes its own store and leaves the imported one
    untouched.

---

## Export Section

Save or export the model to files and external programs.

### Export

![Export model from MIB](images/menuModelExportModel.png){.on-glb align=left width="350"}

Exports the model to an external destination. The **Export** dropdown contains:

<div class="clear-float"></div> 

- **Export model to MATLAB**: Exports to the main MATLAB workspace as a structure (see [Import model from MATLAB](#import-model-from-matlab) for structure fields). Can be re-imported using *Import model from MATLAB*.
- **Export model to another MIB dataset**: Copies the model into another currently open MIB dataset.
- **Export model to Imaris as volume**: Exports to Imaris if available. See [System Requirements](https://mib.helsinki.fi/downloads_systemreq.html#imaris) for details.
- **Export model to Zarr3**: Export the model as a chunked, pyramidal OME-Zarr v3 store (`.zarr3`) - material names and colours are preserved; reopenable in MIB as a [BigData](../../panels/datasets/index.md) model and by external OME-Zarr-compatible tools

    ??? info "Export to Zarr3 - dialog settings (model)"

        A settings dialog appears after choosing the output path. Defaults are adapted to the
        open dataset dimensions (WSI vs. 3-D volumetric).

        | Setting | Description |
        |---------|-------------|
        | **Pyramid levels** (0 = auto) | `0` = auto: starts at full resolution, adds levels while min(Y, X) / 2 ≥ 256 px, up to 8 levels. Enter 1-12 to force a fixed count. |
        | **Chunk size \[Y, X, Z\]** | Zarr chunk dimensions in pixels. |
        | **Shard X-factors \[Y, X, Z\]** | Chunks to bundle per axis into one shard file (0 on any axis = no sharding). |
        | **Compression** | `zstd` (default), `gzip`, `none`. |
        | **Downsampling method** | See table below. |
        | **Downsampling strategy** | Same choices as for [Export to Zarr3](../home/index.md#export-image-to) of the image. Pick the same strategy as the image export, so that the image and model pyramids have levels of the same size. Material indices are never averaged, whichever strategy is chosen. |

        **Downsampling method**

        | Method | Speed | When to use |
        |--------|-------|-------------|
        | **nearest** *(default)* | fast | Most models - picks the nearest source pixel; exact label integers are preserved. |
        | **mode** | slow | Fine structures, thin boundaries - picks the **dominant label** in each output block (majority vote). More semantically accurate; ~4-8× slower than nearest. |

        **Smart defaults (computed from the open dataset)**

        | Dataset type | Chunk \[Y, X, Z\] | Shard X-factors | Strategy |
        |---|---|---|---|
        | 2-D (Z ≤ 2 slices) | 512 × 512 × 1 | 4 × 4 × 1 | XY only |
        | 3-D | 128 × 128 × 16 | 16 × 16 × 4 | Anisotropy-preserving + isotropic level |

---

### Save model

Saves the model to a file in MATLAB format without prompting for a filename.

<div class="h4-like">Filename resolution</div>

- Default template: `Labels_NAME_OF_THE_DATASET.model`.
- Otherwise, the filename from the last *Save model as...* operation.
- Otherwise, the filename assigned when the model was loaded.


!!! info
    Can also be saved using the *Save model* button in the [Quick Access Bar](../../quick-access-bar/index.md).

---

### Save model as...

Prompts for a filename and format to save the model.  
MIB remembers the options you select in the saving dialogs until you close it.

<div class="h4-like">Available formats</div>

- [x] **AM (Amira Mesh)**: RAW, RAW-ASCII, or RLE compressed formats.
- [x] **MAT (MATLAB format)**: Native format for MIB version 1.
- [x] **MODEL (MATLAB format)** (*default*): Native format for MIB version 2.
- [x] **MOD (IMOD format)**: Contours for IMOD.
- [x] **MRC (IMOD format)**: Volume for IMOD.
- [x] **NRRD (Nearly Raw Raster Data)**: Compatible with [3D Slicer](https://www.slicer.org).
- [x] **OME-Zarr v3 (*.zarr3)**: Chunked, pyramidal OME-Zarr v3 store. Material names and colours are preserved; labels are downsampled with **nearest** (fast) or **mode** (majority-vote, more accurate for fine structures); reopenable as a [BigData](../../panels/datasets/index.md) model and by external OME-Zarr tools. Choosing this format opens an export-settings dialog - see [Export model to Zarr3](#export) for all options.
- [x] **PNG**: 2D slices in Portable Network Graphic format.
- [x] **STL (STL format)**: Triangulated mesh for visualization programs like Blender.
- [x] **TIF (TIF format)**: 2D slices or 3D volumes.

!!! tip "Exporting a pyramid level (BigData models)"

    For a disk-backed **BigData** model, the *Save model as...* dialog adds a <span class="widget widget-dropdown">Pyramid level</span> selector (`s0` = full resolution … `sN` = coarsest). The chosen level is **streamed to disk one slice at a time**, so the full model is never loaded into memory. Per-slice streaming is available for **TIFF**, the native **MODEL** (`*.model`), **HDF5** and **OME-Zarr v3**; other formats write the selected level as a whole.

    The same selector appears for a segmentation [imported from a URL](../home/home-importfromurl.md#saving-an-overlay) as an overlay, with one difference: the levels listed are the *segmentation's* own, which start coarser than the image, so each is labelled with how much coarser than the image voxel it is. There is no full-resolution level to default to, which is why the level has to be chosen.

??? info "BigData models - format compatibility & memory use"

    **All** formats above can save a **BigData** model at the chosen pyramid level. They differ only in how much memory the write needs:

    | Format | BigData | Memory-optimized (streamed slice-by-slice) |
    |--------|:-------:|:------------------------------------------:|
    | MODEL (`*.model`) - *native* | ✅ | ✅ disk-backed matfile |
    | TIF | ✅ | ✅ |
    | HDF5 (`*.h5`) | ✅ | ✅ |
    | OME-Zarr v3 (`*.zarr3`) | ✅ | ✅ |
    | AM, MAT, MOD, MRC, NRRD, PNG, STL, mibCat | ✅ | ❌ selected level is gathered whole before writing |

    Use the <span class="widget widget-dropdown">Pyramid level</span> dropdown to bound memory - a coarse level is small. The **memory-optimized** formats never hold even one full level in memory, so prefer them when exporting the full-resolution level (`s0`) of a large model.

---

## Model tools Section

### Materials

![Model materials operations](images/menuModelMaterials.png){.on-glb align=left width="190"}

Operations for model materials, also available by right-clicking the [Segmentation table](../../panels/segm/index.md#segmentation-table).

[:fontawesome-brands-youtube:{.red-color} Materials menu demo](https://youtu.be/l1RkVkq59To)

The **Materials** dropdown contains:

- **Rename material**: Rename the selected material.
- **Add material**: Add a new material to the bottom of the list.
- **Insert material**: Insert a material at a specified position, shifting others down.
- **Swap materials**: Swap positions of two materials.
- **Reorder materials**: Reorder materials with a new sequence.
- **Import material**: Import selected materials (names, colours, and voxels) from a saved model file into the current model. You choose which materials to import; they are appended as new materials and their voxels overwrite the current ones where they overlap. For disk-backed [BigData](../../panels/datasets/index.md) models the source is matched to the closest pyramid level and resized to fit.
- **Export material**: Export the selected material to MATLAB or Imaris.
- **Save material to file**: Save the selected material to a file.
- **Object classes**: Name groups of objects of a model with more than 255 materials; see
  [Object classes](object-classes.md).
- **Remove materials**: Remove selected material(s) from the model.

<div class="clear-float"></div>

---

### List of annotations

![Annotations operations](images/menuModelsAnnotationsMenu.png){.on-glb align=left width="190"}

Operations for the *Annotations* layer.

[:fontawesome-brands-youtube:{.red-color} Demonstration](https://youtu.be/3lARjx9dPi0)

The **List of annotations** dropdown contains:

- **List of annotations**: opens the annotations window (see [Segmentation Tools](../../panels/segm/segm-annotations.md)).
- **Export to Imaris as Spots**: exports annotations as Spots in Imaris (export the dataset first).
- **Remove all annotations**: deletes all annotations in the model.

<div class="clear-float"></div>

---

### Instance editor

Corrects individual objects of an instance model by hand: splitting one object into two, merging
several into one, bridging a gap between two halves of the same object, and deleting false
detections. Objects are picked from a list, by clicking them in the image, or by drawing over them
in the Selection layer.

It is the proofreading step after **Stitch 2D instances to 3D**, which leaves errors that no
threshold can remove. Requires an instance model (16383, 65535 or 4294967295 materials), where every object
has its own index; on BigData datasets, a 16383 or 1073741823 model.

See [Instance editor](model-instance-editor.md) for details.

<div class="clear-float"></div>

---

### Render

![Render options](images/menuModelsRenderMenu.png){.on-glb align=left width="190"}

Renders segmented models using various methods. The **Render** dropdown contains:

<div class="clear-float"></div>

#### MIB rendering

![Rendering of mitochondria in Trypanosoma brucei](images/menuModelRendering-3d-viewer.png){.on-glb align=left width="300"}

Materials can be visualized in MIB with hardware-accelerated volume rendering (MIB 2.5+, MATLAB R2018b+). Datasets can be downsampled. Snapshots and animations are supported.<br>
See more: [MIB 3D Viewer](../home/home-mib3Dviewer.md)

[:fontawesome-brands-youtube:{.red-color} Introduction to updated 3D viewer](https://youtu.be/840o6zni3KE)<br>
[:fontawesome-brands-youtube:{.red-color} Original version of 3D viewer](https://youtu.be/4arfdOiZebk)

<div class="clear-float"></div>

---

#### MATLAB isosurface

![MATLAB Isosurface](images/menuModelRendering-isosurface.jpg){.on-glb align=left width="300"}

Uses MATLAB to generate and visualize isosurfaces with a modified [view3d](http://www.mathworks.com/matlabcentral/fileexchange/334-view3d-m) function by Torsten Vogel.

<div class="h4-like">Demonstrations</div>

- [:fontawesome-brands-youtube:{.red-color} Basic demo](https://youtu.be/svAFGBRfeoI)
- [:fontawesome-brands-youtube:{.red-color} Advanced demo](https://youtu.be/dMeoIZPaDS4?t=16m56s)

<div class="clear-float"></div>

<div class="h4-like">Controls</div>

- Double <mouse class="left"></mouse> to restore the original view.
- other controls available from a toolbar menu in the upper-right corner and via <mouse class="right"></mouse>

---

#### MATLAB volume viewer

![MATLAB Volume Viewer](images/menuModelsRendering-Matlabvolvewer.jpg){.on-glb align=left width="300"}

Renders the model using MATLAB's Volume Viewer (R2017b+). In R2019b+, materials can be displayed 
alongside the volume.

:warning: only for the MATLAB version of MIB

<div class="h4-like">Demonstrations</div>

- [:fontawesome-brands-youtube:{.red-color} Volume demo](https://www.youtube.com/watch?v=J70V33f7bas)
- [:fontawesome-brands-youtube:{.red-color} Materials with dataset](https://youtu.be/GM9V1IxNkTI)

<div class="clear-float"></div>

---

#### Fiji volume viewer

![Fiji Volume](images/menuModelsRendering-fiji.jpg){.on-glb align=left width="400"}

Uses [Fiji 3D Viewer](http://mib.helsinki.fi/tutorials/VisualizationOverview.html) for volume visualization.<br>
Requires Fiji installation (see [System Requirements](https://mib.helsinki.fi/downloads_systemreq.html#fiji)).

[:fontawesome-brands-youtube:{.red-color} Demonstration](https://youtu.be/DZ1Tj3Fh2HM)

<div class="clear-float"></div>

---

#### Imaris surface

![Imaris Surface](images/menuModelsRendering-imaris.jpg){.on-glb align=left width="300"}

Renders the model in Imaris. Requires Imaris and ImarisXT (see [System Requirements](https://mib.helsinki.fi/downloads_systemreq.html#imaris)).

<div class="h4-like">Demonstrations</div>

- [:fontawesome-brands-youtube:{.red-color} Without ImarisXT](https://youtu.be/MbK2JcTrZFw)
- [:fontawesome-brands-youtube:{.red-color} With ImarisXT](https://youtu.be/yODGYJUzTr0)

The rendered material is specified in the Materials list of the [Segmentation Panel](../../panels/segm/index.md).

<div class="clear-float"></div>

---

## Quantification Section

### Quantify

Gets quantification statistics for the selected material, usable to filter the model by object properties.

![Start quantification directly from the Segmentation table](images/menuModelStats-frompanel.png){.on-glb align=left width="230"}

Accessible also via `Segmentation Panel → Materials List → Right-click → Quantify material...`

<div class="clear-float"></div>

See [Mask and Model Quantification](../mask/mask-stats.md) for details.

---

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md)*
