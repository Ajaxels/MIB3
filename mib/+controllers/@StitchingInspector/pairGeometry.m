function geometry = pairGeometry(obj, edgeIdx)
% PAIRGEOMETRY - How tile j of a seam lies in the frame of tile i, rotation included.
%
% Syntax:
%   .. code-block:: matlab
%
%      geometry = obj.pairGeometry(edgeIdx)
%
% The one place the inspector turns a seam into something it can draw and edit.
% Every view and tool of the pair (the overlay, the drag, Shift+click, the
% two-click match) works with tile i as it is and tile j **rotated about its own
% centre** by the linear part of the pair (``geometry.rotateTile``), which leaves
% a pure translation between the two (``geometry.deltaYX``). A fix measured in
% that frame goes back into the edge through ``geometry.edgeFromOffset``, which
% keeps the rotation and replaces only the shift.
%
% Where the pair transform comes from, in this order:
%
% - a user-fixed edge while its fix is not solved yet (``resolvePending``), or
%   after a translation solve - the fix as the user made it: ``.tform`` when
%   stored, else the translation in ``.measured``;
% - the solved per-tile transforms of the Stitching window
%   (``stitching.tforms``, after a Rigid / Similarity / Affine solve) -
%   ``inv(T_i) * T_j``, exactly what the fusers will write. Also for a solved
%   user fix: one made before fixes kept the rotation has no ``.tform`` and would
%   otherwise hide the rotation the solve found;
% - otherwise the difference of the solved positions.
%
% A pair whose linear part moves no corner of tile j by half a pixel or more is
% treated as a translation, so a Translation solve takes the same path as before
% this existed (``geometry.rotated = false``, ``rotateTile`` returns its input).
%
% Input Arguments:
%   - **edgeIdx** - [double] index into ``obj.stitching.edges``
%
% Output Arguments:
%   - **geometry** - [struct] with fields:
%
%     - ``.rotated`` - [logical] the linear part is not the identity
%     - ``.linearPart`` - [2x2] tile j-local to tile i-local, xy order
%     - ``.deltaYX`` - [1x2] offset of the rotated tile j in tile i's frame:
%       its pixel ``(r, c)`` lies on tile i's pixel ``(r + dy, c + dx)``
%     - ``.offsetYX`` - [1x2] shift of tile j's pixel (1,1) in tile i's frame, the
%       convention of ``edge.measured``; equals ``.deltaYX`` without a rotation.
%       What the offset readout shows, so it compares with ``measured``
%     - ``.rotationDeg`` - [double] rotation angle of ``.linearPart``, degrees
%     - ``.pairTform`` - [3x3] the full pair transform, tile j local -> tile i
%       local (xy, column convention), before the half-pixel rounding to a
%       translation; what a turn in the pair view starts from
%     - ``.rotateTile`` - [function_handle] ``tile -> rotated tile`` of the same
%       size, ``[H W]`` or ``[H W D C]``; works on a tile and on a downsampled
%       copy alike, since it turns about the array centre. Pixels rotated in
%       from outside the tile are 0
%     - ``.edgeFromOffset`` - [function_handle] ``deltaYX -> [measuredYX, tform]``,
%       the edge fields of the pair placed at a new ``deltaYX`` with the same
%       linear part: ``measuredYX`` is the shift of tile j's pixel (1,1)
%       (``positions(j) - positions(i)`` once solved), ``tform`` the tile-local
%       map i -> j stored in ``edge.tform`` (``[]`` for a translation)
%
% See also controllers.StitchingInspector.applyUserFix, utils.stitch.solveGlobalAffine

edge = obj.stitching.edges(edgeIdx);
layout = obj.stitching.layout;
tforms = obj.stitching.tforms;

hasSolvedTforms = ~isempty(tforms) && numel(tforms) >= max(edge.i, edge.j);
showsUserValue = strcmp(edge.source, 'user') && (obj.resolvePending || ~hasSolvedTforms);
if showsUserValue && isfield(edge, 'tform') && ~isempty(edge.tform)
    pairTform = inv(double(edge.tform));
elseif showsUserValue
    pairTform = [1 0 edge.measured(2); 0 1 edge.measured(1); 0 0 1];
elseif hasSolvedTforms
    pairTform = double(tforms{edge.i}) \ double(tforms{edge.j});
else
    deltaYX = obj.stitching.positions(edge.j, 1:2) - obj.stitching.positions(edge.i, 1:2);
    pairTform = [1 0 deltaYX(2); 0 1 deltaYX(1); 0 0 1];
end
linearPart = pairTform(1:2, 1:2);
sizeJ = layout(edge.j).tileSize;
centreJ = [(sizeJ(2) + 1) / 2; (sizeJ(1) + 1) / 2];          % xy
rotated = max(abs((linearPart - eye(2)) * [sizeJ(2) / 2; sizeJ(1) / 2]), [], 'all') >= 0.5 || ...
    max(abs((linearPart - eye(2)) * [sizeJ(2) / 2; -sizeJ(1) / 2]), [], 'all') >= 0.5;

cornerXY = pairTform(1:2, :) * [1; 1; 1] - [1; 1];
geometry = struct('rotated', rotated, 'linearPart', linearPart, 'pairTform', pairTform, ...
    'offsetYX', [cornerXY(2), cornerXY(1)], ...
    'rotationDeg', atan2d(linearPart(2, 1), linearPart(1, 1)));
if rotated
    % x_i = L*x_j + t; the rotated tile x' = L*(x_j - c) + c, so x_i = x' + (t + L*c - c)
    shiftXY = pairTform(1:2, 3) + linearPart * centreJ - centreJ;
    geometry.deltaYX = [shiftXY(2), shiftXY(1)];
    geometry.rotateTile = @(tile) rotateAboutCentre(tile, linearPart);
    geometry.edgeFromOffset = @(offsetYX) edgeFromRotatedOffset(offsetYX, linearPart, centreJ);
else
    geometry.linearPart = eye(2);
    geometry.rotationDeg = 0;
    geometry.deltaYX = geometry.offsetYX;
    geometry.rotateTile = @(tile) tile;
    geometry.edgeFromOffset = @(offsetYX) deal(offsetYX(1:2), []);
end
end

% =========================================================================
function [measuredYX, tform] = edgeFromRotatedOffset(offsetYX, linearPart, centreJ)
% EDGEFROMROTATEDOFFSET - Edge fields for the rotated tile j placed at offsetYX.
translationXY = [offsetYX(2); offsetYX(1)] - linearPart * centreJ + centreJ;
pairTform = [linearPart, translationXY; 0 0 1];               % j-local -> i-local
cornerXY = pairTform(1:2, :) * [1; 1; 1] - [1; 1];
measuredYX = [cornerXY(2), cornerXY(1)];
tform = inv(pairTform);                                       % i-local -> j-local, edge.tform
end

% =========================================================================
function tile = rotateAboutCentre(tile, linearPart)
% ROTATEABOUTCENTRE - Turn every plane of a [H W ...] array about its centre.
tileSize = size(tile);
centre = [(tileSize(2) + 1) / 2; (tileSize(1) + 1) / 2];
warpMatrix = [linearPart, centre - linearPart * centre; 0 0 1];
planes = reshape(tile, tileSize(1), tileSize(2), []);
planes = imwarp(planes, affinetform2d(warpMatrix), 'linear', ...
    'OutputView', imref2d(tileSize(1:2)), 'FillValues', 0);
tile = reshape(planes, tileSize);
end
