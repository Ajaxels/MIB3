function timelineMenuOpening(obj, ~)
% TIMELINEMENUOPENING - Select the item under the pointer and show the context menu items that fit it.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.timelineMenuOpening(event)
%
% ``ContextMenuOpeningFcn`` of :attr:`timelineMenu`. The item under the pointer
% (:meth:`hitTestTimeline`) becomes the selection and the frame under the pointer
% :attr:`menuFrame`; the playhead does not move. Items shown:
%
% - camera keyframe: *Jump to*, *Update from the current view* (not for a block-end
%   keyframe, whose view comes from the rotation), *Easing* (of the segment after
%   the keyframe, not for the last item), *Delete*;
% - rotation: *Jump to*, *Easing* (inside the rotation), *Delete*;
% - segment: *Add keyframe here*, *Easing* of the segment;
% - empty camera row: *Add keyframe here*;
% - property keyframe: its value (below), *Jump to*, *Update from the current view*, *Interpolation* and *Easing*
%   of the segment after it, *Delete*;
% - property segment: *Add keyframe here*, *Interpolation*, *Easing*;
% - empty part of a property row: *Add keyframe here*.
%
% The value item of a property keyframe is the first item, with a separator below it:
% a number shows ``Label: value...`` and opens a dialog (:meth:`askSelectedKeyValue`);
% an on/off property shows ``Label: On`` with a submenu *On* / *Off* (a native menu
% item draws no empty box when unchecked, so a single checked item cannot show *Off*);
% a choice has a submenu of its choices with the current one checked; a color opens the color picker. An alpha curve
% has no value item, it is set with *Update from the current view*.
%
% *Easing* is the *Transition speed* item of the menu (``AnimationTimeline.easingLabels``:
% Constant, Slow start, Slow end, Slow start and end).
%
% *Interpolation* lists the modes of ``AnimationTimeline.allowedInterpolations`` for
% the value type and is not shown when there is only *Step* (logical, choice);
% *Easing* is not shown for a *Step* segment. Neither is shown for the last keyframe
% of a property. A separator goes above the first of the two.
%
% The items keep the order in which :meth:`createTimelineMenu` created them, *Jump
% to* first. The current easing or interpolation is checked.
%
% Input Arguments:
%   - **event** - ``ContextMenuOpeningData``, not used

% Updates
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.AnimationEditor.timelineMenuOpening: triggered\n');
end
items = obj.timelineMenu;
obj.dragState = [];
[hit, ~, frame, rowId] = obj.hitTestTimeline(false);
timeline = obj.timeline;
obj.menuFrame = min(max(round(frame), 1), timeline.noFrames);
obj.selection = hit;
obj.updateWidgets();

itemNames = {'value', 'jumpTo', 'addKeyframe', 'updateKeyframe', 'easing', 'interpolation', 'deleteItem'};
switch hit.kind
    case 'cameraKey'
        shownItems = {'jumpTo', 'deleteItem'};
        if ~timeline.isBlockEndKey(hit.index); shownItems{end+1} = 'updateKeyframe'; end
        if hit.index < numel(timeline.cameraItems); shownItems{end+1} = 'easing'; end
    case 'rotation'
        shownItems = {'jumpTo', 'easing', 'deleteItem'};
    case 'segment'
        shownItems = {'addKeyframe', 'easing'};
    case {'propertyKey', 'propertySegment'}
        track = timeline.tracks(timeline.trackIndex(hit.trackId));
        key = track.keys(hit.keyIndex);
        if strcmp(hit.kind, 'propertyKey')
            shownItems = {'jumpTo', 'updateKeyframe', 'deleteItem'};
            if ~strcmp(track.valueType, 'curve'); shownItems{end+1} = 'value'; end
        else
            shownItems = {'addKeyframe'};
        end
        allowedModes = core.AnimationTimeline.allowedInterpolations(track.valueType);
        if hit.keyIndex < numel(track.keys)     % there is a segment after the keyframe
            if numel(allowedModes) > 1; shownItems{end+1} = 'interpolation'; end
            if ~strcmp(key.interpolationOut, 'step'); shownItems{end+1} = 'easing'; end
        end
    case 'track'
        shownItems = {'addKeyframe'};
    otherwise
        shownItems = {};
        if rowId == 1; shownItems = {'addKeyframe'}; end
end
for itemId = 1:numel(itemNames)
    items.(itemNames{itemId}).Visible = ismember(itemNames{itemId}, shownItems);
end
items.easing.Separator = ~ismember('interpolation', shownItems);     % one separator above the pair
items.jumpTo.Separator = ismember('value', shownItems);

% value of a property keyframe, edited the way its type allows
delete(items.value.Children);
items.value.MenuSelectedFcn = '';
if ismember('value', shownItems)
    switch track.valueType
        case 'numeric'
            items.value.Text = sprintf('%s: %g...', track.label, key.value);
            items.value.MenuSelectedFcn = @(~, ~) obj.askSelectedKeyValue();
        case 'logical'
            % a menu item draws no empty box when unchecked, so On / Off are both listed
            stateNames = {'Off', 'On'};
            items.value.Text = sprintf('%s: %s', track.label, stateNames{logical(key.value) + 1});
            for stateId = 1:2
                isOn = stateId == 2;
                uimenu(items.value, 'Text', stateNames{stateId}, 'Checked', logical(key.value) == isOn, ...
                    'MenuSelectedFcn', @(~, ~) obj.setSelectedKeyValue(isOn));
            end
        case 'color'
            items.value.Text = sprintf('%s...', track.label);
            items.value.MenuSelectedFcn = @(~, ~) obj.pickSelectedKeyColor();
        case 'choice'
            items.value.Text = sprintf('%s: %s', track.label, key.value);
            propertyInfo = obj.findProperty(track.id);
            choices = {key.value};
            if ~isempty(propertyInfo) && ~isempty(propertyInfo.items); choices = propertyInfo.items; end
            if ~ismember(key.value, choices); choices = [choices, {key.value}]; end
            for choiceId = 1:numel(choices)
                uimenu(items.value, 'Text', choices{choiceId}, 'Checked', strcmp(choices{choiceId}, key.value), ...
                    'MenuSelectedFcn', @(src, ~) obj.setSelectedKeyValue(src.Text));
            end
    end
end

% texts and check marks of the current settings
if ismember('interpolation', shownItems)
    for modeItem = items.interpolationModes
        modeItem.Visible = ismember(modeItem.Tag, allowedModes);
        modeItem.Checked = strcmp(modeItem.Tag, key.interpolationOut);
    end
end
if ismember('easing', shownItems)
    obj.menuEasingParameter = 'easingOut';
    items.easing.Text = 'Transition speed to the next keyframe';
    switch hit.kind
        case 'rotation'
            obj.menuEasingParameter = 'easing';
            items.easing.Text = 'Transition speed of the rotation';
            currentEasing = timeline.cameraItems(hit.index).easing;
        case {'cameraKey', 'segment'}
            currentEasing = timeline.cameraItems(hit.index).easingOut;
        otherwise
            currentEasing = key.easingOut;
    end
    for modeItem = items.easingModes
        modeItem.Checked = strcmp(modeItem.Tag, currentEasing);
    end
end
end
