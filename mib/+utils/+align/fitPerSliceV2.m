function [pairwiseTforms, translations, rotations, scales, affine_params, ok] = ...
    fitPerSliceV2(obj, Depth, parameters, ratio, readSliceFcn, ...
    pairwiseTforms, translations, rotations, scales, affine_params, pwb, parentFig, subarea)
% FITPERSLICEV2 - Per-slice pairwise feature-based transform fitting (v2 algorithm).
%
% Syntax:
%   .. code-block:: matlab
%
%      [pairwiseTforms, translations, rotations, scales, affine_params, ok] = ...
%          utils.align.fitPerSliceV2(obj, Depth, parameters, ratio, readSliceFcn, ...
%          pairwiseTforms, translations, rotations, scales, affine_params, pwb, parentFig)
%      [...] = utils.align.fitPerSliceV2(..., parentFig, subarea)
%
% Walks slices ``1..Depth``: detects features on each slice, matches them
% against the previous slice that delivered features, RANSAC-fits a 2-D
% transform via ``estgeotform2d``, and stores the pairwise transform plus its
% decomposed translation / rotation / scale components. The first slice that
% delivers features is the reference and gets the identity transform.
% Shared by the in-memory (``AutomaticFeatureBasedV2_Alignment``) and BigData
% (``AutomaticFeatureBasedV2BigData_Alignment``) paths - they differ ONLY in the
% per-slice read, which the caller supplies as ``readSliceFcn``:
%
%   - In-memory: ``@(n) cell2mat(obj.mibModel.getData2D('image', n, [], colCh, opt))``.
%   - BigData: ``@(n) squeeze(ds.image.getData('image', 3, colCh, struct('pyramidLevel', L, 'z', [n n])))``
%     - reads the FULL level-L slice directly, bypassing the view-dependent
%     ``getData2D`` (which returns only the visible viewport for a pyramid).
%
% **Subarea** - per-slice detection is done by
% :func:`utils.align.detectSliceFeaturesV2`: features are detected only inside
% the area given by ``subarea``, but their locations are returned in
% whole-slice pixels, so the fitted transforms apply to the whole slice
% unchanged. For ``'Mask'`` / ``'Selection'``, a slice without mask pixels is
% assumed aligned to the previous slice (identity pairwise transform); the
% next slice with a mask is matched against the last slice that had one,
% which gives the correct relative position because the slices in between
% inherit it unchanged. Slices before the first masked slice also get the
% identity.
%
% **Parallel detection** - with ``parameters.parforArg > 0`` the features are
% detected on the workers of the open parallel pool, in batches of two slices
% per worker. The slices and masks are read on the client, because
% ``readSliceFcn`` and ``subarea.readMaskFcn`` hold the whole dataset and would
% copy it to every worker. Matching and fitting stay on the client and in slice
% order: which slice is the reference depends on the slices before it, and the
% RANSAC of ``estgeotform2d`` draws from the random stream of the client, so the
% result is the same as without workers.
%
% Input Arguments:
%   - **obj** - :class:`controllers.Alignment` (uses ``obj.automaticOptions``).
%   - **Depth** - [numeric] number of Z-slices.
%   - **parameters** - struct with ``detectPointsType``, ``TransformationType``;
%     optional ``maxDistance`` - RANSAC ``MaxDistance`` in the pixels of the
%     ``readSliceFcn`` output. Default: ``obj.automaticOptions.estGeomTransform.MaxDistance``,
%     which is in full-resolution pixels; that matches when ``readSliceFcn``
%     returns full-resolution slices (the point locations are divided by
%     ``ratio`` before the fit). The BigData caller, which reads a coarser
%     pyramid level, passes the setting divided by the level scale.
%     Optional ``parforArg`` - number of parallel workers for the feature
%     detection; default ``0``, detection on the client. The caller starts the pool.
%   - **ratio** - [numeric] extra analysis downsampling (``1`` = none).
%   - **readSliceFcn** - [function handle] ``@(sliceIndex) -> 2-D grayscale slice``.
%   - **pairwiseTforms / translations / rotations / scales / affine_params** -
%     pre-allocated accumulators (see caller).
%   - **pwb** - [:class:`core.PoolWaitbar`] or ``[]``.
%   - **parentFig** - parent figure for error dialogs.
%   - **subarea** *(optional)* - struct; default ``struct('type', 'Full image')``.
%
%     - ``.type`` - [char] ``'Full image'``, ``'Manually specified'``, ``'Mask'``
%       or ``'Selection'``.
%     - ``.x``, ``.y`` - [numeric, 1x2] ``[min max]`` pixel range in the
%       coordinates of the ``readSliceFcn`` output (``'Manually specified'``
%       only; the BigData caller converts full-resolution limits to level L).
%     - ``.readMaskFcn`` - [function handle] ``@(sliceIndex) -> 2-D mask`` of the
%       same size as the slice (``'Mask'`` / ``'Selection'`` only).
%
% Output Arguments:
%   - **pairwiseTforms** - ``{Depth x 1}`` cell of ``affinetform2d``.
%   - **translations / rotations / scales / affine_params** - decomposed params.
%   - **ok** - [logical] ``false`` on cancel / detection failure.
%
% See also: utils.align.detectFeatures, utils.align.smoothCumulativeV2,
% controllers.Alignment.AutomaticFeatureBasedV2_Alignment

