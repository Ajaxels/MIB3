function timelinePointerMoved(obj)
% TIMELINEPOINTERMOVED - Follow the mouse: continue a drag, or show what a click would do.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.timelinePointerMoved()
%
% Window ``WindowButtonMotionFcn``; it also keeps ``CurrentPoint`` of the axes up to
% date for the mouse wheel and the context menu. With a drag in progress
% (:attr:`dragState`, started by :meth:`timelineButtonDown` or :meth:`rulerButtonDown`):
%
% - ``'scrub'`` - the playhead follows the pointer and the frame is shown in the
%   viewer. A frame is applied only when the previous one has been drawn
%   (:attr:`isScrubApplying`), so a slow renderer skips frames instead of lagging
%   behind; the frame under the pointer is applied when the button is released.
% - ``'moveItem'``, ``'resizeBlock'``, ``'moveKey'`` - nothing happens until the
%   pointer has moved ``dragThresholdPixels`` pixels, so a click does not shift an
%   item by a frame. Then the item is placed at its start frame (duration) plus the
%   number of frames the pointer moved; the timeline clamps it between its
%   neighbours. Only the drawing and the inspector are refreshed while dragging.
%
% Without a drag, the pointer over the timeline becomes a hand over an item and a
% resize arrow over the right end of a rotation block.
%
% Not marked for the developer mode: it runs on every mouse move.

% Updates
%

dragThresholdPixels = 3;
if isempty(obj.timelineAxes) || ~isvalid(obj.timelineAxes); return; end
drag = obj.dragState;

if isempty(drag)
    pointerPosition = obj.timelineAxes.CurrentPoint(1, 1:2);
    xLimits = obj.timelineAxes.XLim;
    yLimits = obj.timelineAxes.YLim;
    pointerShape = 'arrow';
    if pointerPosition(1) >= xLimits(1) && pointerPosition(1) <= xLimits(2) ...
            && pointerPosition(2) >= yLimits(1) && pointerPosition(2) <= yLimits(2)
        [hit, isBlockEnd] = obj.hitTestTimeline(false);
        if isBlockEnd
            pointerShape = 'right';
        elseif ismember(hit.kind, {'cameraKey', 'rotation', 'propertyKey'})
            pointerShape = 'hand';
        end
    end
    if ~strcmp(obj.view.gui.Pointer, pointerShape); obj.view.gui.Pointer = pointerShape; end
    return;
end

pointerFrame = drag.axes.CurrentPoint(1, 1);
timeline = obj.timeline;
if strcmp(drag.kind, 'scrub')
    frame = min(max(round(pointerFrame), 1), timeline.noFrames);
    if frame == obj.playhead; return; end
    obj.setPlayhead(frame);
    if obj.isScrubApplying; return; end
    obj.isScrubApplying = true;
    try
        obj.applyPlayheadFrame(false);
        drawnow limitrate;
    catch err
        obj.isScrubApplying = false;
        rethrow(err);
    end
    obj.isScrubApplying = false;
    return;
end

pixelsPerFrame = max(drag.axes.InnerPosition(3), 1) / diff(drag.axes.XLim);
if ~drag.moved && abs(pointerFrame - drag.startFrame) * pixelsPerFrame < dragThresholdPixels; return; end
obj.dragState.moved = true;
frameShift = round(pointerFrame - drag.startFrame);
try
    switch drag.kind
        case 'moveItem'
            timeline.moveItem(drag.itemIndex, drag.itemFrame + frameShift);
        case 'resizeBlock'
            timeline.resizeBlock(drag.itemIndex, drag.itemDuration + frameShift);
        case 'moveKey'
            timeline.moveKey(obj.selection.trackId, obj.selection.keyIndex, drag.itemFrame + frameShift);
    end
catch err
    % the item vanished (e.g. undo by keyboard during the drag): put the timeline back
    obj.timeline = drag.snapshot;
    obj.dragState = [];
    obj.selection = obj.emptySelection();
    obj.updateWidgets();
    obj.showMessage(err.message);
    return;
end
obj.redrawTimeline();
obj.updateInspector();
drawnow limitrate;
end
