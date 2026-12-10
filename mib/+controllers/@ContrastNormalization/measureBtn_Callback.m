function measureBtn_Callback(obj)
% MEASUREBTN_CALLBACK - Measure the target Mean and Std of every color channel of the active dataset for the Manual mode.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.measureBtn_Callback()
%
% Computes, for each color channel of the image, the values that the
% *Automatic* mode would use as the target of the selected ``Target``, so that
% they can be applied in the *Manual* mode to another dataset. The image is
% not changed. Every channel is measured whatever ``ColChannel`` says. The
% statistics are those of the normalization methods, which use the mean of
% the per-slice (or per-frame) means and the mean of the per-slice standard
% deviations, not the pooled values of the whole stack:
%
%   - *Z stack* - all slices of the shown time point, with the black or white
%     pixels left out as ``Exculude`` says (:meth:`normalizeZStack`)
%   - *Masked area* - the pixels of ``MaskLayer`` in all slices of the shown
%     time point; ``Exculude`` is not used (:meth:`normalizeMaskedArea`)
%   - *Background* - as *Masked area*, but only the means are set: the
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
% mean. The measured means are rounded to integers, as the ``Mean`` field
% allows integers only.
%
% Where the values go:
%
%   - the per-channel ``ChannelMean`` / ``ChannelStd`` always get one entry
%     per channel (``ChannelStd`` keeps its entries for *Background*)
%   - a one-channel image also sets the common ``Mean`` / ``Std``, as before
%     the per-channel values existed
%   - an image with several channels turns ``PerChannelValues`` on and leaves
%     the common ``Mean`` / ``Std`` unchanged; picking a channel in
%     ``ColChannel`` then shows its values in the spinners
%
% A BigData or virtual dataset is not supported, and neither is an indexed
% image. The progress dialog is cancelable; a cancel, an empty mask or a
% value below the lower limit of the fields (``Mean`` 1, ``Std`` 0.1) in any
% channel leaves every field unchanged.
%
% **Mapping mode.** Measure fits, for every channel, the line
% ``reference = Gain x sample + Offset`` between two regions: the
% ``MaskLayer`` pixels of the active dataset (the *sample*, one image of the
% set to be normalized) and those of the container picked in the
% ``ReferenceImage`` list (the *reference*), each over all slices of its
% shown time point. ``Target`` and ``Exculude`` are not used. The line is the
% least-squares fit through the 5th, 50th and 95th percentiles of the two
% regions: the percentiles do not depend on the size of the regions, so the
% two images may show different fields of view, and they are robust to a few
% outlying pixels at the edges of a region. Percentiles were chosen over
% mean/std and over a full histogram match after a test on book-page photos
% (mapping fitted on one half of the pages, checked on the other half):
% the 3-point line was the most accurate on unseen content, and a histogram
% look-up table was no better while being nonlinear
% (``development/ports/contrast_normalization_plan.md``). uint8 and uint16
% images are counted in a histogram, so a large region costs no extra
% memory; other classes collect the region values.
%
% The two images need the same number of color channels, the reference a
% memory-resident (Standard) dataset, and both a non-empty region. The
% values go to ``ChannelGain`` / ``ChannelOffset``, plus the common ``Gain``
% / ``Offset`` for a one-channel image; a multi-channel image turns
% ``PerChannelValues`` on, as for Mean and Std. A Gain below the lower limit
% of the field (``Gain{2}(1)``), i.e. a sample that gets darker where the
% reference gets brighter, is reported and nothing is stored.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ContrastNormalization.measureBtn_Callback: triggered\n');
end

id = obj.mibModel.getActiveId();
obj.BatchOpt.id = id;
dataset = obj.mibModel.I{id};
parentFig = obj.view.gui;
measuredValues = 'Mean and Std';
if strcmp(obj.BatchOpt.Mode{1}, 'Mapping'); measuredValues = 'Gain and Offset'; end
dialogTitle = ['Measure ' measuredValues];

