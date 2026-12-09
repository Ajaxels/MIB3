function previewFeaturesBtn_Callback(obj)
% PREVIEWFEATURESBTN_CALLBACK - Visualise feature matches between two consecutive slices.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.previewFeaturesBtn_Callback()
%
% Detects features on the current slice and the next slice using the
% feature detector selected in the ``FeatureDetectorType`` widget, matches
% the descriptors, robust-fits a 2-D geometric transform (RANSAC via
% ``estgeotform2d``), and renders the matches in a dedicated figure
% (two subplots - *with outliers* and *inliers only*). No alignment is
% applied; this is a tuning aid for the feature-based alignment
% algorithms.
%
% The downsampling ratio matches what the alignment algorithm itself
% would use:
%
% - ``Automatic feature-based``    - ``imgWidthForAnalysis / Width``
% - ``Automatic feature-based v2`` - ``1 / imgDownsamplingFactorForAnalysis``
%
% Detection and descriptor extraction go through
% :func:`utils.align.detectSliceFeaturesV2`, the same function the v2
% alignment uses. For ``Automatic feature-based v2`` on an in-memory dataset
% the ``Subarea`` setting is honoured (manual rectangle, mask or selection,
% built by the private ``makeFeatureSubarea``), so the preview shows the
% points the alignment would use. v1 has no subarea, and a BigData preview
% reads the visible viewport through ``getData2D``, where subarea coordinates
% do not apply; both use the whole slice. When the mask / selection is empty
% on either slice of the pair, an informational dialog explains that the
% alignment keeps that slice in place, and nothing is plotted.
%
% Point locations come back in full-resolution pixels, so RANSAC runs at full
% resolution as in the alignment (``MaxDistance`` has the same meaning); for
% display they are scaled by the analysis ratio onto the downsampled images.
% A BigData preview gets the visible region resized for the screen, so its
% locations are in those pixels; ``MaxDistance`` (set in full-resolution
% pixels) is divided by the visible full-resolution width over the returned
% width (an approximation for a view that runs past the image edge).
%
% No-op for ``AMST: median-smoothed template`` (the *Preview* button is
% relabeled *Settings* in that mode).

% Updates
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.Alignment.previewFeaturesBtn_Callback: triggered\n');
end

% Parent figure for any dialogs - ``obj.view`` is empty in batch mode
if ~isempty(obj.view) && isvalid(obj.view) && isvalid(obj.view.gui)
    parentFig = obj.view.gui;
else
    parentFig = obj.mibModel.mibGUI;
end

% --- Let the user tune detector / RANSAC parameters first
status = obj.updateAutomaticOptions();
if status == 0; return; end
if strcmp(obj.BatchOpt.Algorithm{1}, 'AMST: median-smoothed template'); return;  end


id = obj.mibModel.getActiveId();
optionsGetData = struct('blockModeSwitch', 0);
[~, Width, Depth] = obj.mibModel.I{id}.getDatasetDimensions('image', 3, optionsGetData);
if Depth < 2
    utils.dlgs.showErrorDialog(parentFig, ...
        'Feature preview requires at least two slices in the active dataset.', ...
        'Alignment');
    return;
end

% Colour channel
colorCh = find(ismember(obj.BatchOpt.ColorChannel{2}, obj.BatchOpt.ColorChannel{1}));
if isempty(colorCh); colorCh = 1; end

% Downsampling ratio (matches AutomaticFeatureBased*Alignment behaviour)
switch obj.BatchOpt.Algorithm{1}
    case 'Automatic feature-based'
        if obj.automaticOptions.imgWidthForAnalysis == 0
            ratio = 1;
        else
            ratio = obj.automaticOptions.imgWidthForAnalysis / Width;
        end
    case 'Automatic feature-based v2'
        ratio = 1 / obj.automaticOptions.imgDownsamplingFactorForAnalysis;
    otherwise
        ratio = 1;
end

% Pick the slice pair - current + next, clamped to the end of the stack
sliceNo = obj.mibModel.I{id}.slices{obj.mibModel.I{id}.orientation}(1);
if sliceNo >= Depth; sliceNo = Depth - 1; end

original  = cell2mat(obj.mibModel.getData2D('image', sliceNo,     [], colorCh, optionsGetData));
distorted = cell2mat(obj.mibModel.getData2D('image', sliceNo + 1, [], colorCh, optionsGetData));
if isempty(original) || isempty(distorted)
    utils.dlgs.showErrorDialog(parentFig, ...
        'Feature preview requires at least two images to be loaded.', 'Alignment');
    return;
end

