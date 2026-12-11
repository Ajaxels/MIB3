# Object classes

![Object classes dialog](images/object_classes_dlg.png){.on-glb align=left width="300"}

In a model with more than 255 materials every object has its own index. An object class gives
objects a name, such as a cell type or an organelle. The materials table of the
[Segmentation panel](../../panels/segm/index.md) shows the class after the index, for example
*1235 (Cell type A)*.

Object classes are available only when <span class="widget widget-checkbox">3D</span> is ticked in
the Segmentation panel. When the numbering of the objects restarts on every slice, one index means
a different object on each slice and cannot have a class.

Classes are edited in the **Object classes** window. Open it from the Model ribbon:
**Materials** -> **Object classes**, or right-click the materials table and choose
*Materials...* -> *Object classes...*.

Press ++ctrl+z++, in the main window or in the **Object classes** window, to undo a change of the
classes.

## Give a class to one object

![Rename object class name](images/object_classes_rename.png){.on-glb align=right width="300"}

1. Select the material slot that holds the object, or point at the object and press ++ctrl+f++.
2. Press ++f2++ and type the name into <span class="widget widget-edit">Object class (empty = no class):</span>.
3. In <span class="widget widget-dropdown">Apply the class to:</span> choose what the name is for:
    - *this object only* - the object in the slot;
    - *range ...* - all indices of a range that contains the object;
    - *all objects of class ...* - renames the class for every object that has it.

Leave the name empty to remove the class.

## Give a class to a range of indices

When objects of one kind are painted with indices from a planned range, for example cells of type A
as 1000 to 1999, give the class to the whole range at once: in the **Object classes** window press
<span class="widget widget-button">Add range...</span>. The window also opens with
<span class="widget widget-button">Classes...</span> in the dialog opened with ++f2++.

A range inside another range overrides it for its own indices: the range 1000-2000 of
*Cell type A* can hold object 1235 of *Cell type B*. A range with an empty class takes its indices
out of the range around it. Ranges may lie inside each other, but must not partly overlap.

In the **Object classes** window, typing the name of an existing class into another class merges
the two classes.

## Give a class to the selected objects

After a watershed or a deep-learning segmentation the object indices say nothing about the objects.
To classify such objects:

1. Select the objects of one kind: paint over them with the brush, or select them in the
   [Quantification](../mask/mask-stats.md) table.
2. In the **Object classes** window press <span class="widget widget-button">From layer...</span>,
   choose *Selection* in <span class="widget widget-dropdown">Objects under:</span> and type the
   class name.

Every object that touches the Selection on any slice gets the class, even when only part of it is
inside the Selection. Clear the Selection before you mark the objects of the next class.

To use objects marked in the Mask instead, choose *Mask* in
<span class="widget widget-dropdown">Objects under:</span>.

??? example "Example: the selected objects get a class"

    ![The selected objects get a class](images/object_classes_from_layer.png){.on-glb}

In the BigData mode, where the Selection or Mask was painted at a different zoom than the objects,
an object counts as touching it when it does so at the finer of the two zoom levels. Objects that
only come near the Selection or Mask may then get the class too.

## Colors

![Object classes context menu](images/object_classes_colors.png){align=right}

Each class has a color, shown in the **Object classes** window; click the color to change it. When an
object gets a class, loses it or its class changes color, the object is recolored at once. An object
that loses its class gets a random color. Right-click a class to swap its color with another class or
to give it a random color; select two classes to swap their colors with each other.

Tick <span class="widget widget-checkbox">Vary colors per object</span> to give each object its own
lighter or darker shade of its class color, so touching objects of one class can be told apart.
Untick it to give all objects of a class the class color again.

The color schemes of the color wheel button of the [Segmentation panel](../../panels/segm/index.md)
(right-click it) color the classes: the first class in the classes table gets the first color of the
scheme, and so on. Objects without a class keep their colors.

## Measuring objects of each class

To measure the objects of one class, open [Quantification](../mask/mask-stats.md) (Model ribbon,
**Quantify**) and choose the class, for example *Class: Goblet*, in
<span class="widget widget-dropdown">Material</span>. Objects of other classes and objects without a
class are not measured.

To measure all objects, choose *Model* instead. The exported Excel or CSV file then has a *Class*
column with the class of each object.

## Convert to a model with materials

<span class="widget widget-button">To materials...</span> makes a model with one material per
class, named after the class and colored with its color; objects without a class become Exterior.

To convert only some classes, select them in the classes table first and keep *Selected* in
<span class="widget widget-dropdown">Classes:</span>. Objects of the other classes then become
Exterior too.

In <span class="widget widget-dropdown">Put the result into:</span> choose:

- *this model* - the model of the dataset is converted. The object indices are lost; press
  ++ctrl+z++ to get them back.
- another buffer - the dataset is copied there, and the copy gets the new model. The model with the
  objects stays unchanged. A dataset already open in that buffer is closed without saving.

A model with materials holds up to 255 classes.

??? example "Example: objects with classes converted to a model with materials"

    ![Objects with classes converted to a model with materials](images/object_classes_to_materials.png){.on-glb}

In the BigData mode the result is a new model store with up to 63 materials, saved where you
choose. The model with the objects stays on disk unchanged; load it again to return to it.
++ctrl+z++ does not undo this conversion.

## Save and load the classes

<span class="widget widget-button">Save</span> writes the ranges to a CSV file with the columns
*First*, *Last* and *Class*, which can be edited in a spreadsheet;
<span class="widget widget-button">Load</span> reads such a file and adds its ranges to the
current classes or replaces them.

## Keeping the classes

Object classes are saved with the model in the MIB *.model* format and in BigData model stores.

Objects keep their classes when the model is squeezed or compacted, and the pieces of a split
object get its class. Squeezing a model with several time points removes the object classes.
