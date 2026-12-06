function redrawTimeline(obj)
% REDRAWTIMELINE - Draw the tracks, the selection and the playhead of the animation.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.redrawTimeline()
%
% Row 1 of :attr:`timelineAxes` is the camera track, rows 2.. the property tracks in
% the order of ``timeline.tracks``; :attr:`headerAxes` shows their names. The x axis
% is the frame; the time ruler above it is drawn by :meth:`drawRuler`.
%
% - camera keys: diamonds at their frame; rotation blocks: rounded boxes from
%   ``frame`` to ``frame + duration`` labelled with axis and angle; segments: a line
%   from the end of an item to the start of the next one;
% - property keys: diamonds (squares filled with the color for color tracks), labelled
%   with the value; between two keys a solid line for linear interpolation, a
%   dash-dot one for exponential, a dashed one for steps. Muted tracks are grey,
%   tracks of properties that are not in the
%   window now (a removed surface, another model) are marked *(missing)*;
% - the selected item is outlined in red, a selected segment is a thick red line;
%   the playhead is a red vertical line.
%
% Everything is redrawn on each call and has ``HitTest`` off, so that clicks reach
% the axes (:meth:`timelineButtonDown`). Colors of the text and grid follow the
% light/dark theme of the window (``utils.themeColors``).

% Updates
%

if isempty(obj.timelineAxes) || ~isvalid(obj.timelineAxes); return; end
timeline = obj.timeline;
palette = utils.themeColors(obj.view.gui);
timelineAxes = obj.timelineAxes;
headerAxes = obj.headerAxes;
delete(timelineAxes.Children);
delete(headerAxes.Children);
obj.updateAxesLimits();
timelineAxes.XColor = palette.text;
headerAxes.XColor = palette.text;
headerAxes.YColor = palette.text;
timelineAxes.YColor = palette.text;

keyColor = [1 0.6 0.1];
blockColor = [0.3 0.55 0.9];
propertyColor = [0.3 0.75 0.4];
selectedColor = [0.9 0.1 0.1];
mutedColor = palette.disabledText;
noRows = 1 + numel(timeline.tracks);
drawOptions = {'HitTest', 'off', 'PickableParts', 'none'};
lineStyles = struct('linear', '-', 'exponential', '-.', 'step', '--');     % of property segments

% row separators; ylines span the axes at any zoom
for rowId = 1:noRows
    yline(timelineAxes, rowId + 0.5, 'Color', palette.disabledText, drawOptions{:});
    yline(headerAxes, rowId + 0.5, 'Color', palette.disabledText, drawOptions{:});
end

% ---- camera track
text(headerAxes, 0.04, 1, 'Camera', 'Color', palette.text, 'FontWeight', 'bold', ...
    'Interpreter', 'none', drawOptions{:});
items = timeline.cameraItems;
for itemId = 1:numel(items)
    item = items(itemId);
    itemEnd = item.frame + item.duration;
    isSelected = isequal(itemId, obj.selection.index) && ismember(obj.selection.kind, {'cameraKey', 'rotation'});
    if itemId < numel(items)
        segmentColor = palette.dimmedText;
        segmentWidth = 2;
        if isequal(itemId, obj.selection.index) && strcmp(obj.selection.kind, 'segment')
            segmentColor = selectedColor;
            segmentWidth = 3;
        end
        line(timelineAxes, [itemEnd items(itemId+1).frame], [1 1], 'Color', segmentColor, ...
            'LineWidth', segmentWidth, drawOptions{:});
    end
    if strcmp(item.type, 'key')
        edgeColor = palette.text;
        if isSelected; edgeColor = selectedColor; end
        plot(timelineAxes, item.frame, 1, 'd', 'MarkerSize', 10, 'MarkerFaceColor', keyColor, ...
            'MarkerEdgeColor', edgeColor, 'LineWidth', 1 + isSelected, drawOptions{:});
    else
        edgeColor = blockColor * 0.6;
        if isSelected; edgeColor = selectedColor; end
        rectangle(timelineAxes, 'Position', [item.frame, 0.68, item.duration, 0.64], ...
            'Curvature', [0.2 0.5], 'FaceColor', blockColor, 'EdgeColor', edgeColor, ...
            'LineWidth', 1 + isSelected, drawOptions{:});
        axisLabels = {'up', 'X', 'Y', 'Z'};
        axisLabel = axisLabels{strcmp(core.AnimationTimeline.rotationAxes, item.axis)};
        text(timelineAxes, item.frame + item.duration / 2, 1, sprintf('%s %g%s', axisLabel, item.angle, char(176)), ...
            'HorizontalAlignment', 'center', 'Color', [1 1 1], 'FontSize', 8, 'Clipping', 'on', ...
            'Interpreter', 'none', drawOptions{:});
    end
