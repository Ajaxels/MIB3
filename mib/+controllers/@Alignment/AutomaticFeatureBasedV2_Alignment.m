function AutomaticFeatureBasedV2_Alignment(obj, parameters)
% AUTOMATICFEATUREBASEDV2_ALIGNMENT - V2 feature-based alignment with parameter decomposition.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.AutomaticFeatureBasedV2_Alignment(parameters)
%
% Modern feature-based alignment (R2022b+). Compared to v1 this version:
%
% - Uses ``estgeotform2d`` returning :class:`rigidtform2d` /
%   :class:`simtform2d` / :class:`affinetform2d` natively; transforms are
%   composed cumulatively via the new ``.A`` (premultiply) property.
% - Stores **pairwise** transforms separately from **cumulative** ones and
%   decomposes each pairwise matrix into translation / rotation / scale
%   components so the running-average smoothing can act on each parameter
%   independently rather than on the raw matrix entries.
% - Downsamples by ``1 / imgDownsamplingFactorForAnalysis`` instead of
%   ``imgWidthForAnalysis``.
% - Computes the extended canvas via **corner projection** (transform the
%   four image corners through every cumulative tform and union their
%   bounding box) rather than from per-slice ``imref2d`` limits; gives a
%   tighter canvas.
% - Rounds translations to integer pixels when ``TransformationType ==
%   'translation'`` so the resulting stack stays free of resampling blur.
%
% Supported TransformationType: ``'translation'``, ``'rigid'``,
% ``'similarity'``, ``'affine'`` (matches MIB2 v2's allowed list).
%
% ``Subarea`` restricts feature detection to a manual rectangle, the mask or
% the selection; the fitted transforms still apply to the whole slice. A slice
% without mask / selection pixels is assumed aligned to the previous slice.
% See :func:`utils.align.fitPerSliceV2` for the details. ``Subarea`` is
% validated (mask present, selection enabled) before the backup and is
% ignored when transforms are replayed from a loaded ``.coefXY``.
%
% With ``UseParallelComputing`` the features are detected on the workers of the
% open parallel pool, or of a new one with ``preferences.System.cpuParallelLimit``
% workers; no pool is started for a replay. The warping always runs on the
% client: ``imwarp`` is multithreaded, and sending the slices to the workers and
% back takes longer than the warp itself.
%
% In GUI mode a diagnostic plot of the cumulative parameters is shown after
% step 1 and the user can choose **Apply current values** (no smoothing) or
% **Fix drifts** (interactive running-average smoothing loop with per-component
% control over translation, rotation and scale). In batch mode, smoothing
% runs straight from the ``BatchOpt.SubtractRunningAverage*`` fields when the
% flag is set.
%
% Input Arguments:
%   - **parameters** - struct produced by :meth:`continueBtn_Callback`.
%     Reads ``TransformationType``, ``TransformationMode``, ``colorCh``,
%     ``backgroundColor``, ``useBatchMode``, ``method``, ``Subarea``,
%     ``minX`` / ``maxX`` / ``minY`` / ``maxY``, ``UseParallelComputing``.

% Updates
%

id = obj.mibModel.getActiveId();

% Parent figure for any dialogs - ``obj.view`` is empty in batch mode
if ~isempty(obj.view) && isvalid(obj.view) && isvalid(obj.view.gui)
    parentFig = obj.view.gui;
else
    parentFig = obj.mibModel.mibGUI;
end

parameters.detectPointsType = obj.BatchOpt.FeatureDetectorType{1};

% V2 allows only translation / rigid / similarity / affine
if ~ismember(parameters.TransformationType, {'translation', 'rigid', 'similarity', 'affine'})
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf(['TransformationType "%s" is not supported by the v2 algorithm.\n\n' ...
                'Supported types: translation, rigid, similarity, affine.'], ...
                parameters.TransformationType), 'Alignment');
    return;
end

[Height, Width, Depth] = obj.mibModel.I{id}.getDatasetDimensions('image', 3, struct('blockModeSwitch', 0));
if Depth < 2
    utils.dlgs.showErrorDialog(parentFig, ...
        'Automatic feature-based v2 alignment requires at least 2 slices.', 'Alignment');
    return;
end

% --- Subarea for feature detection; validated before the backup. Ignored on
% replay of loaded transforms.
[subarea, errorText] = makeFeatureSubarea(obj, id, parameters.Subarea, ...
    [parameters.minX, parameters.maxX], [parameters.minY, parameters.maxY]);