% --- Guards
if ismember(dataset.datasetType, {'Virtual', 'BigData'})
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('Measuring %s is not available for a %s dataset.', measuredValues, dataset.datasetType), dialogTitle);
    return;
end
if strcmp(dataset.image.colorType, 'indexed')
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('Please convert to grayscale or truecolor first!\nMenu -> Image -> Mode -> ...'), dialogTitle);
    return;
end

if strcmp(obj.BatchOpt.Mode{1}, 'Mapping')
    measureMapping(obj, parentFig, dialogTitle);
    return;
end

target = obj.BatchOpt.Target{1};
useMask = ismember(target, {'Masked area', 'Background'});
if useMask && strcmp(obj.BatchOpt.MaskLayer{1}, 'mask') && dataset.maskExist == 0
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('No mask information found!\n\nPlease draw a Mask for each slice of the dataset and try again.'), dialogTitle);
    return;
end

numChannels = dataset.image.colors;

% --- Collect the statistics of every channel
waitbarHandle = uiprogressdlg(parentFig, 'Title', dialogTitle, ...
    'Message', sprintf('Measuring %s...\nPlease wait.', target), ...
    'Indeterminate', 'on', 'Cancelable', 'on');

statOpt.id = id;
statOpt.waitbar = waitbarHandle;
currentTimePoint = dataset.slices{5}(1);
cancelled = false;
measuredMean = zeros(1, numChannels);
measuredStd = zeros(1, numChannels);
emptyChannels = false(1, numChannels);

for colorCh = 1:numChannels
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
                frameData = double(cell2mat(obj.mibModel.getData2D('image', dataset.slices{3}(1), [], colorCh, statOpt)));
            else
                frameData = double(cell2mat(obj.mibModel.getData3D('image', timePoints(frameIndex), [], colorCh, statOpt)));
            end
            meanValues(frameIndex) = mean(frameData(:));
            stdValues(frameIndex) = std(frameData(:));
        end
    else
        % the per-slice statistics of normalizeZStack / normalizeMaskedArea / normalizeBackground
        [meanValues, stdValues, cancelled] = obj.collectSliceStats(1, dataset.image.depth, currentTimePoint, ...
            colorCh, useMask, statOpt);
    end
    if cancelled; break; end

    if all(isnan(meanValues))
        emptyChannels(colorCh) = true;
        continue;
    end
    % an empty slice takes the values of the next slice with pixels, else of the previous one
    meanValues = fillmissing(fillmissing(meanValues, 'next'), 'previous');
    stdValues = fillmissing(fillmissing(stdValues, 'next'), 'previous');
    measuredMean(colorCh) = round(mean(meanValues));
    measuredStd(colorCh) = mean(stdValues);
end
close(waitbarHandle);
if cancelled; return; end

if any(emptyChannels)
    % the mask and the exclusion do not depend on the channel: in practice all channels or none are empty
    if useMask
        message = sprintf('The "%s" layer appears to be empty!\nPlease draw the mask or select the correct Mask layer.', ...
            obj.BatchOpt.MaskLayer{1});
    else
        message = sprintf('No pixels are left for the statistics of color channel(s) %s after excluding the blacks or whites.', ...
            num2str(find(emptyChannels)));
    end
    utils.dlgs.showErrorDialog(parentFig, message, dialogTitle);
    return;
end

% --- The fields accept Mean >= 1 and Std >= 0.1
tooLow = measuredMean < obj.BatchOpt.Mean{2}(1);
if ~strcmp(target, 'Background'); tooLow = tooLow | measuredStd < obj.BatchOpt.Std{2}(1); end
if any(tooLow)
    channelLines = arrayfun(@(colorCh) sprintf('ColCh %d: Mean %g, Std %g', colorCh, measuredMean(colorCh), measuredStd(colorCh)), ...
        find(tooLow), 'UniformOutput', false);
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('The measured values are below the minimum the fields accept (Mean: %g, Std: %g):\n\n%s', ...
        obj.BatchOpt.Mean{2}(1), obj.BatchOpt.Std{2}(1), strjoin(channelLines, newline)), dialogTitle);
    return;
