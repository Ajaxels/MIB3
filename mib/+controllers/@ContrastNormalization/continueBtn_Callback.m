function continueBtn_Callback(obj, useBatchMode)
% CONTINUEBTN_CALLBACK - Validate, back up, and dispatch to the target-specific normalization method.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.continueBtn_Callback()
%      obj.continueBtn_Callback(useBatchMode)
%
% Checks preconditions (virtual mode, indexed color type, mask presence),
% creates a backup for single-frame operations, then dispatches to the
% appropriate low-level normalization method based on ``obj.BatchOpt.Target``.
% A BigData dataset goes to ``normalizeBigData`` instead (new store, no backup).
%
% The *Mapping* mode ignores ``Target``: :meth:`normalizeMapping` applies
% ``Gain`` and ``Offset`` to every slice of every time point (backed up when
% the dataset has one time point), and no mask is needed.
%
% In the Manual and Mapping modes the values of every selected channel come
% from :meth:`channelSetting` - the per-channel ``ChannelMean`` /
% ``ChannelStd`` (Manual) or ``ChannelGain`` / ``ChannelOffset`` (Mapping)
% when ``PerChannelValues`` is on, else the common ``Mean`` / ``Std`` or
% ``Gain`` / ``Offset``. They are checked before anything else happens: a
% channel with no value, or with one outside the limits of the matching
% field (``Std`` is not checked for *Background*, which does not use it),
% stops the run with an error. When more than one channel is processed from
% the dialog, a Continue/Cancel message lists the values of each channel
% first, so that the user sees whether one pair or per-channel values will
% be applied; Cancel leaves the image unchanged. The message is not shown in
% batch mode.
% On completion the image is re-displayed and the batch controller is notified.
%
% The progress dialog is cancelable and every slice polls it. A cancel, or an
% empty mask layer, stops the run without the action log entry, the user
% points or the BatchOpt hand-over, and stops a running batch protocol. When
% the stop comes after the first slice was written the image is partially
% normalized, and the user is told so: a single time point was backed up
% beforehand (when undo is enabled) and can be restored with Ctrl+Z, a time
% series has no backup and cannot. The method does not run the undo itself,
% because with undo disabled that would restore an older, unrelated state.
%
% Input Arguments:
%   - **useBatchMode** *(optional)* - logical; ``true`` when invoked via
%     the batch processor (no GUI). Default ``false``.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ContrastNormalization.continueBtn_Callback: triggered\n');
end
if nargin < 2; useBatchMode = false; end

id = obj.mibModel.getActiveId();
obj.BatchOpt.id = id;

% Resolve parent figure for dialogs
if ~isempty(obj.view) && isvalid(obj.view) && isvalid(obj.view.gui)
    parentFig = obj.view.gui;
else
    parentFig = obj.mibModel.mibGUI;
end

% --- Guard: virtual stacking mode (a BigData dataset is normalized into a new store, below)
if strcmp(obj.mibModel.I{id}.datasetType, 'Virtual')
    dlgOpt.MsgBoxOnly  = true;
    dlgOpt.Icon        = 'puffin_warning';
    dlgOpt.HeaderLines = 2;
    utils.dlgs.inputUniversalDlg(parentFig, ...
        'Contrast normalization is not available in virtual stacking mode.', {''}, ...
        {'Switch to memory-resident mode and try again.'}, 'Not implemented', dlgOpt);
    notify(obj.mibModel, 'StopProtocol');
    return;
end

% --- Guard: indexed color type
if strcmp(obj.mibModel.I{id}.image.colorType, 'indexed')
    utils.dlgs.showErrorDialog(parentFig, ...
        sprintf('Please convert to grayscale or truecolor first!\nMenu -> Image -> Mode -> ...'), ...
        'Indexed color type');
    notify(obj.mibModel, 'StopProtocol');
    return;
end

% --- Guard: mask layer must exist for Masked area / Background targets (Mapping does not use them)
if ismember(obj.BatchOpt.Target{1}, {'Masked area', 'Background'}) && ~strcmp(obj.BatchOpt.Mode{1}, 'Mapping')
    if strcmp(obj.BatchOpt.MaskLayer{1}, 'mask') && obj.mibModel.I{id}.maskExist == 0
        utils.dlgs.showErrorDialog(parentFig, ...
            sprintf('No mask information found!\n\nPlease draw a Mask for each slice of the dataset and try again.'), ...
            'Missing mask');
        notify(obj.mibModel, 'StopProtocol');
        return;
    end
end

% ---- Resolve color channels ----
dataset = obj.mibModel.I{id};
switch obj.BatchOpt.ColChannel{1}
    case 'All channels'
        colorChannel = 1:dataset.image.colors;
    case 'Shown channels'
        colorChannel = dataset.slices{4};
    otherwise
        colorChannel = str2double(obj.BatchOpt.ColChannel{1}(7:end));
end