shiftsLoaded = ~isempty(obj.shiftsX) && isstruct(obj.shiftsX) && isfield(obj.shiftsX, 'cumulativeTforms');
if ~shiftsLoaded && ~isempty(errorText)
    utils.dlgs.showErrorDialog(parentFig, errorText, 'Alignment');
    return;
end

% --- Backup the full MibDataset before any modification
backupOpt.id = id;
obj.mibModel.backup('mibDataset', 1, backupOpt);

% --- Background fill for the image warp
img5D = obj.mibModel.I{id}.image;
optionsGetData = struct('blockModeSwitch', 0);
if isnumeric(parameters.backgroundColor)
    bgImage = double(parameters.backgroundColor);
elseif strcmp(parameters.backgroundColor, 'black')
    bgImage = 0;
elseif strcmp(parameters.backgroundColor, 'white')
    bgImage = double(img5D.maxInt);
else    % 'mean'
    firstSlice = cell2mat(obj.mibModel.getData2D('image', 1, [], parameters.colorCh, optionsGetData));
    bgImage = mean(firstSlice(:));
end

% --- Downsampling factor (v2 distinctive parameter)
parameters.imgDownsamplingFactor = obj.automaticOptions.imgDownsamplingFactorForAnalysis;
ratio = 1 / parameters.imgDownsamplingFactor;

% --- Settings dialog (skipped in batch mode and on replay)
shiftsLoaded = ~isempty(obj.shiftsX) && isstruct(obj.shiftsX) && isfield(obj.shiftsX, 'cumulativeTforms');
if ~parameters.useBatchMode && ~shiftsLoaded
    status = obj.updateAutomaticOptions();
    if status == 0; return; end
    parameters.imgDownsamplingFactor = obj.automaticOptions.imgDownsamplingFactorForAnalysis;
    ratio = 1 / parameters.imgDownsamplingFactor;
end

% --- Replay path: shifts loaded from .coefXY file
shiftsLoaded = ~isempty(obj.shiftsX) && isstruct(obj.shiftsX) && isfield(obj.shiftsX, 'cumulativeTforms');
if shiftsLoaded
    pairwiseTforms      = obj.shiftsX.pairwiseTforms;
    cumulativeTforms    = obj.shiftsX.cumulativeTforms;
    translations        = obj.shiftsX.translations;
    rotations           = obj.shiftsX.rotations;
    scales              = obj.shiftsX.scales;
    affine_params       = obj.shiftsX.affine_params;
else
    pairwiseTforms   = cell(Depth, 1);
    cumulativeTforms = cell(Depth, 1);
    translations     = zeros(Depth, 2);
    rotations        = zeros(Depth, 1);
    scales           = ones(Depth, 1);
    affine_params    = zeros(Depth, 4);
    affine_params(:, [1 4]) = 1;
end

% --- Set up cancelable progress
pwb = [];
if obj.BatchOpt.showWaitbar
    pwb = core.PoolWaitbar(Depth * 2, 'V2: detecting features & matching...', ...
        parentFig, 'Alignment', true);
end
cleanupWb = onCleanup(@() safeDeleteWaitbar(pwb));

