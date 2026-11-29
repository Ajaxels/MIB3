function measureBtn_Callback(obj)
% MEASUREBTN_CALLBACK - Measure the target Mean and Std of the active dataset for the Manual mode.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.measureBtn_Callback()
%
% Computes the values that the *Automatic* mode would use as the target of
% the selected ``Target`` and writes them to the ``Mean`` and ``Std`` fields,
% so that they can be applied in the *Manual* mode to another dataset. The
% image is not changed. The statistics are those of the normalization
% methods, which use the mean of the per-slice (or per-frame) means and the
% mean of the per-slice standard deviations, not the pooled values of the
% whole stack:
%
%   - *Z stack* - all slices of the shown time point, with the black or white
%     pixels left out as ``Exculude`` says (:meth:`normalizeZStack`)
%   - *Masked area* - the pixels of ``MaskLayer`` in all slices of the shown
%     time point; ``Exculude`` is not used (:meth:`normalizeMaskedArea`)
%   - *Background* - as *Masked area*, but only ``Mean`` is set: the
%     background normalization is a shift and does not use ``Std``
%     (:meth:`normalizeBackground`)
%   - *Time series* - every time point, from the shown slice or the whole
%     stack as ``TimeSeriesNormalization`` says; ``Exculude`` is not used
%     (:meth:`normalizeTimeSeries`). A dataset with one time point gives the
%     values of the shown time point
%
% A slice whose mask (or, for *Z stack*, whose non-excluded part) is empty
% takes the values of the next slice that has pixels, else of the previous
% one, as in the normalization methods; these filled-in slices count in the
% mean. The measured ``Mean`` is rounded to an integer, as the field allows
% integers only.
%
% Manual mode applies one ``Mean`` and ``Std`` to every selected channel, so
% the measurement needs exactly one channel: ``ColChannel`` must resolve to a
% single channel. A BigData or virtual dataset is not supported, and neither
% is an indexed image. The progress dialog is cancelable; a cancel leaves the
% fields unchanged.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ContrastNormalization.measureBtn_Callback: triggered\n');
end

id = obj.mibModel.getActiveId();
obj.BatchOpt.id = id;
dataset = obj.mibModel.I{id};
parentFig = obj.view.gui;
dialogTitle = 'Measure Mean and Std';

% --- Guards
if ismember(dataset.datasetType, {'Virtual', 'BigData'})
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('Measuring Mean and Std is not available for a %s dataset.', dataset.datasetType), dialogTitle);
    return;
end
if strcmp(dataset.image.colorType, 'indexed')
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('Please convert to grayscale or truecolor first!\nMenu -> Image -> Mode -> ...'), dialogTitle);
    return;
end

switch obj.BatchOpt.ColChannel{1}
    case 'All channels'
        colorChannel = 1:dataset.image.colors;
    case 'Shown channels'
        colorChannel = dataset.slices{4};
    otherwise
        colorChannel = str2double(obj.BatchOpt.ColChannel{1}(7:end));
end
if numel(colorChannel) ~= 1
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf(['Select a single color channel to measure.\n\n' ...
        'The Manual mode applies the same Mean and Std to every selected channel.']), dialogTitle);
    return;
end

target = obj.BatchOpt.Target{1};
useMask = ismember(target, {'Masked area', 'Background'});
if useMask && strcmp(obj.BatchOpt.MaskLayer{1}, 'mask') && dataset.maskExist == 0
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('No mask information found!\n\nPlease draw a Mask for each slice of the dataset and try again.'), dialogTitle);
    return;
end

% --- Collect the statistics
waitbarHandle = uiprogressdlg(parentFig, 'Title', dialogTitle, ...
    'Message', sprintf('Measuring %s...\nPlease wait.', target), ...
    'Indeterminate', 'on', 'Cancelable', 'on');

statOpt.id = id;
statOpt.waitbar = waitbarHandle;
currentTimePoint = dataset.slices{5}(1);
cancelled = false;

if strcmp(target, 'Time series')
    % the per-frame statistics of normalizeTimeSeries
    maxT = dataset.image.dim_yxzct(5);
    if maxT > 1
        timePoints = 1:maxT;
    else
        timePoints = currentTimePoint;
    end
    meanValues = zeros(numel(timePoints), 1);
    stdValues = zeros(numel(timePoints), 1);
    for frameIndex = 1:numel(timePoints)
        if waitbarHandle.CancelRequested
            cancelled = true;
            break;
        end
        statOpt.t = [timePoints(frameIndex) timePoints(frameIndex)];
        if strcmp(obj.BatchOpt.TimeSeriesNormalization{1}, 'Based on current 2D slice')
            frameData = double(cell2mat(obj.mibModel.getData2D('image', dataset.slices{3}(1), [], colorChannel, statOpt)));
        else
            frameData = double(cell2mat(obj.mibModel.getData3D('image', timePoints(frameIndex), [], colorChannel, statOpt)));
        end
        meanValues(frameIndex) = mean(frameData(:));
        stdValues(frameIndex) = std(frameData(:));
    end
else
    % the per-slice statistics of normalizeZStack / normalizeMaskedArea / normalizeBackground
    [meanValues, stdValues, cancelled] = obj.collectSliceStats(1, dataset.image.depth, currentTimePoint, ...
        colorChannel, useMask, statOpt);
end
close(waitbarHandle);
if cancelled; return; end

if all(isnan(meanValues))
    if useMask
        message = sprintf('The "%s" layer appears to be empty!\nPlease draw the mask or select the correct Mask layer.', ...
            obj.BatchOpt.MaskLayer{1});
    else
        message = 'No pixels are left for the statistics after excluding the blacks or whites.';
    end
    utils.dlgs.showErrorDialog(parentFig, message, dialogTitle);
    return;
end
% an empty slice takes the values of the next slice with pixels, else of the previous one
meanValues = fillmissing(fillmissing(meanValues, 'next'), 'previous');
stdValues = fillmissing(fillmissing(stdValues, 'next'), 'previous');
measuredMean = round(mean(meanValues));
measuredStd = mean(stdValues);

% --- The fields accept Mean >= 1 and Std >= 0.1
if measuredMean < obj.BatchOpt.Mean{2}(1) || (~strcmp(target, 'Background') && measuredStd < obj.BatchOpt.Std{2}(1))
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('The measured values (Mean: %g, Std: %g) are below the minimum the fields accept (Mean: %g, Std: %g).', ...
        measuredMean, measuredStd, obj.BatchOpt.Mean{2}(1), obj.BatchOpt.Std{2}(1)), dialogTitle);
    return;
end

obj.BatchOpt.Mean{1} = measuredMean;
obj.view.handles.Mean.Value = measuredMean;
if ~strcmp(target, 'Background')
    obj.BatchOpt.Std{1} = measuredStd;
    obj.view.handles.Std.Value = measuredStd;
end
fprintf('ContrastNormalization: measured ColCh %d, %s, Mean: %g, Std: %g\n', colorChannel, target, measuredMean, measuredStd);
end
