function timelineButtonDown(obj, isHeader)
% TIMELINEBUTTONDOWN - Select an item, start a drag or move the playhead by a click on the timeline.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.timelineButtonDown(isHeader)
%
% The item under the pointer comes from :meth:`hitTestTimeline`.
%
% - An item (camera key, rotation block, property key) is selected, and holding the
%   button down starts dragging it (:meth:`timelinePointerMoved`): keys and blocks
%   move, the right end of a block changes its duration, and so does a keyframe
%   sitting on the end of a block (it follows the end). The drag becomes one undo
%   step when the button is released (:meth:`timelineButtonUp`); a click without
%   movement changes nothing.
% - A segment (camera, or between two keyframes of a property) is selected; it cannot
%   be dragged.
% - A click that hits no item, or hits the empty part of a property row, clears the
%   selection (selects the track) and moves the playhead to the clicked frame, which
%   is shown in the viewer; holding the button down scrubs.
% - A double-click on a camera key, a rotation block or a property key moves the
%   playhead to it.
% - A right click is left to the context menu (:meth:`timelineMenuOpening`).
%
% Input Arguments:
%   - **isHeader** - [logical] ``true`` for a click on the track names; selects the track

% Updates
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.AnimationEditor.timelineButtonDown(%d): triggered\n', isHeader);
end
selectionType = obj.view.gui.SelectionType;
if strcmp(selectionType, 'alt'); return; end
obj.dragState = [];
[hit, isBlockEnd, frame] = obj.hitTestTimeline(isHeader);

if isHeader
    if strcmp(hit.kind, 'track')
        obj.selection = hit;
        obj.updateWidgets();
    end
    return;
end

obj.selection = hit;
if isempty(hit.kind) || strcmp(hit.kind, 'track')
    obj.updateWidgets();
    obj.goToFrame(frame);
    obj.dragState = struct('kind', 'scrub', 'axes', obj.timelineAxes);
    return;
end
obj.updateWidgets();
if strcmp(selectionType, 'open') && ismember(hit.kind, {'cameraKey', 'rotation', 'propertyKey'})
    obj.jumpToSelected();
    return;
end

itemIndex = hit.index;
switch hit.kind
    case {'cameraKey', 'rotation'}
        dragKind = 'moveItem';
        if isBlockEnd
            dragKind = 'resizeBlock';
            % a block-end key resizes the rotation before it and follows its end
            if strcmp(hit.kind, 'cameraKey'); itemIndex = hit.index - 1; end
        end
        item = obj.timeline.cameraItems(itemIndex);
        itemFrame = item.frame;
        itemDuration = item.duration;
    case 'propertyKey'
        dragKind = 'moveKey';
        itemFrame = obj.selectedKeyFrame();
        itemDuration = 0;
    otherwise
        return;     % a segment is not dragged
end
obj.dragState = struct('kind', dragKind, 'axes', obj.timelineAxes, 'startFrame', frame, 'itemIndex', itemIndex, ...
    'itemFrame', itemFrame, 'itemDuration', itemDuration, 'snapshot', obj.timeline.copy(), 'moved', false);
end
