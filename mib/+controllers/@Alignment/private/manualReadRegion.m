function [crop, edges] = manualReadRegion(obj, role, rect, level)
% MANUALREADREGION - Read a region of the current pair of the Manual session at a pyramid level.
%
% Syntax:
%   .. code-block:: matlab
%
%      [crop, edges] = manualReadRegion(obj, role, rect, level)
%
% Private helper of the Manual mode: the only place the session reads pixels.
% Used for the overlay textures (:meth:`manualRender`) and for the Shift+click
% correlation (:meth:`manualCorrelate`).
%
%   - **Standard** dataset - the region is cut from the full slice cached for
%     the pair (``obj.manual.cache.refSlice`` / ``.movSlice``); ``level`` is
%     ignored, the result is at full resolution
%   - **BigData** dataset (``obj.manual.isBigData``) - nothing is cached; the
%     region is read from the store at pyramid level ``level`` through
%     ``MibImage.getData`` (``.pyramidLevel`` with ``.x`` / ``.y`` /
%     ``.z`` in full-resolution coordinates). A whole-slide slice is never
%     read, only what the view or the correlation window needs
%
% The pyramid maps full-resolution pixel ``x`` to level pixel ``ceil(x / s)``
% (``s`` = scale factor of the level, ``MibVirtualImage.getDataZarr``), so
% level pixel ``j`` covers the full-resolution data range
% ``[(j - 1) * s + 0.5, j * s + 0.5]``; ``edges`` returns that range for the
% whole crop, which is how the caller places the crop (``imref2d`` world
% limits, surface corners). At ``s = 1`` it is the usual ``[c0 - 0.5, c1 + 0.5]``.
%
% Input Arguments:
%   - **role** - [char] ``'reference'`` or ``'moving'`` image of the current
%     pair (slice and channel from :func:`manualPairSource`)
%   - **rect** - [1x4 double] ``[x0 x1 y0 y1]`` wanted, full-resolution data
%     coordinates; may reach outside the image, it is clipped
%   - **level** - [double] 1-based pyramid level (BigData only)
%
% Output Arguments:
%   - **crop** - [single matrix] the region of the image's colour channel,
%     ``[]`` when ``rect`` does not overlap the image
%   - **edges** - [1x4 double] ``[x0 x1 y0 y1]`` full-resolution data
%     coordinates of the outer pixel edges of ``crop``, ``[]`` with an empty crop

% Updates
%

crop = [];
edges = [];
width = obj.manual.width;
height = obj.manual.height;
x0 = max(1, floor(rect(1)));  x1 = min(width, ceil(rect(2)));
y0 = max(1, floor(rect(3)));  y1 = min(height, ceil(rect(4)));
if x1 < x0 || y1 < y0; return; end

if ~obj.manual.isBigData
    if strcmp(role, 'reference')
        crop = obj.manual.cache.refSlice(y0:y1, x0:x1);
    else
        crop = obj.manual.cache.movSlice(y0:y1, x0:x1);
    end
    edges = [x0 - 0.5, x1 + 0.5, y0 - 0.5, y1 + 0.5];
    return;
end

source = manualPairSource(obj);
if strcmp(role, 'moving')
    sliceIndex = source.movSlice;
    channel = source.movChannel;
else
    sliceIndex = source.refSlice;
    channel = source.refChannel;
end
image = obj.mibModel.I{obj.manual.id}.image;
scales = image.pyramid.levelScaleFactors(level, :);      % [y x z]
getDataOptions = struct('pyramidLevel', level, 'x', [x0 x1], 'y', [y0 y1], ...
    'z', [sliceIndex sliceIndex], 't', [1 1]);
data = image.getData('image', 3, channel, getDataOptions);
crop = single(data(:, :, 1, 1, 1));
if isempty(crop); edges = []; return; end
column0 = max(1, ceil(x0 / scales(2) - 1e-9));
row0 = max(1, ceil(y0 / scales(1) - 1e-9));
column1 = column0 + size(crop, 2) - 1;
row1 = row0 + size(crop, 1) - 1;
edges = [(column0 - 1) * scales(2) + 0.5, column1 * scales(2) + 0.5, ...
    (row0 - 1) * scales(1) + 0.5, row1 * scales(1) + 0.5];
end
