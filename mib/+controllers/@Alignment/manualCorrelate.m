function manualCorrelate(obj, clickXY)
% MANUALCORRELATE - Shift+click in the Manual session: snap the moving slice by local cross-correlation.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.manualCorrelate(clickXY)
%
% The click-to-correlate of the Stitching inspector
% (``StitchingInspector.correlateAtPoint``) for the current pair: a ROI of
% ``obj.manualSettings.roiSize`` pixels (default 128; Shift + mouse wheel) around
% the click is cut from the reference slice and matched by
% :func:`utils.stitch.localCorrelate` against the moving slice within
% ``obj.manualSettings.searchRadius`` pixels of where the current transform puts
% it; ``0`` (the default) uses half of the ROI size. See :meth:`manualSettingsDlg`.
%
% **Level.** Both sizes are in pixels of the level on screen: full resolution
% for a Standard dataset, ``obj.manual.texture.level`` (the pyramid level the
% overlay is drawn from, :meth:`manualRender`) for BigData. The box therefore
% keeps its size on screen at any zoom - on a whole-slide view 128 full-
% resolution pixels would be a dot - and the cost of one click stays the same.
% The found offset is scaled back to full resolution, so its precision is one
% pixel of that level: zoom in and Shift+click again to refine. Pixels come from
% :func:`manualReadRegion`: the reference window, and the part of the moving
% slice that ``inv(P)`` maps onto it (plus two level pixels), never a whole
% slice.
%
% The moving crop is resampled through the current pair transform ``P``
% onto the reference grid of the search window (``imwarp`` with world-limited
% ``imref2d`` views for both crops, ``OutputView``),
% so on a slice already roughly rotated / scaled by hand only the small
% remaining offset under the cursor has to be found. The offset ``[dy dx]``
% (``localCorrelate`` convention: reference pixel ``(r, c)`` matches moving
% pixel ``(r - dy, c - dx)``) says that the moving point shown at the click
% belongs at ``click + [dx dy]``.
%
% That move is applied with :func:`utils.align.anchoredDragMatrix`, exactly as if the user
% had dragged the clicked point to its match, so it respects the anchors: with
% no anchor (and in ``translation``) it is a plain shift; with anchor A it
% rotates (``rigid``) or rotates and scales (``similarity``, ``affine``) about
% A; with anchors A and B (``affine``) it shears with both fixed. ``similarity``
% and ``affine`` put the point exactly on its match, ``rigid`` only on the line
% from A through it. A Shift+click too close to anchor A or on the line AB
% cannot move the point and changes nothing. Repeated Shift+clicks refine the
% result. In ``translation`` the shift is rounded to whole pixels. A match that
% is not confident changes nothing and the status line says why, as in the
% inspector. The minimum peak is the ``localCorrelate`` default (0.5); the
% required lead of the peak over the best value outside its own hill is
% ``obj.manualSettings.minProminence`` (the correlation threshold of the
% settings dialog, ``0`` = off; see ``minProminence`` of
% :func:`utils.stitch.localCorrelate`). A peak of 0.5 or more that fails only
% that lead is reported as ambiguous, with both values, and points to the
% setting; a ridge-shaped peak (``'elongated-peak'``) asks for a corner or a
% spot. The previous state goes to the Ctrl+Z history.
%
% Input Arguments:
%   - **clickXY** - [1x2 double] click ``[x y]`` in reference data coordinates

% Updates
%

if isempty(obj.manual); return; end
pair = obj.manual.pair;
options = struct('roiSize', obj.manualSettings.roiSize, 'searchRadius', obj.manualSettings.searchRadius, ...
    'minProminence', obj.manualSettings.minProminence);
if options.searchRadius <= 0
    options.searchRadius = ceil(options.roiSize / 2);
end

if clickXY(1) < 0.5 || clickXY(2) < 0.5 || clickXY(1) > obj.manual.width + 0.5 || clickXY(2) > obj.manual.height + 0.5
    obj.manual.message = 'Shift+click inside the image to correlate.';
    obj.manualRender(false);
    return;
end

% the level on screen (manualRender); 1 = full resolution, always for Standard
level = 1;
scaleXY = [1 1];
if obj.manual.isBigData && isfield(obj.manual.texture, 'level')
    level = obj.manual.texture.level;
    scaleXY = obj.manual.texture.levelScaleXY;
