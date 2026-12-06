function animationApplyFrame(obj, frame, timeline, applyCamera)
% ANIMATIONAPPLYFRAME - Show one frame of an animation in the 3D viewer.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.animationApplyFrame(frame)
%      obj.animationApplyFrame(frame, timeline)
%      obj.animationApplyFrame(frame, timeline, applyCamera)
%
% Evaluates the camera track and every enabled property track of ``timeline`` at
% ``frame`` and applies them together - the camera and the properties change in the
% same frame. An empty camera track leaves the camera where it is; properties
% without a track are not touched.
%
% A property value equal to the one this method applied last is skipped (cache
% :attr:`animationAppliedValues`), so a colormap or renderer that does not change is
% not rebuilt on every frame. The cache does not see changes the user made in the
% window in between: call :meth:`animationResetApplyCache` before playback,
% scrubbing or recording a movie.
%
% A property that fails to apply gives a warning and the frame goes on with the
% others; playback and movies are not stopped by one property.
%
% :attr:`animationApplying` is ``true`` during the call, so no
% ``AnimationPropertyChanged`` event is fired.
%
% Input Arguments:
%   - **frame** - [numeric] frame number, ``1..timeline.noFrames``
%   - **timeline** *(optional)* - [core.AnimationTimeline] timeline to apply
%     (default, also for ``[]``: :attr:`animation`); MakeMovie passes a temporary one for
%     the spin movie
%   - **applyCamera** *(optional)* - [logical] ``false`` leaves the camera untouched and
%     applies the property tracks only (default: ``true``). The animation editor passes
%     ``false`` for a frame outside the camera path, where the timeline would hold the
%     first or last key, so that clicking there does not move the view the user is
%     setting up
%
% Example:
%   .. code-block:: matlab
%
%      obj.animationResetApplyCache();
%      for frame = 1:obj.animation.noFrames
%          obj.animationApplyFrame(frame);
%          drawnow;
%      end
%
% See also: core.AnimationTimeline.evaluateCamera, core.AnimationTimeline.evaluateTracks

% Updates
%

if nargin < 3 || isempty(timeline); timeline = obj.animation; end
if nargin < 4; applyCamera = true; end
if isempty(timeline) || ~isvalid(obj.viewer); return; end

previousApplying = obj.animationApplying;
obj.animationApplying = true;
restoreApplying = onCleanup(@() restoreApplyingFlag(obj, previousApplying));

cameraState = [];
if applyCamera; cameraState = timeline.evaluateCamera(frame); end
if ~isempty(cameraState)
    obj.viewer.CameraTarget = cameraState.target;
    obj.viewer.CameraPosition = cameraState.position;
    obj.viewer.CameraUpVector = cameraState.upVector;
    obj.viewer.CameraZoom = cameraState.zoom;
end

trackValues = timeline.evaluateTracks(frame);
for trackId = 1:numel(trackValues)
    propertyKey = string(trackValues(trackId).id);
    value = trackValues(trackId).value;
    if isKey(obj.animationAppliedValues, propertyKey)
        appliedValue = obj.animationAppliedValues(propertyKey);
        if isequal(appliedValue{1}, value); continue; end
    end
    try
        obj.animationSetProperty(trackValues(trackId).id, value);
        obj.animationAppliedValues(propertyKey) = {value};
    catch err
        warning('MIB:VolRenApp:animationApply', 'Frame %d: "%s" was not applied: %s', ...
            round(frame), trackValues(trackId).id, err.message);
    end
end
end

function restoreApplyingFlag(obj, previousApplying)
% RESTOREAPPLYINGFLAG - Put animationApplying back, also when applying errors.
if isvalid(obj); obj.animationApplying = previousApplying; end
end
