function applyUserFix(obj, newOffsetYX, description, deferResolve)
% APPLYUSERFIX - Write a user-fixed pair offset into the current edge.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.applyUserFix(newOffsetYX, description)
%      obj.applyUserFix(newOffsetYX, description, deferResolve)
%      obj.applyUserFix(pairTform, description)
%
% The single write path shared by every fixing tool (drag,
% click-to-correlate, two-click match): backs up the original automatic edge
% once (for ``Z`` undo), replaces the measurement by the user's offset with
% ``source = 'user'`` / ``quality = 1`` - the solvers weight user edges at
% ``userEdgeWeight`` and never prune them - and re-solves globally unless
% deferred by the caller or auto-re-solve is off.
%
% Input Arguments:
%   - **newOffsetYX** - [1x2 or 1x3 double] pair offset ``[dy dx]`` (or
%     ``[dy dx dz]``) of tile j AS THE PAIR VIEW DRAWS IT, i.e. turned by the
%     pair's rotation (:meth:`pairGeometry`, ``.deltaYX``). Without a rotation
%     this is the ``positions(j,:) - positions(i,:)`` convention. With one, the
%     rotation is kept: the edge gets ``.tform`` with the same linear part and
%     the new shift, so a fix after a Rigid / Similarity / Affine solve does not
%     pull the two tiles to the same angle
%
%     Or a [3x3] ``pairTform``: the whole pair transform, tile j local -> tile i
%     local (xy), as a turn in the pair view leaves it
%     (:func:`utils.align.anchoredDragMatrix`). Stored as ``.tform =
%     inv(pairTform)``, ``.measured(1:2)`` the shift of tile j's pixel (1,1) and
%     ``.measured(3)`` the seam's current dz (:meth:`fixDz`). A pairTform that
%     moves no corner of tile j by half a pixel from a translation is stored as
%     that translation (``.tform = []``), like every other translation fix
%   - **description** - [char] short provenance text for the status line
%   - **deferResolve** *(optional)* - [logical] skip the auto re-solve
%     (default: ``false``)
%

if nargin < 4; deferResolve = false; end
if ~obj.dataValid() || isempty(obj.currentEdgeIdx); return; end
k = obj.currentEdgeIdx;
geometry = obj.pairGeometry(k);   % before the edge changes: the frame newOffsetYX was measured in

givenTform = [];
if isequal(size(newOffsetYX), [3 3])
    givenTform = newOffsetYX;
    cornerXY = givenTform(1:2, :) * [1; 1; 1] - [1; 1];
    newOffsetYX = [cornerXY(2), cornerXY(1), obj.fixDz(k)];
end
if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.StitchingInspector.applyUserFix: edge %d -> [%g %g] (%s)\n', ...
        k, newOffsetYX(1), newOffsetYX(2), description);
end

% One backup per edge = the ORIGINAL automatic measurement; consecutive fixes
% (e.g. a nudge sequence) keep the first backup so undo restores the auto edge.
if numel(obj.autoBackup) < numel(obj.stitching.edges)
    obj.autoBackup{numel(obj.stitching.edges)} = [];
end
if isempty(obj.autoBackup{k})
    obj.autoBackup{k} = obj.stitching.edges(k);
end

if isempty(givenTform)
    [measuredYX, pairTform] = geometry.edgeFromOffset(newOffsetYX(1:2));
else
    measuredYX = newOffsetYX(1:2);
    sizeJ = obj.stitching.layout(obj.stitching.edges(k).j).tileSize;
    cornerMove = (givenTform(1:2, 1:2) - eye(2)) * [sizeJ(2), sizeJ(2); sizeJ(1), -sizeJ(1)] / 2;
    pairTform = [];
    if max(abs(cornerMove(:))) >= 0.5; pairTform = inv(givenTform); end
end
obj.stitching.edges(k).measured(1:2) = measuredYX;
if numel(newOffsetYX) >= 3
    obj.stitching.edges(k).measured(3) = newOffsetYX(3);
end
obj.stitching.edges(k).source  = 'user';
obj.stitching.edges(k).quality = 1;
obj.stitching.edges(k).valid   = true;
obj.stitching.edges(k).tform   = pairTform;   % [] for a translation

edge = obj.stitching.edges(k);
if ~deferResolve && obj.autoResolveEnabled()
    obj.resolveBtn_Callback();   % re-solve + re-score + re-rank + SeamsUpdated
    obj.setStatus(sprintf('Seam %d-%d fixed (%s) - re-solved', edge.i, edge.j, description));
else
    obj.resolvePending = true;   % Stitch must re-solve first (Stitching.stitchBtn_Callback)
    obj.updateWidgets();
    obj.renderPairView();
    notify(obj, 'SeamsUpdated');
    obj.setStatus(sprintf('Seam %d-%d fixed (%s) - press Re-solve to apply globally', ...
        edge.i, edge.j, description));
end
end
