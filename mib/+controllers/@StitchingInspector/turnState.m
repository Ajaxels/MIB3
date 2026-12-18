function state = turnState(obj)
% TURNSTATE - Can the seam on screen be turned by hand, and about which points.
%
% Syntax:
%   .. code-block:: matlab
%
%      state = obj.turnState()
%
% Turning a tile in the pair view - a left drag or Shift+click with turning points
% pinned, as in the Manual mode of the Alignment tool - needs a solve that keeps a
% rotation: *Transform type* Rigid, Similarity or Affine with *Allow rotation*
% ticked in the parent Stitching window. A Translation solve ignores ``edge.tform``
% and a solve without *Allow rotation* projects every rotation to zero
% (:func:`utils.stitch.solveGlobalAffine`), so a turn made there would be thrown
% away by the next re-solve; turning is refused instead.
%
% Turning points are pinned in tile i's frame (the pair view's axes coordinates,
% full-resolution pixels) and belong to one seam (``obj.turnAnchors.edgeIdx``):
% they are ignored on any other seam and in the Fix Z boundary view. How many
% count follows the transform type, as in :func:`utils.align.anchoredDragMatrix`:
% one for Rigid / Similarity (turn, or turn and scale, about it), two for Affine
% (the grabbed point moves with both fixed).
%
% Output Arguments:
%   - **state** - [struct] with fields:
%
%     - ``.type`` - [char] ``'translation'``, ``'rigid'``, ``'similarity'`` or
%       ``'affine'``, the parent's *Transform type* in the spelling of
%       :func:`utils.align.anchoredDragMatrix`
%     - ``.maxAnchors`` - [double] how many turning points the type uses; ``0``
%       when turning is not available
%     - ``.reason`` - [char] why turning is not available, ``''`` when it is
%     - ``.anchors`` - [n x 2] turning points ``[x y]`` of the seam on screen,
%       empty when there are none or turning is not available
%     - ``.lockedType`` - [char] the type to turn with while scaling is locked
%       (*Lock scaling* of the right-click menu, ``obj.lockTurnScale``, inverted
%       by Shift during a drag): ``'rigid'`` when one turning point is used by a
%       Similarity or Affine type, so the tile turns and keeps its scale;
%       otherwise ``.type`` (Rigid never scales; two Affine points fix the
%       transform by themselves)

state = struct('type', 'translation', 'maxAnchors', 0, 'reason', '', 'anchors', zeros(0, 2), ...
    'lockedType', 'translation');
batchOpt = obj.stitching.BatchOpt;
state.type = lower(batchOpt.TransformType{1});
state.lockedType = state.type;
if strcmp(state.type, 'translation')
    state.reason = 'Turning a tile needs Transform type Rigid, Similarity or Affine (Registration tab)';
    return;
end
if ~batchOpt.AllowRotation
    state.reason = 'Turning a tile needs Allow rotation ticked (Registration tab)';
    return;
end
if obj.boundaryModeActive()
    state.reason = 'The Fix Z view shifts mosaic slices; tiles are turned in Fix XY';
    return;
end
state.maxAnchors = 1 + strcmp(state.type, 'affine');
if ~isempty(obj.turnAnchors) && isequal(obj.turnAnchors.edgeIdx, obj.currentEdgeIdx)
    state.anchors = obj.turnAnchors.points;
end
if size(state.anchors, 1) == 1; state.lockedType = 'rigid'; end
end
