# Stitching

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Dataset](index.md)*

---

## Overview

![Stitching dialog](images/stitchingDialog.png){.on-glb align=right width="340"}

The Stitching tool joins image tiles - 2D images or 3D stacks - into one large mosaic.

It starts from a **rough idea of where each tile goes**, taken from one of:

- a regular grid (rows and columns);
- a position file (TrakEM2, Fibics Atlas, SerialEM, Thermo Fisher Maps);
- the tile file names;
- the stage coordinates stored in the image files.

MIB then measures how neighbouring tiles really overlap, calculates the best position for every
tile, and joins the tiles into a new dataset.

Tiles that are Z-stacks are positioned in X, Y and Z in one calculation, rather than stitched slice
by slice and aligned afterwards.

Small mosaics are built in memory. Larger ones can be written to an OME-Zarr file and opened as a
BigData dataset, or saved as ordinary TIF, PNG or Amira files.

<div class="clear-float"></div>

!!! info "Words used on this page"
    - **Tile** - one image, or one Z-stack, of the mosaic.
    - **Overlap** - the band of the specimen that two neighbouring tiles both show.
    - **Seam** - the overlap of one pair of neighbouring tiles. MIB measures every seam separately.
    - **Rough position** (also *nominal position*) - where a tile is expected to be, from the grid,
      the position file or the stage. It is usually off by a few to a few hundred pixels.
    - **Solved position** - where *Optimize positions* puts the tile. The mosaic is built from
      these positions.
    - **Match score** - a number from 0 to 1 saying how well the two tiles of a seam agree.

---

## The window at a glance

The window is arranged top to bottom in the order you work through it:

| Area | Contains |
|------|----------|
| **Header** | <span class="widget widget-dropdown">Layout source</span> - *how the tiles are arranged*. It decides which settings below are available, so it comes first. The italic line under it explains the selected source. |
| **Settings tabs** | <span class="widget widget-tab">Input tiles</span> (*which files*), <span class="widget widget-tab">Tile settings</span> (*how they are arranged*), <span class="widget widget-tab">Registration</span> (*how they are matched*). |
| **Output panel** | The layout preview on the left; output, blending and project settings on the right; under them, the status line and the coloured alignment-quality chip. |
| **Action strip** | Help, <span class="widget widget-button">Inspect and fix...</span>, <label class="widget widget-checkbox">Autocrop</label>, <span class="widget widget-button">Stitch</span>, <span class="widget widget-button">Close</span>. |

---

## The stitching pipeline

Stitching takes five steps. On a familiar acquisition, set up the first two and press
<span class="widget widget-button">Stitch</span>: it runs all remaining steps by itself. On a new kind
of acquisition, run the steps one at a time and check each result before going on.

