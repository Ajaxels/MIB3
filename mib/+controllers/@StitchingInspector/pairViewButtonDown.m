function pairViewButtonDown(obj, evnt)
% PAIRVIEWBUTTONDOWN - Click/drag state machine of the pair view.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.pairViewButtonDown(evnt)
%
% A **Shift+click** (``SelectionType = 'extend'``; the hover ROI box from
% :func:`pairViewMotion` previews the region) triggers click-to-correlate at
% that spot (:meth:`correlateAtPoint`) - the automated fine-tune. A
% **Ctrl+Shift+click** (Fix Z) runs the same at EVERY Z boundary of the stack
% (:meth:`correlateStackAtPoint`). A plain
% DRAG switches the axes to a live two-layer overlay - tile *i* as a grey
% background, tile *j* at 50% alpha following the pointer (per the plan, no
% ``imfuse`` recompute per mouse event) - and applies the released delta as a
% user fix. A plain click without movement does nothing (stray clicks must
% never move tiles). In two-click landmark mode the point is routed to the
% landmark collector instead. A **right-click drag** (``SelectionType =
% 'alt'``) pans the view instead - it never edits alignment, so it works in
% every mode (including two-click and Fix Z) and is never mistaken for a
% tile fix.
%
% **Esc** during a left drag abandons it (``obj.dragCancelFcn``, called from
% :func:`keyPress_Callback`): the pair view is re-rendered at the offset it had
% before the press and the release applies nothing - the button may still be
% held, so the release handler is detached rather than told to skip.
%
% With **turning points** pinned on the seam (:meth:`turnState`, right-click
% menu), the left drag TURNS tile j instead of shifting it, as in the Manual mode
% of the Alignment tool: about the one point for Rigid (turn) and Similarity
% (turn and scale), with the two points fixed for Affine
% (:func:`utils.align.anchoredDragMatrix`). Tile j is then drawn as a textured
% surface whose four corners follow the transform, so every motion event only
% moves the corners; the release applies the whole pair transform
% (:meth:`applyUserFix`). A move that is undefined (the press on a turning point)
% leaves the tile where it was. With *Lock scaling* (``obj.lockTurnScale``) a turn
% about one point keeps the tile's scale (``turn.lockedType``); Shift held during
% the drag inverts the lock, read on every motion event so it can be pressed and
% released mid-drag (Shift at the PRESS is a Shift+click instead).
%
% A **right-click released without moving** opens the tile-order menu
% (``obj.tileOrderMenu``, the pair view's ``ContextMenu``, filled by
% :meth:`fillTileOrderMenu`). All this function does for it is record whether
% the right press turned into a pan (``obj.rightDragMoved``, >= 3 screen
% pixels), so the menu can stay empty - and therefore closed - after one.
%
% Input Arguments:
%   - **evnt** - hit event from an image ``ButtonDownFcn``
%     (``IntersectionPoint`` in pairAxes data coordinates)
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.StitchingInspector.pairViewButtonDown: triggered\n');
end
if ~obj.dataValid() || isempty(obj.currentEdgeIdx); return; end

startPoint = evnt.IntersectionPoint(1:2);   % [x y] in axes data coords
figureHandle = obj.view.gui;
pairAxes = obj.view.handles.pairAxes;
panPoint = []; panXFull = []; panYFull = [];
pressPixel = [];

% Ctrl+Shift+click: correlate every Z boundary of the stack at this spot. Read
% from the inspector's own key state, BEFORE SelectionType: a Ctrl+click
% reports 'alt', exactly like the right-click pan below.
if obj.ctrlDown && obj.shiftDown && ~obj.twoClick.active
    obj.correlateStackAtPoint(startPoint);
    return;
end
if strcmp(figureHandle.SelectionType, 'alt')   % right-click = pan, never a tile fix
    beginPan();
    return;
end

if obj.twoClick.active
    obj.twoClickHandlePoint(startPoint);
    return;
end
if isempty(obj.pairStrip); return; end

if strcmp(figureHandle.SelectionType, 'extend')   % Shift+click = correlate in the box
    obj.correlateAtPoint(startPoint);
    return;
end

