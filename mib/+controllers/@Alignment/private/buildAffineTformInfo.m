function tformInfo = buildAffineTformInfo(cumTforms, H0, W0, depth, transformMode, bgImage)
% BUILDAFFINETFORMINFO - Output canvas and tformInfo for an affine BigData alignment.
%
% Syntax:
%   .. code-block:: matlab
%
%      tformInfo = buildAffineTformInfo(cumTforms, H0, W0, depth, transformMode, bgImage)
%
% Private helper of the BigData alignment paths (``LandmarksBigData_Alignment``,
% ``manualApply``): projects the four level-0 image corners of every slice
% through its transform to size the output canvas, and fills the ``tformInfo``
% struct of :meth:`applyAlignmentBigData` (``mode = 'affine'``).
%
%   - ``'extended'`` - the canvas is the bounding box of all projected corners;
%     a world-limited ``OutputView`` (``imref2d`` with world limits from the
%     box) places raw, unbaked transforms of any type correctly, and
%     ``originShift`` (``[minX0 - 1, minY0 - 1]``) shifts the bounding box of
%     the dataset by the same amount
%   - ``'cropped'`` - the canvas keeps the source size ``H0 x W0``, everything
%     mapped outside is clipped
%
% Input Arguments:
%   - **cumTforms** - ``{depth x 1}`` cell of ``affinetform2d``, level-0,
%     source -> aligned (column convention ``A``)
%   - **H0**, **W0** - [double] level-0 height and width of the source
%   - **depth** - [double] number of slices
%   - **transformMode** - [char] ``'extended'`` or ``'cropped'``
%   - **bgImage** - [double] background value for areas outside the source
%
% Output Arguments:
%   - **tformInfo** - struct with ``.mode``, ``.tforms``, ``.outputSize``
%     ``[H W]``, ``.originShift`` ``[x y]``, ``.outputView``, ``.backgroundValue``

% Updates
%

corners = [1, 1; W0, 1; W0, H0; 1, H0];
allX = zeros(4 * depth, 1);
allY = zeros(4 * depth, 1);
for k = 1:depth
    [wx, wy] = transformPointsForward(cumTforms{k}, corners(:, 1), corners(:, 2));
    allX((k-1)*4+1:k*4) = wx;
    allY((k-1)*4+1:k*4) = wy;
end
if strcmp(transformMode, 'extended')
    minX0 = floor(min(allX));   maxX0 = ceil(max(allX));
    minY0 = floor(min(allY));   maxY0 = ceil(max(allY));
    newW0 = maxX0 - minX0 + 1;
    newH0 = maxY0 - minY0 + 1;
    outputView = imref2d([newH0, newW0], [minX0, maxX0], [minY0, maxY0]);
    originShift = [minX0 - 1, minY0 - 1];
else   % cropped
    newW0 = W0;   newH0 = H0;
    outputView = imref2d([H0, W0]);
    originShift = [0, 0];
end
tformInfo = struct();
tformInfo.mode            = 'affine';
tformInfo.tforms          = cumTforms;
tformInfo.outputSize      = [newH0, newW0];
tformInfo.originShift     = originShift;
tformInfo.outputView      = outputView;
tformInfo.backgroundValue = bgImage;
end
