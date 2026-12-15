function Manual_Alignment(obj, parameters)
% MANUAL_ALIGNMENT - Start the Manual alignment session in the image view, or apply it.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.Manual_Alignment(parameters)
%
% Called by :meth:`continueBtn_Callback` for ``Algorithm = 'Manual'`` and
% ``'Color channels, manual'``. The first call starts an interactive session,
% the second call (Continue pressed while the session runs) applies it through
% :meth:`manualApply`.
%
% **Two kinds of session** (``obj.manual.kind``), which differ only in what a
% *pair* is (:func:`manualPairSource`) and in how it is applied:
%
%   - ``'slices'`` (``Manual``) - pair ``k`` = slice ``k + 1`` moved onto slice
%     ``k``, in channel ``colorCh``; described below
%   - ``'channels'`` (``Color channels, manual``) - the channel selected in
%     ``ColorChannel`` is the reference, every other channel is a moving
%     channel, pair ``k`` = moving channel ``movingChannels(k)``. Both images
%     of the pair come from the shown slice; browsing slices keeps the pair
%     and shows it on another slice, so the match can be checked through the
%     stack. ``Enter`` (or the last anchor) goes to the next channel. Each
%     channel gets **one** transform for every slice and time point, applied
%     in place on the original canvas (always cropped, nothing else of the
%     dataset changes - :meth:`manualApply`). Needs at least 2 channels; not
%     available for BigData
%
% **The session.** Slices are aligned pair by pair: slice ``z + 1`` (the
% *moving* slice) to slice ``z`` (the *reference*). The image view shows both
% slices as an overlay - reference green, moving magenta at 50 % in the
% ``Falsecolor`` overlay, both grey in ``Blend`` - and the mouse moves the
% moving slice. Each pair keeps its own transform ``P`` (3x3, column
% convention, maps moving data coordinates ``[x; y; 1]`` to reference data
% coordinates). Nothing is written to the dataset during the session; on apply
% the transforms are chained, so every slice after ``z + 1`` follows slice
% ``z + 1``.
%
% ``TransformationType``, each reached through its minimal set of point pairs
% (details in :meth:`manualButtonDown`):
%
%   - ``'translation'`` (1 point) - left-button drag shifts the moving slice;
%     Shift+click correlates a ROI around the click (:meth:`manualCorrelate`);
%     the shift is rounded to whole pixels on release
%   - ``'rigid'`` (2 points), ``'similarity'`` (2), ``'affine'`` (3) -
%     left-button drags change the transform and can be repeated; a
%     right-button click (no movement) fixes an anchor. 0 anchors: a drag
%     translates; 1 anchor A: a drag rotates about A (``rigid``) or rotates
%     and scales about A (``similarity``, ``affine``); 2 anchors A, B
%     (``affine``): a drag moves the grabbed point with A and B fixed. At every
%     stage Shift+click correlates under the cursor and moves the point to its
%     match by the same rule, so a roughly rotated / scaled slice can be
%     finished by correlation. The right click that completes the point set
%     (2nd, 2nd, 3rd) accepts the pair. Ctrl+click on an anchor removes it,
%     also on a pair accepted earlier (browse back to it), which Ctrl+Z
%     cannot reach once later pairs were changed
%
% Keys while the session runs (:meth:`manualKeyPress`): ``Enter`` accept the
% pair and go to the next one, ``Esc`` cancel a drag or remove the last anchor,
% ``Ctrl+Z`` undo the last change, ``Space`` show / hide the moving slice,
% ``R`` reset the pair. The slice keys and slider still browse: the session
% always works on the pair (shown slice, shown slice + 1). A right-button drag
% pans as usual (:meth:`manualButtonDown`); Shift + mouse wheel resizes the
% Shift+click area (:func:`manualReassertMouse`).
%
% While the session runs the Continue button reads ``Apply`` and the Close
% button ``Cancel`` (ends the session without applying, after a confirmation
% when pairs were aligned). The correlation area, search radius and overlay
% colours are in ``obj.manualSettings``, edited by :meth:`manualSettingsDlg`.
%
% **Takeover.** The session owns ``WindowButtonDownFcn`` and
% ``WindowButtonMotionFcn`` of the image document and registers
% ``MibController.keyPressOverride`` - the same pattern as
% ``InstanceEditor.setPickMode`` / ``setShortcutMode``. ``disableSegmentation``
% is set so no segmentation tool acts on a click. Everything is given back by
% :meth:`manualStop`, which ``closeWindow``, a change of algorithm and a new
% dataset all call.
%
% Requirements: a :class:`controllers.MibController` handle (passed by the
% ribbon), a Z-stack of at least 2 slices shown in the XY orientation, no time
% points. Batch mode and HDD mode are rejected in :meth:`continueBtn_Callback`.
%
% **BigData.** The session works the same on a BigData dataset; only the pixel
% access differs. Nothing is cached and no whole slice is read: the overlay and
% the Shift+click correlation read regions from the store at the pyramid level
% on screen (:func:`manualReadRegion`, :meth:`manualRender`,
% :meth:`manualCorrelate`). All transforms, anchors and mouse positions stay in
% full-resolution (level 0) coordinates, which ``convertDataToMouseCoordinates``
% uses for BigData too. Applying writes a new aligned store
% (:meth:`manualApply`, :meth:`applyAlignmentBigData`); the output path is
% checked by :meth:`continueBtn_Callback` before the session starts.
%
% Input Arguments:
%   - **parameters** - struct built by :meth:`continueBtn_Callback`; reads
%     ``colorCh`` at the start, and the whole struct at apply time.
%
% Session state (``obj.manual``):
%
%   - ``.id`` - dataset index the session belongs to
%   - ``.imageDocument`` - the :class:`controllers.MibImageDocument` taken over
%   - ``.height``, ``.width``, ``.depth`` - dataset dimensions (full resolution)
%   - ``.isBigData`` - ``true`` for a BigData dataset (pixels read from the store)
%   - ``.kind`` - ``'slices'`` or ``'channels'``; ``.algorithm`` - the Algorithm
%     item that started the session (selecting another one ends it)
%   - ``.colorChannel`` - channel shown in the overlay (``'slices'``)
%   - ``.referenceChannel``, ``.movingChannels`` - reference channel and the
%     channels aligned to it, one per pair (``'channels'``)
%   - ``.pairs`` - struct: ``.matrix`` / ``.anchors`` ``{numberOfPairs, 1}``
%     cells (``P`` and the ``[n x 2]`` anchor points of pair ``k``, reference
%     coordinates), ``.changed`` ``[numberOfPairs, 1]`` logical;
%     ``numberOfPairs`` = ``depth - 1`` (``'slices'``) or the number of moving
%     channels (``'channels'``)
%   - ``.pair`` - index of the shown pair
%   - ``.z`` - shown slice: the reference slice of the pair (``'slices'``,
%     always equal to ``.pair``), the slice both channels are read from
%     (``'channels'``)
%   - ``.history`` - struct array (``.pair``, ``.matrix``, ``.anchors``) of
%     states before each change, for Ctrl+Z
%   - ``.saved`` - figure callbacks, pointer, flags and button texts to give back
%   - ``.listeners`` - model listeners of the session
%   - ``.graphics`` - overlay handles (see :meth:`manualRender`)
%   - ``.cache``, ``.texture``, ``.dataToAxes`` - render state (see :meth:`manualRender`)
%   - ``.drag`` - ``[]`` or the drag in progress (``.cancelFcn``)
%   - ``.movingVisible`` - ``false`` while Space hides the moving slice
%   - ``.savedViewPort`` - ``image.viewPort`` of the dataset at the start, put
%     back by :meth:`manualStop`; ``[]`` when the dataset was replaced
%
% **Contrast.** The overlay is scaled with the dataset's ``image.viewPort``
% (min, max, gamma of the channel of each image of the pair) on every render
% (:meth:`manualRender`),
% so the Display dialog of the Selection panel (``DisplayAdjust``, which writes
% ``viewPort`` and fires ``ShowImage``) adjusts the overlay while the session
% runs. The change is kept to the session: ``viewPort`` is copied here and
% restored by :meth:`manualStop`, also after apply, and an open Display dialog
% is refreshed to the restored values.