end
levelText = '';
if level > 1; levelText = sprintf(' at pyramid level s%d', level - 1); end

% search window on the reference grid, in level pixels: ROI + search radius + a margin
halfWindow = ceil(options.roiSize / 2 + options.searchRadius + 8);
windowRect = [clickXY(1) + [-1 1] * halfWindow * scaleXY(1), clickXY(2) + [-1 1] * halfWindow * scaleXY(2)];
[refCrop, refEdges] = manualReadRegion(obj, 'reference', windowRect, level);

% the moving slice under the window: the window mapped back through P, plus
% two level pixels so the interpolation has neighbours at the border
pairMatrix = obj.manual.pairs.matrix{pair};
corners = pairMatrix \ [refEdges([1 2 2 1]); refEdges([3 3 4 4]); ones(1, 4)];
movingRect = [min(corners(1, :)) - 2 * scaleXY(1), max(corners(1, :)) + 2 * scaleXY(1), ...
    min(corners(2, :)) - 2 * scaleXY(2), max(corners(2, :)) + 2 * scaleXY(2)];
[movRaw, movEdges] = manualReadRegion(obj, 'moving', movingRect, level);
if isempty(refCrop) || isempty(movRaw)
    obj.manual.message = 'The moving image does not reach the click - drag it closer and try again.';
    obj.manualRender(false);
    return;
end
movingView = imref2d(size(movRaw), movEdges(1:2), movEdges(3:4));
outputView = imref2d(size(refCrop), refEdges(1:2), refEdges(3:4));
movCrop = imwarp(movRaw, movingView, affine2d(pairMatrix.'), 'linear', ...
    'OutputView', outputView, 'FillValues', 0);

obj.manual.message = sprintf('Correlating a %dx%d px ROI around the click%s...', options.roiSize, options.roiSize, levelText);
obj.manualRender(false);
drawnow;

% the click in crop pixels: level pixel j has its centre at (j - 0.5) * s + edge
clickLocal = [(clickXY(1) - refEdges(1)) / scaleXY(1) + 0.5, (clickXY(2) - refEdges(3)) / scaleXY(2) + 0.5];
[offsetYX, score, confident, debugInfo] = utils.stitch.localCorrelate(refCrop, movCrop, clickLocal, [0 0], options);

if ~confident
    if strcmp(debugInfo.reason, 'weak-peak') && score >= 0.5
        % the peak is high but another position scores almost as well
        obj.manual.message = sprintf(['Ambiguous match: NCC %.2f, another position %.2f (difference under %.2f) - ' ...
            'nothing changed. Lower the correlation threshold in the settings, or Shift+click a more distinctive spot.'], ...
            score, debugInfo.secondPeak, options.minProminence);
    elseif strcmp(debugInfo.reason, 'elongated-peak')
        obj.manual.message = sprintf(['The match can slide along a line or an edge under the click (NCC %.2f) - ' ...
            'nothing changed. Shift+click a corner or a small distinct spot.'], score);
    else
        obj.manual.message = sprintf(['No confident match at the click (%s, peak %.2f) - nothing changed. ' ...
            'Try a more distinctive spot, a larger ROI or a wider search.'], debugInfo.reason, score);
    end
    obj.manualRender(false);
    return;
end

shiftXY = [offsetYX(2), offsetYX(1)] .* scaleXY;      % level pixels -> full resolution
transformationType = obj.BatchOpt.TransformationType{1};
newMatrix = utils.align.anchoredDragMatrix(transformationType, pairMatrix, clickXY, clickXY + shiftXY, obj.manual.pairs.anchors{pair});
if isempty(newMatrix)
    obj.manual.message = sprintf(['Match found (NCC %.2f), but the click is too close to an anchor or on the ' ...
        'line between the anchors - nothing changed. Shift+click farther away.'], score);
    obj.manualRender(false);
    return;
end
if strcmp(transformationType, 'translation')
    newMatrix(1:2, 3) = round(newMatrix(1:2, 3));
end
manualPushHistory(obj);
obj.manual.pairs.matrix{pair} = newMatrix;
obj.manual.pairs.changed(pair) = true;
obj.manual.message = sprintf('Correlated%s: point moved by [%.1f %.1f] px, NCC %.2f.', levelText, shiftXY(1), shiftXY(2), score);
obj.manualRender(true);
end
