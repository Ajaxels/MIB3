function updateInspector(obj)
% UPDATEINSPECTOR - Show the selected item in the inspector tabs.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.updateInspector()
%
% The tab of the selected item is brought to the front; its widgets and those of the
% related tabs are filled and enabled, the widgets of the other tabs are disabled:
%
% - camera key: *Camera key* tab, plus the *Segment* tab for the segment after it;
%   for a block-end key (``timeline.isBlockEndKey``) *Update from view* is disabled,
%   since its view comes from the rotation, and the info line says so;
% - rotation block: *Rotation* tab, plus *Segment* for the segment after it;
% - segment: *Segment* tab with the settings of the segment;
% - property key: *Property key* tab, plus the *Segment* tab for the segment after it
%   and the *Property* tab (``propertyTab``) of its property track;
% - property segment (between two keys of a property): *Segment* tab, plus the
%   *Property* tab;
% - property track: *Property* tab.
%
% Times and durations are shown in seconds (``timeline.frameToTime``, ``duration / fps``).
%
% The *Segment* tab lists the interpolations of the selection: *Orbit* for the camera,
% ``AnimationTimeline.allowedInterpolations`` of the value type for a property
% (numeric: Linear, Exponential, Step; color, curve: Linear, Step; logical, choice:
% Step only, the dropdown is disabled). Its widgets are disabled for the last keyframe
% of a property (no segment after it); the easing is disabled with *Step*.
%
% The *Property key* tab shows the one value widget that fits the track type:
% numeric edit field, dropdown (choice), checkbox (logical) or color button; a curve
% has no value widget and is set with *from viewer* only.

% Updates
%

handles = obj.view.handles;
timeline = obj.timeline;
selected = obj.selection;
tabGroup = handles.inspectorTabGroup;

isCameraItem = ismember(selected.kind, {'cameraKey', 'rotation', 'segment'});
isPropertyItem = ismember(selected.kind, {'propertyKey', 'propertySegment', 'track'});
isBlockEndKey = strcmp(selected.kind, 'cameraKey') && timeline.isBlockEndKey(selected.index);
enableWidgets({'keyTimeEdit', 'jumpToKeyButton'}, strcmp(selected.kind, 'cameraKey'));
enableWidgets({'updateKeyButton'}, strcmp(selected.kind, 'cameraKey') && ~isBlockEndKey);
enableWidgets({'segmentInterpolationDropDown', 'segmentEasingDropDown'}, false);
enableWidgets({'rotationStartEdit', 'rotationDurationEdit', 'rotationAxisDropDown', 'rotationAngleEdit', ...
    'rotationEasingDropDown'}, strcmp(selected.kind, 'rotation'));
enableWidgets({'propertyKeyTimeEdit', 'propertyValueEdit', 'propertyValueDropDown', 'propertyValueCheck', ...
    'propertyValueColorButton', 'propertyFromViewerButton'}, strcmp(selected.kind, 'propertyKey'));
enableWidgets({'propertyEnabledCheck', 'deletePropertyButton'}, isPropertyItem);
handles.keyInfoLabel.Text = '';

% ---- Segment tab: the selected segment, or the one after the selected item
if isCameraItem
    item = timeline.cameraItems(selected.index);
    handles.segmentInterpolationDropDown.Items = {'Orbit'};
    handles.segmentInterpolationDropDown.ItemsData = core.AnimationTimeline.interpolationModes;
    handles.segmentInterpolationDropDown.Value = item.interpolationOut;
    handles.segmentEasingDropDown.Value = item.easingOut;
    enableWidgets({'segmentInterpolationDropDown', 'segmentEasingDropDown'}, true);