% Updates
%

if ~isempty(obj.manual)
    obj.manualApply(parameters);
    return;
end

parentFig = obj.view.gui;
if isempty(obj.mibController) || ~isvalid(obj.mibController)
    utils.dlgs.showErrorDialog(parentFig, ...
        'The Manual mode needs the image view: open Alignment from the Dataset tab of the ribbon.', 'Alignment');
    return;
end

algorithm = obj.BatchOpt.Algorithm{1};
if strcmp(algorithm, 'Color channels, manual')
    kind = 'channels';
else
    kind = 'slices';
end
id = obj.mibModel.getActiveId();
dataset = obj.mibModel.I{id};
if dataset.orientation ~= 3
    utils.dlgs.showErrorDialog(parentFig, ...
        'The Manual mode works in the XY orientation only. Switch the view to XY and press Continue again.', 'Alignment');
    return;
end
isBigData = strcmp(dataset.datasetType, 'BigData');
if isBigData
    height = dataset.image.height;      % full resolution (level 0)
    width = dataset.image.width;
    depth = dataset.image.depth;
else
    [height, width, depth] = dataset.getDatasetDimensions('image', 3, struct('blockModeSwitch', 0));
end
referenceChannel = parameters.colorCh;
movingChannels = [];
if strcmp(kind, 'channels')
    if isBigData
        utils.dlgs.showErrorDialog(parentFig, ...
            'The "Color channels, manual" mode is not available for BigData datasets.', 'Alignment');
        return;
    end
    movingChannels = setdiff(1:dataset.image.colors, referenceChannel);
    if isempty(movingChannels)
        utils.dlgs.showErrorDialog(parentFig, ...
            'The "Color channels, manual" mode needs an image with at least 2 colour channels.', 'Alignment');
        return;
    end
    numberOfPairs = numel(movingChannels);
