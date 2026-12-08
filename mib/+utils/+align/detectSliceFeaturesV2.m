function [features, validPts, hasArea, errorText] = detectSliceFeaturesV2(slice, sliceIndex, ...
    subarea, detectPointsType, automaticOptions, ratio)
% DETECTSLICEFEATURESV2 - Detect features and extract descriptors on one slice, restricted to a subarea.
%
% Syntax:
%   .. code-block:: matlab
%
%      [features, validPts, hasArea, errorText] = utils.align.detectSliceFeaturesV2( ...
%          slice, sliceIndex, subarea, detectPointsType, automaticOptions, ratio)
%
% Per-slice detection step of the automatic feature-based v2 alignment, shared
% by :func:`utils.align.fitPerSliceV2` (the alignment) and
% :meth:`controllers.Alignment.previewFeaturesBtn_Callback` (the *Preview*
% button), so the preview shows exactly the points the alignment would use.
%
% Features are detected only inside the area given by ``subarea``, but the
% returned point locations are in **whole-slice, full-resolution pixels**
% (the analysis downsampling ``ratio`` and the crop offset are undone), so a
% transform fitted on them applies to the whole slice unchanged:
%
%   - ``'Full image'`` - the whole slice is used.
%   - ``'Manually specified'`` - the slice is cropped to ``subarea.x`` /
%     ``subarea.y`` (clamped to the slice) before detection.
%   - ``'Mask'`` / ``'Selection'`` - the slice is cropped to the bounding box
%     of ``subarea.readMaskFcn(sliceIndex)`` and points outside the mask are
%     dropped before descriptor extraction. The image outside the mask is NOT
%     filled (as drift correction does): a filled border creates an artificial
%     edge whose features would follow the mask instead of the image. When the
%     mask is empty on this slice, ``hasArea`` is ``false`` and nothing is
%     detected; the caller decides what that means.
%
% Input Arguments:
%   - **slice** - [numeric] 2-D grayscale slice at the caller's resolution.
%   - **sliceIndex** - [numeric] slice number; passed to ``subarea.readMaskFcn``
%     and used in error messages.
%   - **subarea** - struct:
%
%     - ``.type`` - [char] ``'Full image'``, ``'Manually specified'``, ``'Mask'``
%       or ``'Selection'``.
%     - ``.x``, ``.y`` - [numeric, 1x2] ``[min max]`` pixel range in the
%       coordinates of ``slice`` (``'Manually specified'`` only).
%     - ``.readMaskFcn`` - [function handle] ``@(sliceIndex) -> 2-D mask`` of the
%       same size as ``slice`` (``'Mask'`` / ``'Selection'`` only).
%
%   - **detectPointsType** - [char] detector name, see :func:`utils.align.detectFeatures`.
%   - **automaticOptions** - struct with the detector settings and
%     ``rotationInvariance`` (``controllers.Alignment.automaticOptions``).
%   - **ratio** - [numeric] analysis downsampling (``1`` = none).
%
% Output Arguments:
%   - **features** - descriptors from ``extractFeatures``, or ``[]``.
%   - **validPts** - points matching ``features``; ``.Location`` in whole-slice
%     full-resolution pixels, or ``[]``.
%   - **hasArea** - [logical] ``false`` when the Mask / Selection area is empty
%     on this slice (``errorText`` stays empty in that case).
%   - **errorText** - [char] non-empty when the subarea is outside the slice or
%     no features were found; the caller shows it.
%
% See also: utils.align.fitPerSliceV2, utils.align.detectFeatures

features = [];
validPts = [];
hasArea = true;
errorText = '';

offsetX = 0;
offsetY = 0;
areaMask = [];
switch subarea.type
    case 'Manually specified'
        [sliceHeight, sliceWidth] = size(slice, [1 2]);
        x1 = max(1, round(subarea.x(1)));
        x2 = min(sliceWidth, round(subarea.x(2)));
        y1 = max(1, round(subarea.y(1)));
        y2 = min(sliceHeight, round(subarea.y(2)));
        if x2 <= x1 || y2 <= y1
            errorText = sprintf(['The manually specified subarea (x: %g-%g, y: %g-%g) is outside ' ...
                'slice %d (%d x %d pixels).'], subarea.x(1), subarea.x(2), ...
                subarea.y(1), subarea.y(2), sliceIndex, sliceWidth, sliceHeight);
            return;
        end
        slice = slice(y1:y2, x1:x2);
        offsetX = x1 - 1;
        offsetY = y1 - 1;
    case {'Mask', 'Selection'}
        areaMask = subarea.readMaskFcn(sliceIndex) > 0;
        rowsWithArea = find(any(areaMask, 2));
        if isempty(rowsWithArea)
            hasArea = false;
            return;
        end
        colsWithArea = find(any(areaMask, 1));
        y1 = rowsWithArea(1);   y2 = rowsWithArea(end);
        x1 = colsWithArea(1);   x2 = colsWithArea(end);
        slice = slice(y1:y2, x1:x2);
        areaMask = areaMask(y1:y2, x1:x2);
        offsetX = x1 - 1;
        offsetY = y1 - 1;
end

if ratio ~= 1; slice = imresize(slice, ratio, 'bicubic'); end
points = utils.align.detectFeatures(slice, detectPointsType, automaticOptions);

% Mask / Selection: keep only points inside the area (locations are in the
% resized crop, the mask is at the crop's original resolution)
if ~isempty(areaMask) && ~isempty(points)
    locations = double(points.Location) / ratio;
    cols = min(max(round(locations(:, 1)), 1), size(areaMask, 2));
    rows = min(max(round(locations(:, 2)), 1), size(areaMask, 1));
    points = points(areaMask(sub2ind(size(areaMask), rows, cols)));
end

if isempty(points)
    if strcmp(subarea.type, 'Full image')
        errorText = sprintf('No features detected on slice %d with "%s".', ...
            sliceIndex, detectPointsType);
    else
        errorText = sprintf(['No features detected inside the subarea (%s) on slice %d with "%s".\n\n' ...
            'Enlarge the area or adjust the feature-detector settings.'], ...
            subarea.type, sliceIndex, detectPointsType);
    end
    return;
end

if ~strcmp(detectPointsType, 'Oriented FAST and rotated BRIEF (ORB)')
    [features, validPts] = extractFeatures(slice, points, ...
        'Upright', automaticOptions.rotationInvariance);
else
    [features, validPts] = extractFeatures(slice, points);
end
validPts.Location = validPts.Location / ratio + [offsetX, offsetY];
end
