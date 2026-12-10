# Normalize Layers

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Image](index.md)*

---

![Normalize layers dialog](images/menuImage-contrast-norm.png){.on-glb align=left width="320"}

Normalizes image intensities slice-by-slice across Z or time to reduce illumination variation.

<div class="h4-like">Demonstration</div>

- [:fontawesome-brands-youtube:{.red-color} Image normalization tutorial](https://youtu.be/MmBmdGtuUdM)


<div class="clear-float"></div>

<span class="widget widget-dropdown">Target</span>: what to normalize:

- **Z stack**: normalize each Z-slice to a common mean and standard deviation.
- **Time series**: normalize each time frame; controlled by <span class="widget widget-dropdown">Time series normalization</span> - either *Based on current 2D slice* or *Based on complete 3D stack*.
- **Masked area**: compute normalization coefficients only from the masked region (see <span class="widget widget-dropdown">Mask layer</span>).
- **Background**: shift each slice so that the mean intensity of the masked background area matches the dataset mean.

<span class="widget widget-dropdown">Mode</span>:

- **Automatic**: coefficients (mean and std) are computed from the data.
- **Manual**: use the fixed target <span class="widget widget-edit">Mean</span> and <span class="widget widget-edit">Std</span> values.
  Press <span class="widget widget-button">Measure</span> to take these values from the current dataset,
  from the part selected in <span class="widget widget-dropdown">Target</span>; the image is not changed.
  Then switch to another dataset and press <span class="widget widget-button">Normalize</span> to give it
  the same intensities.

    On an image with several color channels, <span class="widget widget-button">Measure</span> takes
    the values of each channel separately and ticks
    <span class="widget widget-checkbox">per-channel values</span>. To see or change the values of one
    channel, select that channel in <span class="widget widget-dropdown">Color channel</span>. To
    normalize all channels, each with its own values, select `All channels` before pressing
    <span class="widget widget-button">Normalize</span>; MIB lists the values of each channel and asks
    to continue. Untick <span class="widget widget-checkbox">per-channel values</span> to give every
    channel the same Mean and Std.
- **Mapping**: give a whole set of images the same fixed correction,
  `output = Gain × input + Offset`, so that they match a reference image. Gain and Offset are
  measured once on a few marked images; the other images need no marking. See
  [Mapping](#mapping) below.
- **BasedOnSlice**: use the slice specified by <span class="widget widget-edit">Reference slice No</span> as the normalization reference.

<span class="widget widget-dropdown">Color channel</span>: channels to normalize (`All channels`, `Shown channels`, or a specific channel).

<span class="widget widget-dropdown">Exclude</span>: pixels to exclude from mean/std calculations - `Whole range`, `Exclude blacks`, or `Exclude whites`.

<span class="widget widget-dropdown">Mask layer</span> *(Masked area, Background and Mapping)*: `selection` or `mask` layer used to define the region.

??? info "Normalization algorithm"

    1. Calculate mean intensity and standard deviation (std) for the whole dataset.
    2. Calculate mean and std for each slice.
    3. Shift each slice by the difference between its mean and the dataset mean; stretch by the ratio of dataset std to slice std.

    For 4D datasets, normalization can be done across time.<br>
    For Z-stacks, black or white pixels can be excluded from the statistics.

## Mapping

Use **Mapping** when many images were taken under the same conditions, for example photos of book
pages, and all of them need the same correction to match a reference image, but only a few of them
can be marked. The correction is measured once on marked areas and then applied unchanged to every
image of the set.

Every pixel of the image is changed as

`output = Gain × input + Offset`

<span class="widget widget-edit">Gain</span> stretches (above 1) or compresses (below 1) the
contrast, and <span class="widget widget-edit">Offset</span> then makes the image brighter (positive)
or darker (negative). For example, with Gain 1.2 and Offset -15, a pixel of 100 becomes 105 and a
pixel of 200 becomes 225. Each color channel has its own Gain and Offset. The result is rounded and
kept within the range of the image, 0-255 for an 8-bit image: values above 255 become 255. All
slices and time points of the image get the same correction.

The correction is the same over the whole image: it does not even out lighting that is brighter on
one side of the image than on the other.

**Measure Gain and Offset**

1. Open the reference image in one container. Open the images to correct in another container,
   either all of them as one stack (one image per slice) or a single image of the set.
2. Mark areas with the same kind of content in the reference and in one image to correct, using the
   selection or the mask. For book pages, mark the page and leave out the background. The two areas
   do not need the same size or position. In a stack, mark one slice, or a few to cover more
   content; slices without marks are not used for the measurement.
3. Make the container with the images to correct the active dataset and open **Normalize layers**.
4. Set <span class="widget widget-dropdown">Mode</span> to `Mapping`, choose the marked layer in
   <span class="widget widget-dropdown">Mask layer</span>, and choose the container of the reference
   in <span class="widget widget-dropdown">Reference image</span>.
5. Press <span class="widget widget-button">Measure</span>. The image is not changed. On a color
   image, select a channel in <span class="widget widget-dropdown">Color channel</span> to see its
   Gain and Offset.

**Correct the images**

1. With `All channels` selected, press <span class="widget widget-button">Normalize</span>. Every
   slice of the active dataset is corrected, marked or not. On a color image, MIB lists the Gain and
   Offset of each channel and asks to continue.
2. If the images of the set are in separate files, open the next one and press
   <span class="widget widget-button">Normalize</span> again; it needs no marking. To correct many
   files at once, use **Contrast -> Normalize layers** in a batch protocol.

Gain and Offset are kept until <span class="widget widget-button">Measure</span> is pressed again;
they can also be typed in.

??? info "How Measure finds Gain and Offset"

    For each color channel, Measure collects the pixels of the marked area of the reference and of
    the active image, from all marked slices of the shown time point. In each area it finds three levels:
    the dark level (5% of the pixels are darker), the middle level (the median) and the bright level
    (95% of the pixels are darker). Gain and Offset are chosen so that the three levels of the active
    image, after the correction, come as close as possible to those of the reference (a straight
    line fitted through three points).

    These levels do not depend on how many pixels are marked, so the two areas can differ in size,
    and a few odd pixels at the edge of an area hardly change them. Measure reports an error when an
    area is empty, when the marked area of the active image has a single intensity, or when the
    result would make bright parts dark (Gain below 0.0001).

## BigData datasets

On a [BigData](../../../getting-started/dataset-types/index.md#bigdata) dataset only **Z stack** and
the **Mapping** mode are available. For **Z stack**, the mean and std of each slice are computed
from a sample of its rows. The normalized image is written to a new OME-Zarr store, as for the
[image filters](image-filters.md#bigdata-datasets). For **Mapping**, press
<span class="widget widget-button">Measure</span> on regular (not BigData) images, then switch to the
BigData image and press <span class="widget widget-button">Normalize</span>.

---

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Image](index.md)*
