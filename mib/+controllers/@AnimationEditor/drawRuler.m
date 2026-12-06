function drawRuler(obj)
% DRAWRULER - Draw the time ruler and the time grid for the frame range shown.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.drawRuler()
%
% The ruler (:attr:`rulerAxes`) is labelled in time, ``m:ss`` or ``m:ss.s``, where
% frame ``f`` is at ``(f - 1) / fps`` seconds. The label step is the smallest of
% 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30 s, 1, 2, 5, 10, 30, 60 min that keeps labels
% at least ``minLabelPixels`` apart and is not shorter than one frame. When a frame
% is wide enough (``minFramePixels``), every frame also gets a short tick. The same
% time steps are drawn as dotted lines across the tracks (tag ``'timeGrid'``, below
% everything else in :attr:`timelineAxes`). The part that is played and recorded
% (``timeline.playRange``, *Start* / *End*) is a blue bar along the top of the ruler,
% from the start of its first frame to the end of its last one. The playhead is a
% red line in the ruler as well (:attr:`rulerPlayheadLine`).
%
% Called by :meth:`updateAxesLimits`, i.e. after every zoom, pan, resize and redraw.

% Updates
%

minLabelPixels = 70;
minFramePixels = 6;
if isempty(obj.rulerAxes) || ~isvalid(obj.rulerAxes); return; end
rulerAxes = obj.rulerAxes;
timelineAxes = obj.timelineAxes;
delete(rulerAxes.Children);
delete(findobj(timelineAxes, 'Tag', 'timeGrid'));
palette = utils.themeColors(obj.view.gui);
rulerAxes.XColor = palette.text;
rulerAxes.YColor = palette.text;
drawOptions = {'HitTest', 'off', 'PickableParts', 'none'};

fps = obj.timeline.fps;
xLimits = rulerAxes.XLim;
pixelsPerFrame = max(rulerAxes.InnerPosition(3), 1) / diff(xLimits);
pixelsPerSecond = pixelsPerFrame * fps;

candidateSteps = [0.1 0.2 0.5 1 2 5 10 15 30 60 120 300 600 1800 3600];
candidateSteps = candidateSteps(candidateSteps * fps >= 1);
stepIndex = find(candidateSteps * pixelsPerSecond >= minLabelPixels, 1);
if isempty(stepIndex); stepIndex = numel(candidateSteps); end
timeStep = candidateSteps(stepIndex);
decimals = double(timeStep < 1);

firstTime = (xLimits(1) - 1) / fps;
lastTime = (xLimits(2) - 1) / fps;
tickTimes = (max(0, ceil(firstTime / timeStep - 1e-9)):floor(lastTime / timeStep + 1e-9)) * timeStep;
tickFrames = tickTimes * fps + 1;

% range that is played and recorded
range = obj.timeline.playRange();
patch(rulerAxes, [range(1) - 0.5, range(2) + 0.5, range(2) + 0.5, range(1) - 0.5], [0.82 0.82 1 1], ...
    [0.3 0.55 0.9], 'EdgeColor', 'none', drawOptions{:});

% frame ticks
if pixelsPerFrame >= minFramePixels
    frames = ceil(xLimits(1)):floor(xLimits(2));
    line(rulerAxes, reshape([frames; frames; nan(size(frames))], 1, []), ...
        reshape([zeros(size(frames)); 0.15 + zeros(size(frames)); nan(size(frames))], 1, []), ...
        'Color', palette.dimmedText, drawOptions{:});
end

% labelled ticks
if ~isempty(tickFrames)
    line(rulerAxes, reshape([tickFrames; tickFrames; nan(size(tickFrames))], 1, []), ...
        reshape([zeros(size(tickFrames)); 0.4 + zeros(size(tickFrames)); nan(size(tickFrames))], 1, []), ...
        'Color', palette.text, drawOptions{:});
    for tickId = 1:numel(tickFrames)
        text(rulerAxes, tickFrames(tickId), 0.45, [' ' obj.formatTime(tickTimes(tickId), decimals)], ...
            'Color', palette.text, 'FontSize', 8, 'VerticalAlignment', 'bottom', 'Clipping', 'on', ...
            'Interpreter', 'none', drawOptions{:});
    end
    yLimits = timelineAxes.YLim;
    gridLine = line(timelineAxes, reshape([tickFrames; tickFrames; nan(size(tickFrames))], 1, []), ...
        reshape([yLimits(1) + zeros(size(tickFrames)); yLimits(2) + zeros(size(tickFrames)); nan(size(tickFrames))], 1, []), ...
        'Color', palette.disabledText, 'LineStyle', ':', 'Tag', 'timeGrid', drawOptions{:});
    uistack(gridLine, 'bottom');
end

obj.rulerPlayheadLine = xline(rulerAxes, obj.playhead, 'Color', [0.9 0.1 0.1], 'LineWidth', 2, drawOptions{:});
end
