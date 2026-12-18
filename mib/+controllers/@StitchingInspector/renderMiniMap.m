function renderMiniMap(obj)
% RENDERMINIMAP - Layout overview: tiles coloured by their worst seam score.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.renderMiniMap()
%
% Each tile is a patch at its SOLVED position, coloured by the worst score of
% its incident edges (green → red; grey when all incident edges are excluded).
% The current pair's tiles get a bold blue outline. Clicking jumps the review
% to whichever SEAM of the current layer is nearest the click point - not
% just the clicked tile's single worst seam, and not just whichever patch
% happens to be drawn on top of an overlap - see
% :meth:`controllers.StitchingInspector.edgeAtMiniMapPoint`.
%
% Only the tiles of ONE Z-layer are drawn - the layer of the current seam (the
% lower tile of a cross-layer pair). A multi-layer mosaic stacks every layer at
% the same XY, so drawing them all overlaps the boxes and merges the labels;
% restricting to the current layer keeps the overview readable and it follows
% the selected seam. The layer is named in the axes title when there is more
% than one.
%
% When the per-tile thumbnails are available (:func:`ensureTileThumbs`), a
% low-res FUSED preview is composited at the solved positions behind the
% patches (which then drop to a light tint), so a gross misplacement shows in
% the actual image content - re-composited on every redraw, so it tracks each
% re-solve.
%

if ~obj.hasWidget('miniMapAxes'); return; end
mapAxes = obj.view.handles.miniMapAxes;
cla(mapAxes);
% Harmless fallback only - see the real (always-present, always-pickable)
% hit target laid down below, which is what actually receives every click.
mapAxes.ButtonDownFcn = @(~, ~) obj.miniMapButtonDown();

layout = obj.stitching.layout;
edges = obj.stitching.edges;
positions = obj.stitching.positions;
numTiles = numel(layout);

% Worst incident VALID seam score per tile - over the seams the TABLE lists in
% the current fix mode (in-plane in Fix XY, cross-layer / section-to-section in
% Fix Z), so a tile's tint and its rows agree. Counting every seam made a tile
% amber in Fix XY over a section-to-section link the table does not show (and
% which scores low by nature: it compares two different sections). A mode with
% no such seam on the drawn layer (Z-stacks on one layer, Fix Z) falls back to
% all seams rather than leave the map grey.
isCrossLayer = strcmp({edges.direction}, 'z');
countedSeams = isCrossLayer == strcmp(obj.fixMode(), 'z');
drawnTiles = obj.currentLayerTiles();
if ~any(countedSeams & (ismember([edges.i], drawnTiles) | ismember([edges.j], drawnTiles)))
    countedSeams = true(size(isCrossLayer));
end
worstScore = nan(numTiles, 1);
for k = 1:numel(edges)
    if ~edges(k).valid || ~countedSeams(k); continue; end
    s = edges(k).seamScore;
    if isempty(s); s = NaN; end
    for tileIdx = [edges(k).i, edges(k).j]
        if isnan(worstScore(tileIdx)) || (~isnan(s) && s < worstScore(tileIdx))
            worstScore(tileIdx) = s;
        end
        if isnan(s); worstScore(tileIdx) = -Inf; end   % NaN-scored edge: worst
    end
end

% Fix Z shows a crop of the MOSAIC, not a tile pair: no tile is outlined, the
% crop's rectangle is drawn instead (below the tiles loop).
currentTiles = [];
showsMosaicCrop = obj.boundaryModeActive() && ~isempty(obj.zMosaicCrops);
if ~showsMosaicCrop && ~isempty(obj.currentEdgeIdx)
    currentTiles = [edges(obj.currentEdgeIdx).i, edges(obj.currentEdgeIdx).j];
end
% Serial sections: label tiles by their folder, as the seam table names them.
isSectionLayout = obj.isSectionLayout();

% Draw a single Z-layer: the current seam's layer (its lower tile for a
% cross-layer pair), else the first layer. Layers stack at the same XY, so
% this is what stops the boxes/labels from overlapping.
zLayers = arrayfun(@(t) t.zLayer, layout);
drawTiles = obj.currentLayerTiles();
currentLayer = layout(drawTiles(1)).zLayer;

hold(mapAxes, 'on');

% One CLICKABLE object spanning every drawn tile's bounding box, laid down
% FIRST (bottom of the stack). The tile patches above it are
% PickableParts='none', so a click anywhere in the layout passes straight
% through them to whichever pixel of THIS object is underneath - giving an
% exact CurrentPoint with no z-order ambiguity. (A UIAxes' own ButtonDownFcn
% is not a reliable fallback once every child is non-pickable, so the mini-map
% needs one real, always-present hit target rather than relying on that.)
extentX0 = min(positions(drawTiles, 2)); extentY0 = min(positions(drawTiles, 1));
extentX1 = max(positions(drawTiles, 2) + arrayfun(@(t) layout(t).tileSize(2), drawTiles(:)));
extentY1 = max(positions(drawTiles, 1) + arrayfun(@(t) layout(t).tileSize(1), drawTiles(:)));