edge = obj.stitching.edges(obj.currentEdgeIdx);
deltaYX = obj.pairStrip.deltaYX;
geometry = [];   % Fix XY: tile j as the pair view draws it (pairGeometry); set when a drag starts
displayScale = obj.pairStrip.scale;
% Axes data units are full-res pixels: keep the click-vs-drag threshold at
% ~3 SCREEN pixels regardless of the display downsampling.
dragThreshold = 3 * displayScale;

dragActive = false;
imageJ = [];
baseX = []; baseY = [];
turn = obj.turnState();
turning = ~isempty(turn.anchors);   % turning points pinned: the drag turns tile j
startPairTform = [];                % pair transform before the drag (turning)
pairTform = [];                     % pair transform the drag has reached (turning)
cornersJ = [];                      % tile j corners, tile j local [x; y; 1] (turning)

figureHandle.WindowButtonMotionFcn = @(~, ~) onMotion();
figureHandle.WindowButtonUpFcn = @(~, ~) onRelease();
obj.dragCancelFcn = @cancelDrag;

    % -----------------------------------------------------------------
    function point = axesPoint()
        currentPoint = pairAxes.CurrentPoint;
        point = currentPoint(1, 1:2);
    end

    % -----------------------------------------------------------------
    function beginPan()
        % Right-click drag: pans XLim/YLim, clamped to the rendered extent
        % (same border clamp as the mouse-wheel zoom in scrollWheel_Callback)
        % so the view cannot be dragged into empty space.
        panPoint = axesPoint();
        pressPixel = figureHandle.CurrentPoint;
        obj.rightDragMoved = false;   % a still right-click opens the tile-order menu
        imageHandles = findobj(pairAxes, 'Type', 'image');
        if ~isempty(imageHandles)
            panXFull = [min(cellfun(@(x) min(x), {imageHandles.XData})), ...
                        max(cellfun(@(x) max(x), {imageHandles.XData}))] + [-0.5, 0.5];
            panYFull = [min(cellfun(@(y) min(y), {imageHandles.YData})), ...
                        max(cellfun(@(y) max(y), {imageHandles.YData}))] + [-0.5, 0.5];
        else
            panXFull = pairAxes.XLim;
            panYFull = pairAxes.YLim;
        end
        figureHandle.Pointer = 'hand';
        figureHandle.WindowButtonMotionFcn = @(~, ~) onPanMotion();
        figureHandle.WindowButtonUpFcn = @(~, ~) onPanRelease();
    end

    % -----------------------------------------------------------------
    function onPanMotion()
        if ~obj.rightDragMoved && max(abs(figureHandle.CurrentPoint - pressPixel)) >= 3
            obj.rightDragMoved = true;
        end
        point = axesPoint();
        shift = point - panPoint;
        if all(shift == 0); return; end
        newXLimits = pairAxes.XLim - shift(1);
        newYLimits = pairAxes.YLim - shift(2);
        newXLimits = newXLimits - max(0, newXLimits(2) - panXFull(2)) + max(0, panXFull(1) - newXLimits(1));
        newYLimits = newYLimits - max(0, newYLimits(2) - panYFull(2)) + max(0, panYFull(1) - newYLimits(1));
        pairAxes.XLim = newXLimits;
        pairAxes.YLim = newYLimits;
        panPoint = axesPoint();   % re-anchor using the (possibly clamped) new mapping
    end

    % -----------------------------------------------------------------
    function onPanRelease()
        figureHandle.Pointer = 'arrow';
        figureHandle.WindowButtonMotionFcn = @(~, ~) obj.pairViewMotion();
        figureHandle.WindowButtonUpFcn = '';
        % Persist like the wheel zoom, so the panned view survives the next
        % re-render (score refresh, nudge, fix) of this same seam.
        obj.pairZoom = struct('edgeIdx', obj.currentEdgeIdx, ...
            'xLim', pairAxes.XLim, 'yLim', pairAxes.YLim);
    end

    % -----------------------------------------------------------------
    function onMotion()
        point = axesPoint();
        if ~dragActive
            if max(abs(point - startPoint)) < dragThreshold; return; end
            beginDrag();
        end
        if isempty(imageJ) || ~isvalid(imageJ); return; end
        if turning
            dragType = turn.type;
            if xor(obj.lockTurnScale, obj.shiftDown); dragType = turn.lockedType; end
            newTform = utils.align.anchoredDragMatrix(dragType, startPairTform, startPoint, point, turn.anchors);
            if isempty(newTform); return; end   % on the turning point: undefined, keep the last
            pairTform = newTform;
            placeCorners();
        else
            shift = point - startPoint;
            imageJ.XData = baseX + shift(1);
            imageJ.YData = baseY + shift(2);
        end
    end

    % -----------------------------------------------------------------
    function cancelDrag()
        % Esc: drop the press as if it never happened. Nothing was applied yet
        % (fixes are applied on release only), so re-rendering restores the
        % pre-drag view exactly.
        figureHandle.WindowButtonMotionFcn = @(~, ~) obj.pairViewMotion();
        figureHandle.WindowButtonUpFcn = '';
        obj.dragCancelFcn = [];
        if dragActive
            obj.renderPairView();
            obj.setStatus('Drag cancelled - nothing changed.');
        end
    end

    % -----------------------------------------------------------------
    function onRelease()
        % Restore the persistent hover handler (the Shift ROI box).
        figureHandle.WindowButtonMotionFcn = @(~, ~) obj.pairViewMotion();
        figureHandle.WindowButtonUpFcn = '';
        obj.dragCancelFcn = [];
        if ~dragActive
            return;   % plain click without movement: intentionally a no-op
        end
        shift = axesPoint() - startPoint;               % [dx dy] in full-res px
        if turning
            if isequal(pairTform, startPairTform)
                obj.renderPairView();   % nothing turned: back to the normal view
                return;
            end
            linearPart = pairTform(1:2, 1:2);
            obj.applyUserFix(pairTform, sprintf('turned by %.2f deg', ...
                atan2d(linearPart(2, 1), linearPart(1, 1)) - geometry.rotationDeg));
            return;
        end
        if obj.boundaryModeActive()
            % Fix Z boundary view: the drag re-aligns mosaic slice z to z-1.
            newDelta = deltaYX + [shift(2), shift(1)];
            obj.applyZBoundaryFix(newDelta, sprintf('drag [%.1f %.1f]', shift(2), shift(1)));
        else
            newOffsetYX = geometry.deltaYX + [shift(2), shift(1)];
            obj.applyUserFix([newOffsetYX, obj.fixDz(obj.currentEdgeIdx)], ...
                sprintf('drag [%.1f %.1f]', shift(2), shift(1)));
        end
    end

    % -----------------------------------------------------------------
    function beginDrag()
        % Two-layer full-pair overlay in the tile-i coordinate frame (same
        % frame as renderPairView, so pointer deltas are full-res pixels):
        % tile i grey in place, tile j at 50% alpha following the pointer.
        dragActive = true;
        % Drag exactly the slices on screen (renderPairView stored them).
        sliceA = 1; sliceB = 1;
        if ~isempty(obj.viewSlice) && isequal(obj.viewSlice.edgeIdx, obj.currentEdgeIdx)
            sliceA = obj.viewSlice.sliceA;
            sliceB = obj.viewSlice.sliceB;
        end
        if obj.boundaryModeActive()
            % Fix Z boundary view: the fused mosaic crops of slices z-1 and z
            % on screen (buildZMosaicCrops) - exactly the pixels shown.
            tileI = obj.zMosaicCrops.sliceA;
            tileJ = obj.zMosaicCrops.sliceB;
        else
            geometry = obj.pairGeometry(obj.currentEdgeIdx);
            tileI = takeSlice(obj.readerFcn(edge.i), sliceA);
            tileJ = takeSlice(obj.readerFcn(edge.j), sliceB);
            if ~turning
                tileJ = geometry.rotateTile(tileJ);   % turned as drawn; the surface turns itself
            end
        end
        if displayScale > 1
            tileI = imresize(tileI, 1 / displayScale);
            tileJ = imresize(tileJ, 1 / displayScale);
        end
        low = min(min(tileI(:)), min(tileJ(:)));
        high = max(max(tileI(:)), max(tileJ(:)));
        if high <= low; high = low + 1; end

        cla(pairAxes);
        obj.pairImageHandles = [];
        xI = [1, 1 + (size(tileI, 2) - 1) * displayScale];
        yI = [1, 1 + (size(tileI, 1) - 1) * displayScale];
        xJ = xI + deltaYX(2);
        yJ = yI + deltaYX(1);
        image(pairAxes, 'XData', xI, 'YData', yI, ...
            'CData', repmat((tileI - low) / (high - low), 1, 1, 3));
        if turning
            % Pixel EDGES of tile j, full resolution, in its own frame: the surface
            % spans them exactly as the image would, and a parallelogram textured
            % surface shows the affine warp exactly.
            sizeJ = obj.stitching.layout(edge.j).tileSize;
            cornersJ = [0.5, sizeJ(2) + 0.5, 0.5, sizeJ(2) + 0.5; ...
                        0.5, 0.5, sizeJ(1) + 0.5, sizeJ(1) + 0.5; 1 1 1 1];
            startPairTform = geometry.pairTform;
            pairTform = startPairTform;
            hold(pairAxes, 'on');
            imageJ = surface(pairAxes, zeros(2), zeros(2), ones(2), ...
                'CData', repmat((tileJ - low) / (high - low), 1, 1, 3), ...
                'FaceColor', 'texturemap', 'EdgeColor', 'none', 'FaceAlpha', 0.5, ...
                'HitTest', 'off', 'PickableParts', 'none');
            hold(pairAxes, 'off');
            placeCorners();
            placed = pairTform * cornersJ;
            xJ = [min(placed(1, :)), max(placed(1, :))];
            yJ = [min(placed(2, :)), max(placed(2, :))];
            obj.drawTurnAnchors();
        else
            imageJ = image(pairAxes, 'XData', xJ, 'YData', yJ, ...
                'CData', repmat((tileJ - low) / (high - low), 1, 1, 3));
            imageJ.AlphaData = 0.5;
            baseX = xJ; baseY = yJ;
        end
        set(pairAxes, 'YDir', 'reverse', 'XTick', [], 'YTick', []);
        if ~isempty(obj.pairZoom) && isequal(obj.pairZoom.edgeIdx, obj.currentEdgeIdx)
            % Keep the user's wheel zoom - fine drags are done zoomed in.
            set(pairAxes, 'XLim', obj.pairZoom.xLim, 'YLim', obj.pairZoom.yLim);
        else
            % Filled to the axes' shape like every other view, so the drag
            % preview does not jump to a letterboxed column and back.
            [dragXLim, dragYLim] = obj.pairAxesFillLimits( ...
                [min(xI(1), xJ(1)) - 1, max(xI(2), xJ(2)) + 1], ...
                [min(yI(1), yJ(1)) - 1, max(yI(2), yJ(2)) + 1]);
            set(pairAxes, 'XLim', dragXLim, 'YLim', dragYLim);
        end
        if turning
            title(pairAxes, sprintf('Turning tile %d (50%% alpha) about the turning point - release to fix, Esc to cancel', ...
                edge.j));
        elseif obj.boundaryModeActive()
            title(pairAxes, sprintf(['Dragging slice %d (50%% alpha) over slice %d - ' ...
                'release to shift the mosaic above, Esc to cancel'], sliceB, sliceA));
        else
            title(pairAxes, sprintf('Dragging tile %d (50%% alpha) over tile %d - release to fix, Esc to cancel', ...
                edge.j, edge.i));
        end
    end

    % -----------------------------------------------------------------
    function placeCorners()
        % PLACECORNERS - Put the turning surface where pairTform takes tile j.
        placed = pairTform * cornersJ;   % columns: top-left, top-right, bottom-left, bottom-right
        imageJ.XData = [placed(1, 1), placed(1, 2); placed(1, 3), placed(1, 4)];
        imageJ.YData = [placed(2, 1), placed(2, 2); placed(2, 3), placed(2, 4)];
    end
end

% =====================================================================
function slice = takeSlice(tile, sliceIdx)
% TAKESLICE - [H W D C] -> single 2D slice (first channel), index clamped.
tile = single(tile(:, :, :, 1));
slice = tile(:, :, min(max(sliceIdx, 1), size(tile, 3)));
end

