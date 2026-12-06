function createTimelineMenu(obj)
% CREATETIMELINEMENU - Create the context menu of the timeline.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.createTimelineMenu()
%
% One native ``uicontextmenu`` is attached to :attr:`timelineAxes` (the property
% names column has none); all items are created here, and :meth:`timelineMenuOpening`
% shows those that fit the item under the pointer. The handles are kept in
% :attr:`timelineMenu`. Items that act on an item work on the selection, which the
% opening function sets to the item under the pointer; *Add keyframe here* uses the
% frame under the pointer (:attr:`menuFrame`).
%
% The first item, *Value*, edits the value of a property keyframe; it is filled for
% the type of the property by :meth:`timelineMenuOpening`.
%
% *Add keyframe here* and *Update from the current view* serve both kinds of rows:
% in the camera row they add / update a camera keyframe, in a property row a
% keyframe of that property (:meth:`addKeyframe`, :meth:`updateSelectedKeyframe`).
% The item names its shortcut, A, which does the same at the playhead.

% Updates
%

menu = uicontextmenu(obj.view.gui);
menu.ContextMenuOpeningFcn = @(~, event) obj.timelineMenuOpening(event);
items.menu = menu;
% value of a property keyframe; text, children and callback are set when the menu opens
items.value = uimenu(menu, 'Text', 'Value');
items.jumpTo = uimenu(menu, 'Text', 'Jump to', ...
    'MenuSelectedFcn', @(~, ~) obj.jumpToSelected());
items.addKeyframe = uimenu(menu, 'Text', 'Add keyframe here (A)', ...
    'MenuSelectedFcn', @(~, ~) obj.addKeyframe(obj.menuFrame));
items.updateKeyframe = uimenu(menu, 'Text', 'Update from the current view', ...
    'MenuSelectedFcn', @(~, ~) obj.updateSelectedKeyframe());

items.interpolation = uimenu(menu, 'Text', 'Interpolation', 'Separator', 'on');
interpolationModes = core.AnimationTimeline.propertyInterpolationModes;
items.interpolationModes = gobjects(1, numel(interpolationModes));
for modeId = 1:numel(interpolationModes)
    items.interpolationModes(modeId) = uimenu(items.interpolation, 'Tag', interpolationModes{modeId}, ...
        'Text', regexprep(interpolationModes{modeId}, '^.', '${upper($0)}'), ...
        'MenuSelectedFcn', @(src, ~) obj.setSelectedParameter('interpolationOut', src.Tag));
end
items.easing = uimenu(menu, 'Text', 'Transition speed');
easingModes = core.AnimationTimeline.easingModes;
easingLabels = core.AnimationTimeline.easingLabels;
items.easingModes = gobjects(1, numel(easingModes));
for modeId = 1:numel(easingModes)
    items.easingModes(modeId) = uimenu(items.easing, 'Text', easingLabels{modeId}, 'Tag', easingModes{modeId}, ...
        'MenuSelectedFcn', @(src, ~) obj.setSelectedParameter(obj.menuEasingParameter, src.Tag));
end

items.deleteItem = uimenu(menu, 'Text', 'Delete', 'Separator', 'on', ...
    'MenuSelectedFcn', @(~, ~) obj.deleteSelected());

obj.timelineMenu = items;
obj.timelineAxes.ContextMenu = menu;
end
