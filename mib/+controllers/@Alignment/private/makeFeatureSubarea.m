function [subarea, errorText] = makeFeatureSubarea(obj, id, subareaType, xRange, yRange)
% MAKEFEATURESUBAREA - Build the in-memory subarea struct for feature-based v2 detection.
%
% Syntax:
%   .. code-block:: matlab
%
%      [subarea, errorText] = makeFeatureSubarea(obj, id, subareaType, xRange, yRange)
%
% Builds the ``subarea`` struct consumed by :func:`utils.align.detectSliceFeaturesV2`
% for an in-memory dataset, and validates that the requested layer can be
% used. Shared by :meth:`AutomaticFeatureBasedV2_Alignment` and
% :meth:`previewFeaturesBtn_Callback` so the preview restricts detection
% exactly as the alignment does. Not used for BigData / HDD: those callers
% accept only a manual rectangle and build the struct themselves.
%
% Input Arguments:
%   - **obj** - :class:`controllers.Alignment`.
%   - **id** - [numeric] dataset id.
%   - **subareaType** - [char] ``'Full image'``, ``'Manually specified'``,
%     ``'Mask'`` or ``'Selection'`` (``BatchOpt.Subarea{1}``).
%   - **xRange**, **yRange** - [numeric, 1x2] ``[min max]`` pixel limits of the
%     manual rectangle (``BatchOpt.minX/maxX``, ``minY/maxY``).
%
% Output Arguments:
%   - **subarea** - struct with ``type``, ``x``, ``y`` and ``readMaskFcn``; for
%     ``'Mask'`` / ``'Selection'``, ``readMaskFcn`` reads the layer of slice ``n``
%     of the current orientation via ``getData2D``.
%   - **errorText** - [char] non-empty when Mask is selected but the dataset
%     has no mask, or Selection is selected but the selection layer is
%     disabled (``enableSelection == 0``); the caller shows it and stops.

errorText = '';
subarea = struct('type', subareaType, 'x', xRange, 'y', yRange, 'readMaskFcn', []);
if ~ismember(subareaType, {'Mask', 'Selection'}); return; end

if strcmp(subareaType, 'Mask') && ~obj.mibModel.I{id}.maskExist
    errorText = 'Subarea is set to Mask, but the dataset has no mask.';
    return;
end
if strcmp(subareaType, 'Selection') && obj.mibModel.I{id}.enableSelection == 0
    errorText = 'Subarea is set to Selection, but the selection layer is disabled.';
    return;
end
layerName = lower(subareaType);
subarea.readMaskFcn = @(sliceIndex) cell2mat(obj.mibModel.getData2D( ...
    layerName, sliceIndex, [], NaN, struct('blockModeSwitch', 0)));
end