end

% --- Store the values
obj.padChannelValues(numChannels);      % ChannelStd keeps its entries for Background
obj.setChannelValues('ChannelMean', measuredMean);
if ~strcmp(target, 'Background')
    obj.setChannelValues('ChannelStd', measuredStd);
end
if numChannels == 1
    obj.BatchOpt.Mean{1} = measuredMean;
    if ~strcmp(target, 'Background')
        obj.BatchOpt.Std{1} = measuredStd;
    end
else
    obj.BatchOpt.PerChannelValues = true;
    obj.view.handles.PerChannelValues.Value = true;
end
obj.updateContextualWidgets();      % the spinners show the values of the picked channel

for colorCh = 1:numChannels
    fprintf('ContrastNormalization: measured ColCh %d, %s, Mean: %g, Std: %g\n', colorCh, target, measuredMean(colorCh), measuredStd(colorCh));
end
end

% ---------------------------------------------------------------------------
function measureMapping(obj, parentFig, dialogTitle)
% MEASUREMAPPING - Fit Gain and Offset of each channel between the sample region and the reference region.
% The sample is the active dataset, the reference the container in ReferenceImage; the regions are
% their MaskLayer pixels in all slices of the shown time point of each. See the main docblock.
sampleId = obj.mibModel.getActiveId();
referenceId = sscanf(obj.view.handles.ReferenceImage.Value, 'Container %d');
maskLayer = obj.BatchOpt.MaskLayer{1};
if referenceId == sampleId
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf(['The reference image is the active dataset.\n\n' ...
        'Select the container of the reference image in the "Reference image" list, ' ...
        'and make the sample image the active dataset.']), dialogTitle);
    return;
end
sample = obj.mibModel.I{sampleId};
reference = obj.mibModel.I{referenceId};
if ~strcmp(reference.datasetType, 'Standard') || strcmp(reference.image.colorType, 'indexed')
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('The reference image (Container %d) must be a memory-resident grayscale or color image.', referenceId), dialogTitle);
    return;
end
numChannels = sample.image.colors;
if reference.image.colors ~= numChannels
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('The reference image has %d color channel(s) and the sample image %d; they must have the same number.', ...
        reference.image.colors, numChannels), dialogTitle);
    return;
end
if strcmp(maskLayer, 'mask') && (reference.maskExist == 0 || sample.maskExist == 0)
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('Both the reference image (Container %d) and the sample image need a Mask.', referenceId), dialogTitle);
    return;
end

waitbarHandle = uiprogressdlg(parentFig, 'Title', dialogTitle, ...
    'Message', sprintf('Measuring the %s regions...\nPlease wait.', maskLayer), ...
    'Indeterminate', 'on', 'Cancelable', 'on');
fitLevels = [5 50 95];
gain = zeros(1, numChannels);
offset = zeros(1, numChannels);
referenceQuantiles = zeros(numChannels, numel(fitLevels));
sampleQuantiles = zeros(numChannels, numel(fitLevels));
for colorCh = 1:numChannels
    [referenceQuantiles(colorCh, :), referenceCount, cancelled] = ...
        regionQuantiles(obj.mibModel, referenceId, colorCh, maskLayer, fitLevels, waitbarHandle);
    if ~cancelled
        [sampleQuantiles(colorCh, :), sampleCount, cancelled] = ...
            regionQuantiles(obj.mibModel, sampleId, colorCh, maskLayer, fitLevels, waitbarHandle);
    end
    if cancelled
        close(waitbarHandle);
        return;
    end
    if referenceCount == 0 || sampleCount == 0
        close(waitbarHandle);
        emptyName = sprintf('Container %d', referenceId);
        if sampleCount == 0; emptyName = sprintf('the sample image (Container %d)', sampleId); end
        utils.dlgs.showErrorDialog(parentFig, ...
            sprintf(['The "%s" layer of %s is empty.\n\n' ...
            'Mark comparable areas in the reference and in the sample image and try again.'], maskLayer, emptyName), dialogTitle);
        return;
    end
    if sampleQuantiles(colorCh, end) <= sampleQuantiles(colorCh, 1)
        close(waitbarHandle);
        utils.dlgs.showErrorDialog(parentFig, ...
            sprintf('Color channel %d of the sample region has no intensity variation; Gain cannot be measured.', colorCh), dialogTitle);
        return;
    end
    coefficients = polyfit(sampleQuantiles(colorCh, :), referenceQuantiles(colorCh, :), 1);
    gain(colorCh) = coefficients(1);
    offset(colorCh) = coefficients(2);
