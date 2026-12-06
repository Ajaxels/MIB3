# Animation editor

---

## Overview

![Animation editor](images/menuFileRenderingMIB_AnimationEditor.png){.on-glb align=left width="360"}

The Animation editor makes movies in which the camera moves around the dataset while the display
settings change. For example, the view can turn around a cell while a slice moves through it and
one of the materials slowly appears.

<div class="clear-float"></div>

Open the editor with <span class="widget widget-button">Animation</span> on the *Viewer* tab of
**3D Controls**, or with **Tools -> Animation editor** in its menu. The editor works together with
the **3D Viewer** window: the 3D Viewer always shows the scene at the moment selected in the
editor, and the movie is recorded from it.

The editor window has four parts, described in the sections below:

1. [Top controls](#top-controls): add camera keyframes and rotations, set the length of the movie,
   move through time, preview and record.
2. [Timeline](#timeline): shows what happens when.
3. [Properties](#properties): the settings of the item selected in the timeline.
4. [Bottom buttons](#bottom-buttons): start a new animation, load, save, and make the movie.

Closing the editor does not lose the animation: it is kept as long as the 3D viewer is open. To
keep it for later, save it to a file with <span class="widget widget-button">Save</span>.

---

## Camera path and viewer properties

An animation has two independent parts that play at the same time.

**The camera path** is the top row of the timeline, *Camera*. It describes where the camera is and
where it looks. Each camera keyframe stores the view of the 3D Viewer at the moment it was added:
the position of the camera, the point it looks at, which direction is up, and the zoom.

![Camera](images/menuFileRenderingMIB_camera.png)

- Between two camera keyframes the camera moves along an arc around the point it looks at
  (*Orbit*), the way you would walk around a table to look at an object on it from another side.
  The camera does not cut through the volume, and its distance and zoom change smoothly. If the
  two keyframes look at different points, the camera also glides from the first point to the
  second, so you can travel from one structure to another and zoom in on it.
- A **rotation** turns the camera around the dataset by a given angle, for example one full turn
  of 360 degrees.
- Before the first camera keyframe the movie shows the view of the first keyframe, and after the
  last one the view of the last keyframe.

**Viewer properties** are the rows below the camera row. Each row is one setting of **3D
Controls**, for example the colormap, the transparency of a material or the position of a slice.
They are added with the <span class="widget widget-button">Record</span> button (see
[Making an animation](#making-an-animation)).

![Camera](images/menuFileRenderingMIB_properties.png)

- Numbers and colors change gradually from one keyframe to the next.
- On/off settings (for example *Show box*) and settings chosen from a list (for example the
  *Renderer*) change at once, at the moment of the next keyframe.

Because the two parts are independent, a property keyframe does not need a camera keyframe at the
same moment. For example, the camera can circle once around a cell during 10 seconds, while the Z
slice moves from the bottom to the top of the volume during the same 10 seconds, and a material
fades in between 4 and 6 seconds.

These settings of **3D Controls** can be animated:

| Tab | Settings |
|-----|----------|
| Viewer | Ambient light, Diffuse light, Show scale bar, Show orientation axes, Show box, Background color, Background gradient color, Background gradient |
| Volume | Renderer, Iso-value, Gradient opacity, Show volume, Transparent volume, Colormap, Invert colormap, Black point, White point, Alpha curve, X, Y and Z slices |
| Model | Overlay rendering style, Hide all materials, and for each material its transparency (Alpha) and Show |
| Surfaces | Hide all surfaces, and for each surface its transparency (Alpha) and Show |

The view itself (camera position, zoom) is not a viewer property: set it with camera keyframes.

---

## Making an animation

1. Prepare the scene: set the view in the 3D Viewer and the settings in **3D Controls** as they
   should be at the start of the movie.
2. In the editor, set the length of the movie in <span class="widget widget-edit">Duration, s</span>.
3. **Camera path**:
    1. Move the playhead to the start of the movie with the first-frame button (or the ++home++ key)
       and press <span class="widget widget-button">Add keyframe</span>.
    2. Move the playhead to a later moment: click on the timeline at that time, or type the time
       into <span class="widget widget-edit">Playhead time / frame</span>.
    3. Change the view in the 3D Viewer with the mouse (rotate, zoom, move) and press
       <span class="widget widget-button">Add keyframe</span> again.
    4. Repeat for as many views as you need.
4. **Rotation**: to turn around the dataset, move the playhead to the moment where the turn should
   start and press <span class="widget widget-button">Add rotation</span>. Everything on the camera
   row after this moment moves later by the length of the rotation.
5. **Viewer properties**:
    1. Press <span class="widget widget-button">Record</span>.
    2. Move the playhead to a moment and change a setting in **3D Controls**. The editor adds a row
       for this setting (if there is none yet) and a keyframe with the new value at the playhead.
       The first time a setting is changed, the editor also keeps its old value at the start of
       the movie, so the setting changes at the playhead and not slowly from the beginning.
    3. To make a setting change gradually between two moments, record it at both: for example, to
       move the Z slice from slice 10 at 2 seconds to slice 200 at 8 seconds, set the Z slice to 10
       with the playhead at 2 seconds, and to 200 with the playhead at 8 seconds.
    4. Press <span class="widget widget-button">Record</span> again to switch recording off.
6. Press the play button to preview the animation in the 3D Viewer.
7. Press <span class="widget widget-button">Make movie</span> to record the movie, and
   <span class="widget widget-button">Save</span> to keep the animation for later.

!!! warning
    Switch <span class="widget widget-button">Record</span> off when you have finished recording.
    While it is on, every change you make in **3D Controls** becomes part of the animation.

!!! tip
    To keep a setting unchanged until a certain moment and only then let it change, right-click its
    row at that moment and choose **Add keyframe here**: the editor adds a keyframe with the
    current value of the setting.

---

## Top controls

![Top controls of the Animation editor](images/menuFileRenderingMIB_AnimationEditor_TopControls.png){.on-glb}

- <span class="widget widget-button">Add keyframe</span>: add a camera keyframe with the current
  view of the 3D Viewer at the playhead. A camera keyframe already at this moment is replaced.
- <span class="widget widget-button">Add rotation</span>: insert a rotation of the camera at the
  playhead. A dialog asks for:
    - **Angle, degrees**: 360 makes one full turn.
    - **Direction**: clockwise or counterclockwise, as seen when looking along the rotation axis
      from its end; for *Camera up*, as seen from above.
    - **Axis**: *Camera up* turns the dataset around the vertical direction of the screen, like an
      object on a turntable; *X*, *Y* and *Z* turn it around the axes of the dataset.
    - **Duration, seconds**: how long the turn takes.
- <span class="widget widget-edit">Duration, s</span>: the length of the movie. When the new length
  is shorter than the animation, the editor asks whether to remove the keyframes after the new end.
- <span class="widget widget-edit">FPS</span>: the number of frames per second, used for the preview
  and offered for the movie. Keyframes keep their times when FPS changes.
- <span class="widget widget-edit">Playhead time / frame</span>: the moment shown in the 3D Viewer,
  in seconds and as a frame number. Type a value to move the playhead there.
- <span class="widget widget-edit">Start time, s</span> and
  <span class="widget widget-edit">End time, s</span>: the part of the animation that is previewed
  and made into a movie. It is shown as a blue bar along the top of the time ruler. Use it to check
  or make a movie of a piece of a long animation.

The row of buttons, from left to right:

| Button | What it does | Key |
|--------|--------------|-----|
| First frame | move the playhead to the start of the movie | ++home++ |
| Previous frame | move the playhead one frame back | ++arrow-left++ |
| Play / Stop | preview the animation in the 3D Viewer, or stop the preview | ++space++ |
| <label class="widget widget-checkbox">Loop</label> | when checked, the preview starts again from the beginning after the end | |
| Next frame | move the playhead one frame forward | ++arrow-right++ |
| Last keyframe | move the playhead to the last keyframe | ++end++ |
| Previous keyframe | move the playhead to the previous keyframe | ++shift+arrow-left++ |
| Next keyframe | move the playhead to the next keyframe | ++shift+arrow-right++ |
| Record | when on (red), changes made in **3D Controls** are added to the animation at the playhead | |
| Fit | show the part of the timeline between *Start time* and *End time* | |
| Undo / Redo | take back the last change of the animation, or repeat it | ++ctrl+z++ / ++ctrl+y++ |

---

## Timeline

![Timeline of the Animation editor](images/menuFileRenderingMIB_AnimationEditor_Timeline.png){.on-glb}

The timeline shows the animation from left to right in time, with a time ruler on top. The left
column names the rows: the camera row first, then one row for each recorded viewer property.

- **Camera row**: diamonds are camera keyframes, blue boxes are rotations (labelled with the axis
  and the angle), and the line between them is the camera moving from one to the next.
- **Property rows**: diamonds are keyframes, labelled with their values; for colors, squares filled
  with the color. The line between two keyframes shows how the value changes: a solid line for a
  gradual change, a dash-dot line for an *Exponential* change, a dashed line when the value stays
  the same and jumps at the next keyframe (*Step*).
- A grey row is a property that is switched off (see [Viewer property](#properties)). A row marked
  *(missing)* belongs to a setting that does not exist in **3D Controls** now, for example a
  surface that was removed or a material of another model.

Mouse:

- <mouse class="left"></mouse> on an empty place or on the ruler: move the playhead there; the 3D
  Viewer shows the scene at that moment. Keep the button pressed and move the mouse to run through
  the animation.
- <mouse class="left"></mouse> on a keyframe, a rotation or the line between two keyframes: select
  it and show its settings in the [Properties](#properties) tabs.
- Drag a keyframe or a rotation to move it in time. Drag the right end of a rotation to make it
  longer or shorter.
- Double-click a keyframe or a rotation to move the playhead to it.
- <mouse class="right"></mouse>: open a menu for the item under the mouse (see below).
- Mouse wheel: zoom in and out in time. ++shift++ + wheel: move the visible part left and right.
  ++ctrl++ + wheel, or the wheel over the names column: scroll the rows up and down.

![Right-click menu](images/menuFileRenderingMIB_AnimationEditor_context.png){.on-glb align=right width="280"}

**Right-click menu** (only the items that fit the clicked item are shown):

- **The value of a property keyframe**, at the top: change the value directly. A number opens a
  small dialog, an on/off setting and a setting from a list show a submenu, a color opens the color
  picker.
- **Jump to**: move the playhead to the keyframe or rotation.

<div class="clear-float"></div>

- **Add keyframe here**: in the camera row, add a camera keyframe with the current view of the 3D
  Viewer; in a property row, add a keyframe with the current value of the setting in **3D
  Controls**. The ++a++ key does the same at the playhead.
- **Update from the current view**: replace the keyframe with the current view of the 3D Viewer or
  with the current value of the setting.
- **Interpolation**: how a property changes on the way to the next keyframe:
    - *Linear*: evenly, by the same amount every frame.
    - *Exponential*: by the same proportion every frame. Use it for values that differ many times,
      for example a transparency going from 0.01 to 1, which with *Linear* would look as if it
      jumped at the start.
    - *Step*: the value stays the same and changes at the next keyframe.
- **Transition speed**: how the change is spread in time: *Constant*, *Slow start*, *Slow end*, or *Slow start
  and end*. A slow start and end make the camera movement look smooth and natural.
- **Delete**: remove the keyframe or the rotation (also the ++delete++ key).

Other keys: ++plus++ / ++minus++ zoom the timeline in and out, ++page-up++ / ++page-down++ scroll
the rows.

---

## Properties

The tabs under the timeline show the item selected in the timeline; the matching tab opens when you
click an item.

![Properties tabs of the Animation editor](images/menuFileRenderingMIB_AnimationEditor_Properties.png)

**Camera keyframe** tab:

- <span class="widget widget-edit">Time point, s</span>: the moment of the keyframe. Type a new time
  to move it.
- <span class="widget widget-button">Jump to</span>: move the playhead to the keyframe.
- <span class="widget widget-button">Update from view</span>: replace the keyframe with the current
  view of the 3D Viewer. Use it after adjusting the view at the keyframe.
- <span class="widget widget-button">Clear track</span>: remove all camera keyframes and rotations.

**Keyframe** tab, for a keyframe of a viewer property:

- <span class="widget widget-edit">Time point, s</span>: the moment of the keyframe.
- <span class="widget widget-edit">Value</span>: the value of the setting at this keyframe, as a
  number, a list, a checkbox, or the <span class="widget widget-button">Color</span> button.
- <span class="widget widget-button">Update from view</span>: take the current value of the setting
  from **3D Controls**.

**Segments** tab, for the line between two keyframes:

- <span class="widget widget-dropdown">Interpolation</span>: *Orbit* for the camera; *Linear*,
  *Exponential* or *Step* for a viewer property (see [Timeline](#timeline)).
- <span class="widget widget-dropdown">Transition speed</span>: *Constant*, *Slow start*, *Slow end*
  or *Slow start and end*.

**Rotation** tab:

- <span class="widget widget-edit">Start, s</span> and <span class="widget widget-edit">Duration, s</span>:
  when the rotation starts and how long it takes.
- <span class="widget widget-dropdown">Rotation axis</span>: *Camera up*, *X*, *Y* or *Z*, as in
  [Add rotation](#top-controls).
- <span class="widget widget-edit">Rotation angle</span>: in degrees; a negative angle turns the
  other way.
- <span class="widget widget-dropdown">Transition speed</span>: *Slow start and end* lets the turn
  start and stop gently.

**Viewer property** tab, for a whole property row:

- <label class="widget widget-checkbox">enable property</label>: when unchecked, the animation
  leaves this setting as it is and the row turns grey. Use it to compare the movie with and without
  the change, without deleting the keyframes.
- <span class="widget widget-button">Delete property</span>: remove the row with all its keyframes.

---

## Bottom buttons

![Bottom buttons](images/menuFileRenderingMIB_AnimationEditor_bottom.png)

- <span class="widget widget-button">Help</span>: open this page.
- <span class="widget widget-button">New</span>: start an empty animation. Undo brings the previous
  animation back.
- <span class="widget widget-button">Load</span>: load an animation from a file. Animation files of
  earlier MIB versions (`.animation`) can be loaded too: their camera keyframes are spread evenly
  over the movie, and the camera path may differ slightly from the old one.
- <span class="widget widget-button">Save</span>: save the animation to a file. The file name is
  asked only the first time; ++ctrl+s++ does the same, and ++ctrl+shift+s++ saves under a new name.
- <span class="widget widget-button">Make movie</span>: open the [movie maker](home-makevideo.md) to
  record the part of the animation between *Start time* and *End time*.
- <span class="widget widget-button">Close</span>: close the editor. The animation is kept while the
  3D viewer is open.

---

*Back to [MIB](../../../index.md) | [User interface](../../index.md) | [Ribbon](../index.md) | [Home](index.md) | [MIB 3D Viewer](home-mib3Dviewer.md)*