% --- Step 1: fit per-slice pairwise transforms (skipped when replayed)
if ~shiftsLoaded
    if parameters.UseParallelComputing
        parameters.parforArg = obj.mibModel.preferences.System.cpuParallelLimit;
        if isempty(gcp('nocreate'))
            if ~isempty(pwb); pwb.updateText(sprintf('Starting a parallel pool of %d workers...', parameters.parforArg)); end
            try
                parpool(parameters.parforArg);
            catch err
                utils.dlgs.showErrorDialog(parentFig, err, 'Parallel pool');
                return;
            end
        end
    end
    if ~isempty(pwb); pwb.updateText('Step 1/2: detecting & matching features...'); end
    % In-memory read: resident stack via getData2D (full slice, orient 3).
    readSliceFcn = @(sliceIndex) cell2mat(obj.mibModel.getData2D( ...
        'image', sliceIndex, [], parameters.colorCh, optionsGetData));
    [pairwiseTforms, translations, rotations, scales, affine_params, ok] = ...
        utils.align.fitPerSliceV2(obj, Depth, parameters, ratio, readSliceFcn, ...
        pairwiseTforms, translations, rotations, scales, affine_params, pwb, parentFig, subarea);
    if ~ok; return; end

    % --- Compose cumulative parameters
    cumulativeTranslations = cumsum(translations, 1);
    cumulativeRotations    = cumsum(rotations,    1);
    cumulativeScales       = cumprod(scales,      1);
    % cumulativeAffineParams = cumsum(affine_params, 1); will not correct affine, 
    % so commulative affines are not needed, but will show them as plots

    % --- Interactive (GUI) or BatchOpt-driven (batch) smoothing
    useSmoothed = false;
    if ~parameters.useBatchMode
        [cumulativeTranslations, cumulativeRotations, cumulativeScales, useSmoothed, userCancelled] = ...
            utils.align.interactiveSmoothingV2(cumulativeTranslations, cumulativeRotations, ...
                cumulativeScales, affine_params, Depth, parameters.TransformationType, parentFig);
        if userCancelled; return; end
    elseif obj.BatchOpt.SubtractRunningAverage
        [cumulativeTranslations, cumulativeRotations, cumulativeScales] = ...
            utils.align.smoothCumulativeV2(cumulativeTranslations, cumulativeRotations, ...
                cumulativeScales, Depth, parameters.TransformationType, obj.BatchOpt);
        useSmoothed = true;
    end

    % --- Rebuild cumulative tforms (from smoothed parameters or raw chain)
    if ~isempty(pwb)
        if pwb.getCancelState(); return; end
        pwb.updateText('Step 1/2: calculating cumulative tforms...'); 
    end

    cumulativeTforms{1} = affinetform2d(eye(3));
    for layer = 2:Depth
        if useSmoothed
            T = pairwiseTforms{layer}.A;
            T(1, 3) = cumulativeTranslations(layer, 1);
            T(2, 3) = cumulativeTranslations(layer, 2);
            switch parameters.TransformationType
                case 'rigid'
                    theta = cumulativeRotations(layer);
                    R = [cos(theta), -sin(theta); sin(theta), cos(theta)];
                    T(1:2, 1:2) = R;
                case {'similarity', 'affine'}
                    theta = cumulativeRotations(layer);
                    s = cumulativeScales(layer);
                    R = [cos(theta), -sin(theta); sin(theta), cos(theta)];
                    T(1:2, 1:2) = s * R;
            end
        else
            T = pairwiseTforms{layer}.A * cumulativeTforms{layer - 1}.A;
        end
        cumulativeTforms{layer} = affinetform2d(T);

        % Round translations to integer pixels for pure-translation mode
        if strcmp(parameters.TransformationType, 'translation')
            cumulativeTforms{layer}.A(1, 3) = round(cumulativeTforms{layer}.A(1, 3));
            cumulativeTforms{layer}.A(2, 3) = round(cumulativeTforms{layer}.A(2, 3));
        end
    end
end

% --- Step 2: determine apply canvas
if ~isempty(pwb)
    if pwb.getCancelState(); return; end
    pwb.updateText('Step 2/2: calculating canvas area...'); 
end

if strcmp(parameters.TransformationMode, 'extended')
    % Project the four image corners through every cumulative tform and union
    corners = [1, 1; Width, 1; Width, Height; 1, Height];
    allX = zeros(4 * Depth, 1);
    allY = zeros(4 * Depth, 1);
    for k = 1:Depth
        warpedCorners = [corners, ones(4, 1)] * cumulativeTforms{k}.A';
        allX((k-1)*4+1:k*4) = warpedCorners(:, 1);
        allY((k-1)*4+1:k*4) = warpedCorners(:, 2);
    end
    minX = floor(min(allX));   maxX = ceil(max(allX));
    minY = floor(min(allY));   maxY = ceil(max(allY));
    outputWidth  = maxX - minX + 1;
    outputHeight = maxY - minY + 1;
    refImgSize   = imref2d([outputHeight, outputWidth], [minX, maxX], [minY, maxY]);
else                                                  % cropped
    refImgSize = imref2d([Height, Width]);
    minX = 0;
    minY = 0;
end

% --- Step 2: apply transforms
if ~isempty(pwb)
    if pwb.getCancelState(); return; end
    pwb.updateText('Step 2/2: warping...'); 
    pwb.updateIndeterminateMode(true);
end
ok = applyV2(obj, id, Depth, cumulativeTforms, refImgSize, minX, minY, ...
    bgImage, strcmp(parameters.TransformationMode, 'extended'), pwb);
if ~ok; return; end

% --- Bounding-box shift (extended mode only)
if strcmp(parameters.TransformationMode, 'extended')
    maxXshift = minX;
    maxYshift = minY;
    maxZshift = 0;
    ds = obj.mibModel.I{id};
    switch ds.orientation
        case 3
            maxXshift = maxXshift * ds.image.pixSize.x;
            maxYshift = maxYshift * ds.image.pixSize.y;
        case 2
            maxZshift = maxXshift * ds.image.pixSize.z;
            maxYshift = maxYshift * ds.image.pixSize.y;
            maxXshift = 0;
        case 1   % ZX: horizontal X, vertical Z
            maxZshift = maxYshift * ds.image.pixSize.z;
            maxXshift = maxXshift * ds.image.pixSize.x;
            maxYshift = 0;
    end
    obj.mibModel.I{id}.updateBoundingBox([], [maxXshift, maxYshift, maxZshift]);
