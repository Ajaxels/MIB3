function manualPlaceMoving(obj, pairMatrix)
% MANUALPLACEMOVING - Put the moving slice of the Manual session where the pair transform maps it.
%
% Syntax:
%   .. code-block:: matlab
%
%      manualPlaceMoving(obj, pairMatrix)
%
% Private helper of the Manual mode, called by :meth:`manualRender` and on
% every mouse move of a drag (:meth:`manualButtonDown`). The texture of the
% moving slice covers the rectangle ``obj.manual.texture.movRect``
% (``[x0 x1 y0 y1]``, full-resolution moving data coordinates, pixel edges -
% also for a texture read at a coarser pyramid level); its four corners
% are mapped through ``pairMatrix`` (3x3, column convention, moving ->
% reference data coordinates) and written to ``XData`` / ``YData`` of
% ``movSurface``. The surface is then a parallelogram in reference data
% coordinates, inside ``movGroup`` whose ``Matrix`` is only the data -> axes
% map ``L`` (scale and shift).
%
% Why not ``movGroup.Matrix = L * P``: ``hgtransform`` accepts translation,
% rotation and scaling, but any shear - the affine step with two anchors, or a
% rotation while ``L`` scales X and Y differently - makes it warn
% ``MATLAB:hg:DiceyTransformMatrix`` ("may cause rendering problems") on every
% assignment. A 2x2 textured surface is drawn as two triangles, and both
% triangles of a parallelogram carry the same affine texture mapping, so moving
% the corners renders any affine ``P`` exactly. Setting four corners per mouse
% move costs no more than setting the matrix.
%
% Input Arguments:
%   - **pairMatrix** - [3x3 double] transform of the pair to show

% Updates
%

if isempty(obj.manual) || ~isfield(obj.manual.texture, 'movRect') || ...
        ~isfield(obj.manual.graphics, 'movSurface') || ~isgraphics(obj.manual.graphics.movSurface)
    return;
end
rect = obj.manual.texture.movRect;
if isempty(rect); return; end       % no part of the moving slice near the view
% grid points of the surface: (1,1) = (x0, y0), (1,2) = (x1, y0), (2,1) = (x0, y1), (2,2) = (x1, y1)
cornerX = [rect(1), rect(2); rect(1), rect(2)];
cornerY = [rect(3), rect(3); rect(4), rect(4)];
set(obj.manual.graphics.movSurface, ...
    'XData', pairMatrix(1, 1) * cornerX + pairMatrix(1, 2) * cornerY + pairMatrix(1, 3), ...
    'YData', pairMatrix(2, 1) * cornerX + pairMatrix(2, 2) * cornerY + pairMatrix(2, 3));
end