% ---- Manual and Mapping modes: check the values and show them before the run ----
isMapping = strcmp(obj.BatchOpt.Mode{1}, 'Mapping');
if strcmp(obj.BatchOpt.Mode{1}, 'Manual') || isMapping
    if isMapping
        settingNames = {'Gain', 'Offset'};
        useSecond = true;
    else
        settingNames = {'Mean', 'Std'};
        useSecond = ~strcmp(obj.BatchOpt.Target{1}, 'Background');   % Background is a shift, Std is not used
    end
    firstValues = arrayfun(@(colorCh) obj.channelSetting(settingNames{1}, colorCh), colorChannel);
    secondValues = arrayfun(@(colorCh) obj.channelSetting(settingNames{2}, colorCh), colorChannel);
    firstLimits = obj.BatchOpt.(settingNames{1}){2};
    secondLimits = obj.BatchOpt.(settingNames{2}){2};
    % written as "not within" so that NaN (no value for the channel) fails too
    invalid = ~(firstValues >= firstLimits(1) & firstValues <= firstLimits(2));
    if useSecond
        invalid = invalid | ~(secondValues >= secondLimits(1) & secondValues <= secondLimits(2));
    end
    if any(invalid)
        if obj.BatchOpt.PerChannelValues
            utils.dlgs.showErrorDialog(parentFig, ...
                sprintf(['Color channel(s) %s have no valid per-channel values.\n\n' ...
                'Channel%s: "%s"\nChannel%s: "%s"\n\n' ...
                'Select each of these channels in the Color channel list and enter its values, or press the Measure button.'], ...
                num2str(colorChannel(invalid)), settingNames{1}, obj.BatchOpt.(['Channel' settingNames{1}]), ...
                settingNames{2}, obj.BatchOpt.(['Channel' settingNames{2}])), 'Per-channel values');
        else
            utils.dlgs.showErrorDialog(parentFig, ...
                sprintf('%s must be between %g and %g, %s between %g and %g.', ...
                settingNames{1}, firstLimits(1), firstLimits(2), settingNames{2}, secondLimits(1), secondLimits(2)), ...
                [obj.BatchOpt.Mode{1} ' values']);
        end
        notify(obj.mibModel, 'StopProtocol');
        return;
    end

    if ~useBatchMode && numel(colorChannel) > 1
        channelLines = cell(numel(colorChannel), 1);
        for chIdx = 1:numel(colorChannel)
            if useSecond
                channelLines{chIdx} = sprintf('ColCh %d: %s %g, %s %g', colorChannel(chIdx), ...
                    settingNames{1}, firstValues(chIdx), settingNames{2}, secondValues(chIdx));
            else
                channelLines{chIdx} = sprintf('ColCh %d: %s %g', colorChannel(chIdx), settingNames{1}, firstValues(chIdx));
            end
        end
        if isMapping && obj.BatchOpt.PerChannelValues
            header = sprintf(['Each color channel is mapped with its own Gain and Offset,\n' ...
                'output = Gain x input + Offset, on every slice and time point:']);
        elseif isMapping
            header = sprintf(['All color channels are mapped with the same Gain and Offset.\n' ...
                'To use separate values, tick "per-channel values" and pick each channel in the list.']);
        elseif obj.BatchOpt.PerChannelValues
            header = 'Each color channel is normalized to its own target values:';
        else
            header = sprintf(['All color channels are normalized to the same target values.\n' ...
                'To use separate values, tick "per-channel values" and pick each channel in the list.']);
        end
        questOpt.Icon = 'puffin_info';
        questOpt.WindowWidth = 460;
        questOpt.WindowHeight = 170 + 20 * numel(colorChannel);
        answer = utils.dlgs.inputQuestDlg(parentFig, ...
            sprintf('%s\n\n%s', header, strjoin(channelLines, newline)), ...
            'Contrast normalization', 'Continue', 'Cancel', 'Continue', questOpt);
        if ~strcmp(answer, 'Continue'); return; end
    end
end

% ---- BigData: read-only image, normalized into a new store ----
if strcmp(dataset.datasetType, 'BigData')
    obj.normalizeBigData(colorChannel, parentFig);   % parentFig [] headless: errors are raised
    return;
end

% ---- Resolve Z and time ranges ----
maxZ = dataset.image.depth;
maxT = dataset.image.dim_yxzct(5);

currentTimePoint = dataset.slices{5}(1);
currentSlice     = dataset.slices{3}(1);

t1 = currentTimePoint;
t2 = currentTimePoint;
z1 = 1;
z2 = maxZ;

if isMapping
    % the fixed mapping goes to every slice of every time point
    t1 = 1;
    t2 = maxT;
elseif strcmp(obj.BatchOpt.Target{1}, 'Time series') && maxT > 1
    if strcmp(obj.BatchOpt.TimeSeriesNormalization{1}, 'Based on current 2D slice')
        z1 = currentSlice;
        z2 = currentSlice;
    end
    t1 = 1;
    t2 = maxT;
end

