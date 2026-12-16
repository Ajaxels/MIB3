# Alignment and Drift Correction

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Dataset](index.md)*

---

## Algorithm compatibility

The table below lists the available alignment algorithms and the dataset modes each supports:

- **Standard** - the dataset is loaded into memory (the default mode); all algorithms are available.
- **HDD** - image files are aligned directly on disk without loading into MIB (suitable for large image collections); enabled with the <label class="widget widget-checkbox">HDD mode</label> checkbox. See [Alignment details](#alignment-details).
- **BigData** - disk-backed pyramidal OME-Zarr v3 (whole-slide / gigapixel) datasets; a new aligned store is written to disk. See [BigData datasets](#bigdata-datasets).

| Algorithm | Standard | HDD | BigData |
|-----------|:--------:|:---:|:-------:|
| [Manual](#manual) | ✔ | ✘ | ✔ |
| [Drift correction](#drift-correction) | ✔ | ✔ | ✔ |
| [Automatic feature-based v2](#automatic-feature-based-v2) | ✔ | ✔ | ✔ |
| [Single landmark point](#single-landmark-point) | ✔ | ✘ | ✔ |
| [Landmarks, multi points](#landmarks-multi-points) | ✔ | ✘ | ✔ |
| [Template matching](#template-matching) | ✔ | ✘ | ✔ |
| [AMST: median-smoothed template](#amst-alignment-to-median-smoothed-template) | ✔ | ✘ | ✘ |
| [Color channels, manual](#color-channels-manual) | ✔ | ✘ | ✘ |

!!! note "BigData landmark modes"
    In **BigData** mode the landmark modes take their corresponding points from the **Annotation** layer, and the *Subarea → Selection / Mask* options are not used (choose *Full image* or *Manually specified*).

---

## Overview

![Alignment](images/menuDatasetAlignment.png){.on-glb align=left width="300"}

The Alignment and Drift Correction tool aligns the slices of the currently opened dataset, or its color channels to each other.

<div class="h3-like">Demos and tutorials</div>

- [:fontawesome-brands-youtube:{.red-color} How to do image alignment](https://youtu.be/-qwoO5z02aA)
- [:fontawesome-brands-youtube:{.red-color} Multi-point landmarks](https://youtu.be/rlXoyZcTpJs)
- [:fontawesome-brands-youtube:{.red-color} Automatic feature-based](https://youtu.be/-en5zD5Ou9s)
- [:fontawesome-brands-youtube:{.red-color} Automatic feature-based using HDD mode](https://youtu.be/tpe9GhpS2o8)
- [:fontawesome-brands-youtube:{.red-color} HDD mode](https://youtu.be/FtvWjDUMZ1I) (Drift correction and Automatic feature-based only)

---

<div class="clear-float"></div>

## Current dataset panel

![Current Dataset Panel](images/menuDatasetAlignTool_1.png){align=left}

<div class="clear-float"></div>

The *Current dataset panel* displays details of the currently opened dataset, such as its filename, dimensions, and pixel size.

---

## Alignment algorithms

![Align Panel](images/menuDatasetAlignTool_2.png){align=left}

Select the alignment algorithm from the <span class="widget widget-dropdown">Algorithm</span> dropdown.

<div class="clear-float"></div>

### Manual

Align the slices by hand in the image view, one pair of slices at a time: the next slice is moved over the current one until the two match.
All slices after the moved slice follow it, so the rest of the stack stays aligned with it.

1. Show the slice to start from in the XY orientation and press <span class="widget widget-button">Continue</span>.
   The image view shows the current slice in green and the next slice in magenta on top of it; where the two match the image turns grey.
2. Move the magenta slice with the mouse (see below).
3. Press ++enter++ to accept the pair and go on to the next one.
4. Press <span class="widget widget-button">Continue</span> again to apply the alignment to the dataset. Until then the dataset is not changed, and you can browse back to any pair with the slice keys to correct it.

After the alignment is applied, ++ctrl+z++ restores the dataset as it was before.

!!! note "BigData datasets"
    The aligned dataset is written to a new store, given in <span class="widget widget-edit">Output store</span> of the [BigData panel](#bigdata-datasets), and the original store is not changed. ++ctrl+z++ cannot undo this alignment.
    Before writing, MIB shows how large the new store will be; writing a large dataset takes a long time.

    ++shift++ + <mouse class="left"></mouse> compares the slices at the detail shown on screen, so the yellow box keeps its size at any zoom.
    When the view is zoomed out, the match is only as precise as the pixels on screen: zoom in and ++shift++ + <mouse class="left"></mouse> again to finish.

??? example "Scheme of the manual alignment"
    <div class="flow-scheme">
    <svg viewBox="-30 0 790 644" role="img" aria-label="Scheme of the manual alignment: start, align each pair with translation, rigid, similarity or affine moves, accept, apply">
    <defs><marker id="flow-scheme-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M0,0 L10,5 L0,10 z" class="arrowhead"/></marker></defs>
    <rect class="box" x="170" y="10" width="420" height="44" rx="6"/>
    <text x="380" y="28">1. Algorithm: Manual, choose TransformationType,</text>
    <text x="380" y="45">show the first slice of the pair in XY</text>
    <path class="line" d="M380,54 V78" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="box" x="170" y="80" width="420" height="44" rx="6"/>
    <text x="380" y="98">2. Continue: the current slice (green) and the</text>
    <text x="380" y="115">next slice (magenta) are shown together</text>
    <path class="line dashed" d="M590,102 H608"/>
    <rect class="box dashed" x="610" y="80" width="140" height="44" rx="6"/>
    <text x="680" y="98">Cancel: stop,</text>
    <text x="680" y="115">dataset unchanged</text>
    <path class="line" d="M380,124 V140 M130,140 H630"/>
    <path class="line" d="M130,140 V158" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M380,140 V158" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M630,140 V158" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="hdr" x="20" y="160" width="220" height="28" rx="6"/>
    <text class="hdr-text" x="130" y="179">translation</text>
    <rect class="hdr" x="270" y="160" width="220" height="28" rx="6"/>
    <text class="hdr-text" x="380" y="179">rigid / similarity</text>
    <rect class="hdr" x="520" y="160" width="220" height="28" rx="6"/>
    <text class="hdr-text" x="630" y="179">affine</text>
    <path class="line" d="M130,188 V202" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M380,188 V202" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M630,188 V202" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="box" x="20" y="204" width="220" height="44" rx="6"/>
    <text x="130" y="222">Drag LMB: shift</text>
    <text x="130" y="239">Shift+LMB: snap to the match</text>
    <rect class="box" x="270" y="204" width="220" height="44" rx="6"/>
    <text x="380" y="222">Drag LMB: shift</text>
    <text x="380" y="239">Shift+LMB: snap to the match</text>
    <rect class="box" x="520" y="204" width="220" height="44" rx="6"/>
    <text x="630" y="222">Drag LMB: shift</text>
    <text x="630" y="239">Shift+LMB: snap to the match</text>
    <path class="line" d="M130,248 V262" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M380,248 V262" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M630,248 V262" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="pill" x="20" y="264" width="220" height="28" rx="14"/>
    <text x="130" y="283">Enter: accept the pair</text>
    <rect class="pill" x="270" y="264" width="220" height="28" rx="14"/>
    <text x="380" y="283">RMB click: anchor 1</text>
    <rect class="pill" x="520" y="264" width="220" height="28" rx="14"/>
    <text x="630" y="283">RMB click: anchor 1</text>
    <path class="line" d="M380,292 V306" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M630,292 V306" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="box" x="270" y="308" width="220" height="44" rx="6"/>
    <text x="380" y="326">Drag / Shift+LMB: rotate about</text>
    <text x="380" y="343">anchor 1 (similarity: + scale)</text>
    <rect class="box" x="520" y="308" width="220" height="44" rx="6"/>
    <text x="630" y="326">Drag / Shift+LMB: rotate and</text>
    <text x="630" y="343">scale about anchor 1</text>
    <path class="line" d="M380,352 V366" marker-end="url(#flow-scheme-arrow)"/>
    <path class="line" d="M630,352 V366" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="pill" x="270" y="368" width="220" height="28" rx="14"/>
    <text x="380" y="387">RMB click: anchor 2, accept</text>
    <rect class="pill" x="520" y="368" width="220" height="28" rx="14"/>
    <text x="630" y="387">RMB click: anchor 2</text>
    <path class="line" d="M630,396 V410" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="box" x="520" y="412" width="220" height="44" rx="6"/>
    <text x="630" y="430">Drag / Shift+LMB: shear with</text>
    <text x="630" y="447">anchors 1 and 2 fixed</text>
    <path class="line" d="M630,456 V470" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="pill" x="520" y="472" width="220" height="28" rx="14"/>
    <text x="630" y="491">RMB click: anchor 3, accept</text>
    <path class="line" d="M130,292 V508 M380,396 V508 M630,500 V508 M130,508 H630"/>
    <path class="line" d="M380,508 V518" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="box" x="170" y="520" width="420" height="44" rx="6"/>
    <text x="380" y="538">3. Pair accepted: the view moves to the next pair</text>
    <text x="380" y="555">(Enter accepts the pair at any step)</text>
    <path class="line" d="M170,542 H0 V102 H168" marker-end="url(#flow-scheme-arrow)"/>
    <text class="note" transform="translate(-6,330) rotate(-90)">next pair</text>
    <path class="line" d="M380,564 V588" marker-end="url(#flow-scheme-arrow)"/>
    <rect class="box" x="170" y="590" width="420" height="44" rx="6"/>
    <text x="380" y="608">4. Continue (Apply): all pairs are applied, later</text>
    <text x="380" y="625">slices follow. Ctrl+Z restores the dataset</text>
    </svg>
    </div>

Choose how the slice moves in <span class="widget widget-dropdown">TransformationType</span>:

- **translation** - drag with <mouse class="left"></mouse> to shift the next slice.
  ++shift++ + <mouse class="left"></mouse> on a distinctive spot finds the exact match around that spot automatically; a yellow box shows the area that is compared.
  Hold ++shift++ and turn the mouse wheel to make the box larger or smaller.
  If no reliable match is found, nothing moves; drag the slice closer by hand and try again.
- **rigid** - shift and rotate; **similarity** - shift, rotate and scale; **affine** - shift, rotate, scale and shear (the slice may also be stretched more in one direction than in the other):
    1. Drag with <mouse class="left"></mouse> until one structure matches, then click <mouse class="right"></mouse> on it to pin it (first anchor).
    2. Drag with <mouse class="left"></mouse> on a second structure: the slice now turns around the first anchor (**rigid**), or turns and changes size (**similarity**, **affine**). When the second structure matches, click <mouse class="right"></mouse> on it. In **rigid** and **similarity** this finishes the pair and goes on to the next one.
    3. **affine** only: drag with <mouse class="left"></mouse> on a third structure until it matches; both anchors stay in place. Click <mouse class="right"></mouse> to finish the pair and go on to the next one.

    Each step can take as many drags as needed. A drag with <mouse class="right"></mouse> pans the view as usual.

    ??? tip "Local correlation (++shift++ + <mouse class="left"></mouse>) also works after placing anchors"
        ++shift++ + <mouse class="left"></mouse> runs a local correlation: it compares the area in the yellow box around the cursor on both slices, finds the exact match of the structure under the cursor and moves the next slice there.
        It can replace the drag in each of the steps above, not only in step 1. In step 1 it shifts the slice; in step 2 it turns the slice around the first anchor (and changes its size in **similarity** and **affine**); in step 3 it stretches the slice with both anchors kept in place.
        Turn or stretch the slice roughly by hand, then ++shift++ + <mouse class="left"></mouse> on the structure you want to match.

        Do not ++shift++ + <mouse class="left"></mouse> right next to an anchor: there is nothing to turn around, and nothing changes.

        In **rigid**, the structure is turned towards its match but keeps its distance to the first anchor.

Other keys while aligning:

| Key | Action |
|-----|--------|
| ++space++ | hide or show the next slice, to compare the two |
| ++escape++ | cancel the drag in progress, or remove the last anchor |
| ++ctrl++ + click on an anchor | remove this anchor |
| ++ctrl+z++ | undo the last change |
| ++r++ | restart alignment of the visible slice |

To correct a pair accepted earlier, browse back to it with the slice keys: its anchors are shown again. ++ctrl++ + click an anchor to remove it, adjust the slice, and place the anchor again.

To make the slices easier to compare, press <span class="widget widget-button">Display</span> in the [View Settings panel](../../panels/selection_imview/viewsettings.md) and change the contrast. This contrast is used only while aligning; when the alignment ends, the image is shown with the contrast it had before.

While aligning, the <span class="widget widget-button">Close</span> button reads <span class="widget widget-button">Cancel</span>: it ends the manual alignment without changing the dataset, as do selecting another algorithm and closing the window.

With **Manual** selected, the <span class="widget widget-button">Preview</span> button of the feature-based modes becomes a settings button :octicons-gear-16:. It sets the size of the area compared by ++shift++ + <mouse class="left"></mouse>, how far the match is searched (the largest shift one click can make; `0` = half of the area size), the correlation threshold and the overlay colours (green/magenta or grey).
If ++shift++ + <mouse class="left"></mouse> reports an *ambiguous match* on a spot that clearly matches, lower the **correlation threshold** (for example to `0.01`), or set it to `0` to switch the check off. The threshold is how much better the best match must be than any other position. If a click then snaps the slice to a wrong position, press ++ctrl+z++.
MIB remembers these settings until it is closed.

### Drift correction

Translation correction; recommended for small shifts or comparably sized images.
Also implemented for image files without loading into MIB (see *HDD mode*).

### Automatic feature-based v2

Automatic alignment based on features (blobs, regions, or corners) detected on
consecutive slices. The features are registered to find a suitable transformation and the images are aligned accordingly.

<div class="h3-like">Demonstration</div>

* [:fontawesome-brands-youtube:{.red-color} Standard mode](https://youtu.be/-en5zD5Ou9s)
* [:fontawesome-brands-youtube:{.red-color} HDD mode](https://youtu.be/tpe9GhpS2o8)

**Transformations** (based on [estgeotform2d](https://se.mathworks.com/help/releases/R2024b/vision/ref/estgeotform2d.html)):

- *translation*: 2-D translation
- *rigid*: nonreflective rigid (translation + rotation)
- *similarity*: nonreflective similarity (translation + rotation + scaling)
- *affine*: general affine<br>
  ([see more about various transformation types](https://se.mathworks.com/help/releases/R2024b/images/matrix-representation-of-geometric-transformations.html))

Results can be cropped (<span class="widget widget-dropdown">Mode: cropped</span>) to the first image's size/position or extended (<span class="widget widget-dropdown">Mode: extended</span>).

Use <span class="widget widget-button">Preview</span> to check and modify detection of points.<br>
See [matchFeatures](https://se.mathworks.com/help/vision/ref/matchfeatures.html) for details.
Also implemented for HDD mode.<br>

**Feature detectors ([see more on different point feature types](https://se.mathworks.com/help/vision/ug/point-feature-types.html))**:

* **Blobs: Speeded-Up Robust Features ([SURF](https://se.mathworks.com/help/vision/ref/detectsurffeatures.html))**: robust, fast, less effective for highly detailed targets (e.g., electrical boards)
* **Blobs: Detect scale invariant feature transform ([SIFT](https://se.mathworks.com/help/vision/ref/detectsiftfeatures.html))**: scale-invariant feature transform
* **Regions: Maximally Stable Extremal Regions ([MSER](https://se.mathworks.com/help/vision/ref/detectmserfeatures.html))**: Maximally stable extremal regions algorithm
* **Corners: [Harris-Stephens](https://se.mathworks.com/help/vision/ref/detectharrisfeatures.html)**: more efficient than the minimum eigenvalue algorithm
* **Corners: Binary Robust Invariant Scalable Keypoints ([BRISK](https://se.mathworks.com/help/vision/ref/detectbriskfeatures.html))**: similar to ORB, slightly more CPU-intensive
* **Corners: Features from Accelerated Segment Test ([FAST](https://se.mathworks.com/help/vision/ref/detectfastfeatures.html))**: fast, extracts many keypoints, not rotation-invariant
* **Corners: [Minimum Eigenvalue](https://se.mathworks.com/help/vision/ref/detectmineigenfeatures.html)**: uses minimum eigenvalue metric to determine corner locations
* **Oriented FAST and rotated BRIEF ([ORB](https://se.mathworks.com/help/vision/ref/detectorbfeatures.html))**: rotation-invariant, best for general use, comparable to SURF

### Single landmark point

Manual mode; mark corresponding areas on consecutive slices using the Brush tool (spot) or Annotations tool.
Images are translated to align marked areas.

### Landmarks, multi points

Align based on multiple marked points using the Selection layer or Annotations (*recommended*).
Corresponding points must have the same name.<br>
[Transformation types](https://se.mathworks.com/help/images/matrix-representation-of-geometric-transformations.html):<br>
![Landmark Modes](images/menuDatasetAlignToolLandmarkModes.jpg){.on-glb align=left}

<div class="clear-float"></div>

### Template matching

Translation correction; best for aligning two stacks when the second stack is smaller than the main stack.
Not recommended for the currently opened stack.

### AMST: Alignment to Median Smoothed Template

Compensates for slight local deformations in 3D electron microscopy datasets.<br>
Pre-align with Drift correction, then register against a median-smoothed Z copy.<br>
Based on [Hennies et al., 2020](https://www.nature.com/articles/s41598-020-58736-7).

[:fontawesome-brands-youtube:{.red-color} Demo](https://youtu.be/MNt_Yzt4pw0)

- <span class="widget widget-edit">Median size</span>: number of Z-sections for smoothing.
- <span class="widget widget-button">Settings</span>: configure parameters (see [imregtform](https://se.mathworks.com/help/images/ref/imregtform.html)).

### Color channels, manual

Align the color channels to each other by hand, for example to correct the shift between channels recorded with different cameras or filters.
Each channel gets one correction, which is applied to all of its slices and time points.

1. In <span class="widget widget-dropdown">Reference</span>, select the channel that the other channels should match, and press <span class="widget widget-button">Continue</span>.
   The image view shows the selected channel in green and the next channel in magenta on top of it.
2. Move the magenta channel with the mouse, the same way as the slices in [Manual](#manual): drag with <mouse class="left"></mouse>, ++shift++ + <mouse class="left"></mouse> for local correlation, and <mouse class="right"></mouse> for anchors in **rigid**, **similarity** and **affine**.
3. Press ++enter++ to go on to the next channel. After the last channel, ++enter++ returns to the first one, so you can correct any channel again.
4. Press <span class="widget widget-button">Continue</span> again to apply the alignment.

While aligning, browse the slices with the slice keys to check that the channels match through the whole stack.

Only the channels you moved are changed: the selected channel, the model, the mask and the annotations stay as they are. After the alignment is applied, ++ctrl+z++ restores the channels.

??? example "Color Channel alignment example"
    ![Color Channel alignment](images/menuDatasetAlignTool-colorchannels.jpg){.on-glb align=left}

<div class="clear-float"></div>

---

## Alignment details

![Alignment tool settings](images/menuDatasetAlignTool-settings.png){align=left}

<div class="clear-float"></div>

- <label class="widget widget-checkbox">HDD mode</label>: align files specified in
  `Options → HDD Mode (Image directories and formats)`
  without loading into MIB. Suitable for large image collections.<br>
  Only for "Drift correction" (*same size required*) and "Automatic feature-based v2" algorithms.

<div class="h3-like">Demonstrations:</div>

- [:fontawesome-brands-youtube:{.red-color} Drift correction](https://youtu.be/FtvWjDUMZ1I)
- [:fontawesome-brands-youtube:{.red-color} Feature-based](https://youtu.be/tpe9GhpS2o8)

<span class="widget widget-dropdown">Correlate with</span>: reference slice options

  - **Previous slice**: align each slice to the previous one.
  - **First slice**: align all to the first Z-slice; good for drift correction with minimal dataset changes.
  - **Relative to**: align each slice to an earlier slice, defined by <span class="widget widget-edit">Step</span>.

<span class="widget widget-dropdown">Color channel</span>: select the color channel for alignment. In [Color channels, manual](#color-channels-manual) it is called <span class="widget widget-dropdown">Reference</span> and selects the channel that the other channels are aligned to.

<label class="widget widget-checkbox">Use intensity gradient</label>: use intensity gradients instead of raw images for better alignment.

<label class="widget widget-checkbox">use parallel computing</label>: use several processor cores to speed up *Automatic feature-based v2* and *AMST*. Not available for BigData datasets. If no parallel pool is running, MIB starts one first, which takes a few seconds. Set the number of workers in *Home ribbon -> Preferences -> Parallel workers*.

<span class="widget widget-dropdown">Background</span>: define background after alignment:

  - **White**: all background pixels white.
  - **Black**: all background pixels black.
  - **Mean**: average value of original dataset pixels.
  - **Custom**: specify a custom intensity.

---

## Options panel

![Options Panel](images/menuDatasetAlignTool_3.png){align=left}

<div class="clear-float"></div>

<span class="widget widget-dropdown">Subarea</span>: defines the image area used to calculate alignment shifts:

- **Full image**: use the entire image (default).
- **Manually specified**: restrict to a sub-region defined by <span class="widget widget-edit">minX</span>, <span class="widget widget-edit">minY</span>, <span class="widget widget-edit">maxX</span>, <span class="widget widget-edit">maxY</span>, or <span class="widget widget-button">Get from Selection</span>.
- **Selection**: calculate from selected areas only. Use the Brush tool to mark distinct areas on the first and last slices, then interpolate with ++i++ or `Ribbon → Selection → Interpolate as Shape`.
- **Mask**: calculate from masked areas only.

With *Automatic feature-based v2*, features are searched only inside the chosen area, but the whole image is transformed. <span class="widget widget-button">Preview</span> shows the points found inside the same area. When *Subarea* is **Selection** or **Mask**, a slice without selected or masked pixels is not moved relative to the previous slice. In *HDD Mode*, use *Full image* or *Manually specified*.

<label class="widget widget-checkbox">Save/Load shifts to file</label>: save/load translation shifts to disk.

**HDD Mode (image directories and formats) panel**: used when *HDD Mode* is enabled

  - <span class="widget widget-dropdown">Extension</span>: file extension to align.
  - <label class="widget widget-checkbox">Bio</label>: enable Bio-Formats reader for microscope formats.
  - <span class="widget widget-edit">Index</span>: series index to load from a container \[Bio-Formats only\].
  - <span class="widget widget-button">...</span>: select directory with images.
  - **Output subfolder and extension**: specify output subfolder (relative to input) and file format.

---

## BigData datasets

When the current dataset is a **BigData** store (a disk-backed pyramidal OME-Zarr v3, opened for whole-slide / gigapixel data), alignment works differently because the source pyramid is read-only and its canvas is fixed:

- Alignment **writes a new aligned `.zarr3` store** to disk (plus a sibling `Labels_<name>.zarr3` when a model exists) and switches the current buffer to it. **The original store is left untouched and acts as the backup** - there is no in-place undo for BigData alignment.
- Transforms are computed at the chosen level and scaled to full resolution; the aligned image is then streamed slice-by-slice, so memory use stays low even for very large slides.
- The **image, model, mask, selection and annotations are all aligned together** and stay registered at every zoom level.

<div class="h3-like">BigData panel</div>

![Image title](images/menuDatasetAlignTool_bigdataPanel.png){align=left}

<div class="clear-float"></div>

A dedicated **BigData panel** replaces the *HDD Mode* panel:

- <span class="widget widget-dropdown">Analysis level</span>: the pyramid level used to *compute* the shifts/transforms. Coarser levels are much faster but quantise the result; `<auto>` picks the level nearest ~3000 px wide. Choose s0 (full resolution) for the most precise shifts.
- <span class="widget widget-edit">Output store</span>: path of the new aligned `.zarr3` (prefilled as `<name>_aligned.zarr3`); use <span class="widget widget-button">...</span> to change it.

!!! note "Supported in BigData"

    - Drift correction
    - Template matching
    - Automatic feature-based v2
    - Landmark modes (Single landmark point, Landmarks, multi points). For landmark modes the corresponding points are taken from the **Annotation** layer. 
    - Manual. The <span class="widget widget-dropdown">Analysis level</span> is not used: the slices are shown and compared at the level that matches the zoom.

    **Not supported**:

    - *AMST*
    - *Color channels, manual*
    - the *Subarea → Selection / Mask* options are not used (choose *Full image* or *Manually specified*).

!!! tip "Precision vs. speed"
    Analysis at a coarse level quantises shifts to roughly that level's pixel size. If sub-pixel accuracy matters, pick a finer *Analysis level* (at the cost of speed).

---

## References and Acknowledgements

The alignment algorithm is based on:

- JC Russ, *The image processing handbook*, CRC Press, Boca Raton, FL, 1994.
- JD Sugar, AW Cummings, BW Jacobs, DB Robinson, *A Free MATLAB Script For Spatial Drift Correction*, Microscopy Today, Volume 22, Number 5, 2014. [Link](https://se.mathworks.com/matlabcentral/fileexchange/45453-drifty-shifty-deluxe-m)

---

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Dataset](index.md)*