1. **Choose the layout source** *(header)* - say how the tiles are arranged: a regular
   <span class="widget widget-dropdown">Grid</span>, a
   <span class="widget widget-dropdown">Position file</span>, a
   <span class="widget widget-dropdown">Filename pattern</span>, or
   <span class="widget widget-dropdown">Bio-Formats metadata</span>.
   → [Layout source](#layout-source)

2. **Pick the tiles and preview them** - select the files on the
   <span class="widget widget-tab">Input tiles</span> tab, adjust the arrangement on the
   <span class="widget widget-tab">Tile settings</span> tab, and press
   <span class="widget widget-button">Preview layout</span>. The preview draws every tile as a
   numbered rectangle at its rough position. Check the grid size, tile order and overlap here,
   **before** any long calculation. To move a tile by hand, tick
   <label class="widget widget-checkbox">Edit layout</label> and drag it.
   → [Input tiles tab](#input-tiles-tab), [Tile settings tab](#tile-settings-tab)

3. **Measure overlaps** *(Registration tab)* - for every pair of neighbouring tiles, MIB finds how
   their overlap really lines up, and gives each seam a match score.
   → [Measure overlaps](#measure-overlaps)

4. **Optimize positions** *(Registration tab)* - MIB calculates one position for every tile from
   all the seam measurements together. The preview then shows the tiles at these positions, and the
   alignment chip rates the result.
   → [Optimize positions](#optimize-positions), [Alignment quality](#alignment-quality)

5. **Stitch** *(action strip)* - MIB copies the tile pixels to their positions, combines the
   overlaps, and opens the mosaic as a new dataset or writes it to disk.
   → [Output panel](#output-panel)

!!! tip "Some steps can be skipped"
    A [Fibics Atlas mosaic](#fibics-atlas-mosaics), a [SerialEM montage](#serialem-montages) or a
    [Thermo Fisher Maps project](#thermo-fisher-maps-projects) can bring its own seam measurements,
    so step 3 is not needed. When they also bring their final positions, step 4 is not needed
    either. A [project file](#project-files) restores everything.

---

## Alignment quality

![Alignment quality](images/stitching_alignment_quality.png){.off-glb align=right}

After *Optimize positions*, the coloured chip under the preview rates the mosaic: **Excellent**
(green), **Good**, **Fair** or **Poor** (red). Its tooltip shows the details. The rating combines
two separate checks:

1. **Solver error** - how much the seam measurements still disagree with each other once the tiles
   are at their solved positions, in pixels. `0 px` means every measurement fits exactly.
2. **Pixel check of the seams** - MIB looks at the overlap pixels again at every solved seam and
   scores how well the two tiles match there. The
   [Stitching Inspector](dataset-stitch-inspector.md) ranks the seams by the same score. If the
   worst seam matches poorly, the chip turns orange (**Check seams**) or red (**Seams disagree**),
   even when the solver error looks perfect.

??? info "Why the solver error alone is not enough"
    The solver error can only show a problem where the seams form a **loop**. In a 2×2 mosaic you
    can walk from tile 1 → 2 → 4 → 3 → 1: these four measurements have to add up, so one wrong
    measurement shows as disagreement.

    A **single row or column** of tiles has no loop. Every tile is held by one seam only, so every
    measurement fits exactly and the solver error reads about 0 px however wrong the measurements
    are. Judge such a mosaic by the pixel check.

    A red chip with a small solver error usually means a wrong tile order or grid orientation, or a
    measurement that locked onto the wrong place.

Two more ratings you may see:

- **Alignment incomplete** (orange) - at least one tile has no accepted seam, so no check covers
  it and it simply stays at its rough position. Check the rows and columns, or fix the seams of that
  tile in the [Stitching Inspector](dataset-stitch-inspector.md).
- **Check Z alignment** (orange) - for Z-stack tiles, the seams between Z layers match better at a
  different Z offset. The inspector names that offset (for example *pixels prefer dz+2*).

While the [Stitching Inspector](dataset-stitch-inspector.md) is open, the chip follows your changes
there.

??? tip "Seams edited: you do not have to press Re-solve"
    If you fix a seam in the [Stitching Inspector](dataset-stitch-inspector.md) with *Auto re-solve*
    switched off, the chip reads **Seams edited / Rating stale until re-solved / Re-solve now, or
    just Stitch**.

    This means **the tiles have not moved yet**. Your fix is stored, but the rating still describes
    the mosaic from before the fix.

    Both ways forward are safe:

    - press <span class="widget widget-button">Re-solve</span> to apply the fix now and see the new
      rating - useful while you work through several seams;
    - or press <span class="widget widget-button">Stitch</span>, which always applies the fix before
      it builds the mosaic.

    Closing the Stitching Inspector does not cancel the fix. The chip keeps the warning until the fix
    is applied.

??? note "Cancelling the pixel check"
    On a large mosaic the pixel check is the slowest part of *Optimize positions*, so its progress
    window has a <span class="widget widget-button">Cancel</span> button.

    - Cancelling keeps the solved positions; only the check is skipped.
    - The chip then reads **Seam match: not checked** and is based on the solver error alone.
    - To get the check back, press <span class="widget widget-button">Optimize positions</span>
      again or open the Stitching Inspector.

    The check runs once for each set of positions. It runs again only when tiles move, when seams
    change, or when <span class="widget widget-dropdown">Intensity correction</span> changes.

---

## When automatic stitching fails: Inspect & fix

Automatic stitching can fail without warning. On a specimen with a repeating pattern, a seam can be
measured one pattern period off. Such a seam fits the other measurements perfectly, so the rating
stays green while a tile sits a whole period out of place.

<span class="widget widget-button">Inspect and fix...</span> opens the **Stitching Inspector**. It
shows the seams worst first, and lets you correct a bad one by clicking a landmark, dragging the
tile, or matching two points. The button becomes available once the seams are measured; if the
positions are not calculated yet, it runs *Optimize positions* first. The Stitching window and the
inspector can be used side by side.

[**→ Stitching Inspector: reviewing and fixing seams**](dataset-stitch-inspector.md)

---

## Layout source

![Layout source](images/stitching_layout.png){.off-glb align=right}

The <span class="widget widget-dropdown">Layout source</span> dropdown says **how the tiles are
arranged**. Changing it switches on the settings that apply on the *Tile settings* tab, rebuilds the
layout and updates the italic line underneath.

<div class="clear-float"></div>

=== "Grid"

    The tiles form a regular grid. Set the rows, columns, acquisition order and overlap on the
    [*Tile settings* tab](#tile-settings-tab).

    The tiles are put into the grid in the order of their **file names**, sorted the way a person
    would (`tile_2` before `tile_10`), so the file names only have to sort correctly.

=== "Position file"

    **A file that says where every tile goes.** Four kinds are recognised, by their file extension:

    - a **TrakEM2 position file** - one line per tile, `filename X Y` or `filename X Y Z` - see
      [TrakEM2 position files](#trakem2-position-files);
    - a **Fibics Atlas mosaic** (`MosaicInfo_<name>.ve-mif`) - see
      [Fibics Atlas mosaics](#fibics-atlas-mosaics);
    - a **SerialEM montage** (`<name>.mrc.mdoc`) - see [SerialEM montages](#serialem-montages);
    - a **Thermo Fisher Maps project** (`MapsProject.xml`) - see
      [Thermo Fisher Maps projects](#thermo-fisher-maps-projects).

    The last three can bring their own finished stitch with them.

=== "Filename pattern"

    The position of each tile is read from its file name (or, for tiles that are folders, from the
    **folder** name): the number after `X` is the column and the number after `Y` is the row. For
    example, `tile_X02-Y03.tif` is column 2, row 3. When the tiles form several Z layers, add the
    layer number after `Z`: `tile_Z01-X02-Y03.tif`.

    Set the overlap on the [*Tile settings* tab](#tile-settings-tab), or tick
    <label class="widget widget-checkbox">Estimate overlap</label>.

    ??? note "How to name the tiles"
        - The letters may be upper or lower case, in any order:
          `tile_X02-Y03`, `tile_y03_x02` and `tile_x2_y3` all describe the same tile.
        - Number the tiles from 1: the first tile is `X01-Y01`.
        - Every name must have both `X` and `Y`. Tiles named another way (`tile_r1c1`,
          `tile_r1c2`, …) need the **Grid** source instead.
        - Add `Z` either to all names or to none.

=== "Bio-Formats metadata"

    The tile positions are read from the **stage coordinates stored in the image files** (the OME
    `Plane PositionX/Y/Z` fields), so nothing has to be arranged by hand.

    Point it at one file with several series (each series is a tile) or at several single-tile
    files. The stage coordinates are in **micrometres** and are converted to pixels with the pixel
    size stored in the files. Tiles at different stage Z positions are placed on separate layers.

### TrakEM2 position files

This is the plain-text format of
[TrakEM2](https://syn.mrc-lmb.cam.ac.uk/acardona/INI-2008-2011/trakem2_manual.html)'s *Import images
as listed in a text file*, so the same file works in TrakEM2 and in MIB. It has **one line per
tile**, `filename X Y Z`, separated by spaces, tabs or commas:

```text
Image1.tif 0 0 30
Image2.tif 2048 0 30
Image3.tif 4096 0 30
```

`Z` says which layer the tile belongs to. MIB also accepts lines **without Z** (`filename X Y`, all
tiles on one layer) and **comment lines** that start with `#` or `%`.

!!! warning "The coordinates are in pixels, not micrometres"
    The file says where each tile sits **in the mosaic image**. Above, `Image2.tif` starts 2048
    pixels to the right of `Image1.tif`, so its X is `2048`, whatever distance the stage travelled.

| Column | Unit | Meaning |
|--------|------|---------|
| `X` | **pixels** | position of the tile's **top-left corner**, counted to the **right** |
| `Y` | **pixels** | position of the top-left corner, counted **downward** (as image rows, not as a plot axis) |
| `Z` *(optional)* | **slices** | the slice the tile starts at - a whole number of slices, **not** a depth in µm |

Coordinates start at 0 (the top-left tile is at `0 0`) and may have decimals (`130.5`).

??? tip "If your coordinates are in micrometres"
    Divide them by the pixel size before writing the file (`X_px = X_µm / pixelSizeX_µm`). Or skip
    the file and use the **Bio-Formats metadata** source, which reads the stage coordinates from the
    images and converts them for you.

    The positions only need to be **roughly** right: *Measure overlaps* and *Optimize positions*
    correct them. Errors of a few tens of pixels are normal. An overlap that is wrong for every tile
    (for example coordinates in the wrong unit) is not.

??? example "Three example files"
    **A 2×2 mosaic of 512×512 tiles with about 20 % overlap** (step = 512 × 0.8 ≈ 410 px):

    ```text
    # tile               X     Y
    tiles/tile_01.tif      0     0
    tiles/tile_02.tif    410     0
    tiles/tile_03.tif      0   410
    tiles/tile_04.tif    410   410
    ```

    **The same mosaic on two Z layers**, each 40 slices thick, overlapping by 8 slices. Each tile is
    a **folder** holding one Z-stack:

    ```text
    # tile folder          X     Y     Z
    stacks/tile_01_L1      0     0     0
    stacks/tile_02_L1    410     0     0
    stacks/tile_01_L2      0     0    32
    stacks/tile_02_L2    410     0    32
    ```

    **Comma-separated, with full paths and a file name containing spaces:**

    ```text
    D:\data\scan 1\tile A.tif, 0, 0
    D:\data\scan 1\tile B.tif, 410, 0
    ```

??? note "How the file is read"
    - [x] **One tile per line**, at least 3 columns. Shorter lines are skipped with a warning.
    - [x] The **separator is taken from the first tile line**: a comma if there is one, otherwise a
      tab, otherwise spaces. File names with spaces therefore need commas or tabs.
    - [x] Empty lines and lines starting with `#` or `%` are **comments**. The header lines in the
      examples above are only for the reader.
    - [x] A `filename` can be **relative** to the folder of the position file, or a full path.
    - [x] A `filename` can name **an image or a folder** holding that tile's Z-stack, so the two can
      be mixed. The <label class="widget widget-checkbox">Tiles are folders (Z-stacks)</label>
      checkbox is therefore not needed for this source.
    - [x] Each **different `Z` value becomes one layer**, in increasing order. Without the Z column
      all tiles are on one layer.
    - [x] The tiles can be listed in **any order**.

### Fibics Atlas mosaics

Mosaics acquired with **Fibics Atlas** (Zeiss SEM / FIB-SEM) need no position file of their own.
Point <span class="widget widget-button">Pick tiles</span> at the mosaic's
`MosaicInfo_<name>.ve-mif` file: the tile list, the grid and the stage positions are read from it.

The `.ve-mif` is the **only** Atlas file the file dialog offers. If Atlas has **already stitched**
the mosaic, its result is stored in two more files beside it. MIB finds them and asks how much of
that stitch to use:

![Atlas stitching](images/stitching_atlas_stitching.png){.on-glb align=right width="300"}

- <span class="widget widget-button">Nominal grid only</span> - ignore the Atlas stitch and start
  from the stage positions. MIB measures and calculates everything itself.
- <span class="widget widget-button">Atlas seam measurements</span> - take the seams Atlas measured
  and let MIB calculate the positions from them. **No seam is measured again.**
- <span class="widget widget-button">Atlas seams + solved positions</span> - also take the Atlas
  positions, so the mosaic is ready as it is: press
  <span class="widget widget-button">Stitch</span> and **nothing is recalculated**.

??? note "The three Atlas files, and what MIB does with each"
    Atlas writes up to three files with one base name. The first one always exists; the other two
    appear once the mosaic has been stitched in Atlas.

    | File | What Atlas stores in it | What MIB uses it for |
    |------|-------------------------|----------------------|
    | `MosaicInfo_<name>.ve-mif` | the acquisition: each tile's row and column, its **stage position in µm**, the tile size, the pixel size and the planned overlap | the **rough positions** |
    | `MosaicInfo_<name>.ve-tie` | the **seam measurements**: for each pair of overlapping tiles, the measured shift, a confidence, and whether a person placed it by hand | the seams, instead of *Measure overlaps* |
    | `MosaicInfo_<name>.ve-updates` | the **final position** of every tile | the solved positions, instead of *Optimize positions* |

    Two other files usually beside them are **not** used: `StageStitchedOverview_<name>.jpg` (a
    preview at the stage positions) and `ServerNotifications.log`.

    The tile paths inside these files point to the **acquisition computer** (`E:\...`). MIB
    therefore looks for each tile **by its file name in the folder of the `.ve-mif`**, so a mosaic
    folder works wherever it was copied to.

    One `.ve-mif` describes **one mosaic** (one section), stitched as a single layer.

??? tip "When to pick *Nominal grid only*"
    **Pick it when the Atlas stitch itself came out wrong.** Atlas builds its stitch on the stage
    coordinates, and under some imaging conditions these do not match where the tiles really
    overlap. Taking over that stitch would take over the problem. With *Nominal grid only*, MIB
    finds the overlaps in the images instead.

    The stage positions are only a starting point in every mode: they are often a few tens of
    pixels off.

!!! info "An imported stitch is checked"
    MIB does not take an imported stitch on trust. It looks at the overlap pixels at the Atlas
    positions and scores every seam, so the [alignment chip](#alignment-quality) rates the mosaic
    exactly as it rates one calculated by MIB.

    Seams that a person placed by hand in Atlas count as **user** seams: they weigh as much as your
    own fixes in the [Stitching Inspector](dataset-stitch-inspector.md), and they are kept when the
    seams are measured again.

### SerialEM montages

Montages acquired with **SerialEM** (transmission EM) need no position file either. A montage is
**two files**: an MRC stack in which every tile is a **slice**, and a text file `.mdoc` beside it
that says where these slices go. Point <span class="widget widget-button">Pick tiles</span> at the
**`.mdoc`** file; it names its image stack, which is then found automatically.

The `.mdoc` is the only SerialEM file the file dialog offers, because the stack alone does not say
where its slices go.

As for Atlas, when the montage has already been stitched, MIB asks how much of that stitch to use:
<span class="widget widget-button">Nominal grid only</span>,
<span class="widget widget-button">SerialEM seam measurements</span>, or
<span class="widget widget-button">SerialEM seams + solved positions</span>. An imported stitch is
checked the same way.

??? note "The tiles are slices, not files"
    Other layout sources expect one file (or folder) per tile. Here the whole montage is one `.mrc`
    file, and MIB reads each tile directly out of it. Nothing has to be unpacked first.

    Stacks stored as decimal numbers or as signed integers are converted to `uint16` with the range
    stored in the file, so all tiles get **one intensity scale**.

??? note "What MIB reads from the `.mdoc`"
    A montage `.mdoc` can store three stages of the same stitch, one block per slice. The last two
    appear once the montage has been stitched (in SerialEM or with IMOD's *blendmont*).

    | Entry | What SerialEM stores in it | What MIB uses it for |
    |-------|----------------------------|----------------------|
    | `PieceCoordinates` | the **planned position** of each tile, in pixels | the **rough positions** |
    | `XedgeDxy` / `YedgeDxy` | the **measured shift** of each seam | the seams, instead of *Measure overlaps* |
    | `AlignedPieceCoords` | the **final position** of each tile | the solved positions, instead of *Optimize positions* |

    The montage is turned upside down on the way in, because SerialEM counts Y upwards while image
    rows run downwards. The tiles come out oriented as in SerialEM's own stitched image.

    `AlignedPieceCoords` are whole pixels, so recalculating the positions from the imported seams can
    differ from them by up to half a pixel. That is rounding, not a disagreement.

    SerialEM writes the same file type for **tilt series**, which are not montages; MIB says so
    instead of trying to stitch them.

!!! tip "Uneven illumination is a separate problem"
    In TEM the beam makes each tile brighter on one side, which leaves visible steps at the seams
    **even when the tiles are aligned perfectly**. Aligning the tiles does not remove these steps -
    [Intensity correction](#intensity-correction) does.

### Thermo Fisher Maps projects

A project of the **Thermo Fisher Maps** software can hold many tile sets. Point
<span class="widget widget-button">Pick tiles</span> at the `MapsProject.xml` file and tick what to
stitch:

- **one tile set** becomes one mosaic, or one volume when its tiles were imaged at several planes;
- **several tile sets or a whole group** become a stack: each tile set is stitched on its own and
  becomes one section. Enter the **section thickness** in µm, because Maps does not store it
  reliably.

![MAPS import dialog](images/stitching_tf_maps.png){.on-glb align=right width="340"}

To tick many tile sets at once, tick the first one, hold ++shift++ and tick the last one: all tile
sets between them are ticked too. Unticking works the same way. You can also right-click a tile set
for the same choices.

The table on the right lists the sections in stack order. They are sorted by the numbers in their
names. To change the order, select rows and press
<span class="widget widget-button">Move up</span> or
<span class="widget widget-button">Move down</span>. A section missing from the series does not leave
an empty slice in the stack.

When all chosen tile sets were stitched in Maps, MIB asks how much of that stitch to use. The
suggested answer, <span class="widget widget-button">Maps seam measurements</span>, takes the seams
measured in Maps; MIB then calculates the tile positions from them. Press
<span class="widget widget-button">Optimize positions</span>, or open
<span class="widget widget-button">Inspect and fix...</span> directly.

Maps cannot place every tile, for example when a tile shows mostly empty resin. MIB reports how many
tiles were not placed. To let MIB measure all seams itself, press
<span class="widget widget-button">Measure overlaps</span>: this replaces the seams from Maps and
may place more tiles, or fewer. To go back to the Maps seams, pick the project again. Tiles that stay
unplaced can be moved by hand in the [Stitching Inspector](dataset-stitch-inspector.md).

!!! important "Align the stack after stitching"
    A stack of tile sets is array tomography: Maps records no Z position that relates one section to
    the next, and the sections are rotated against each other. The stitching tool therefore does not
    align them. Use [Dataset → Alignment](dataset-alignment.md) on the stitched stack.

!!! tip "Look at the tiles without stitching"
    Double-click `MapsProject.xml` in the
    [Directory contents](../../panels/dircontents/index.md#file-list-box) panel to open the tiles of
    the chosen tile sets as a stack, one tile per slice.

---

## Input tiles tab

![Input tiles tab](images/stitching_input_tiles.png){.off-glb }

Select the image files or folders to stitch.

<div class="clear-float"></div>

- <span class="widget widget-button">Pick tiles</span>: opens the file or folder selection dialog.
  Use ++ctrl++ + <mouse class="left"></mouse> or ++shift++ + <mouse class="left"></mouse> to select
  several.
- <label class="widget widget-checkbox">Tiles are folders (Z-stacks)</label>: each tile is a
  **folder of slice images** instead of a single image file.
    - It changes only how each tile is stored, not how the tiles are arranged.
    - It is available for **Grid** and **Filename pattern**. The other sources find out by
      themselves: a position file can name folders directly, and Atlas, SerialEM and Bio-Formats
      files describe their own tiles.
- <label class="widget widget-checkbox">Register slices</label> *(tiles that are folders)*: whether
  the slices in the tile folders belong together.
    - **Ticked** (*default*): the slices are aligned to each other, as set by
      <span class="widget widget-dropdown">Section alignment</span> on the
      [Registration tab](#registration-tab). Every mode except *Prealigned* needs all folders to
      hold the same number of images.
    - **Unticked**: the slices are unrelated. Every slice is stitched on its own and the slices are
      not aligned to each other.
- <span class="widget widget-edit">Input tiles</span>: what <span class="widget widget-button">Pick
  tiles</span> selected, **one path per row** - tile files, tile folders, the position file, or the
  Bio-Formats files. The order does not matter, because the tiles are sorted by name. For *Grid* and
  *Filename pattern* a single folder also works: every image in it becomes a tile. Batch protocols
  normally use this form.

---

## Tile settings tab

![Tile settings tab](images/stitching_tile_settings.png){.off-glb }

<div class="clear-float"></div>

How the selected tiles are arranged. Which settings apply depends on the
<span class="widget widget-dropdown">Layout source</span>; the others are greyed out:

| Setting | Grid | Filename pattern | Position file, Bio-Formats metadata |
|---------|:----:|:----------------:|:-----------------------------------:|
| Tile order, Rows, Cols | ✓ | | |
| Overlap X / Y, Estimate overlap | ✓ | ✓ | |

A position file and Bio-Formats metadata give every tile its own position, so the overlaps follow
from those positions and there is nothing to enter. Any change on this tab rebuilds the layout and
redraws the preview.

- <span class="widget widget-dropdown">Tile order</span>: the order in which the tiles were acquired,
  which decides how the sorted file names fill the grid
    - **Horizontal**: left to right, row by row.
    - **Horizontal snake**: left to right, then right to left on the next row.
    - **Vertical**: top to bottom, column by column.
    - **Vertical snake**: top to bottom, then bottom to top on the next column.
- <span class="widget widget-edit">Rows (0=auto)</span> /
  <span class="widget widget-edit">Cols (0=auto)</span>: the size of the grid.
    - `0` works the size out from the number of tiles: the most square grid that the tiles fill
      completely. A *Horizontal* order gives the wide grid (12 tiles → 3×4), a *Vertical* order
      the tall one (12 → 4×3).
    - For a grid with missing tiles (11 tiles of a 3×4 acquisition), enter both numbers.
- <span class="widget widget-edit">Overlap X (%)</span> /
  <span class="widget widget-edit">Overlap Y (%)</span>: how much neighbouring tiles overlap, in
  percent of the tile size (0-90). While <label class="widget widget-checkbox">Estimate
  overlap</label> is ticked, these fields only show the estimated values.
- <label class="widget widget-checkbox">Estimate overlap</label>: find the real overlap from the
  images before measuring (*recommended, ticked by default*). MIB compares a sample of neighbouring
  tiles and takes the typical overlap, so a few pairs that fail do not matter.

!!! tip
    With <label class="widget widget-checkbox">Estimate overlap</label> ticked, any rough overlap
    value will do. Without it, the value must be right to within a few percent: *Measure overlaps*
    copes with tiles that are tens of pixels off, but not with an overlap that is wrong for every
    tile.

---

## Registration tab

![Registration tab](images/stitching_registration.png){.off-glb }

<div class="clear-float"></div>

How neighbouring tiles are matched. The settings come first; the two buttons at the bottom of the
tab, [Measure overlaps](#measure-overlaps) and [Optimize positions](#optimize-positions), run the
two matching steps. After changing a setting, run both steps again.

**How the tiles may move**

- <span class="widget widget-dropdown">Transform type</span>: what may change between tiles
    - **Translation** (*default*): tiles only shift. This is right for a microscope stage, which
      moves but does not turn. The original pixel values are kept exactly.
    - **Rigid**: shift and rotation, no change of size.
    - **Similarity**: shift, rotation and one size change per tile.
    - **Affine**: shift, rotation, size change and shear per tile.

    ??? note "What Rigid, Similarity and Affine change"
        - **Measuring**: they always use the *Feature-based* method, so
          <span class="widget widget-dropdown">Registration method</span> is greyed out.
        - **Stitching**: the tiles are **interpolated** to their new shape, so the pixel values
          change slightly. With *Translation*, the original pixels are copied unchanged.
        - **Z-stacks**: every slice of a tile is transformed in the same way, in XY only.
        - **Speed**: they are not slower than *Translation*.

- <label class="widget widget-checkbox">Allow rotation</label> *(Rigid, Similarity, Affine)*: tick
  it only when the tiles are **really rotated** against each other.
    - **Unticked** (*default*): no rotation is allowed. A microscope stage does not rotate, and a few
      noisy measurements cannot add small false rotations that grow across a large mosaic.
      *Similarity* still allows size changes, *Affine* size changes and shear; *Rigid* then equals
      *Translation*.
    - **Ticked**: rotation is allowed, and the feature matching also recognises rotated
      structures.

    ??? note "Why one checkbox does both"
        Matching a rotated tile needs two things: **finding** matching structures in rotated tiles,
        and **allowing** the result to contain a rotation. Allowing a rotation that cannot be found
        would achieve nothing, so one checkbox sets both.

        Without it, the matching tolerates a few degrees of accidental tilt, but stops working at
        about 20°. With it, tiles rotated by 45° still match.

**How each seam is measured**

- <span class="widget widget-dropdown">Registration method</span>: how the overlap of two tiles is
  compared
    - **Phase correlation** (*default*): compares the overlap bands of the two tiles directly. Best
      for the usual case of tiles a few tens of pixels off their rough positions, and it works on
      low-contrast images where no distinct structures are found.
    - **Feature-based**: finds distinct structures (for example blobs and corners) in both whole
      tiles and matches them. Use it when the rough positions are far off or unknown, because phase
      correlation searches only near the rough position. It fails on images with few distinct
      structures or with a strongly repeating pattern.
- <span class="widget widget-dropdown">Feature detector</span> *(Feature-based only)*: which kind of
  structures to look for. These are the same eight choices as in the
  [Alignment](dataset-alignment.md) tool. SURF suits most microscopy images.
- :octicons-gear-16: *(next to the detector; Feature-based only)*: fine-tune the detector, how much
  the tiles are reduced in size before searching (1 = full size; larger is faster but less precise),
  and how strictly matches are checked.
- <label class="widget widget-checkbox">Sub-pixel placement</label>: measure each seam to a
  fraction of a pixel. Off by default.

    ??? note "What it does and does not affect"
        - **It affects the measurement**: each seam is measured to a fraction of a pixel instead of
          to whole pixels.
        - **It does not affect the final placement**: tiles are still placed at whole pixels, so
          the pixel values are not interpolated.
        - **When it helps**: in large grids with small overlaps, where the rounding of every seam
          adds up across the mosaic.

- <span class="widget widget-edit">Quality threshold</span>: the lowest match score (0-1, default
  0.30) at which a seam is accepted.
    - Raise it when wrong matches get through, for example on a repeating pattern.
    - Lower it for low-contrast images, where correct matches also score low.

!!! tip "Which registration method?"
    Keep **Phase correlation** for tidy grids and position files. Switch to **Feature-based** when
    the result is rated *Poor* with a large solver error and you suspect that the tiles are far from
    their rough positions.

**How the positions are calculated**

- <span class="widget widget-edit">Nominal position weight</span>: how strongly a tile with weak or
  rejected seams is held at its rough position (0-1, default 0.10). With `0`, such a tile is placed
  only by its other, accepted seams.
- <span class="widget widget-dropdown">Section alignment</span> *(Register slices ticked)*: how the
  slices of the tiles are aligned to each other
    - **Prealigned** (*default*): each tile's stack is already aligned, so it is placed as one
      block. For Z-stacks from a confocal microscope or FIB-SEM, or tiles aligned beforehand.
    - **Follow image content**: every slice is stitched and aligned to the next by its image
      content. Right when the sample can move between sections (FIB-SEM montages, serial sections).
      Structures running at an angle through Z can make the stack lean slightly.
    - **Trust stage positions**: every slice is stitched and stays near its tile's stage position;
      only the small stage play is corrected. Right when the sample cannot move (serial block-face
      imaging of a fixed block).

    The last two work with *Translation* only.

??? note "Sample drift or stage play?"
    After *Optimize positions* the status line reports how far whole sections move through the
    stack. The tooltip of the alignment chip compares this with what the stage play alone explains.

    - **Within the stage play**: choose *Trust stage positions*.
    - **More than that**: either the sample drifts, or structures run at an angle through Z - the
      measurements cannot tell these apart. Choose *Follow image content* if your sample can move,
      *Trust stage positions* if it cannot.
    - **If unsure**, stitch with both and scroll through Z. Whole sections sliding sideways mean
      drift; the whole stack slowly leaning means structures at an angle.

### Measure overlaps

<span class="widget widget-button">Measure overlaps</span> finds out how every pair of neighbouring
tiles really overlaps. For each seam MIB:

1. cuts the expected overlap out of both tiles, using their rough positions;
2. finds the shift at which the two pieces show the same structures, with the selected
   <span class="widget widget-dropdown">Registration method</span>;
3. gives the seam a match score from 0 to 1. A seam that scores below
   <span class="widget widget-edit">Quality threshold</span> is **rejected** and not used for the
   positions.

The tiles do not move yet; that is done by *Optimize positions*. The status line reports how many
seams were measured.

??? example "What Measure overlaps does"
    ![Measure overlaps](images/stitching_measure_overlaps.svg){.on-glb}

    1. Tile 2 is drawn at its rough position, a few pixels off its true position, so the structures
       in the overlap appear twice.
    2. The overlap is cut out of both tiles. Moving tile 2 by the measured shift makes the two
       copies line up.
    3. Seam 1-2 matches well and is kept. Seam 2-4 shows almost nothing that could be matched, its
       score is below the quality threshold, and it is rejected.

### Optimize positions

<span class="widget widget-button">Optimize positions</span> calculates the final position of every
tile from all the accepted seams.

Each accepted seam says how far apart its two tiles should be. The measurements carry small errors,
and around a loop of tiles they rarely add up exactly. Placing tiles one after another would pile
these errors up across the mosaic, so MIB calculates **all positions together** instead, so that
every seam fits as well as possible:

- seams with a higher match score count more;
- a seam that disagrees with the seams around it is outvoted;
- a tile with no accepted seam stays near its rough position
  (<span class="widget widget-edit">Nominal position weight</span>).

The preview then shows the tiles at their solved positions, and the chip rates the result - see
[Alignment quality](#alignment-quality).

You do not always need to press this button: <span class="widget widget-button">Inspect and
fix...</span> and <span class="widget widget-button">Stitch</span> run it when the positions are
missing.

??? example "What Optimize positions does"
    ![Optimize positions](images/stitching_optimize_positions.svg){.on-glb}

    Think of every accepted seam as a spring between two tiles.

    1. Each spring wants its two tiles at the measured distance. One seam (red) disagrees with the
       others around it. Tile 6 has no accepted seam.
    2. All tiles move at once until the springs are as relaxed as possible. The red seam is
       outvoted by the loops around it. Tile 6 is held at its rough position by a weak spring of its
       own.

---

## Output panel

![Output panel](images/stitching_output_panel.png){.off-glb }

<div class="clear-float"></div>

Below the tabs, whichever tab is open: the **layout preview** on the left, the output and project
settings on the right, and under them the **status line** (how far you are through the steps) and
the [alignment-quality chip](#alignment-quality).

??? tip "Edit layout: move tiles by hand"
    Tick <label class="widget widget-checkbox">Edit layout</label> to drag tiles in the preview.
    Moving a tile changes its rough position and clears the earlier measurements, so the next
    *Measure overlaps* and *Optimize positions* start from your corrected layout. Untick it to
    return to the normal preview, which shows the **solved** positions once they exist (the title
    says which positions are shown).

- <span class="widget widget-dropdown">Blend mode</span> - how the pixels of overlapping tiles are
  combined - see [Blend modes](#blend-modes).
- <span class="widget widget-dropdown">Intensity correction</span> - even out the brightness of the
  tiles - see [Intensity correction](#intensity-correction).
- <span class="widget widget-dropdown">Canvas color</span> - the colour of areas that no tile
  covers - see [Canvas color](#canvas-color).
- <span class="widget widget-dropdown">Output mode</span>: where the mosaic goes
    - **In memory**: built in memory and replaces the current dataset. For mosaics that easily fit
      into memory.
    - **OME-Zarr3 (BigData)**: written piece by piece to an OME-Zarr file and opened as a BigData
      dataset. For mosaics of any size.
    - **Image files**: saved as ordinary TIF, PNG or Amira files - see
      [Image file output](#image-file-output). For software that cannot read OME-Zarr.
- <span class="widget widget-edit">Output path</span> - where the OME-Zarr file or the image files
  are written; not used by **In memory**. Press the browse button next to it to choose the path. In
  **Image files** mode the same dialog also sets the file format.
- <label class="widget widget-checkbox">Save project JSON</label> - after stitching, save a
  [project file](#project-files) next to the input tiles.

??? info "Name and pixel size of the stitched dataset"
    - **Name**: the dataset is named after its source with `_stitch` added, for example
      `Cell1.mrc.mdoc` becomes `Cell1_stitch.tif`. A grid of tiles is named after its first tile, a
      mosaic from a Maps project after the chosen tile set or group. The dataset belongs to the
      **source folder**, so <span class="widget widget-button">Save as</span> opens there.
    - **Pixel size**: taken from the source when the source stores one - a SerialEM `.mdoc`, a Fibics
      Atlas `.ve-mif`, a Maps project, or Bio-Formats metadata. Grid, Filename pattern and TrakEM2
      position files have no pixel size, so the mosaic gets 1 µm; set the real value afterwards in
      [Dataset → Parameters](index.md).
    - **Z size**: none of these formats stores a section thickness, so the Z size is set equal to
      the pixel size in X and Y (Maps stacks use the section thickness you enter).

??? info "Pyramid settings dialog (OME-Zarr3 only)"
    In **OME-Zarr3 (BigData)** mode, <span class="widget widget-button">Stitch</span> first shows the
    **Export to Zarr3** dialog, so the mosaic is written with several resolution levels (a pyramid)
    for fast viewing:

    - **pyramid levels** - `0` adds levels automatically, up to 8;
    - **chunk size** and **shard factors** - how the file is divided into pieces;
    - **compression** (`zstd`, `gzip` or `none`) and its level;
    - the **downsampling** method, and `XY only` or `Anisotropy-preserving` for 3D stacks with a
      thicker Z step.

    The suggested values come from the size of the mosaic. Your choice is remembered for the output
    path, so stitching again after a fix in the [Stitching Inspector](dataset-stitch-inspector.md)
    reuses it. Batch runs skip the dialog.

### Blend modes

How pixel values are combined where tiles overlap. Blending is the **last** step: it cannot improve a
bad alignment or even out uneven brightness.

| Mode | What it does | Use it when |
|------|--------------|-------------|
| **Overwrite** *(default)* | The tile written last covers the others; nothing is mixed. With **Re-exposure damage** correction, the tile imaged first is on top. The order can be changed per tile in the [Stitching Inspector](dataset-stitch-inspector.md#tile-order). | **Almost always.** It is the only mode that keeps the overlap as sharp as the tiles themselves, and every misalignment stays visible. The change from one tile to the next may show as a line. |
| **Feather** | Mixes the tiles across the overlap, so one tile fades into the next. | A seam **line** bothers you more than a soft band, usually when the tiles still differ in brightness. |
| **Average** | Takes the mean of all tiles covering the pixel. | You want less noise in the overlaps and the tiles already match in brightness. It costs sharpness like Feather. |
| **Max** | The brightest tile wins. | Dark artefacts are in one tile only: a shadow, a damaged corner, debris. |
| **Min** | The darkest tile wins. | Bright artefacts are in one tile only: a hot spot, a reflection, a charged patch. |

??? tip "Why Overwrite is the default"
    **Mixing the overlap costs sharpness exactly where the image is already least sharp.**

    - Every tile is less sharp at its edges than in its centre, because of the optics.
    - A seam is made of the edges of two tiles. *Feather* and *Average* mix these two less sharp
      copies, and any small misalignment between them blurs the result further. The result is a
      blurred band along every seam.
    - *Overwrite* takes the pixels of one tile only, so the overlap stays as sharp as that tile.
    - Mixing also hides a misalignment, which you want to see while you judge the stitch.

    If a seam line shows, fix the brightness first with
    [Intensity correction](#intensity-correction). *Feather* only spreads the brightness step out,
    and takes sharpness with it.

??? warning "Blending hides a brightness step; it does not remove it"
    If neighbouring tiles differ in brightness, **Feather** spreads the difference across the
    overlap instead of drawing a line. It is fainter, but still there, now as a gradient across the
    specimen. Fix the cause with [Intensity correction](#intensity-correction) first.

??? note "Max and Min ignore empty areas"
    Both compare only the tiles that cover a pixel, so the empty background never wins. Otherwise a
    black background would win every pixel under **Min**.

### Intensity correction

Blending hides a seam; it cannot remove one. This dropdown fixes the cause: tiles that differ in
brightness.

- **None** *(default)* - use the pixels as they are.
- **Flat-field (shared)** - find one shading pattern from the average of all tiles, and remove it
  from each tile. Fast and simple, but see the caveat below.
- **Flat-field (overlap-solved)** - find the same kind of shading pattern, but from where the tiles
  **disagree in their overlaps** rather than from their average. **Use this one if seams still
  show.**
- **Match tile means** - scale each tile so that all tiles have the same mean brightness. For a
  **detector or staining that drifts** during a long acquisition. It does *not* fix uneven
  illumination within a tile.
- **Re-exposure damage** - for **beam-sensitive samples**, where an area imaged a second time comes
  out darker. Removes that darkening from the tile acquired later, including the darker line just
  past the edge of the earlier tile.

The correction is used everywhere the tool reads a tile, so the seams are measured, rated and
stitched on the same corrected pixels.

Correcting brightens the dimmer parts of each tile. When that would turn pixels white, the whole
mosaic comes out slightly darker instead, so no detail is lost. This does not apply to
**Re-exposure damage**.

??? example "Examples of intensity correction"

    ![Stitching of 5x5 tiles imaged using TEM](images/stitching_example_tem.jpg){.on-glb align=left width="600"}
    /// caption
    Example of stitching tiled 5x5 TEM dataset
    ///

    <div class="clear-float"></div>

    ![Stitching of 4x4 tiles imaged using SEM](images/stitching_example_sem.jpg){.on-glb align=left width="600"}
    /// caption
    Example of stitching tiled 4x4 SEM dataset of a mouse astrocyte using the re-exposure damage correction. 
    The dataset is courtesy of Mara-Camelia Rusu and Séverine Kunz, [Max Delbrück Center, Berlin](https://www.mdc-berlin.de/electron-microscopy)
    ///

    <div class="clear-float"></div>

    ??? tip "Recognising re-exposure damage"
        - The tile acquired second shows a **darker band exactly as wide as the overlap**, often
          with an even darker line just beyond it. Corners imaged three or four times are darkest.
        - The tile acquired first looks normal in the same place.
        - The flat-field methods cannot remove this: it is a sharp-edged patch in one tile, not
          shading shared by all tiles.

        Choose **Re-exposure damage**. MIB works out from the images which tile of each overlap was
        imaged second, so the acquisition order does not need to be entered. If no overlap is
        darker on one side, the tiles are left unchanged.

        Keep <span class="widget widget-dropdown">Blend mode</span> = **Overwrite**. With this
        correction it puts the tile imaged **first** on top, so every overlap shows the undamaged
        copy of the specimen; the [Stitching Inspector](dataset-stitch-inspector.md#tile-order) can
        change that per tile. The correction evens out the brightness of the damaged copy, but it
        cannot restore detail the beam destroyed.

??? note "The whole mosaic is evened out, not only the tiles"
    Matching every seam does not by itself make the whole mosaic evenly lit: what remains between
    whole tiles can add up to a slow brightness gradient from one side of the mosaic to the other.
    **Flat-field (overlap-solved)** therefore also removes such a gradient. This does not change any
    seam.

    A *real* gradient across the specimen is removed too, because nothing can tell the two apart.

??? failure "If you see a grid of darker bands along the seams"
    The tile *centres* are brightened too much, rather than the seams being darkened. MIB checks for
    this and refuses such a correction, so if you still see it on a dataset, please report it.

??? failure "If one side of the mosaic is darker than the other"
    Check the seams first, with <span class="widget widget-dropdown">Blend mode</span> =
    **Overwrite** (the default), which shows every seam as a hard edge.

    - If the seams are clean and only the *overall* brightness changes across the mosaic, choose
      **Flat-field (overlap-solved)**: it removes that gradient.
    - If the seams themselves still show steps, the correction has not worked; try
      **Flat-field (overlap-solved)** if you used another method.

### Canvas color

Tiles never fill the output rectangle exactly. The tiles move a few pixels during
*Optimize positions*, so the outer tiles do not line up and the mosaic gets a **ragged frame** of
uncovered pixels. This dropdown sets the colour of that frame:

- **white** *(default)*: the brightest value the image can hold (255 for 8-bit, 65535 for 16-bit).
  In transmission EM an empty area *is* bright, so the frame looks like more empty resin rather than
  a black border around the specimen.
- **black**: zero, the usual background in fluorescence and other light microscopy.

The same colour also fills any gap *inside* the mosaic, such as a tile that failed to load.

??? tip "Or remove the frame instead of colouring it"
    <label class="widget widget-checkbox">Autocrop</label> in the [action strip](#action-strip) cuts
    the frame off. Gaps inside the mosaic keep the colour chosen here, so you may need both settings.

### Image file output

With <span class="widget widget-dropdown">Output mode</span> = **Image files** the mosaic is saved to
disk and **not** opened in MIB; the current dataset stays as it is. Press the browse button next to
<span class="widget widget-edit">Output path</span> to choose both the location and the format.

| Format | Writes | Memory needed |
|---|---|---|
| `TIF format uncompressed, 2D sequence (*.tif)` | one numbered `.tif` per slice; readable by any software and the fastest to write | one slice at a time |
| `TIF format LZW compression, 2D sequence (*.tif)` | the same pixels, compressed without loss; slower to write | one slice at a time |
| `Portable Network Graphics, 2D sequence (*.png)` | one numbered `.png` per slice, compressed without loss | one slice at a time |
| `Amira Mesh binary, 2D sequence (*.am)` | one numbered `.am` per slice | the whole mosaic |
| `Amira Mesh binary, 3D stack (*.am)` | the whole mosaic in a single `.am` | the whole mosaic |

A 2D sequence is numbered from the name you chose: `mosaic.tif` becomes `mosaic_001.tif`,
`mosaic_002.tif`, …, so the files sort in Z order in any file browser.

??? info "Pixel size in the saved files"
    The pixel size is the same as for a mosaic opened in memory: taken from the source when the
    source stores one, otherwise 1 µm. MIB reads it back when the files are opened.

    **No pixel size dialog is shown before saving**, unlike
    <span class="widget widget-button">Save as</span>. Check the pixel size before pressing
    <span class="widget widget-button">Stitch</span>.

??? tip "LZW does not always make the files smaller"
    LZW shrinks most EM images well, because they are largely smooth. A very noisy image, however,
    becomes a few percent **larger**. For a noisy mosaic, use the PNG sequence when size matters.

??? warning "The two Amira formats need the whole mosaic in memory"
    Only the TIF and PNG sequences are written slice by slice. Both Amira formats build the complete
    mosaic first, so they need as much memory as **In memory**. For a mosaic that does not fit, use a
    TIF or PNG sequence, or **OME-Zarr3 (BigData)**.


---

## Project files

A project file (`*.mibstitch.json`) stores the complete stitching state - the tile list, the rough
and solved positions, all seam measurements with their scores - and **every setting of the
window**.

- <span class="widget widget-button">Save project</span> writes it;
  <span class="widget widget-button">Load project</span> reads it back.
- While <label class="widget widget-checkbox">Save project JSON</label> is ticked, it is also written
  after every <span class="widget widget-button">Stitch</span>, so every mosaic records how it was
  made.
- With it, you can stitch the same tiles again with other blending or output settings, without
  measuring again.

<span class="widget widget-button">Load project</span> asks what to restore:

- **Restore everything**: the tiles, seam measurements and solved positions, and all settings of
  the window. Use it to reopen, inspect or re-stitch a mosaic.
- **Settings only**: only the settings (layout source, grid and overlap, transform, registration,
  blending and output mode), applied to the tiles selected **now**. The current
  <span class="widget widget-edit">Input tiles</span> and
  <span class="widget widget-edit">Output path</span> are kept. Use it to stitch a new acquisition
  exactly like an earlier one.

!!! note
    Project files from older versions contain no settings and are loaded without the question. In
    *Settings only* mode, when the saved layout source does not fit the selected input (for example
    a *Position file* project applied to a folder of tiles), the status line asks you to select the
    input again.

### Settings are remembered within the session

When you close the window, its settings are remembered, and the next time it opens it starts from
them: the <span class="widget widget-dropdown">Layout source</span>, grid and overlap, transform and
registration settings, blending, intensity correction, canvas colour, output mode and the feature
detector settings. A second mosaic from the same acquisition therefore starts where the first one
ended.

Two things are **not** remembered:

- the <span class="widget widget-edit">Input tiles</span>, which belong to the finished job;
- the <span class="widget widget-edit">Output path</span>, so that
  <span class="widget widget-button">Stitch</span> cannot overwrite the mosaic already saved there.

This lasts until MATLAB is closed. To keep settings longer - for another session, another computer
or a colleague - save a project and load it with *Settings only*. Batch protocols are not affected:
they contain all their own settings, and running one does not change the window's settings.

---

## Action strip

![Action strip](images/stitching_action_strip.png){.off-glb }

<div class="clear-float"></div>

- <span class="widget widget-button">Help</span> - open this page.
- <span class="widget widget-button">Inspect and fix...</span> - review the seams and correct bad
  ones in the [Stitching Inspector](dataset-stitch-inspector.md). Available once the seams are
  measured; runs *Optimize positions* first when the positions are not calculated yet.
- <label class="widget widget-checkbox">Autocrop</label> - *off by default*. Cuts off the ragged
  frame of uncovered pixels: the mosaic is cropped to the **largest rectangle that the tiles cover
  on every slice**. Leave it off to keep the full mosaic, framed in the chosen
  [canvas color](#canvas-color).

??? note "Autocrop removes the frame, not the holes"
    Autocrop trims only the **edges**. A gap *inside* the mosaic, such as a tile that failed to load,
    still shows the [canvas color](#canvas-color). A gap is also why the crop can come out much
    smaller than expected: the kept rectangle has to avoid it.

??? tip "Autocrop and 3D"
    The crop is in XY only, and the rectangle must be covered on **every** slice. A stack whose
    layers are shifted against each other is therefore cropped to their common area. The number of
    slices never changes.

- <span class="widget widget-button">Stitch</span> - build the mosaic.

??? note "What Stitch does when the earlier steps were not run"
    <span class="widget widget-button">Stitch</span> runs every step that is not done yet, in this
    order:

    1. If the [Stitching Inspector](dataset-stitch-inspector.md) holds a fix that is not applied yet,
       the positions are recalculated first.
    2. **Build the layout** from the selected <span class="widget widget-dropdown">Layout
       source</span>.
    3. If <label class="widget widget-checkbox">Estimate overlap</label> is ticked, find the real
       overlap and rebuild the layout with it.
    4. **Measure overlaps** - skipped when the seams are already known: measured earlier, loaded
       from a project, or imported from an [Atlas mosaic](#fibics-atlas-mosaics),
       [SerialEM montage](#serialem-montages) or [Maps project](#thermo-fisher-maps-projects).
    5. **Optimize positions** - skipped when the positions are already known, so an imported stitch
       is used exactly as it is.
    6. Work out the size of the mosaic.
    7. Redraw the preview at the solved positions.
    8. **Build the mosaic** with the selected <span class="widget widget-dropdown">Blend
       mode</span> and open it as a new dataset (a BigData dataset for OME-Zarr3). With **Image
       files** output, the files are only saved; nothing is opened.
    9. Save the project file, if <label class="widget widget-checkbox">Save project JSON</label> is
       ticked.

    The preview is redrawn only after the long calculations. For a new kind of acquisition, press
    <span class="widget widget-button">Preview layout</span> yourself first: it only draws the
    rough positions, so a wrong grid size, tile order or overlap shows before any long calculation
    starts.

- <span class="widget widget-button">Close</span> - close the window.


---

## Batch mode

The tool can be used in [Batch processing](../home/home-batchprocessing.md)
(*Ribbon → Dataset → Stitching*). In batch mode all steps run without the window, from the settings
given in the protocol. The `showWaitbar` option (batch only) shows or hides the progress bar.

---

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Dataset](index.md)*