% ---- Backup ----
if t1 == t2
    backupOpt.id = id;
    obj.mibModel.backup('image', 1, backupOpt);
end

% ---- Open progress dialog ----
waitbarHandle = [];
if obj.BatchOpt.showWaitbar
    waitbarHandle = uiprogressdlg(parentFig, ...
        'Title',   'Contrast Normalization', ...
        'Message', sprintf('Normalizing...\nPlease wait.'), ...
        'Value',   0, ...
        'Cancelable', 'on');
end

% ---- Build shared options struct passed to per-target methods ----
normOpt.id           = id;
normOpt.t            = [currentTimePoint, currentTimePoint];
normOpt.t1           = t1;
normOpt.t2           = t2;
normOpt.z1           = z1;
normOpt.z2           = z2;
normOpt.currentZ     = currentSlice;
normOpt.parentFig    = parentFig;
normOpt.waitbar      = waitbarHandle;
normOpt.waitbarOffset = 0;
normOpt.totalSteps   = numel(colorChannel) * maxZ * max(1, t2 - t1 + 1);
normOpt.meanValsStr  = '';
normOpt.stdValsStr   = '';
normOpt.cancelled    = false;   % the user pressed Cancel
normOpt.failed       = false;   % stopped by an error that was already reported
normOpt.modified     = false;   % at least one slice was written

% ---- Dispatch to the Mapping or to the target-specific method ----
dispatchTarget = obj.BatchOpt.Target{1};
if isMapping; dispatchTarget = 'Mapping'; end
switch dispatchTarget
    case 'Mapping'
        normOpt = obj.normalizeMapping(colorChannel, normOpt);

    case 'Z stack'
        normOpt = obj.normalizeZStack(colorChannel, normOpt);

    case 'Time series'
        normOpt = obj.normalizeTimeSeries(colorChannel, normOpt);

    case 'Masked area'
        normOpt = obj.normalizeMaskedArea(colorChannel, normOpt);

    case 'Background'
        normOpt = obj.normalizeBackground(colorChannel, normOpt);
end

% ---- Close waitbar ----
if ~isempty(waitbarHandle); close(waitbarHandle); end

% ---- Stopped by Cancel or by an error ----
if normOpt.cancelled || normOpt.failed
    if normOpt.modified
        if t1 == t2 && obj.mibModel.Backup.enableSwitch
            restoreText = 'Press Ctrl+Z to restore the original image.';
        else
            restoreText = 'This cannot be undone: reload the dataset to get the original image back.';
        end
        dlgOpt.MsgBoxOnly  = true;
        dlgOpt.Icon        = 'puffin_warning';
        dlgOpt.HeaderLines = 1;
        utils.dlgs.inputUniversalDlg(parentFig, ...
            'Contrast normalization was stopped before it finished.', {''}, ...
            {sprintf('Part of the image is already normalized.\n%s', restoreText)}, ...
            'Normalization stopped', dlgOpt);
    end
    notify(obj.mibModel, 'StopProtocol');
    notify(obj.mibModel, 'ShowImage');
    return;
end

% ---- Update the session settings with any Manual / Mapping values ----
if strcmp(obj.BatchOpt.Mode{1}, 'Manual') || isMapping
    storedFields = {'PerChannelValues', 'ChannelMean', 'ChannelStd', 'ChannelGain', 'ChannelOffset'};
    for fieldIndex = 1:numel(storedFields)
        obj.mibModel.sessionSettings.ContNorm.(storedFields{fieldIndex}) = obj.BatchOpt.(storedFields{fieldIndex});
    end
    spinnerFields = {'Mean', 'Std', 'Gain', 'Offset'};
    for fieldIndex = 1:numel(spinnerFields)
        obj.mibModel.sessionSettings.ContNorm.(spinnerFields{fieldIndex}) = obj.BatchOpt.(spinnerFields{fieldIndex}){1};
    end
end

% ---- Write action log ----
if isMapping
    logText = sprintf('ContrastNorm: Mapping, Ch: %s, Gain: %s, Offset: %s', ...
        num2str(colorChannel), normOpt.gainValsStr, normOpt.offsetValsStr);
else
    logText = sprintf('ContrastNorm: %s, Mode: %s, Ch: %s, Mean: %s, Std: %s', ...
        obj.BatchOpt.Target{1}, obj.BatchOpt.Mode{1}, ...
        num2str(colorChannel), normOpt.meanValsStr, normOpt.stdValsStr);
end
obj.mibModel.I{id}.image.updateActionLog(logText);

% ---- Count user's points ----
obj.mibModel.preferences.Users.Tiers.numberOfContrastAdjustments = obj.mibModel.preferences.Users.Tiers.numberOfContrastAdjustments + 1;
notify(obj.mibModel, 'UpdateUserScore', core.ToggleEventData(2));    % scale scoring by factor 2

% ---- Notify ----
obj.returnBatchOpt();
notify(obj.mibModel, 'ShowImage');

end
