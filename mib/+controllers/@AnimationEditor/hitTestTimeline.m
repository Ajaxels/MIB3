function [hit, isBlockEnd, frame, rowId] = hitTestTimeline(obj, isHeader)
% HITTESTTIMELINE - Item of the timeline under the mouse pointer.
%
% Syntax:
%   .. code-block:: matlab
%
%      [hit, isBlockEnd, frame, rowId] = obj.hitTestTimeline(isHeader)
%
% Hit-testing uses the pointer position (``CurrentPoint`` of the axes) and a
% tolerance of ``pickPixels`` pixels around keys and block ends, not the graphics
% objects, so dense keys stay pickable. In the camera row the order is: a key near
% the point, the right end of a rotation block (the half of the block nearer to its
% end only, so that a short block can still be moved), the block under the point,
% the segment under the point. In a property row: a key near the point, the
% segment between two keys under the point (``'propertySegment'``, ``.keyIndex`` =
% its left key), otherwise the track. In the track names column a property row
% gives its track.
%
% Input Arguments:
%   - **isHeader** - [logical] ``true`` for the track names column (:attr:`headerAxes`)
%
% Output Arguments:
%   - **hit** - [struct] like :attr:`selection`; ``.kind`` is empty when no item is
%     under the pointer
%   - **isBlockEnd** - [logical] ``true`` when the pointer is at the right end of the
%     rotation block in ``hit``, or on a block-end key (``timeline.isBlockEndKey``) in
%     ``hit``; dragging there resizes the rotation
%   - **frame** - [numeric] frame under the pointer, not rounded
%   - **rowId** - [numeric] row under the pointer: 1 camera, 2.. property tracks; may
%     be outside the existing rows

% Updates
%

pickPixels = 6;
timeline = obj.timeline;
hit = obj.emptySelection();
isBlockEnd = false;
if isHeader
    pointerPosition = obj.headerAxes.CurrentPoint(1, 1:2);
else
    pointerPosition = obj.timelineAxes.CurrentPoint(1, 1:2);
end
frame = pointerPosition(1);
rowId = round(pointerPosition(2));
noRows = 1 + numel(timeline.tracks);

if isHeader
    if rowId >= 2 && rowId <= noRows
        hit.kind = 'track';
        hit.trackId = timeline.tracks(rowId - 1).id;
    end
    return;
end

axesWidth = max(obj.timelineAxes.InnerPosition(3), 1);
pickFrames = pickPixels * diff(obj.timelineAxes.XLim) / axesWidth;

if rowId == 1 && ~isempty(timeline.cameraItems)
    items = timeline.cameraItems;
    starts = [items.frame];
    durations = [items.duration];
    ends = starts + durations;
    isKey = strcmp({items.type}, 'key');
    keyIndices = find(isKey);
    [distance, nearestKey] = min(abs(starts(isKey) - frame));
    endIndex = find(~isKey & abs(ends - frame) <= pickFrames & frame >= starts + durations / 2, 1);
    blockIndex = find(~isKey & starts <= frame & ends >= frame, 1);
    segmentIndex = find(ends(1:end-1) < frame & starts(2:end) > frame, 1);
    if ~isempty(distance) && distance <= pickFrames
        hit.kind = 'cameraKey';
        hit.index = keyIndices(nearestKey);
        isBlockEnd = timeline.isBlockEndKey(hit.index);   % its drag resizes the rotation before it
    elseif ~isempty(endIndex)
        hit.kind = 'rotation';
        hit.index = endIndex;
        isBlockEnd = true;
    elseif ~isempty(blockIndex)
        hit.kind = 'rotation';
        hit.index = blockIndex;
    elseif ~isempty(segmentIndex)
        hit.kind = 'segment';
        hit.index = segmentIndex;
    end
elseif rowId >= 2 && rowId <= noRows
    track = timeline.tracks(rowId - 1);
    hit.kind = 'track';
    hit.trackId = track.id;
    if ~isempty(track.keys)
        keyFrames = [track.keys.frame];
        [distance, nearestKey] = min(abs(keyFrames - frame));
        if distance <= pickFrames
            hit.kind = 'propertyKey';
            hit.keyIndex = nearestKey;
        elseif frame > keyFrames(1) && frame < keyFrames(end)
            hit.kind = 'propertySegment';
            hit.keyIndex = find(keyFrames < frame, 1, 'last');
        end
    end
end
end
