function timelineButtonUp(obj)
% TIMELINEBUTTONUP - Finish the drag in progress.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.timelineButtonUp()
%
% Window ``WindowButtonUpFcn``. A drag that moved or resized an item becomes one undo
% step (the copy taken when the button was pressed goes onto the undo stack); a click
% without movement leaves the undo stack alone. After scrubbing, the frame at the
% playhead is applied, since frames are skipped while the viewer is still drawing.

% Updates
%

drag = obj.dragState;
if isempty(drag); return; end
if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.AnimationEditor.timelineButtonUp(%s): triggered\n', drag.kind);
end
obj.dragState = [];
if strcmp(drag.kind, 'scrub')
    obj.applyPlayheadFrame(false);
    return;
end
if ~drag.moved; return; end
obj.pushUndo(drag.snapshot);
obj.updateWidgets();
end