elseif ismember(selected.kind, {'propertyKey', 'propertySegment'})
    track = timeline.tracks(timeline.trackIndex(selected.trackId));
    key = track.keys(selected.keyIndex);
    modes = core.AnimationTimeline.allowedInterpolations(track.valueType);
    handles.segmentInterpolationDropDown.Items = regexprep(modes, '^.', '${upper($0)}');
    handles.segmentInterpolationDropDown.ItemsData = modes;
    handles.segmentInterpolationDropDown.Value = key.interpolationOut;
    handles.segmentEasingDropDown.Value = key.easingOut;
    hasSegment = selected.keyIndex < numel(track.keys);     % the last keyframe has no segment after it
    enableWidgets({'segmentInterpolationDropDown'}, hasSegment && numel(modes) > 1);
    enableWidgets({'segmentEasingDropDown'}, hasSegment && ~strcmp(key.interpolationOut, 'step'));
    if strcmp(selected.kind, 'propertySegment'); tabGroup.SelectedTab = handles.segmentTab; end
end

% ---- camera track
if isCameraItem
    switch selected.kind
        case 'cameraKey'
            handles.keyTimeEdit.Value = timeline.frameToTime(item.frame);
            handles.keyInfoLabel.Text = sprintf('position [%s], target [%s], up [%s], zoom %.3g', ...
                formatVector(item.position), formatVector(item.target), formatVector(item.upVector), item.zoom);
            if isBlockEndKey
                handles.keyInfoLabel.Text = ['Follows the end of the rotation; ' handles.keyInfoLabel.Text];
            end
            tabGroup.SelectedTab = handles.cameraKeyTab;
        case 'rotation'
            handles.rotationStartEdit.Value = timeline.frameToTime(item.frame);
            handles.rotationDurationEdit.Value = item.duration / timeline.fps;
            handles.rotationAxisDropDown.Value = item.axis;
            handles.rotationAngleEdit.Value = item.angle;
            handles.rotationEasingDropDown.Value = item.easing;
            tabGroup.SelectedTab = handles.rotationTab;
        case 'segment'
            tabGroup.SelectedTab = handles.segmentTab;
    end
end

% ---- property tracks
if isPropertyItem
    track = timeline.tracks(timeline.trackIndex(selected.trackId));
    handles.propertyNameLabel.Text = track.label;
    handles.propertyNameLabel.Tooltip = track.id;
    handles.propertyEnabledCheck.Value = track.enabled;
    if strcmp(selected.kind, 'track')
        tabGroup.SelectedTab = handles.propertyTab;
    elseif strcmp(selected.kind, 'propertyKey')
        key = track.keys(selected.keyIndex);
        handles.propertyKeyTimeEdit.Value = timeline.frameToTime(key.frame);
        valueWidgets = {'propertyValueEdit', 'propertyValueDropDown', 'propertyValueCheck', 'propertyValueColorButton'};
        switch track.valueType
            case 'numeric'
                shownWidget = 'propertyValueEdit';
                handles.propertyValueEdit.Value = key.value;
            case 'choice'
                shownWidget = 'propertyValueDropDown';
                propertyInfo = obj.findProperty(track.id);
                choices = {key.value};
                if ~isempty(propertyInfo) && ~isempty(propertyInfo.items); choices = propertyInfo.items; end
                if ~ismember(key.value, choices); choices = [choices, {key.value}]; end
                handles.propertyValueDropDown.Items = choices;
                handles.propertyValueDropDown.Value = key.value;
            case 'logical'
                shownWidget = 'propertyValueCheck';
                handles.propertyValueCheck.Value = key.value;
            case 'color'
                shownWidget = 'propertyValueColorButton';
                handles.propertyValueColorButton.BackgroundColor = key.value;
            otherwise
                shownWidget = '';
        end
        for widgetId = 1:numel(valueWidgets)
            isShown = strcmp(valueWidgets{widgetId}, shownWidget);
            handles.(valueWidgets{widgetId}).Visible = isShown;
            labelName = [valueWidgets{widgetId} 'Label'];
            if isfield(handles, labelName); handles.(labelName).Visible = isShown; end
        end
        tabGroup.SelectedTab = handles.propertyKeyTab;
    end
else
    handles.propertyNameLabel.Text = '';
end

    function enableWidgets(widgetNames, isEnabled)
        for nameId = 1:numel(widgetNames)
            handles.(widgetNames{nameId}).Enable = isEnabled;
        end
    end
end

function vectorText = formatVector(vector)
% FORMATVECTOR - Three numbers of a camera vector as short text.
vectorText = sprintf('%.3g %.3g %.3g', vector);
end
