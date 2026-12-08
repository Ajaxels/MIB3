# Preferences

The Preferences dialog lets you customize Microscopy Image Browser to suit your workflow, 
from interface appearance to tool behavior and external integrations.<br>
Open it via [Ribbon → Home → Preferences](../index.md). 
<br>Settings are grouped into categories, accessible through a tree on the left, 
making it easy to tweak everything from fonts to undo history.

## Overview

The dialog organizes settings into eight categories, shown as nodes in the **Categories Tree** on the left side:

![Preferences dialog](images/file-preferences-ui.png){.on-glb align=left width="300"}

- **User interface**: controls fonts, GUI scaling, mouse actions, and update checks settings.
- **Colors and styles**: sets colors for models, masks, annotations, and contour styles.
- **Backup and undo**: configures undo history for 2D and 3D operations.
- **External directories**: specifies paths for external tools like Fiji or Python.
- **Keyboard shortcuts**: defines custom key bindings for MIB actions.
- **Segmentation tools**: adjusts settings and options for segmentation tools.
- **Input / output**: selects the OME-Zarr (zarr3) read/write engine, the zarr chunk cache size, and
  BigData label smoothing.
- **Fine-tuning**: small adjustments of existing actions, such as the zoom step of the
  ++q++ / ++w++ keys.

At the bottom, you’ll find buttons to manage changes:

![Preferences dialog](images/file-preferences-buttons.png){align=left}

<div class="clear-float"></div>

- <span class="widget widget-button">Help</span>: opens help documentation for the Preferences dialog.
- <span class="widget widget-button">Default</span>: restores all settings to their original values.
- <span class="widget widget-button">OK</span>: saves changes and closes the dialog.
- <span class="widget widget-button">Apply</span>: saves changes without closing.
- <span class="widget widget-button">Cancel</span>: discards changes and closes.

Use the **Categories Tree** to switch between panels. Click a node (e.g., **User interface**) 
to show its settings. Changes are saved only when you click **OK** or **Apply**.

## User Interface

![User Interface Preferences](images/file-preferences-ui.png){.on-glb align=left width="300"}

This category customizes how MIB’s interface looks and behaves, covering fonts, 
scaling, mouse interactions, and update frequency.

<div class="clear-float"></div>


### GUI Tweaks

![Preferences, GUI Tweaks](images/file-preferences-ui-tweaks.png){align=right}

Fine-tune how the mouse and rendering work:

<span class="widget widget-dropdown">Mouse wheel action</span>: a dropdown to set the mouse wheel’s function:

- `Zoom In/Out`: zooms the image.
- `Change slices/frames`: switches between slices or time frames (*default*).
<br>

<span class="widget widget-dropdown">Left mouse action</span>: a dropdown to assign the left mouse button’s role:

- `Pan image`: Moves the image.
- `Selection/drawing`: Enables drawing and segmentation (*default*).
!!! info 
    selecting any of these options swaps the mouse button so that <mouse class="right"></mouse> takes the other role.

<span class="widget widget-dropdown">Image resize method</span>: a dropdown to choose how images are 
interpolated for visualization in the [Image Document](../../image-document/index.md):

- `auto`: uses `nearest` for >100% zoom, `bicubic` for <100% (default).
- `nearest`: fastest, lower quality.
- `bicubic`: slowest, highest quality.
<br>

<span class="widget widget-dropdown">Enable selection</span>: a dropdown to toggle existence of the Selection layer:

  - `yes`: Enables segmentation tools (default).
  - `no`: Saves memory but disables segmentation.

This setting is applied to the currently shown dataset and to every dataset loaded
afterwards. It does not affect the empty placeholder datasets that MIB creates at
startup and when a dataset is closed: those always keep the Selection layer, so the
brush and the other segmentation tools can be tried on the default image right away.
<br>