end

% --- Persist alignment state as a struct so it can replayed
alignStruct = struct();
alignStruct.pairwiseTforms   = pairwiseTforms;
alignStruct.cumulativeTforms = cumulativeTforms;
alignStruct.translations     = translations;
alignStruct.rotations        = rotations;
alignStruct.scales           = scales;
alignStruct.affine_params    = affine_params;
obj.shiftsX = alignStruct;
obj.shiftsY = [];

% --- Export coefficients to the MATLAB workspace (before NewDataset clears them)
exportShiftsToWorkspace(obj);

% --- Save tforms / rbMatrix to file if requested
if obj.BatchOpt.SaveShiftsToFile
    saveV2ToFile(obj, id, parameters.useBatchMode, parentFig, alignStruct);
end

obj.mibModel.I{id}.image.updateActionLog(sprintf( ...
    'Aligned using %s; type=%s, mode=%s, detector=%s, imgScale=%d, rotation=%d, subarea=%s', ...
    parameters.method, parameters.TransformationType, parameters.TransformationMode, ...
    parameters.detectPointsType, parameters.imgDownsamplingFactor, ...
    1 - obj.automaticOptions.rotationInvariance, parameters.Subarea));

% keepBackup=true so the 'mibDataset' snapshot stored by backup() above is
% not wiped by listener_newDataset.
notify(obj.mibModel, 'NewDataset', core.ToggleEventData(struct('index', id, 'keepBackup', true)));
notify(obj.mibModel, 'ShowImage');
end

% =============================================================================
function ok = applyV2(obj, id, Depth, cumulativeTforms, refImgSize, ...
    dxCanvas, dyCanvas, bgImage, isExtended, pwb)
% Warp image + service layers using the cumulative tforms and the
% pre-computed reference image size. In extended mode ``refImgSize``
% carries the union canvas's world limits; in cropped mode it's the
% original ``imref2d([H, W])``. Annotations are pushed through the
% same cumulative tform; in extended mode they are additionally shifted
% by ``(-dxCanvas, -dyCanvas)`` so they land in the new canvas frame.

ok = false;
optionsGetData = struct('blockModeSwitch', 0);
ds       = obj.mibModel.I{id};
img5D    = ds.image;
nColors  = img5D.colors;
nTime    = img5D.time;
imgClass = class(img5D.data);
isLabels63 = isa(ds.labels, 'core.MibLabels63');

newH = refImgSize.ImageSize(1);
newW = refImgSize.ImageSize(2);
canvasChanged = isExtended && (newH ~= img5D.height || newW ~= img5D.width);

% update progress bar
if ~isempty(pwb)
    %stepIncrement = max([1 floor(Depth/10)]);
    %pwb.updateMaxNumberOfIterations(Depth);
    %pwb.setCurrentIteration(0);
    %pwb.setIncrement(stepIncrement);
    pwb.updateText('Step 2/2: warping the image layer...');
end

% --- Warp every image slice
Iout = zeros(newH, newW, Depth, nColors, imgClass) + cast(bgImage, imgClass);
for layer = 1:Depth
    slice2D = cell2mat(obj.mibModel.getData2D('image', layer, [], NaN, optionsGetData));
    warped  = imwarp(slice2D, cumulativeTforms{layer}, 'cubic', ...
        'OutputView', refImgSize, 'FillValues', double(bgImage));
    Iout(:, :, layer, :) = reshape(warped, newH, newW, 1, nColors);
end

if canvasChanged
    % Replace the image canvas atomically
    img5D.data   = reshape(Iout, [newH, newW, Depth, nColors, nTime]);
    img5D.height    = newH;
    img5D.width     = newW;
    img5D.dim_yxzct = [newH, newW, Depth, nColors, nTime];

    ds.dim_yxzct = img5D.dim_yxzct;
    oldSlices = ds.slices;
    ds.slices{1} = [1, newH];
    ds.slices{2} = [1, newW];
    ds.slices{ds.orientation} = repmat(oldSlices{ds.orientation}(1), 1, 2);
else
    % Cropped mode - write back per slice
    for layer = 1:Depth
        obj.mibModel.setData2D(squeeze(Iout(:, :, layer, :)), 'image', layer, [], NaN, optionsGetData);
    end