end
close(waitbarHandle);

if any(gain < obj.BatchOpt.Gain{2}(1))
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf(['The measured Gain of color channel(s) %s is %s, below %g: the brighter the sample, the darker the reference.\n\n' ...
        'Check that the two regions mark the same kind of area.'], ...
        num2str(find(gain < obj.BatchOpt.Gain{2}(1))), num2str(gain(gain < obj.BatchOpt.Gain{2}(1)), '%.3g '), ...
        obj.BatchOpt.Gain{2}(1)), dialogTitle);
    return;
end

% --- Store the values: per channel always; also common for a one-channel image
obj.padChannelValues(numChannels);
obj.setChannelValues('ChannelGain', gain);
obj.setChannelValues('ChannelOffset', offset);
if numChannels == 1
    obj.BatchOpt.Gain{1} = gain;
    obj.BatchOpt.Offset{1} = offset;
else
    obj.BatchOpt.PerChannelValues = true;
    obj.view.handles.PerChannelValues.Value = true;
end
obj.updateContextualWidgets();      % the spinners show the values of the picked channel

for colorCh = 1:numChannels
    fprintf(['ContrastNormalization: Mapping ColCh %d, Gain: %g, Offset: %g ', ...
        '(p5/p50/p95 sample %s -> reference %s)\n'], colorCh, gain(colorCh), offset(colorCh), ...
        num2str(round(sampleQuantiles(colorCh, :))), num2str(round(referenceQuantiles(colorCh, :))));
end
end

% ---------------------------------------------------------------------------
function [quantiles, pixelCount, cancelled] = regionQuantiles(mibModel, id, colorCh, maskLayer, levels, waitbarHandle)
% REGIONQUANTILES - Percentiles of one channel over the maskLayer pixels of all slices of the shown time point.
% uint8 / uint16 images are counted in a histogram (exact, little memory); other classes collect the values.
dataset = mibModel.I{id};
timePoint = dataset.slices{5}(1);
getOpt = struct('id', id, 't', [timePoint timePoint]);
useHistogram = ismember(dataset.image.dataClass, {'uint8', 'uint16'});
counts = zeros(65536, 1);
values = cell(dataset.image.depth, 1);
cancelled = false;
quantiles = NaN(1, numel(levels));
for z = 1:dataset.image.depth
    if waitbarHandle.CancelRequested
        cancelled = true;
        return;
    end
    regionMask = cell2mat(mibModel.getData2D(maskLayer, z, 3, [], getOpt)) > 0;
    if ~any(regionMask(:)); continue; end
    slice = cell2mat(mibModel.getData2D('image', z, 3, colorCh, getOpt));
    regionValues = slice(regionMask);
    if useHistogram
        counts = counts + accumarray(double(regionValues) + 1, 1, [65536 1]);
    else
        values{z} = double(regionValues);
    end
end
if useHistogram
    pixelCount = sum(counts);
    if pixelCount == 0; return; end
    cumulative = cumsum(counts) / pixelCount;
    for levelIndex = 1:numel(levels)
        quantiles(levelIndex) = find(cumulative >= levels(levelIndex) / 100, 1) - 1;
    end
else
    allValues = vertcat(values{:});
    pixelCount = numel(allValues);
    if pixelCount == 0; return; end
    quantiles = prctile(allValues, levels);
end
end
