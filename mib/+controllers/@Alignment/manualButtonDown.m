function manualButtonDown(obj)
% MANUALBUTTONDOWN - Mouse press in the image view during the Manual alignment session.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.manualButtonDown()
%
% Installed as ``WindowButtonDownFcn`` of the image document by
% :func:`manualReassertMouse`. What the press does:
%
% =======================  =====================================================
% Press                    Action
% =======================  =====================================================
% left drag                change the pair transform ``P`` (see below); a press
%                          that moves less than 3 screen pixels changes nothing
% Shift + left click       :meth:`manualCorrelate` at the click, at every stage:
%                          the clicked point is moved to its match by the same
%                          rule as a drag, so the anchors stay fixed
% right drag (>= 3 px)     pan, delegated to ``MibImageDocument.gui_WindowButtonDownFcn``
% right click              ``rigid`` / ``similarity`` / ``affine``: add an anchor at
%                          the click; the anchor that completes the point set of
%                          the type (2, 2, 3) accepts the pair
%                          (:func:`manualAcceptPair`). Ignored in ``translation``
% Ctrl + click (either     remove the anchor of the shown pair nearest to the
% button)                  click, when it lies within ``anchorPickRadius`` (15)
%                          screen pixels; recorded for Ctrl+Z
% double click             ignored
% =======================  =====================================================
%
% **Removing an anchor.** Ctrl+Z undoes changes in the order they were made,
% so it cannot reach the anchors of a pair accepted several pairs back. A pair
% keeps its anchors after it is accepted and shows them again when the user
% browses back to it, where Ctrl+click removes one. Only the anchor goes: the
% transform ``P`` stays, the following anchors move up one place (B becomes A
% when A is removed), and the next drag works at the stage of the anchors that
% are left. The right click that completes the point set again accepts the pair
% again. Distances are measured on screen (data distance / ``magFactor``), so
% the pick radius does not depend on the zoom. On Windows Ctrl + left click
% arrives as ``SelectionType = 'alt'``, the same as the right button, and
% Ctrl is read from ``MibController.currentModifier``.
%
% **The drag** moves the point of the moving slice under the press ``s`` to the
% current point ``p`` (reference data coordinates) from the transform ``P0`` at
% the press, by :func:`utils.align.anchoredDragMatrix`: a shift with no anchor (or in
% ``translation``), a rotation about anchor A - with scaling in ``similarity`` and
% ``affine`` - with one anchor, an affine map keeping A and B with two
% (``affine``). So each type is reached through its minimal point set: one pair of points
% fixes a translation, two fix a rigid or a similarity transform (rotation,
% and the uniform scale from the change of distance to A), three fix an affine.
% A type switched in the middle of a pair just caps the stage; the anchors stay.
%
% During the drag only the corners of the moving surface change
% (:func:`manualPlaceMoving`), so the moving slice follows
% the pointer at once. In ``translation`` the shift is rounded to whole pixels on
% release. Releasing records the state before the drag for Ctrl+Z
% (:func:`manualPushHistory`) and re-renders with new textures, because the
% moving slice now covers a different area. ``Esc`` during the drag calls
% ``obj.manual.drag.cancelFcn``: the transform goes back to ``P0`` and the
% figure callbacks are restored, the button may still be down. The scroll wheel
% is switched off during the drag, a zoom would change the mapping under it.
%
% **The right button** is the pan button of MIB, so the press is first handed
% to the document, which starts its pan; the document's ``WindowButtonUpFcn`` is
% then chained so that on release (a) the pan ends as usual, (b) the mouse is
% taken back (:func:`manualReassertMouse` - the pan restores MIB's handlers) and
% (c) a press that did not move becomes the anchor click. The anchor is the point
% under the cursor at the press, before the pan changed the axes coordinates.

% Updates
%

if isempty(obj.manual) || ~isempty(obj.manual.drag); return; end
imageDocument = obj.manual.imageDocument;
if ~isvalid(imageDocument); return; end
hFig = imageDocument.UIFigure;
imViewAxes = imageDocument.handles.imViewAxes;
selectionType = hFig.SelectionType;
modifier = obj.mibController.currentModifier;
dataToAxes = obj.manual.dataToAxes;
pair = obj.manual.pair;
transformationType = obj.BatchOpt.TransformationType{1};
usesAnchors = ~strcmp(transformationType, 'translation');
switch transformationType
    case 'affine';                 anchorsToFinish = 3;
    case {'rigid', 'similarity'};  anchorsToFinish = 2;
    otherwise;                     anchorsToFinish = Inf;
end
anchors = obj.manual.pairs.anchors{pair};

pressPoint = toData(imViewAxes, dataToAxes);
pressPixel = hFig.CurrentPoint;

switch selectionType
    case 'normal'
        startDrag();
    case 'extend'       % Shift + click (also the middle button)
        obj.manual.message = '';
        obj.manualCorrelate(pressPoint);
    case 'alt'
        if any(strcmp(modifier, 'control'))     % Ctrl + either button
            removeAnchor();
            return;
        end
        startRightPress();
end

    % ---------------------------------------------------------------------
    function removeAnchor()
        anchorPickRadius = 15;      % screen pixels
        if isempty(anchors)
            obj.manual.message = 'This pair has no anchors to remove.';
            obj.manualRender(false);
            return;
        end
        screenDistances = vecnorm(anchors - pressPoint, 2, 2) / obj.mibModel.getMagFactor();
        [nearestDistance, anchorIndex] = min(screenDistances);
        if nearestDistance > anchorPickRadius
            obj.manual.message = 'No anchor next to the click: Ctrl+click on an anchor to remove it.';
            obj.manualRender(false);
            return;
        end
        manualPushHistory(obj);
        obj.manual.pairs.anchors{pair}(anchorIndex, :) = [];
        obj.manual.message = sprintf('Anchor %d removed.', anchorIndex);
        obj.manualRender(false);
    end

    % ---------------------------------------------------------------------
    function startRightPress()
        imageDocument.gui_WindowButtonDownFcn();
        panUpFcn = hFig.WindowButtonUpFcn;
        if isempty(panUpFcn)     % no pan was started: treat as the click
            manualReassertMouse(obj);
            rightClick();
            return;
        end
        hFig.WindowButtonUpFcn = @(src, evnt) rightRelease(panUpFcn, src, evnt);
    end

    % ---------------------------------------------------------------------
    function rightRelease(panUpFcn, src, evnt)
        moved = max(abs(hFig.CurrentPoint - pressPixel)) >= 3;
        panUpFcn(src, evnt);
        if ~isvalid(obj) || isempty(obj.manual); return; end
        manualReassertMouse(obj);
        if ~moved; rightClick(); end
    end

    % ---------------------------------------------------------------------
    function rightClick()
        if ~usesAnchors || isempty(obj.manual) || obj.manual.pair ~= pair; return; end
        currentAnchors = obj.manual.pairs.anchors{pair};
        manualPushHistory(obj);
        obj.manual.pairs.anchors{pair} = [currentAnchors; pressPoint];
        if size(currentAnchors, 1) + 1 >= anchorsToFinish
            manualAcceptPair(obj);
        else
            obj.manual.message = sprintf('Anchor %d at [%.0f %.0f].', size(currentAnchors, 1) + 1, pressPoint(1), pressPoint(2));
            obj.manualRender(false);
        end
    end

    % ---------------------------------------------------------------------
    function startDrag()
        startMatrix = obj.manual.pairs.matrix{pair};
        dragActive = false;
        saved = struct('motion', {hFig.WindowButtonMotionFcn}, 'up', {hFig.WindowButtonUpFcn}, ...
            'scroll', {hFig.WindowScrollWheelFcn});
        hFig.WindowScrollWheelFcn = [];
        hFig.WindowButtonMotionFcn = @(~, ~) onMotion();
        hFig.WindowButtonUpFcn = @(~, ~) onRelease();
        obj.manual.drag = struct('cancelFcn', @cancelDrag);

        % -----------------------------------------------------------------
        function onMotion()
            if ~dragActive
                if max(abs(hFig.CurrentPoint - pressPixel)) < 3; return; end
                dragActive = true;
                hFig.Pointer = 'fleur';
                obj.manual.message = '';
                if isfield(obj.manual.graphics, 'roiBox') && isgraphics(obj.manual.graphics.roiBox)
                    obj.manual.graphics.roiBox.Visible = 'off';
                end
            end
            newMatrix = utils.align.anchoredDragMatrix(transformationType, startMatrix, pressPoint, toData(imViewAxes, dataToAxes), anchors);
            if isempty(newMatrix); return; end
            obj.manual.pairs.matrix{pair} = newMatrix;
            manualPlaceMoving(obj, newMatrix);
        end

        % -----------------------------------------------------------------
        function onRelease()
            restoreCallbacks();
            if ~dragActive; return; end
            newMatrix = obj.manual.pairs.matrix{pair};
            if ~usesAnchors     % translation: whole pixels, no resampling blur
                newMatrix(1:2, 3) = round(newMatrix(1:2, 3));
            end
            obj.manual.pairs.matrix{pair} = newMatrix;
            if ~isequal(newMatrix, startMatrix)
                manualPushHistory(obj, startMatrix, anchors);
                obj.manual.pairs.changed(pair) = true;
            end
            obj.manualRender(true);
        end

        % -----------------------------------------------------------------
        function cancelDrag()
            restoreCallbacks();
            obj.manual.pairs.matrix{pair} = startMatrix;
            obj.manual.message = 'Drag cancelled - nothing changed.';
            obj.manualRender(false);
        end

        % -----------------------------------------------------------------
        function restoreCallbacks()
            hFig.WindowButtonMotionFcn = saved.motion;
            hFig.WindowButtonUpFcn = saved.up;
            hFig.WindowScrollWheelFcn = saved.scroll;
            hFig.Pointer = 'crosshair';
            obj.manual.drag = [];
        end
    end
end

% =========================================================================
function point = toData(imViewAxes, dataToAxes)
% Cursor position as reference data coordinates [x y].
axesPoint = imViewAxes.CurrentPoint(1, 1:2);
dataPoint = dataToAxes \ [axesPoint(:); 1];
point = dataPoint(1:2).';
end