% Low-res fused preview behind the patches (skipped when thumbs declined).
obj.ensureTileThumbs();
patchAlpha = 0.85;   % opaque score fill when there is no image behind
if ~isempty(obj.tileThumbs)
    scale = obj.thumbScale;
    minY = min(positions(drawTiles, 1)); minX = min(positions(drawTiles, 2));
    canvasH = 1; canvasW = 1;
    placeRC = zeros(numTiles, 2);
    for tileIdx = drawTiles(:)'
        placeRC(tileIdx, :) = round((positions(tileIdx, 1:2) - [minY, minX]) / scale) + 1;
        canvasH = max(canvasH, placeRC(tileIdx, 1) + size(obj.tileThumbs{tileIdx}, 1) - 1);
        canvasW = max(canvasW, placeRC(tileIdx, 2) + size(obj.tileThumbs{tileIdx}, 2) - 1);
    end
    fusedCanvas = zeros(canvasH, canvasW, 'single');
    for tileIdx = drawTiles(:)'
        thumb = obj.tileThumbs{tileIdx};
        rows = placeRC(tileIdx, 1):placeRC(tileIdx, 1) + size(thumb, 1) - 1;
        cols = placeRC(tileIdx, 2):placeRC(tileIdx, 2) + size(thumb, 2) - 1;
        fusedCanvas(rows, cols) = thumb;   % overwrite blend - preview only
    end
    % Pixel-centre extents in full-res units, same convention as the pair view.
    hitTarget = image(mapAxes, 'XData', [minX, minX + (canvasW - 1) * scale], ...
        'YData', [minY, minY + (canvasH - 1) * scale], ...
        'CData', repmat(fusedCanvas, 1, 1, 3));
    patchAlpha = 0.25;   % light score tint so the image stays readable
else
    % No thumbnail to double as the hit target: an invisible patch instead.
    % FaceAlpha=0 makes it fully transparent WITHOUT disabling hit-testing on
    % its face (only HitTest/PickableParts do that).
    hitTarget = patch(mapAxes, 'XData', [extentX0, extentX1, extentX1, extentX0], ...
        'YData', [extentY0, extentY0, extentY1, extentY1], ...
        'FaceColor', [1 1 1], 'FaceAlpha', 0, 'EdgeColor', 'none');
end
hitTarget.ButtonDownFcn = @(~, ~) obj.miniMapButtonDown();
% All tiles are one patch: with an object per tile the map of a 328-tile mosaic
% took over a second, twice after every fix.
tileSizes = reshape([layout(drawTiles).tileSize], [], numel(drawTiles))';
x0 = positions(drawTiles, 2);
y0 = positions(drawTiles, 1);
x1 = x0 + tileSizes(:, 2);
y1 = y0 + tileSizes(:, 1);
tileFaces = reshape(1:4 * numel(drawTiles), 4, [])';
tileVertices = [reshape([x0, x1, x1, x0]', [], 1), reshape([y0, y0, y1, y1]', [], 1)];
faceColors = cell2mat(arrayfun(@tileColor, reshape(worstScore(drawTiles), [], 1), 'UniformOutput', false));
patch(mapAxes, 'Faces', tileFaces, 'Vertices', tileVertices, ...
    'FaceVertexCData', faceColors, 'FaceColor', 'flat', 'FaceAlpha', patchAlpha, ...
    'EdgeColor', [0.25 0.25 0.25], 'LineWidth', 0.5, 'HitTest', 'off', 'PickableParts', 'none');
isCurrent = ismember(drawTiles(:), currentTiles);
if any(isCurrent)
    patch(mapAxes, 'Faces', tileFaces(isCurrent, :), 'Vertices', tileVertices, 'FaceColor', 'none', ...
        'EdgeColor', [0.10 0.35 0.95], 'LineWidth', 2.5, 'HitTest', 'off', 'PickableParts', 'none');
end
tileLabels = drawTiles(:);
if isSectionLayout; tileLabels = [layout(drawTiles).stageTile]'; end
% Labels only while they fit into the tiles: on a mosaic of hundreds they ran into
% each other and hid the score colours (and were most of the drawing time).
mapPixels = getpixelposition(mapAxes);
screenScale = min(mapPixels(3:4) ./ [extentX1 - extentX0, extentY1 - extentY0]);
labelSize = [7 * numel(sprintf('%d', max(tileLabels))), 12];     % [width height], screen px at FontSize 9
if all(screenScale * median([x1 - x0, y1 - y0], 1) >= labelSize)
    % black in both themes: the label sits on the pale tile colour, not on the axes background
    text(mapAxes, (x0 + x1) / 2, (y0 + y1) / 2, compose('%d', tileLabels), 'Clipping', 'on', ...
        'Color', [0 0 0], 'HorizontalAlignment', 'center', 'FontSize', 9, 'HitTest', 'off', ...
        'PickableParts', 'none');
end
if showsMosaicCrop
    cropBox = obj.zMosaicCrops.regionPositions;   % [r0 r1; c0 c1], solved-position frame
    patch(mapAxes, 'XData', cropBox(2, [1 2 2 1]), 'YData', cropBox(1, [1 1 2 2]), ...
        'FaceColor', 'none', 'EdgeColor', [0.10 0.35 0.95], 'LineWidth', 2.5, ...
        'HitTest', 'off', 'PickableParts', 'none');
end
hold(mapAxes, 'off');
set(mapAxes, 'YDir', 'reverse', 'XTick', [], 'YTick', []);
axis(mapAxes, 'equal');
axis(mapAxes, 'tight');

% Name the shown layer only when the mosaic actually has more than one.
if numel(unique(zLayers)) > 1
    title(mapAxes, sprintf('Z-layer %d', currentLayer), 'FontSize', 9);
else
    title(mapAxes, '');
end

end

% =====================================================================
function color = tileColor(worstScore)
% TILECOLOR - Worst incident score to a face colour (grey = no scored edges).
if isnan(worstScore)
    color = [0.8 0.8 0.8];
elseif worstScore >= 0.7
    color = [0.55 0.85 0.55];
elseif worstScore >= 0.4
    color = [0.98 0.85 0.45];
else
    color = [0.95 0.45 0.45];
end
end