else
    if depth < 2
        utils.dlgs.showErrorDialog(parentFig, 'The Manual mode needs a stack of at least 2 slices.', 'Alignment');
        return;
    end
    numberOfPairs = depth - 1;
end

selectedSet = obj.mibModel.Sets.selectedSet;
imageDocument = [];
if numel(obj.mibController.cImageDoc) >= selectedSet
    imageDocument = obj.mibController.cImageDoc{selectedSet};
end
if isempty(imageDocument) || ~isvalid(imageDocument)
    utils.dlgs.showErrorDialog(parentFig, 'The image view of the active dataset was not found.', 'Alignment');
    return;
end
override = obj.mibController.keyPressOverride;
if ~isempty(override) && isvalid(override.owner) && ~isequal(override.owner, obj)
    utils.dlgs.showErrorDialog(parentFig, ...
        'Another tool has taken over the keyboard shortcuts of the image view. Switch its shortcuts off and press Continue again.', 'Alignment');
    return;
end

% --- session state
session = struct();
session.id = id;
session.imageDocument = imageDocument;
session.height = height;
session.width = width;
session.depth = depth;
session.isBigData = isBigData;
session.kind = kind;
session.algorithm = algorithm;
session.colorChannel = referenceChannel;
session.referenceChannel = referenceChannel;
session.movingChannels = movingChannels;
session.pairs.matrix = repmat({eye(3)}, numberOfPairs, 1);
session.pairs.anchors = repmat({zeros(0, 2)}, numberOfPairs, 1);
session.pairs.changed = false(numberOfPairs, 1);
if strcmp(kind, 'channels')
    session.z = dataset.getCurrentSliceNumber();
    session.pair = 1;
else
    session.z = min(dataset.getCurrentSliceNumber(), depth - 1);
    session.pair = session.z;
end
session.history = struct('pair', {}, 'matrix', {}, 'anchors', {});
session.graphics = struct();
session.cache = struct('z', NaN, 'pair', NaN);
session.texture = struct();
session.dataToAxes = eye(3);
session.drag = [];
session.movingVisible = true;
session.savedViewPort = dataset.image.viewPort;     % the Display dialog changes the overlay only
session.banner = [];          % uihtml naming the shown pair, see manualRender
session.bannerNote = '';      % extra banner line from manualAcceptPair, shown while pair bannerNotePair is on screen
session.bannerNotePair = NaN;

