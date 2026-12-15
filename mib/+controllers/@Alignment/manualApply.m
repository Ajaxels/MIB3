function manualApply(obj, parameters)
% MANUALAPPLY - Apply the pair transforms of the Manual alignment session to the dataset.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.manualApply(parameters)
%
% Called by :meth:`Manual_Alignment` when Continue is pressed while a session
% runs. The pair transforms ``P(k)`` (moving slice ``k + 1`` to reference slice
% ``k``, column convention) are chained from the first slice,
% ``M(1) = I``, ``M(k + 1) = M(k) * P(k)``, so every slice after an aligned pair
% follows it; pairs that were not touched contribute the identity. Each ``M(k)``
% different from the identity becomes ``tformMatrix{k} = affine2d(M(k).')``
% (row convention ``.T``, as the other landmark algorithms use), the others stay
% empty, which the helpers treat as "leave the slice where it is".
%
% The session is ended (:meth:`manualStop`) before anything is written, so the
% image view is MIB's again when the dataset events fire. The rest is the
% common apply frame of the landmark algorithms: ``backup('mibDataset', 1)``
% (one undo step for the whole alignment), :func:`applyCroppedMode` or
% :func:`applyExtendedMode` by ``parameters.TransformationMode`` (image cubic,
% service layers nearest), :func:`relocateAnnotations`, the bounding-box shift in
% extended mode, ``obj.shiftsX / obj.shiftsY`` = ``tformMatrix`` / ``rbMatrix``
% (the cell-array form, so the saved ``.coefXY`` replays through *Landmarks,
% multi points* with *Load shifts*), workspace export, optional save to file and
% ``NewDataset`` with ``keepBackup``. Translation pairs hold whole-pixel shifts,
% and cubic interpolation at whole-pixel shifts returns the original values, so
% a translation-only alignment does not blur the image.
%
% Nothing aligned yet keeps the session running and says so. A chain whose
% matrix degenerates (a scaling dragged to almost zero) is rejected before
% anything is written.
%
% **BigData.** The chained matrices become level-0 ``affinetform2d`` (column
% convention) and go to :meth:`applyAlignmentBigData`, which writes a NEW
% aligned store (plus the labels store) and swaps the buffer to it; the source
% store stays as the backup, there is no ``mibModel.backup`` and no Ctrl+Z.
% Before anything happens a warning states the output path, the size
% (canvas from :func:`buildAffineTformInfo` x depth x channels x bytes,
% uncompressed), that the model is written too, whether pixels are copied or
% resampled, and that there is no undo; "Keep aligning" returns to the session.
% When every cumulative matrix is a whole-pixel shift, the exact
% ``mode = 'translation'`` path is used (pixels copied, ``nearest``); otherwise
% ``mode = 'affine'`` (cubic). Annotations are carried over by
% :func:`attachWarpedAnnotations` (the integer-shift canvas of the translation
% path is the same as the one ``buildAffineTformInfo`` computes, so the
% positions fit both). The session must end before the write, because the swap
% fires ``NewDataset``; when the write is cancelled (e.g. in the store options
% dialog) or fails, the session is started again with its pairs and undo
% history, so no alignment work is lost. The per-slice level-0 transforms go
% to the workspace as ``shiftsX`` (``affine2d`` cell, empty = unchanged slice,
% as for Standard) with an empty ``shiftsY``. *Save shifts to file* is not done
% for BigData: the ``.coefXY`` replay of the cell form (*Landmarks, multi
% points* with *Load shifts*) needs the per-slice ``imref2d`` canvases of the
% in-memory path, which the BigData path does not produce.
%
% **Colour channels** (``obj.manual.kind = 'channels'``, *Color channels,
% manual*). Nothing is chained: the transform ``P`` of each aligned channel
% maps that channel onto the reference channel and is applied to the channel
% on every slice and every time point, on the original canvas
% (``TransformationMode`` is ignored, always cropped). Channels left at the
% identity are not touched, nor are the reference channel, the model, mask,
% selection and annotations, which belong to the reference geometry. A
% whole-pixel shift is warped with ``nearest`` (exact copy), anything else
% with ``cubic``; the uncovered border gets ``backgroundColor`` (``'mean'`` =
% mean of slice 1 of that channel, shown time point). All warps are computed first
% while the session still runs and written only when every one is done, so
% Cancel in the progress bar leaves the dataset unchanged and the session
% running - at the cost of holding one warped copy of
% the aligned channels in memory. One ``backup('mibDataset', 1)`` before the
% write gives one Ctrl+Z step. A degenerate transform (scaled to almost
% nothing) keeps the session running and says which channel. The transforms
% are written to the action log, not to ``shiftsX``: the *Load shifts*
% replay expects per-slice transforms.
%
% Input Arguments:
%   - **parameters** - struct built by :meth:`continueBtn_Callback`; reads
%     ``TransformationMode``, ``backgroundColor``, ``colorCh``

% Updates
%

session = obj.manual;
parentFig = obj.view.gui;
if ~any(session.pairs.changed)
    obj.manual.message = 'No pair has been aligned yet - nothing to apply.';
    obj.manualRender(false);
    return;
end
if strcmp(session.kind, 'channels')
    applyChannels(obj, session, parameters, parentFig);
    return;
end

% --- chain the pair transforms
depth = session.depth;
tformMatrix = cell(depth, 1);
cumulativeMatrices = repmat({eye(3)}, depth, 1);
cumulative = eye(3);
for pairIndex = 1:depth - 1
    cumulative = cumulative * session.pairs.matrix{pairIndex};
    if abs(det(cumulative(1:2, 1:2))) < 1e-3
        utils.dlgs.showErrorDialog(parentFig, sprintf(['The transform of slice %d is degenerate ' ...
            '(scaled to almost nothing). Fix the pairs up to slice %d and press Continue again.'], ...
            pairIndex + 1, pairIndex + 1), 'Manual alignment');
        return;
    end
    cumulativeMatrices{pairIndex + 1} = cumulative;
    if max(abs(cumulative - eye(3)), [], 'all') > 1e-9
        tformMatrix{pairIndex + 1} = affine2d(cumulative.');
    end
end
alignedPairs = nnz(session.pairs.changed);

if session.isBigData
    applyBigData(obj, session, parameters, cumulativeMatrices, tformMatrix, parentFig);
    return;
end
id = session.id;
obj.manualStop();

% --- background fill for the image warp
[height, width] = obj.mibModel.I{id}.getDatasetDimensions('image', 3, struct('blockModeSwitch', 0));
img5D = obj.mibModel.I{id}.image;
if isnumeric(parameters.backgroundColor)
    bgImage = double(parameters.backgroundColor);
elseif strcmp(parameters.backgroundColor, 'black')
    bgImage = 0;
elseif strcmp(parameters.backgroundColor, 'white')
    bgImage = double(img5D.maxInt);
else    % 'mean'
    firstSlice = cell2mat(obj.mibModel.getData2D('image', 1, [], parameters.colorCh, struct('blockModeSwitch', 0)));
    bgImage = mean(firstSlice(:));
end

backupOptions.id = id;
obj.mibModel.backup('mibDataset', 1, backupOptions);

pwb = [];
if obj.BatchOpt.showWaitbar
    pwb = core.PoolWaitbar(depth * 2, 'Manual alignment...', parentFig, 'Alignment', true);
end
cleanupWb = onCleanup(@() safeDeleteWaitbar(pwb));

rbMatrix = cell(depth, 1);
refImgSize = imref2d([height, width]);
isCropped = strcmp(parameters.TransformationMode, 'cropped');
if isCropped
    if ~isempty(pwb); pwb.updateText('Warping (cropped)...'); end
    applyCroppedMode(obj, id, depth, tformMatrix, refImgSize, bgImage, pwb);
    rbMatrix(:) = {refImgSize};
    dxCanvas = 0;
    dyCanvas = 0;
else
    if ~isempty(pwb); pwb.updateText('Warping (extended)...'); end
    [dxCanvas, dyCanvas, rbMatrix] = applyExtendedMode(obj, id, depth, tformMatrix, rbMatrix, bgImage, pwb);
    if isempty(dxCanvas)
        % cancelled: before the image was replaced nothing changed, after it the
        % service layers are not done yet and the backup taken above restores it
        dlgOpt.MsgBoxOnly = true;
        dlgOpt.Icon = 'puffin_warning';
        dlgOpt.HeaderLines = 2;
        if obj.mibModel.I{id}.image.height == height && obj.mibModel.I{id}.image.width == width
            message = 'Cancelled - the dataset was not changed.';
        else
            message = sprintf('Cancelled while the layers were transformed.\nPress Ctrl+Z to restore the dataset.');
            notify(obj.mibModel, 'NewDataset', core.ToggleEventData(struct('index', id, 'keepBackup', true)));
        end
        utils.dlgs.inputUniversalDlg(parentFig, message, {}, {}, 'Manual alignment', dlgOpt);
        return;
    end
end

if obj.mibModel.I{id}.annotations.getLabelsNumber() > 0
    relocateAnnotations(obj, id, depth, tformMatrix, rbMatrix, isCropped, dxCanvas, dyCanvas);
end

if ~isCropped
    pixSize = obj.mibModel.I{id}.image.pixSize;
    obj.mibModel.I{id}.updateBoundingBox([], [dxCanvas * pixSize.x, dyCanvas * pixSize.y, 0]);
end

obj.shiftsX = tformMatrix;
obj.shiftsY = rbMatrix;
exportShiftsToWorkspace(obj);
if obj.BatchOpt.SaveShiftsToFile
    saveTformsToFile(obj, id, false, parentFig, 'manual alignment');
end

obj.mibModel.I{id}.image.updateActionLog(sprintf('Aligned manually; %d pair(s), type=%s, mode=%s', ...
    alignedPairs, obj.BatchOpt.TransformationType{1}, parameters.TransformationMode));

notify(obj.mibModel, 'NewDataset', core.ToggleEventData(struct('index', id, 'keepBackup', true)));
notify(obj.mibModel, 'ShowImage');

obj.mibModel.preferences.Users.Tiers.numberOfAlignments = obj.mibModel.preferences.Users.Tiers.numberOfAlignments + 1;
notify(obj.mibModel, 'UpdateUserScore', core.ToggleEventData(5));
end

% =========================================================================
function applyBigData(obj, session, parameters, cumulativeMatrices, tformMatrix, parentFig)
% Write the alignment of a BigData dataset as a new store, after the warning
% about what that costs. Cancelling the warning keeps the session; a write
% that is cancelled or fails starts the session again with the same pairs.
id = session.id;
dataset = obj.mibModel.I{id};
depth = session.depth;
height = session.height;
width = session.width;

cumulativeTforms = cellfun(@(matrix) affinetform2d(matrix), cumulativeMatrices, 'UniformOutput', false);
tformInfo = buildAffineTformInfo(cumulativeTforms, height, width, depth, parameters.TransformationMode, 0);

% whole-pixel shifts only: the store is written by copying pixels, otherwise
% every pixel is resampled (cubic)
isTranslation = all(cellfun(@(matrix) isequal(matrix(1:2, 1:2), eye(2)) && ...
    all(abs(matrix(1:2, 3) - round(matrix(1:2, 3))) < 1e-9), cumulativeMatrices));

% --- the warning: size, no undo, resampling
bytesPerPixel = 1;
try
    bytesPerPixel = numel(typecast(cast(0, dataset.image.dataClass), 'uint8'));
catch
end
outputSize = tformInfo.outputSize;
gigabytes = prod(outputSize) * depth * dataset.image.colors * bytesPerPixel / 1024^3;
if gigabytes >= 1
    sizeText = sprintf('%.1f GB', gigabytes);
else
    sizeText = sprintf('%.0f MB', max(1, gigabytes * 1024));
end
if isTranslation
    pixelText = 'The slices are shifted by whole pixels; pixel values are copied unchanged.';
else
    pixelText = 'Every pixel is resampled (cubic interpolation), because slices are rotated, scaled or sheared.';
end
modelText = '';
if dataset.modelExist
    modelText = ' The model, mask and selection are transformed into a second new store.';
end
message = sprintf(['The aligned dataset is written to disk as a new BigData store:\n%s\n\n' ...
    'Size: %d x %d px (width x height), %d slices, %d channel(s), about %s uncompressed.%s\n%s\n\n' ...
    'Writing may take a long time. The original dataset is not changed and remains the backup; ' ...
    'Ctrl+Z cannot undo this alignment.'], ...
    char(parameters.outputPath), outputSize(2), outputSize(1), depth, dataset.image.colors, sizeText, ...
    modelText, pixelText);
questOpt.Icon = 'puffin_warning';
questOpt.WindowStyle = 'modal';
questOpt.WindowWidth = 560;
answer = utils.dlgs.inputQuestDlg(parentFig, message, 'Apply manual alignment', 'Apply', 'Keep aligning', 'Keep aligning', questOpt);
if ~strcmp(answer, 'Apply'); return; end

% --- background fill; 'mean' from the coarsest level that keeps every slice
if isnumeric(parameters.backgroundColor)
    backgroundValue = double(parameters.backgroundColor);
elseif strcmp(parameters.backgroundColor, 'white')
    backgroundValue = double(dataset.image.maxInt);
elseif strcmp(parameters.backgroundColor, 'mean')
    scales = dataset.image.pyramid.levelScaleFactors;
    meanLevel = find(abs(scales(:, 3) - 1) < 1e-9, 1, 'last');
    if isempty(meanLevel); meanLevel = 1; end
    firstSlice = dataset.image.getData('image', 3, parameters.colorCh, ...
        struct('pyramidLevel', meanLevel, 'z', [1 1], 't', [1 1]));
    backgroundValue = mean(double(firstSlice(:)));
else
    backgroundValue = 0;
end
tformInfo.backgroundValue = backgroundValue;
tformInfo = attachWarpedAnnotations(tformInfo, dataset, cumulativeTforms, depth);
if isTranslation
    % same canvas as buildAffineTformInfo, through the exact integer-shift path
    % of applyAlignmentBigData, which bakes the canvas offset into its own
    % transforms and therefore must not get the world-limited outputView
    translationInfo = struct('mode', 'translation', ...
        'shiftX0', cellfun(@(matrix) round(matrix(1, 3)), cumulativeMatrices), ...
        'shiftY0', cellfun(@(matrix) round(matrix(2, 3)), cumulativeMatrices), ...
        'backgroundValue', backgroundValue);
    if isfield(tformInfo, 'annotations'); translationInfo.annotations = tformInfo.annotations; end
    tformInfo = translationInfo;
end

% --- write; the session has to end first: the swap of the buffer fires NewDataset
savedSession = struct('pairs', session.pairs, 'history', session.history, ...
    'viewPort', obj.mibModel.I{session.id}.image.viewPort);     % overlay contrast, restored by manualStop
obj.manualStop();
% level-0 transforms to the workspace now - NewDataset at the end of the write
% empties obj.shiftsX (see exportShiftsToWorkspace)
obj.shiftsX = tformMatrix;
obj.shiftsY = [];
exportShiftsToWorkspace(obj);
result = 0;
errorText = '';
try
    result = obj.applyAlignmentBigData(parameters, tformInfo);
catch err
    errorText = err.message;
end
if result == 1
    obj.mibModel.preferences.Users.Tiers.numberOfAlignments = obj.mibModel.preferences.Users.Tiers.numberOfAlignments + 1;
    notify(obj.mibModel, 'UpdateUserScore', core.ToggleEventData(5));
    return;
end

% cancelled or failed: nothing was swapped in, continue where the user was
if ~isempty(errorText)
    utils.dlgs.showErrorDialog(parentFig, sprintf('The aligned store was not written:\n%s', errorText), 'Manual alignment');
end
obj.Manual_Alignment(parameters);
if isempty(obj.manual); return; end
obj.manual.pairs = savedSession.pairs;
obj.manual.history = savedSession.history;
obj.mibModel.I{obj.manual.id}.image.viewPort = savedSession.viewPort;    % the dataset's own copy is in obj.manual.savedViewPort
obj.manual.message = 'The alignment was not applied; the session continues with all pairs kept.';
obj.manualRender(true);
end

% =========================================================================
function applyChannels(obj, session, parameters, parentFig)
% One transform per aligned colour channel, applied to every slice and time
% point of that channel in place; see the docblock of manualApply.
pairIndices = find(session.pairs.changed);
for pairIndex = pairIndices(:).'
    pairMatrix = session.pairs.matrix{pairIndex};
    if abs(det(pairMatrix(1:2, 1:2))) < 1e-3
        utils.dlgs.showErrorDialog(parentFig, sprintf(['The transform of channel %d is degenerate ' ...
            '(scaled to almost nothing). Fix it and press Continue again.'], ...
            session.movingChannels(pairIndex)), 'Manual alignment');
        return;
    end
end
id = session.id;
dataset = obj.mibModel.I{id};
[height, width, depth, ~, timePoints] = dataset.getDatasetDimensions('image', 3, struct('blockModeSwitch', 0));
getDataOptions = struct('blockModeSwitch', 0, 'id', id);
outputView = imref2d([height, width]);
numberOfSteps = numel(pairIndices) * timePoints;

pwb = [];
if obj.BatchOpt.showWaitbar
    pwb = core.PoolWaitbar(numberOfSteps, 'Aligning colour channels...', parentFig, 'Alignment', true);
end
cleanupWb = onCleanup(@() safeDeleteWaitbar(pwb));

% --- warp everything first, while the session still runs: a cancel leaves the
% dataset untouched and the session with all its channels
cancelMessage = 'Cancelled - nothing was applied; the session continues.';
warpedStacks = cell(numel(pairIndices), timePoints);
logText = cell(1, numel(pairIndices));
for listIndex = 1:numel(pairIndices)
    pairIndex = pairIndices(listIndex);
    channel = session.movingChannels(pairIndex);
    pairMatrix = session.pairs.matrix{pairIndex};
    isWholeShift = isequal(pairMatrix(1:2, 1:2), eye(2)) && ...
        all(abs(pairMatrix(1:2, 3) - round(pairMatrix(1:2, 3))) < 1e-9);
    if isWholeShift
        interpolation = 'nearest';
    else
        interpolation = 'cubic';
    end
    if isnumeric(parameters.backgroundColor)
        backgroundValue = double(parameters.backgroundColor);
    elseif strcmp(parameters.backgroundColor, 'white')
        backgroundValue = double(dataset.image.maxInt);
    elseif strcmp(parameters.backgroundColor, 'mean')
        firstSlice = cell2mat(obj.mibModel.getData2D('image', 1, 3, channel, ...
            struct('blockModeSwitch', 0, 'id', id)));
        backgroundValue = mean(double(firstSlice(:)));
    else    % black
        backgroundValue = 0;
    end
    for timePoint = 1:timePoints
        if ~isempty(pwb)
            if pwb.getCancelState()
                obj.manual.message = cancelMessage;
                obj.manualRender(false);
                return;
            end
            pwb.increment();
        end
        stack = cell2mat(obj.mibModel.getData3D('image', timePoint, 3, channel, getDataOptions));
        stack = reshape(stack, height, width, depth);     % [h, w, z, 1]; imwarp warps each plane
        warpedStacks{listIndex, timePoint} = imwarp(stack, affine2d(pairMatrix.'), interpolation, ...
            'OutputView', outputView, 'FillValues', backgroundValue);
    end
    logText{listIndex} = sprintf('ch%d [%s]', channel, strjoin(compose('%.4g', pairMatrix(1:2, :).'), ' '));
end
if ~isempty(pwb) && pwb.getCancelState()
    obj.manual.message = cancelMessage;
    obj.manualRender(false);
    return;
end

% --- write: the session ends first (NewDataset below), one undo step for the
% whole alignment
obj.manualStop();
obj.mibModel.backup('mibDataset', 1, struct('id', id));
for listIndex = 1:numel(pairIndices)
    channel = session.movingChannels(pairIndices(listIndex));
    for timePoint = 1:timePoints
        obj.mibModel.setData3D(warpedStacks{listIndex, timePoint}, ...      % [h, w, z] = one channel
            'image', timePoint, 3, channel, getDataOptions);
        warpedStacks{listIndex, timePoint} = [];
    end
end

obj.mibModel.I{id}.image.updateActionLog(sprintf( ...
    'Aligned colour channels manually to channel %d; type=%s; P (2x3, rows) %s', ...
    session.referenceChannel, obj.BatchOpt.TransformationType{1}, strjoin(logText, ', ')));
notify(obj.mibModel, 'NewDataset', core.ToggleEventData(struct('index', id, 'keepBackup', true)));
notify(obj.mibModel, 'ShowImage');
obj.mibModel.preferences.Users.Tiers.numberOfAlignments = obj.mibModel.preferences.Users.Tiers.numberOfAlignments + 1;
notify(obj.mibModel, 'UpdateUserScore', core.ToggleEventData(5));
end

% =========================================================================
function safeDeleteWaitbar(pwb)
if ~isempty(pwb) && isvalid(pwb)
    pwb.deletePoolWaitbar();
end
end