<span class="widget widget-edit">Number of recent dirs</span>: a numeric field to set how many recently accessed 
directories MIB remembers.
??? info "Where to find recently used directories"
    The previously accessed directories are available via a dedicated dropdown in the [Status Bar](../../statusbar/index.md#working-directory) working directory group.

<span class="widget widget-dropdown">3D rendering engine</span>: a dropdown to select the engine for 3D visualization:

- `Viewer3d, R2022b`: Modern engine, available in R2022b or newer version of MATLAB (default).
- `Volshow, R2018b`: Legacy engine, available in R2018b or newer :material-information-outline:{.red-color title="Not implemented for MIB3" }. 
<br>

<span class="widget widget-dropdown">Hold Alt with Scroll Wheel</span>: a dropdown to define behavior 
when holding ++alt++ while scrolling :material-information-outline:{.red-color title="May not work yet in MIB3 due to a limitations of a new AppContainers framework" }:

- `Return to the slice`: returns to the current slice upon release of ++alt++ (default)
- `Scroll time points`: ++alt++ + :material-mouse-scroll-wheel:{.orange-color} **mouse wheel** scrolls through time points.


### Update Check

![Preferences, update check settings](images/file-preferences-ui-update.png){align=right}

Set how often MIB looks for a new version:

<span class="widget widget-edit">Recheck for update, days</span>: a numeric field (minimum 1) 
to define the interval between update checks (default: 30 days).

### Font

![Preferences, font settings](images/file-preferences-ui-font.png){align=right}

Adjust the font used across MIB interface:

- <span class="widget widget-button">Select font...</span>: a button that opens a font selection dialog. 
  The chosen font is displayed in the **Current Font** label field below.
- <span class="widget widget-edit">Font size</span>: a numeric field (minimum 1) 
  to set the font size for GUI widgets, like buttons and labels.
- <span class="widget widget-edit">Font size for directory contents</span>: a numeric field (minimum 1) 
  to set the font size for the file list in the [Directory Contents Panel](../../panels/dircontents/index.md).

### Parallel Processing

![Preferences, GUI scaling](images/file-preferences-ui-parfor.png){align=left}

<span class="widget widget-edit">Number of CPUs</span>: a numeric field to set the maximum number of CPU cores
used for parallel processing operations. Reducing this value frees CPU resources for other applications running
on the same workstation.

!!! warning "Compiled (standalone) version"
    In the compiled version of MIB the upper limit is fixed by the number of CPU cores available on the
    workstation that was used to compile MIB. It cannot exceed that value even if your machine has more cores.

### GUI Scaling

![Preferences, GUI scaling](images/file-preferences-ui-scaling.png){align=left}

Scale MIB’s interface, useful for high-DPI screens or accessibility:

<div class="clear-float"></div>

<span class="widget widget-edit">OS Scaling Factor</span>: a numeric field to input the 
operating system’s scaling factor (as ratio vs 100%), ensuring accurate mouse coordinates.
??? info "How to find scaling factor on Windows"

    Do <mouse class="right"></mouse> on Windows Desktop and select **Display settings**  
    ![Preferences, GUI scaling](images/file-preferences-ui-scaling-os1.png)<br>
    Find the scaling factor and type it as value in %% divided by 100 (*i.e.* `1` for the snapshot below):
    ![Preferences, GUI scaling](images/file-preferences-ui-scaling-os2.png)
     
<span class="widget widget-edit">MIB Scaling Factor</span>: a numeric field to scale selected GUI elements, 
such as panels or tables specified as a ratio relative to default size.
!!! warning 
    The scaling is done relative to initial size of MIB widgets rendered at MIB startup

<div class="h4-like">Checkboxes to choose which elements to scale</div>
It is possible to configure each element specifically as on some MacOS versions the scaling needs to be done
excluding some widgets.

  - <span class="widget widget-checkbox">uipanel</span>: scales panel containers.
  - <span class="widget widget-checkbox">uitab</span>: scales tab elements.
  - <span class="widget widget-checkbox">uitable</span>`: scales tables.
  - <span class="widget widget-checkbox">uibuttongroup</span>: scales button groups.
  - <span class="widget widget-checkbox">uitabgroup</span>: scales tab groups.
  - <span class="widget widget-checkbox">axes</span>: scales axis displays.
  - <span class="widget widget-checkbox">uicontrol</span>: scales other control elements like buttons.

<span class="widget widget-button">Rescale GUI</span>: press the button to instantly apply scaling changes to MIB’s main window.
!!! warning

    Press of the button is always rescales MIB interface relative to the current state. If after the initial resizing step, you 
    feel that additional scaling is needed, try to estimate how much the scaling factor needs to be relative to the initial size of MIB 
    interface. Set this value and restart MIB!

---    

## Colors and Styles

![Colors and Styles Preferences](images/file-preferences-colors.png){.on-glb align=left width="300"}

This category lets you customize colors for materials of the model, color channels, layers, and contours, as well as rendering styles.

<div class="clear-float"></div>

### Palette generator
Generate color palettes from several predefined presets for visualization of materials 
within the [Segmentation table](../../panels/segm/index.md#segmentation-table).

![Palette generator](images/file-preferences-colors-palgen.png)

- <span class="widget widget-dropdown">Palette generator</span>: a dropdown to pick predefined color palettes for the tables.
- <span class="widget widget-dropdown">Number of colors</span>: a dropdown to set the number of colors in the generated palette, 
  depending on the selected preset. 

### Colors of the materials table

![Colors of the materials table](images/file-preferences-colors-table.png){align=left}

The table shows the colors of materials that define visualization of the model. The colors can be changed by typing intensity
value for each Red, Green, Blue channels in range from 0-1 or 0-255 (depending on <span class="widget widget-checkbox">scale to 0-1</span>)
or by <mouse class="left"></mouse> the colored cells.<br>

<div class="h4-like">Manage color palettes for visualization via a context menu <mouse class="right"></mouse>:</div>

<div class="clear-float"></div>

- **Reverse colormap**: press to reverse the order of colors in the palette
- **Insert color**: insert a new random color at the following row in the table
- **Replace with random color**: replace the selected color with a random color
- **Swap two colors**: swap the selected color with another one
- **Delete color(s)**: delete selected color from the palette
- **Import (from MATLAB or file)**: import a palette from the main MATLAB workspace or from a file 
- **Export (to MATLAB or file)**: export the current palette to the main MATLAB workspace or to a file

<span class="widget widget-checkbox">scale to 0-1</span>: a checkbox to normalize colors between 0 and 1, otherwise the colors are 
scaled between 0 and 255.

??? tip "Update material colors directly from the Segmentation table"
    The colors can be changed via a context menu of the [Segmentation table -> Recolor...](../../panels/segm/index.md#-squeeze-recolor-buttons) <img src="../../panels/segm/images/PanelsSegmentation_recolor_button.png">
       
    ![Colors and Styles Preferences](../../panels/segm/images/PanelsSegmentation_recolor_context.png){.on-glb align=left}
 
### Colors for LUT and image layers

![LUT colors for color channels](images/file-preferences-colors-lut.png){align=left}

**LUT Colors for Color Channels** - is a table with columns for Red, Green, Blue, and a Preview, used for 
definition of LUT (**L**ook **U**p **T**able) colors to visualize individual color channels of the dataset.
<br><br>
The LUT color channel is also available from the View Settings panel. Whenever <span class="widget widget-checkbox">LUT</span> is checked in the [View Settings->LUT table](../../panels/selection_imview/viewsettings.md#colors-table-and-lut-checkbox)
these colors are used.

<div class="clear-float"></div>

<span class="widget widget-button">Selection</span>: a button to specify color to be used for rendering of the [Selection](../../../getting-started/image-layers.md) layer
<br>
<span class="widget widget-button">Mask</span>: a button to specify color to be used for rendering of the [Mask](../../../getting-started/image-layers.md) layer
<br>
<span class="widget widget-button">Annotations</span> a button to specify color to be used for rendering of [annotations](../../panels/segm/segm-annotations.md)
<br>
<span class="widget widget-checkbox">cursor matching selected material</span>: when checked, the brush cursor takes the color of the material or Mask it paints into; otherwise it stays dark green

### Contours

![Contours Preferences](images/file-preferences-colors-cont.png){align=left}

Adjust how contours are drawn for models and masks:

<span class="widget widget-dropdown">Rendering</span>: a dropdown for contour rendering method:

  - `quality`: high-quality rendering (default).
  - `performance`: faster, but touching objects use the earlier material’s color.
<div class="clear-float"></div>

<span class="widget widget-edit">Model thickness</span>: a numeric field for line thickness in Contour mode for models (default: 1).
<br>
<span class="widget widget-edit">Mask thickness</span>: a numeric field for line thickness in Contour mode for masks (default: 1).
    
<span class="widget widget-dropdown">Mask method</span>: a dropdown for Mask contour direction:

  - `inwards`: Shrinks the mask object (default).
  - `outwards`: Grows the mask object.

### Labels

![Labels Preferences](images/file-preferences-colors-labels.png){align=left}

Control Labels layer appearance:<br>
<span class="widget widget-checkbox widget-checkbox-unchecked">show as contours</span>: show the Labels layer as filled shapes (*default*)<br>
<span class="widget widget-checkbox">show as contours</span>: show the Labels layer as contours instead of filled shapes

??? tip "Quick toggle from the Segmentation panel"
    The contour/filled rendering for Labels can also be switched directly via the eye button in the [Segmentation panel](../../panels/segm/index.md).

### Masks

![Masks Preferences](images/file-preferences-colors-masks.png){align=left}

Control Mask layer appearance:<br>
<span class="widget widget-checkbox">show as contours</span>: show the Mask layer as contours instead of filled shapes (*default*)<br>
<span class="widget widget-checkbox widget-checkbox-unchecked">show as contours</span> show the mask as filled shape<br>

??? info "Examples of different mask visualization styles"
    ![Masks styles](images/file-preferences-colors-mask-styles.png)

<span class="widget widget-dropdown">Downsampling</span>: how the mask is drawn when the image is zoomed out:

  - `Nearest`: the fastest (default). Mask lines thinner than the zoom-out factor may disappear from the view.
  - `Max pooling`: a screen pixel is drawn as mask whenever any mask pixel under it is set, so thin lines, such as the [Stereology](../tools/tools-stereology.md) grid, stay visible at every zoom level. Small mask objects look slightly larger when zoomed out.

??? info "Example of mask downsampling styles"
    ![Masks styles](images/file-preferences-colors-mask-downsample.png)

??? tip "Quick toggle from the Segmentation panel"
    The contour/filled rendering for Masks can also be switched directly via the eye button in the [Segmentation panel](../../panels/segm/index.md).

      
---

## Backup and Undo

![Masks Preferences](images/file-preferences-backup.png){.on-glb align=left width="300"}

Configure undo functionality for editing operations:

<span class="widget widget-checkbox">enable undo</span>: a checkbox to turn on undo support.<br>

<div class="clear-float"></div>

<span class="widget widget-edit">Number of history steps to store</span>: a numeric field (minimum 0) for the total number of 2D and 3D operations to store. 
Higher values save more steps but use more memory.
<span class="widget widget-edit">Number of 3D history steps to store</span>: a numeric field (minimum 0) for 3D operations only. 
Must be smaller than the total history steps.

!!! tip
    The backup and undo system requires additional allocation of memory and slows down performance.<br>
    Balance memory usage and undo needs by setting reasonable history limits, especially for large datasets.

---

## External Directories

![External Directories](images/file-preferences-ext.png){.on-glb align=left width="300"}

Specify paths for external tools and packages that integrate with MIB. Leave fields empty if you don’t use a particular package.

<div class="clear-float"></div>

<span class="widget widget-edit">Bioformats Memoizer temporary directory</span>: a text field and <span class="widget widget-button">...</span> to set the temporary directory for Bioformats Memoizer. 
Use any temporary directory available on your system. The created files can be removed any moment.
<br><br>
<span class="widget widget-edit">BM3D installation directory</span>: a text field and <span class="widget widget-button">...</span> 
to set the path to [BM3D](https://webpages.tuni.fi/foi/GCF-BM3D/index.html) 4.0 or newer (*MATLAB version only*), see more in the [System requirements](https://mib.helsinki.fi/downloads_systemreq.html#BMxD) section.
<br><br>
<span class="widget widget-edit">Directory to store network architectures for DeepMIB</span>: a text field and 
<span class="widget widget-button">...</span> to set the [DeepMIB](../../../deepmib/index.md) and [SAM](../../panels/segm/segm-sam.md) network storage paths.
<br><br>
<span class="widget widget-edit">Fiji installation directory</span>: a text field and <span class="widget widget-button">...</span> to set the path 
to [Fiji](https://imagej.net/software/fiji/), see more in the [System requirements](https://mib.helsinki.fi/downloads_systemreq.html#fiji) section.
<br><br>
<span class="widget widget-edit">Imaris installation directory</span>: a text field and <span class="widget widget-button">...</span> 
to set the path to [Imaris](https://imaris.oxinst.com/), see more in the [System requirements](https://mib.helsinki.fi/downloads_systemreq.html#imaris) section.
<br><br>
<span class="widget widget-edit">Java path (R2026b or newer)</span>: the Java that MIB uses for Bio-Formats,
Fiji, Imaris and OMERO; MATLAB R2026b and newer come without Java.
<span class="widget widget-button">Find Java...</span> lists the Java installations found on the computer,
<span class="widget widget-button">Configure Java...</span> connects MATLAB to the selected Java, which takes
effect after restarting MATLAB and MIB. A path changed without pressing
<span class="widget widget-button">Configure Java...</span> is connected when pressing **OK** or **Apply**.
See [Enable Java](../../../getting-started/installation/java.md) for step-by-step instructions.
<br><br>
<span class="widget widget-edit">OMERO installation directory</span>: a text field and <span class="widget widget-button">...</span> to set 
the path to [OMERO](https://omero.readthedocs.io/en/stable/developers/Matlab.html), see more in the [System requirements](https://mib.helsinki.fi/downloads_systemreq.html#omero) section.
<br><br>
<span class="widget widget-edit">Python installation path</span>: a text field and <span class="widget widget-button">...</span> 
button to set the path to Python, required for [SAM](../../panels/segm/segm-sam.md), see more in the [System requirements](https://mib.helsinki.fi/downloads_systemreq_sam2.html) section.
<br><br>
<span class="widget widget-dropdown">Python execution mode</span>: a dropdown to choose how MIB launches the Python
interpreter (used by [SAM](../../panels/segm/segm-sam.md) and other Python-based tools):

- `OutOfProcess`: Python and PyTorch run in a **separate process** with their own GPU (CUDA) context (*default, recommended*).
- `InProcess`: Python runs **inside the MATLAB process**, sharing its GPU context.

!!! warning "Why OutOfProcess is the default"
    In `InProcess` mode Python shares MATLAB's GPU (CUDA) context. Running [DeepMIB](../../../deepmib/index.md)
    training or prediction resets that context (via `gpuDevice`), which frees the GPU memory still held by a
    loaded SAM model. The next SAM click then fails with `CUDA error: an illegal memory access was encountered`,
    and MATLAB must be restarted. `OutOfProcess` isolates Python in its own process, so DeepMIB and SAM no longer
    interfere. Use `InProcess` only as a fallback on systems where the out-of-process Python host fails to launch.

!!! note
    Changing this setting takes effect the next time the Python environment is initialised. If Python is already
    loaded in the current session, restart MIB (or MATLAB) for the new mode to apply.

---

## Keyboard Shortcuts

![Keyboard Shortcuts](images/file-preferences-shortcuts.png){.on-glb align=left width="300"}

Customize key bindings for quick access to MIB actions:

- **Shortcuts Table**: Lists the actions with their shortcuts; changed shortcuts are shown in bold. Click a column header to sort the table.
- **Filter**: Shows only the actions whose category, name or shortcut contain the typed text. Type `Select` to find the actions that switch directly to one of the first nine materials or to a segmentation tool; they have no shortcut until you record one.
- **Record**: Select an action, press **Record**, then press the new key combination; ++esc++ cancels. If another action already uses the combination, you can move it to the selected action.
- **Clear**: Removes the shortcut of the selected action.
- **Reset**: Restores the default shortcut of the selected action.
- **Pressed Key**: A label showing the last key pressed (e.g., ++ctrl++ + ++s++) when the panel is active. Click the panel and press a key to test.
- **Reset all**: Restores all default key shortcuts.

!!! warning
    Ensure the Keyboard Shortcuts panel is selected to capture key presses for testing.

---

## Segmentation Tools

![Segmentation Tools settings](images/file-preferences-segmtools.png){.on-glb align=left width="300"}

Adjust settings for segmentation tools, including interpolation, annotations, and favorites.

<div class="clear-float"></div>

### Annotations

![Segmentation Tools Annotations](images/file-preferences-segmtools-ann.png){align=left}

Customize how annotations appear:

<span class="widget widget-dropdown">Font size:</span>: a dropdown for annotation font size:
  - Options: 1 (pt 8), 2 (pt 10), 3 (pt 12), 4 (pt 14), 5 (pt 16), 6 (pt 18), 7 (pt 20) (default: 1).
<div class="clear-float"></div>
<span class="widget widget-edit">Extra depth to show:</span>: a spinner (minimum 0) to extend annotation visibility 
across slices (*e.g.*, 3 shows annotations 3 slices before and after).
<br><br>
<span class="widget widget-button">Color</span>: a button to pick the annotation color (same as in Colors and Styles).

!!! tip
    Style for the annotations can also be specified in the [Annotation list -> Settings](../../panels/segm/segm-annotations.md#tools-panel) window

### Interpolation

![Segmentation Tools Interpolation](images/file-preferences-segmtools-int.png){align=left}

Configure how MIB interpolates between points:

<span class="widget widget-dropdown">Type</span>: a dropdown to choose the interpolant:

  - `shape`: Best for blobs (default).
  - `line`: Suited for non-closed linear objects.

<span class="widget widget-edit">Number of points</span>: a numeric field for points used in interpolation. 
Higher values improve quality but slow performance.
<br><br>
<span class="widget widget-edit">Line width, px</span>: a numeric field for the thickness of lines in `line` interpolation.

### Favorite Tools

![Segmentation Tools Interpolation](images/file-preferences-segmtools-fav.png){align=left}

Set quick-access segmentation tools:

<span class="widget widget-dropdown">Favorite tool A</span>: a dropdown to select a tool accessed via ++shift+d++:

  - Options: 3D ball, 3D lines, Annotations, Brush, BW Thresholding, 
  Drag & Drop materials, Lasso, MagicWand-RegionGrowing, Membrane ClickTracker, Object Picker, 
  Segment-anything model, Spot (default: Brush).
<br><br>
  - 
<span class="widget widget-dropdown">Favorite tool B</span>: a dropdown to select a tool accessed via ++ctrl+d++:
  - Same options as Favorite tool A (default: Segment-anything model).

---

## Input / Output

![Input / Output Preferences](images/file-preferences-io.png){.on-glb align=left width="300"}

This category configures reading and writing of **OME-Zarr v3** (`.zarr3`) datasets, used by the
BigData and virtual dataset modes.

<div class="clear-float"></div>

### Zarr library

![Preferences, Zarr library](images/file-preferences-io-zarr.png){align=left}

<span class="widget widget-dropdown">Zarr library</span>: a dropdown to select the engine used for
reading and writing zarr data:

- `native`: the bundled **zarrMex** engine - no external dependencies (*default, recommended*).
- `python`: the **zarr-python** library, called through the Python interpreter set in
  [External directories → Python installation path](#external-directories). Requires the `zarr` and
  `numpy` packages installed in that environment. Reading a **remote** (HTTP/HTTPS) store with this
  engine additionally requires `aiohttp` and `requests`, which zarr-python uses to fetch chunks over
  the network:

    ```bash
    "<path-to-python.exe>" -m pip install aiohttp requests
    ```

A short description of the selected library is shown in the label beneath the dropdown. The setting
takes effect immediately on <span class="widget widget-button">OK</span> / <span class="widget widget-button">Apply</span> - no restart needed.

!!! info
    Metadata (array/group creation, attributes, resizing) is always handled by the native engine for
    an identical on-disk structure; only the bulk pixel read/write honours this selection.

    This dropdown applies to **zarr v2 and v3 alike**: it selects an engine, never a format. Both
    engines read and write both formats, and return identical data.

!!! tip "Python is optional"
    Since the `zarrMex` engine gained Zarr v2 support, **no zarr dataset needs Python** - v2 and v3,
    local and remote, image and model. The native engine reads remote stores with HTTP range
    requests. Python is only involved if you deliberately select the `python` engine above, which is
    worth doing only to cross-check a store against the reference implementation.

    The one thing that could override this choice is a store whose compressor declares a setting
    the native engine does not recognise. The engine rejects such an array outright, so MIB reads
    **that array** with zarr-python and reports it in the command window; the rest of the session
    stays native, and only that fallback needs the packages listed above. No store is currently
    known to need it - the optional `checksum` flag some tools write next to the zstd compression
    level used to trigger it, and the engine now accepts it.

<div class="h3-like"> Chunk cache</div>

<span class="widget widget-edit">Chunk Cache</span>: memory, in megabytes, held for decoded zarr
chunks (*default: 512*). Applies to zarr v2 and v3, local and remote, both engines.

A chunk is the smallest unit a zarr store hands over, and volumes are commonly chunked for 3D
access rather than for browsing one plane at a time - `64 x 128 x 128` is typical, meaning **every
chunk carries 64 slices**. Without a cache each slice change re-fetches and re-decodes those chunks
and keeps only one plane of each. With it, the other 63 slices are already in memory.

The effect is dramatic on a remote store and still worthwhile locally, where it saves the decode
rather than the download. Measured on a remote OME-Zarr v2 volume at full resolution: **~2 s per
slice change without the cache, ~0.01 s with it**, and panning back to a region already visited is
equally free.

Set it to **0** to disable caching entirely - the escape hatch on a machine short of memory. When
the budget is reached the least recently used chunks are dropped, so the figure is a ceiling, not an
allocation. Lowering it releases the memory as soon as
<span class="widget widget-button">Apply</span> is pressed.

The same value can also be changed in the [Import from URL / Zarr](home-importfromurl.md) dialog,
where it takes effect without pressing Apply.

!!! tip
    512 MB holds roughly eight full-resolution screenfuls of a `64 x 128 x 128` store. Raise it if
    you work at full resolution on a remote dataset and have the RAM; there is no benefit in setting
    it larger than the volume you actually browse.

<div class="h3-like"> Smoothing</div>

<span class="widget widget-checkbox">Smoothing</span>: a checkbox controlling how a segmentation edit
made at a low-magnification (zoomed-out) level of a **BigData** model is propagated into the
higher-resolution pyramid levels (*default: enabled*).

- When **enabled**, coarse edits are reconstructed with a signed-distance transform so boundaries
  appear as smooth curves instead of blocky steps when you zoom in.
- When **disabled**, a faster nearest-neighbour upsampling is used, leaving blockier boundaries.

!!! note
    Smoothing rounds the staircase pattern of a coarse edit but cannot add detail finer than the
    level you drew at — draw at a higher magnification for crisp boundaries.

---

## Fine-tuning

![Input / Output Preferences](images/file-preferences-finetune.png){.on-glb align=left width="300"}

This category collects small settings that change *how much* an existing action does, for example
how strongly the ++q++ / ++w++ keys and the mouse wheel zoom, or how many slices the arrow keys
skip. Settings changed from their default are shown in bold.

<div class="clear-float"></div>

!!! tip
    For a smooth zoom with the ++q++ / ++w++ keys, set **Zoom step of the Q/W keys** to `1.05`
    or `1.1`; the default `2` doubles or halves the magnification.

---

*Back to [MIB](../../../index.md) | [User Interface](../../index.md) | [Ribbon](../index.md) | [Home](index.md)*