if nargin < 13 || isempty(subarea); subarea = struct('type', 'Full image'); end
ok = false;
maxDistance = obj.automaticOptions.estGeomTransform.MaxDistance;
if isfield(parameters, 'maxDistance'); maxDistance = parameters.maxDistance; end
parforArg = 0;
if isfield(parameters, 'parforArg'); parforArg = parameters.parforArg; end
% one slice in memory at a time without workers, two per worker with them
batchSize = max(1, 2 * parforArg);

% the parfor body must not refer to obj: it would be copied to the workers
automaticOptions = obj.automaticOptions;
detectPointsType = parameters.detectPointsType;

% update progress bar
stepIncrement = max([1 floor(Depth/10)]);
if ~isempty(pwb)
    pwb.updateMaxNumberOfIterations(Depth);
    pwb.setCurrentIteration(0);
    pwb.setIncrement(stepIncrement);
end

referenceIndex = 0;     % last slice that delivered features, 0 = none yet
featuresOriginal = [];
validPtsOriginal = [];
for layer = 1:Depth
    if ~isempty(pwb)
        if pwb.getCancelState(); return; end
        if mod(layer, stepIncrement)==0; pwb.increment(); end
    end

    batchIndex = mod(layer - 1, batchSize) + 1;
    if batchIndex == 1
        % --- detect the features of the next batch of slices
        batchLayers = layer:min(layer + batchSize - 1, Depth);
        numBatchLayers = numel(batchLayers);
        slices = cell(numBatchLayers, 1);
        subareas = repmat({subarea}, numBatchLayers, 1);
        for k = 1:numBatchLayers
            slices{k} = readSliceFcn(batchLayers(k));
            if ismember(subarea.type, {'Mask', 'Selection'})
                sliceMask = subarea.readMaskFcn(batchLayers(k));
                subareas{k}.readMaskFcn = @(~) sliceMask;   % holds the mask of this slice only
            end
        end
        batchFeatures = cell(numBatchLayers, 1);
        batchValidPts = cell(numBatchLayers, 1);
        batchHasArea  = false(numBatchLayers, 1);
        batchErrors   = cell(numBatchLayers, 1);
        parfor (k = 1:numBatchLayers, parforArg)
            [batchFeatures{k}, batchValidPts{k}, batchHasArea(k), batchErrors{k}] = ...
                utils.align.detectSliceFeaturesV2(slices{k}, batchLayers(k), subareas{k}, ...
                detectPointsType, automaticOptions, ratio);
        end
        if parforArg > 0; drawnow limitrate; end     % deliver a Cancel click made during the batch
    end
    featuresDistorted = batchFeatures{batchIndex};
    validPtsDistorted = batchValidPts{batchIndex};

    if ~isempty(batchErrors{batchIndex})
        utils.dlgs.showErrorDialog(parentFig, batchErrors{batchIndex}, 'Alignment');
        return;
    end
    if ~batchHasArea(batchIndex)
        % Mask / Selection: a slice without the area is assumed aligned to the previous one
        pairwiseTforms{layer} = affinetform2d(eye(3));
        continue;
    end

    if referenceIndex == 0
        % the first slice with features is the reference
        pairwiseTforms{layer} = affinetform2d(eye(3));
    else
        indexPairs = matchFeatures(featuresOriginal, featuresDistorted);
        if isempty(indexPairs) || size(indexPairs, 1) < 3
            utils.dlgs.showErrorDialog(parentFig, ...
                sprintf(['Not enough matched points between slice %d and %d (%d found, 3 or more required).\n\n' ...
                        'Adjust feature-detector settings to produce more points.'], ...
                        referenceIndex, layer, size(indexPairs, 1)), 'Alignment');
            return;
        end
        matchedOriginal  = validPtsOriginal(indexPairs(:, 1));
        matchedDistorted = validPtsDistorted(indexPairs(:, 2));

        try
            tform = estgeotform2d(matchedDistorted, matchedOriginal, ...
                parameters.TransformationType, ...
                'MaxNumTrials', obj.automaticOptions.estGeomTransform.MaxNumTrials, ...
                'Confidence',   obj.automaticOptions.estGeomTransform.Confidence, ...
                'MaxDistance',  maxDistance);
        catch ME
            utils.dlgs.showErrorDialog(parentFig, ME, 'AutomaticFeatureBasedV2_Alignment', ...
                sprintf('estgeotform2d failed on slice %d', layer));
            return;
        end

        % Store pairwise transform as a uniform ``affinetform2d``.
        T = tform.A;
        pairwiseTforms{layer} = affinetform2d(T);

        % Decompose into translation / rotation / scale parameters
        translations(layer, :) = [T(1, 3), T(2, 3)];
        if ismember(parameters.TransformationType, {'rigid', 'similarity', 'affine'})
            rotations(layer) = atan2(T(2, 1), T(1, 1));
        end
        if ismember(parameters.TransformationType, {'similarity', 'affine'})
            scales(layer) = sqrt(T(1, 1)^2 + T(2, 1)^2);
        end
        if strcmp(parameters.TransformationType, 'affine')
            affine_params(layer, :) = [T(1, 1), T(1, 2), T(2, 1), T(2, 2)];
        end
    end

    % Roll forward
    featuresOriginal = featuresDistorted;
    validPtsOriginal = validPtsDistorted;
    referenceIndex = layer;
end

if referenceIndex == 0
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('No %s areas were found. Mark the area to use for alignment, or set Subarea to Full image.', ...
        lower(subarea.type)), 'Alignment');
    return;
end
ok = true;
end
