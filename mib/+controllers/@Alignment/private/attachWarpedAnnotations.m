function tformInfo = attachWarpedAnnotations(tformInfo, ds, cumTforms, depth)
% ATTACHWARPEDANNOTATIONS - Carry the annotations of a BigData dataset into the aligned canvas.
%
% Syntax:
%   .. code-block:: matlab
%
%      tformInfo = attachWarpedAnnotations(tformInfo, ds, cumTforms, depth)
%
% Private helper of the BigData alignment paths (``LandmarksBigData_Alignment``,
% ``manualApply``). :meth:`applyAlignmentBigData` re-initialises the dataset from
% the new store, so the annotations are captured here and re-added there. Each
% position (``[z x y t]``, level-0) is mapped by the transform of its slice and
% then from world to pixel coordinates of ``tformInfo.outputView`` (from
% :func:`buildAffineTformInfo`). Positions on slices outside ``1..depth`` are
% kept as they are. Without annotations ``tformInfo`` is returned unchanged.
%
% Input Arguments:
%   - **tformInfo** - struct from :func:`buildAffineTformInfo`
%   - **ds** - :class:`core.MibDataset` with the annotations
%   - **cumTforms** - ``{depth x 1}`` cell of ``affinetform2d``, level-0
%   - **depth** - [double] number of slices
%
% Output Arguments:
%   - **tformInfo** - with ``.annotations`` (``.labelText``,
%     ``.labelPositions``, ``.labelValues``) when the dataset has annotations

% Updates
%

if ds.annotations.getLabelsNumber() == 0; return; end
[aText, aVal, aPos] = ds.annotations.getLabels();   % [z x y t]
warpedPos = aPos;
for a = 1:size(aPos, 1)
    zSlice = round(aPos(a, 1));
    if zSlice < 1 || zSlice > depth; continue; end
    [wx, wy] = transformPointsForward(cumTforms{zSlice}, aPos(a, 2), aPos(a, 3));
    [px, py] = worldToIntrinsic(tformInfo.outputView, wx, wy);
    warpedPos(a, 2) = px;
    warpedPos(a, 3) = py;
end
tformInfo.annotations = struct('labelText', {aText}, ...
    'labelPositions', warpedPos, 'labelValues', aVal);
end
