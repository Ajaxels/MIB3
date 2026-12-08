function manualUpdateRoiBox(obj)
% MANUALUPDATEROIBOX - Show the Shift+click correlation area under the cursor, or hide it.
%
% Syntax:
%   .. code-block:: matlab
%
%      manualUpdateRoiBox(obj)
%
% Private helper of the Manual mode (see :meth:`Manual_Alignment`). The box
% (``obj.manual.graphics.roiBox``, a dashed square of ``obj.manualSettings.roiSize``
% pixels of the level on screen - full resolution for Standard, the pyramid
% level of the overlay for BigData (``obj.manual.texture.levelScaleXY``) - drawn
% in full-resolution reference data coordinates inside the reference
% ``hgtransform``) follows the cursor while Shift is held and no drag runs - a
% Shift+click correlates at every stage of every type (:meth:`manualCorrelate`).
% Called on every mouse
% motion and on the Shift key press. Shift is read from
% ``MibController.currentModifier``, never from the figure.

% Updates
%

if isempty(obj.manual) || ~isfield(obj.manual.graphics, 'roiBox') || ~isgraphics(obj.manual.graphics.roiBox)
    return;
end
roiBox = obj.manual.graphics.roiBox;
showBox = any(strcmp(obj.mibController.currentModifier, 'shift')) && isempty(obj.manual.drag);
if ~showBox
    roiBox.Visible = 'off';
    return;
end
scaleXY = [1 1];      % ROI size is in pixels of the level on screen (BigData), see manualCorrelate
if isfield(obj.manual.texture, 'levelScaleXY'); scaleXY = obj.manual.texture.levelScaleXY; end
axesPoint = obj.manual.imageDocument.handles.imViewAxes.CurrentPoint(1, 1:2);
dataPoint = obj.manual.dataToAxes \ [axesPoint(:); 1];
half = obj.manualSettings.roiSize / 2 * scaleXY;
roiBox.XData = dataPoint(1) + half(1) * [-1 1 1 -1 -1];
roiBox.YData = dataPoint(2) + half(2) * [-1 -1 1 1 -1];
roiBox.Visible = 'on';
end
