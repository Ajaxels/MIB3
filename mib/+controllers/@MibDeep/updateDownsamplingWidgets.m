function updateDownsamplingWidgets(obj)
% UPDATEDOWNSAMPLINGWIDGETS - update state and tooltip of the "Image downsampling" widgets.
%
% Syntax:
%   .. code-block:: matlab
%
%       obj.updateDownsamplingWidgets()
%
% "Image downsampling" (``P_ImageDownsampling``) and its settings button are enabled:
%
%   - for the semantic and patch-wise workflows, with the Blocked-image prediction mode;
%   - for StarDist, which predicts on the image resized by ``1 / factor`` in any mode (see
%     :func:`startPredictionInstances`). SOLOv2 does not use the downsampling.
%
% StarDist accepts factors from 0.1, values below 1 enlarge the image. For other
% architectures factors in ``obj.ImageDownsamplingOpt`` below 1 are raised to 1.
%
% The tooltip shows the current settings. It is stored in ``BatchOpt.mibBatchTooltip`` as
% well, because updateWidgets re-applies the tooltips from there.
%
% Called by :func:`selectArchitecture`, by :func:`updateBatchOptFromGUI` when the prediction
% mode changes, and by :func:`updateImageDownsamplingSettings`.

isStarDist = strcmp(obj.BatchOpt.Workflow{1}, '2D Instance') && strcmp(obj.BatchOpt.Architecture{1}, 'StarDist');
if isStarDist
    isAvailable = true;
else
    isAvailable = ~strcmp(obj.BatchOpt.Workflow{1}, '2D Instance') && strcmp(obj.BatchOpt.P_PredictionMode{1}, 'Blocked-image');
    obj.ImageDownsamplingOpt.Factor = max(1, obj.ImageDownsamplingOpt.Factor);
end
obj.view.handles.P_ImageDownsampling.Enable = isAvailable;
obj.view.handles.P_ImageDownsamplingSettings.Enable = isAvailable;

downsamplingOpt = obj.ImageDownsamplingOpt;
if isStarDist
    settingsText = sprintf('divide by %g', downsamplingOpt.Factor(1));
    tooltipText = ['StarDist: resize images before prediction, results at the original size; ' ...
        '2D_versatile_fluo expects nuclei of about 20 pixels: use diameter of your nuclei / 20'];
else
    if strcmp(downsamplingOpt.Mode, 'Image size')
        settingsText = sprintf('%d x %d pixels (width x height)', downsamplingOpt.ImageSize);
        if downsamplingOpt.KeepAspectRatio; settingsText = ['fit into ' settingsText]; end
    elseif downsamplingOpt.KeepAspectRatio
        settingsText = sprintf('divide by %g', downsamplingOpt.Factor(1));
    else
        settingsText = sprintf('divide X, Y, Z by %g, %g, %g', downsamplingOpt.Factor);
    end
    tooltipText = 'Resize images before prediction, results at the original size; for 2 classes predictions are also smoothed';
end
obj.BatchOpt.mibBatchTooltip.P_ImageDownsampling = sprintf('%s\nCurrent settings: %s', tooltipText, settingsText);
obj.view.handles.P_ImageDownsampling.Tooltip = obj.BatchOpt.mibBatchTooltip.P_ImageDownsampling;
end