hFig = imageDocument.UIFigure;
session.saved = struct( ...
    'WindowButtonDownFcn', hFig.WindowButtonDownFcn, ...
    'WindowButtonMotionFcn', hFig.WindowButtonMotionFcn, ...
    'Pointer', hFig.Pointer, ...
    'disableSegmentation', obj.mibModel.disableSegmentation, ...
    'continueText', '', 'closeText', '');
if isfield(obj.view.handles, 'continueBtn') && ~isempty(obj.view.handles.continueBtn.Text)
    session.saved.continueText = obj.view.handles.continueBtn.Text;
end
if isfield(obj.view.handles, 'closeBtn') && ~isempty(obj.view.handles.closeBtn.Text)
    session.saved.closeText = obj.view.handles.closeBtn.Text;
end
obj.manual = session;

% --- take over the image view
obj.mibModel.disableSegmentation = true;
manualReassertMouse(obj);
obj.mibController.keyPressOverride = struct('owner', obj, ...
    'fcn', @(key, modifier) obj.manualKeyPress(key, modifier));

listeners = cell(1, 5);
listeners{1} = addlistener(obj.mibModel, 'SliceChanged', @(~, ~) sliceChanged(obj));
listeners{2} = addlistener(obj.mibModel, 'AxesLimitsChanged', @(~, ~) viewChanged(obj));
listeners{3} = addlistener(obj.mibModel, 'ShowImage', @(~, ~) viewChanged(obj));
listeners{4} = addlistener(obj.mibModel, 'UpdateGuiWidgets', @(~, ~) guiWidgetsUpdated(obj));
listeners{5} = addlistener(obj.mibModel, 'NewDataset', @(~, ~) datasetReplaced(obj));
obj.manual.listeners = listeners;

if ~isempty(obj.manual.saved.continueText)
    obj.view.handles.continueBtn.Text = 'Apply';
end
if ~isempty(obj.manual.saved.closeText)
    obj.view.handles.closeBtn.Text = 'Cancel';    % ends the session without applying, see gui_Callbacks
end

% show the first pair
if dataset.getCurrentSliceNumber() ~= obj.manual.z
    dataset.slices{3} = [obj.manual.z, obj.manual.z];
    notify(obj.mibModel, 'SliceChanged');     % renders through sliceChanged
else
    obj.manualRender(true);
end
end

% =========================================================================
function sliceChanged(obj)
% The slice keys / slider moved the view: work on the pair (slice, slice+1),
% or show the channel pair on the new slice.
if isempty(obj.manual); return; end
slice = obj.mibModel.I{obj.manual.id}.getCurrentSliceNumber();
if ~isempty(obj.manual.drag); obj.manual.drag.cancelFcn(); end
if strcmp(obj.manual.kind, 'channels')
    obj.manual.z = slice;
else
    obj.manual.z = min(slice, obj.manual.depth - 1);
    obj.manual.pair = obj.manual.z;
end
obj.manualRender(true);
end

% =========================================================================
function viewChanged(obj)
% Zoom, pan or a redraw of the image: the data-to-axes mapping may have changed.
if isempty(obj.manual) || ~isempty(obj.manual.drag); return; end
obj.manualRender(false);
end

% =========================================================================
function guiWidgetsUpdated(obj)
% MIB refreshed its widgets: a switch to another dataset ends the session,
% otherwise take the mouse back (updateGuiWidgets reinstalls MIB's handlers).
if isempty(obj.manual); return; end
if obj.mibModel.getActiveId() ~= obj.manual.id || ~isvalid(obj.manual.imageDocument)
    obj.manualStop('The manual alignment session was ended because the active dataset changed; nothing was applied.');
    return;
end
manualReassertMouse(obj);
end

% =========================================================================
function datasetReplaced(obj)
% A new dataset was loaded into the buffer of the session: its slices are not
% the ones the pairs were aligned on.
if isempty(obj.manual); return; end
obj.manual.savedViewPort = [];      % belongs to the old dataset
obj.manualStop('The manual alignment session was ended because the dataset was replaced; nothing was applied.');
end
