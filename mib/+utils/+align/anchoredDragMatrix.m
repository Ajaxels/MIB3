function newMatrix = anchoredDragMatrix(transformationType, startMatrix, startPoint, currentPoint, anchors)
% ANCHOREDDRAGMATRIX - Pair transform after moving one point of the moving image, with the anchors fixed.
%
% Syntax:
%   .. code-block:: matlab
%
%      newMatrix = utils.align.anchoredDragMatrix(transformationType, startMatrix, startPoint, currentPoint, anchors)
%
% The one rule for "the point of the moving image shown at ``startPoint`` goes to
% ``currentPoint``" while the anchors stay where they are. Used by a mouse drag and
% by Shift+click, which moves the clicked point to its correlation match, in two
% places: the Manual mode of the Alignment tool
% (:meth:`controllers.Alignment.manualButtonDown`,
% :meth:`controllers.Alignment.manualCorrelate`; moving = slice z+1, reference =
% slice z) and the pair view of the Stitching Inspector
% (:meth:`controllers.StitchingInspector.pairViewButtonDown`,
% :meth:`controllers.StitchingInspector.correlateAtPoint`; moving = tile j,
% reference = tile i). All points are reference data coordinates ``[x y]``; the
% result is ``D * startMatrix``.
%
% The stage is the number of anchors, capped by the type - ``translation`` 0,
% ``rigid`` / ``similarity`` 1, ``affine`` 2:
%
%   - stage 0: ``D`` = shift by ``currentPoint - startPoint``
%   - stage 1, anchor A: ``D`` = rotation about A by the angle between
%     ``startPoint - A`` and ``currentPoint - A``; ``similarity`` and ``affine``
%     also scale by ``|currentPoint - A| / |startPoint - A|``, so the point lands
%     exactly; ``rigid`` keeps the scale at 1, so it lands on the line from A
%     through the target at its old distance from A. Undefined (``[]``) while
%     ``|startPoint - A| < 2`` px
%   - stage 2, anchors A and B (``affine``): ``D`` = the affine map with
%     ``A -> A``, ``B -> B``, ``startPoint -> currentPoint``
%     (``D = [A B c; 1 1 1] / [A B s; 1 1 1]``). Undefined while ``startPoint``
%     is on (or within about 1 px of) the line AB
%
% Input Arguments:
%   - **transformationType** - [char] ``'translation'``, ``'rigid'``,
%     ``'similarity'`` or ``'affine'``
%   - **startMatrix** - [3x3] pair transform before the move (column convention)
%   - **startPoint**, **currentPoint** - [1x2] from / to, reference coordinates
%   - **anchors** - [n x 2] anchors of the pair, reference coordinates
%
% Output Arguments:
%   - **newMatrix** - [3x3] new pair transform, or ``[]`` when the move is
%     undefined at this stage (the caller keeps the old transform)

% Updates
%

switch transformationType
    case 'affine';                 maxStage = 2;
    case {'rigid', 'similarity'};  maxStage = 1;
    otherwise;                     maxStage = 0;
end
stage = min(size(anchors, 1), maxStage);

newMatrix = [];
switch stage
    case 0
        delta = currentPoint - startPoint;
        change = [1 0 delta(1); 0 1 delta(2); 0 0 1];
    case 1
        anchor = anchors(1, :);
        startVector = startPoint - anchor;
        currentVector = currentPoint - anchor;
        if norm(startVector) < 2 || norm(currentVector) < 1e-6; return; end
        angle = atan2(currentVector(2), currentVector(1)) - atan2(startVector(2), startVector(1));
        scale = 1;
        if ~strcmp(transformationType, 'rigid'); scale = norm(currentVector) / norm(startVector); end
        rotation = scale * [cos(angle), -sin(angle); sin(angle), cos(angle)];
        change = [rotation, anchor(:) - rotation * anchor(:); 0 0 1];
    otherwise
        source = [anchors(1, :).', anchors(2, :).', startPoint(:); 1 1 1];
        target = [anchors(1, :).', anchors(2, :).', currentPoint(:); 1 1 1];
        % startPoint on (or next to) the line AB: twice the triangle area below 1 px * |AB|
        if abs(det(source)) < max(1, norm(anchors(2, :) - anchors(1, :))); return; end
        change = target / source;
end
newMatrix = change * startMatrix;
end