% --- Subarea: v2 restricts detection exactly as the alignment does. v1 has no
% subarea; a BigData preview reads the visible viewport, where the subarea
% coordinates do not apply, so both use the whole slice.
subarea = struct('type', 'Full image');
isBigData = ~isempty(obj.isBigData) && obj.isBigData;
if strcmp(obj.BatchOpt.Algorithm{1}, 'Automatic feature-based v2') && ~isBigData
    [subarea, errorText] = makeFeatureSubarea(obj, id, obj.BatchOpt.Subarea{1}, ...
        [obj.BatchOpt.minX{1}, obj.BatchOpt.maxX{1}], [obj.BatchOpt.minY{1}, obj.BatchOpt.maxY{1}]);
    if ~isempty(errorText)
        utils.dlgs.showErrorDialog(parentFig, errorText, 'Alignment');
        return;
    end
end

% --- Detect features + extract descriptors; locations come back in
% full-resolution slice pixels
featureDetectorType = obj.BatchOpt.FeatureDetectorType{1};
[featuresOriginal, validPtsOriginal, hasAreaOriginal, errorText] = utils.align.detectSliceFeaturesV2( ...
    original, sliceNo, subarea, featureDetectorType, obj.automaticOptions, ratio);
if isempty(errorText)
    [featuresDistorted, validPtsDistorted, hasAreaDistorted, errorText] = utils.align.detectSliceFeaturesV2( ...
        distorted, sliceNo + 1, subarea, featureDetectorType, obj.automaticOptions, ratio);
end
if ~isempty(errorText)
    utils.dlgs.showErrorDialog(parentFig, errorText, 'Alignment');
    return;
end
if ~hasAreaOriginal || ~hasAreaDistorted
    emptySliceNo = sliceNo + double(hasAreaOriginal);
    dlgOpt.MsgBoxOnly  = true;
    dlgOpt.Icon        = 'puffin_warning';
    dlgOpt.HeaderLines = 1;
    utils.dlgs.inputUniversalDlg(parentFig, sprintf('Slice %d has no %s', emptySliceNo, ...
        lower(subarea.type)), {''}, ...
        {sprintf(['The alignment does not move this slice relative to the previous slice.\n' ...
        'To preview the matching, go to a slice where it and the next slice both have the %s.'], ...
        lower(subarea.type))}, 'Feature preview', dlgOpt);
    return;
end

% Display images are downsampled as for the analysis
if ratio ~= 1
    original  = imresize(original,  ratio, 'bicubic');
    distorted = imresize(distorted, ratio, 'bicubic');
end

% --- Match descriptors
indexPairs = matchFeatures(featuresOriginal, featuresDistorted);
if isempty(indexPairs)
    utils.dlgs.showErrorDialog(parentFig, ...
        'No matching descriptors found. Adjust detector settings and retry.', ...
        'Alignment');
    return;
end
matchedOriginal  = validPtsOriginal(indexPairs(:, 1));
matchedDistorted = validPtsDistorted(indexPairs(:, 2));

% --- Robust transform fit (RANSAC). MaxDistance is in full-resolution pixels;
% a BigData preview reads the visible region resized for the screen, so it is
% converted to those pixels (visible full-resolution width / returned width)
maxDistance = obj.automaticOptions.estGeomTransform.MaxDistance;
if isBigData
    axesX = obj.mibModel.I{id}.axesX;
    visibleWidth = min(Width, axesX(2)) - max(0, axesX(1));
    maxDistance = maxDistance / max(visibleWidth / size(original, 2) * ratio, eps);
end
try
    [~, inlierIdx] = estgeotform2d(matchedDistorted, matchedOriginal, ...
        obj.BatchOpt.TransformationType{1}, ...
        'MaxNumTrials', obj.automaticOptions.estGeomTransform.MaxNumTrials, ...
        'Confidence',   obj.automaticOptions.estGeomTransform.Confidence, ...
        'MaxDistance',  maxDistance);
catch ME
    utils.dlgs.showErrorDialog(parentFig, ME, 'Not enough points');
    return;
end

% --- Render in a dedicated figure (uifigure so it shows above the AppContainer)
hFig = findall(groot, 'Type', 'figure', 'Tag', 'mib_FeaturePreview');
if isempty(hFig)
    hFig = figure('Tag', 'mib_FeaturePreview', 'NumberTitle', 'off', ...
        'Name', 'MIB: feature preview');
else
    figure(hFig);
    clf(hFig);
end
% point locations are full-resolution; scale them onto the downsampled display images
displayOriginal  = double(matchedOriginal.Location)  * ratio;
displayDistorted = double(matchedDistorted.Location) * ratio;
hS1 = subplot(1, 2, 1, 'Parent', hFig);
showMatchedFeatures(original, distorted, displayOriginal, displayDistorted, 'Parent', hS1);
title(hS1, sprintf('Matched points with outliers (slice %d to %d)', sliceNo, sliceNo + 1));
hS2 = subplot(1, 2, 2, 'Parent', hFig);
showMatchedFeatures(original, distorted, ...
    displayOriginal(inlierIdx, :), displayDistorted(inlierIdx, :), 'Parent', hS2);
title(hS2, sprintf('Inliers only (%d / %d)', nnz(inlierIdx), numel(inlierIdx)));

end