end

% ---- property tracks
for trackId = 1:numel(timeline.tracks)
    track = timeline.tracks(trackId);
    rowId = trackId + 1;
    isTrackSelected = ismember(obj.selection.kind, {'propertyKey', 'propertySegment', 'track'}) && strcmp(obj.selection.trackId, track.id);
    label = track.label;
    if isempty(obj.findProperty(track.id)); label = [label ' (missing)']; end
    labelColor = palette.text;
    if ~track.enabled; labelColor = mutedColor; end
    labelWeight = 'normal';
    if isTrackSelected; labelWeight = 'bold'; end
    text(headerAxes, 0.04, rowId, label, 'Color', labelColor, 'FontWeight', labelWeight, ...
        'Interpreter', 'none', 'Clipping', 'on', drawOptions{:});

    trackColor = propertyColor;
    if ~track.enabled; trackColor = mutedColor; end
    keys = track.keys;
    for keyId = 1:numel(keys)
        if keyId < numel(keys)
            segmentColor = trackColor;
            segmentWidth = 1.5;
            if isTrackSelected && strcmp(obj.selection.kind, 'propertySegment') && isequal(obj.selection.keyIndex, keyId)
                segmentColor = selectedColor;
                segmentWidth = 3;
            end
            line(timelineAxes, [keys(keyId).frame keys(keyId+1).frame], [rowId rowId], 'Color', segmentColor, ...
                'LineStyle', lineStyles.(keys(keyId).interpolationOut), 'LineWidth', segmentWidth, drawOptions{:});
        end
        isSelected = isTrackSelected && strcmp(obj.selection.kind, 'propertyKey') && isequal(obj.selection.keyIndex, keyId);
        edgeColor = palette.text;
        if isSelected; edgeColor = selectedColor; end
        markerShape = 'd';
        faceColor = trackColor;
        if strcmp(track.valueType, 'color')
            markerShape = 's';
            faceColor = keys(keyId).value;
        end
        plot(timelineAxes, keys(keyId).frame, rowId, markerShape, 'MarkerSize', 9, 'MarkerFaceColor', faceColor, ...
            'MarkerEdgeColor', edgeColor, 'LineWidth', 1 + isSelected, drawOptions{:});
        valueText = keyValueText(keys(keyId).value, track.valueType);
        if ~isempty(valueText)
            text(timelineAxes, keys(keyId).frame, rowId - 0.28, ['  ' valueText], 'Color', palette.text, ...
                'FontSize', 8, 'Clipping', 'on', 'Interpreter', 'none', drawOptions{:});
        end
    end
end

obj.playheadLine = xline(timelineAxes, obj.playhead, 'Color', selectedColor, 'LineWidth', 1.5, drawOptions{:});
end

function valueText = keyValueText(value, valueType)
% KEYVALUETEXT - Short text of a key value shown next to the key.
switch valueType
    case 'numeric'
        valueText = sprintf('%g', value);
    case 'logical'
        valueText = 'off';
        if value; valueText = 'on'; end
    case 'choice'
        valueText = char(value);
    otherwise
        valueText = '';     % colors are shown by the marker, curves have no short text
end
end