end
clear Iout;

% --- Service layers
if ~isempty(pwb)
    pwb.updateText('Step 2/2: warping the service layers...');
end

if isLabels63
    warpAndWriteServiceCanvas(obj, id, 'everything', cumulativeTforms, refImgSize, ...
        canvasChanged, Depth, nTime, ds.labels.containerClass, 0);
else
    if ds.modelExist
        warpAndWriteServiceCanvas(obj, id, 'labels', cumulativeTforms, refImgSize, ...
            canvasChanged, Depth, nTime, class(ds.labels.data), NaN);
    end
    if ds.maskExist
        warpAndWriteServiceCanvas(obj, id, 'mask', cumulativeTforms, refImgSize, ...
            canvasChanged, Depth, nTime, 'uint8', 0);
    end
    if ds.enableSelection
        warpAndWriteServiceCanvas(obj, id, 'selection', cumulativeTforms, refImgSize, ...
            canvasChanged, Depth, nTime, 'uint8', NaN);
    end
end

% --- Annotations
if ds.annotations.getLabelsNumber() > 0
    for layer = 1:Depth
        [labelsList, labelValues, labelPositions, indices] = ds.getSliceLabels(layer);
        if isempty(labelsList); continue; end
        [labelPositions(:, 2), labelPositions(:, 3)] = transformPointsForward( ...
            cumulativeTforms{layer}, labelPositions(:, 2), labelPositions(:, 3));
        if isExtended
            labelPositions(:, 2) = labelPositions(:, 2) - dxCanvas;
            labelPositions(:, 3) = labelPositions(:, 3) - dyCanvas;
        end
        ds.annotations.updateLabels(indices, labelsList, labelPositions, labelValues);
    end
end
ok = true;
end

% =============================================================================
function warpAndWriteServiceCanvas(obj, id, layerType, cumulativeTforms, ...
    refImgSize, canvasChanged, Depth, nTime, dataClass, colArg)
% Warp a single service layer (nearest neighbour) with the same
% ``OutputView`` as the image, pre-resizing the layer container when the
% canvas grew (``canvasChanged`` true).

src = obj.mibModel.getData4D(layerType, [], colArg);
src = squeeze(cell2mat(src));
newH = refImgSize.ImageSize(1);
newW = refImgSize.ImageSize(2);
out3D = zeros(newH, newW, Depth, dataClass);
for layer = 1:Depth
    out3D(:, :, layer) = imwarp(src(:, :, layer), cumulativeTforms{layer}, ...
        'nearest', 'OutputView', refImgSize, 'FillValues', 0);
end

if canvasChanged
    switch layerType
        case 'labels';     ds = obj.mibModel.I{id}.labels;
        case 'mask';       ds = obj.mibModel.I{id}.mask;
        case 'selection';  ds = obj.mibModel.I{id}.selection;
        case 'everything'; ds = obj.mibModel.I{id}.labels;
    end
    ds.data   = zeros([newH, newW, Depth, nTime], dataClass);
    ds.height    = newH;
    ds.width     = newW;
    if isprop(ds, 'depth'); ds.depth = Depth; end
    ds.dim_yxzct = [newH, newW, Depth, 1, nTime];
end
obj.mibModel.setData4D(out3D, layerType, [], colArg);
end

% =============================================================================
function saveV2ToFile(obj, id, useBatchMode, parentFig, alignStruct)
% Save the v2 alignment struct (pairwise + cumulative tforms + decomposed
% parameters) to a ``.coefXY`` file via ``save(..., '-struct', ...)``.

if useBatchMode
    fn = obj.mibModel.I{id}.image.sliceName('Filename');
    [pathstr, name, ~] = fileparts(fn);
    fullPath = fullfile(pathstr, [name '_align.coefXY']);
elseif ~isempty(obj.view) && isvalid(obj.view) && isfield(obj.view.handles, 'saveShiftsXYpath')
    fullPath = obj.view.handles.saveShiftsXYpath.Value;
else
    return;
end
fprintf('Saving v2 alignment struct to file: %s ... ', fullPath);
try
    save(fullPath, '-struct', 'alignStruct');
    fprintf('done!\n');
catch ME
    fprintf('failed.\n');
    utils.dlgs.showErrorDialog(parentFig, ME, 'Save shifts');
end
end

% =============================================================================
function safeDeleteWaitbar(pwb)
if ~isempty(pwb) && isvalid(pwb)
    pwb.deletePoolWaitbar();
end
end
