% Author: Ilya Belevich, University of Helsinki (ilya.belevich @ helsinki.fi)
% part of Microscopy Image Browser, http:\\mib.helsinki.fi
% License: BSD-3 clause (https://opensource.org/license/bsd-3-clause/)

classdef ContrastNormalization < handle
% CONTRASTNORMALIZATION - Controller for slice-by-slice contrast normalization of 3D/4D datasets.
%
% Normalizes image contrast across Z-slices or time frames using one of four
% strategies: full-frame Z-stack, time-series, masked-area, or background shift.
% Fully compatible with the MIB3 batch-processing pipeline (BatchOpt).
%
% Usage:
%   .. code-block:: matlab
%
%      obj.mibController.startController('controllers.ContrastNormalization');
%      controllers.ContrastNormalization(mibModel, [], BatchOpt);   % headless batch run
%      controllers.ContrastNormalization(mibModel, [], NaN);        % return BatchOpt schema
%      obj.startController('controllers.ContrastNormalization');    % start from MibController
%      obj.startController('controllers.ContrastNormalization');    % start from MibController

    properties
        mibModel        % handle to MibModel
        view            % handle to the ContrastNormalizationGUI .mlapp (empty in batch mode)
        listener        % cell array of listener handles
        BatchOpt        % structure compatible with batch processing
        bigDataOptions  % controllers.BigDataOptions - BigData_* BatchOpt fields, the BigData output panel and the BigData run
    end

    events
        CloseEvent      % fired when the window closes
    end

    methods (Static)
        function ViewListner_Callback2(obj, ~, evnt)
            % VIEWLISTNER_CALLBACK2 - Static guarded listener callback.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.ViewListner_Callback2(src, evnt)
            %
            % Routes ``UpdateGuiWidgets`` and ``NewDataset`` model events to
            % :meth:`updateWidgets`. Deletes stale listeners when the controller
            % or its view has been destroyed.
            %
            % Input Arguments:
            %   - **obj** - :class:`controllers.ContrastNormalization` instance.
            %   - **evnt** - event data from the model.
            if ~isvalid(obj) || isempty(obj.view) || ~isvalid(obj.view.gui)
                for i = 1:numel(obj.listener); delete(obj.listener{i}); end
                return;
            end
            switch evnt.EventName
                case {'UpdateGuiWidgets', 'NewDataset'}
                    obj.updateWidgets();
            end
        end
    end

    methods
        % --- External method file declarations ---
        gui_Callbacks(obj, source, event)
        continueBtn_Callback(obj, useBatchMode)
        measureBtn_Callback(obj)
        options = normalizeZStack(obj, colorChannel, options)
        options = normalizeTimeSeries(obj, colorChannel, options)
        options = normalizeMaskedArea(obj, colorChannel, options)
        options = normalizeBackground(obj, colorChannel, options)
        options = normalizeMapping(obj, colorChannel, options)
        [mean_val, std_val, cancelled] = collectSliceStats(obj, z1, z2, t, colorCh, useMask, options)
        normalizeBigData(obj, colorChannel, parentFig)

        % ---------------------------------------------------------------
        function [targetMean, targetStd] = manualTarget(obj, colorCh)
            % MANUALTARGET - Target Mean and Std of one color channel in the Manual mode.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [targetMean, targetStd] = obj.manualTarget(colorCh)
            %
            % The ``Mean`` and ``Std`` of :meth:`channelSetting`. A channel the
            % per-channel lists do not reach gives ``NaN``;
            % :meth:`continueBtn_Callback` rejects that before anything is
            % normalized.
            %
            % Input Arguments:
            %   - **colorCh** - scalar color-channel index
            %
            % Output Arguments:
            %   - **targetMean**, **targetStd** - target values, double
            targetMean = obj.channelSetting('Mean', colorCh);
            targetStd = obj.channelSetting('Std', colorCh);
        end

        % ---------------------------------------------------------------
        function value = channelSetting(obj, settingName, colorCh)
            % CHANNELSETTING - Value of ``Mean``, ``Std``, ``Gain`` or ``Offset`` for one color channel.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      value = obj.channelSetting('Gain', colorCh)
            %
            % With ``BatchOpt.PerChannelValues`` the entry of channel
            % ``colorCh`` in the per-channel field (``ChannelMean``,
            % ``ChannelStd``, ``ChannelGain``, ``ChannelOffset``), otherwise the
            % common value (``Mean{1}`` ...) shared by every channel. A channel
            % the per-channel list does not reach gives ``NaN``.
            %
            % Input Arguments:
            %   - **settingName** - ``'Mean'``, ``'Std'``, ``'Gain'`` or ``'Offset'``
            %   - **colorCh** - scalar color-channel index
            %
            % Output Arguments:
            %   - **value** - double
            if obj.BatchOpt.PerChannelValues
                values = obj.channelValues(['Channel' settingName]);
                values(end+1:colorCh) = NaN;
                value = values(colorCh);
            else
                value = double(obj.BatchOpt.(settingName){1});
            end
        end

        % ---------------------------------------------------------------
        function values = channelValues(obj, fieldName)
            % CHANNELVALUES - Per-channel values of ``ChannelMean``, ``ChannelStd``, ``ChannelGain`` or ``ChannelOffset`` as a row vector.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      values = obj.channelValues('ChannelMean')
            %
            % The fields hold text, one value per color channel starting from
            % channel 1, separated by commas, semicolons or spaces
            % (``'128, 110, 95'``), so that they can be typed in the batch
            % panel. A numeric vector is accepted too. An entry that is not a
            % number gives ``NaN``; an empty field gives an empty vector.
            %
            % Input Arguments:
            %   - **fieldName** - ``'ChannelMean'``, ``'ChannelStd'``, ``'ChannelGain'`` or ``'ChannelOffset'``
            %
            % Output Arguments:
            %   - **values** - ``[1 x N]`` double
            text = obj.BatchOpt.(fieldName);
            if isnumeric(text)
                values = double(text(:))';
                return;
            end
            text = strtrim(char(text));
            if isempty(text)
                values = zeros(1, 0);
                return;
            end
            values = str2double(regexp(text, '[,;\s]+', 'split'));
        end

        % ---------------------------------------------------------------
        function setChannelValues(obj, fieldName, values)
            % SETCHANNELVALUES - Write per-channel values to ``ChannelMean``, ``ChannelStd``, ``ChannelGain`` or ``ChannelOffset`` as text.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setChannelValues('ChannelMean', [128 110 95])
            %
            % Input Arguments:
            %   - **fieldName** - ``'ChannelMean'``, ``'ChannelStd'``, ``'ChannelGain'`` or ``'ChannelOffset'``
            %   - **values** - numeric vector, one value per color channel
            %     starting from channel 1; stored as ``'128, 110, 95'``, with
            %     6 significant digits (``%g``), enough for a gain like
            %     ``0.937512``
            textValues = arrayfun(@(value) sprintf('%g', value), values, 'UniformOutput', false);
            obj.BatchOpt.(fieldName) = strjoin(textValues, ', ');
        end

        % ---------------------------------------------------------------
        function padChannelValues(obj, numChannels)
            % PADCHANNELVALUES - Give every color channel a per-channel value.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.padChannelValues(numChannels)
            %
            % Extends ``ChannelMean`` / ``ChannelStd`` / ``ChannelGain`` /
            % ``ChannelOffset`` to ``numChannels`` entries with the common
            % ``Mean`` / ``Std`` / ``Gain`` / ``Offset``, so that a channel
            % picked in the dialog always has values to show and edit. Existing
            % entries, including the ones beyond ``numChannels``, are kept.
            %
            % Input Arguments:
            %   - **numChannels** - number of color channels of the dataset
            settingNames = {'Mean', 'Std', 'Gain', 'Offset'};
            for settingIndex = 1:numel(settingNames)
                fieldName = ['Channel' settingNames{settingIndex}];
                values = obj.channelValues(fieldName);
                if numel(values) < numChannels
                    values(end+1:numChannels) = double(obj.BatchOpt.(settingNames{settingIndex}){1});
                    obj.setChannelValues(fieldName, values);
                end
            end
        end

        % ---------------------------------------------------------------
        function colorCh = editedChannel(obj)
            % EDITEDCHANNEL - Color channel whose per-channel values the Mean / Std (Manual) or Gain / Offset (Mapping) spinners edit.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      colorCh = obj.editedChannel()
            %
            % Output Arguments:
            %   - **colorCh** - index of the channel picked in ``ColChannel``
            %     when ``PerChannelValues`` is on; ``[]`` when the spinners
            %     edit the common ``Mean`` / ``Std`` (checkbox off) or when
            %     "All channels" / "Shown channels" is picked (spinners
            %     disabled)
            colorCh = [];
            if obj.BatchOpt.PerChannelValues && startsWith(obj.BatchOpt.ColChannel{1}, 'ColCh ')
                colorCh = str2double(obj.BatchOpt.ColChannel{1}(7:end));
            end
        end

        % ---------------------------------------------------------------
        function obj = ContrastNormalization(mibModel, varargin)
            % CONTRASTNORMALIZATION - Construct the contrast-normalization controller.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = controllers.ContrastNormalization(mibModel)
            %      obj = controllers.ContrastNormalization(mibModel, [])
            %      obj = controllers.ContrastNormalization(mibModel, [], BatchOptInput)
            %      obj = controllers.ContrastNormalization(mibModel, [], NaN)
            %
            % Input Arguments:
            %   - **mibModel** - handle to :class:`models.MibModel`.
            %   - **varargin{1}** *(optional)* - reserved compatibility slot.
            %   - **varargin{2}** *(optional)* - ``BatchOpt`` struct for headless run,
            %     or ``NaN`` to return the default ``BatchOpt`` schema via ``SyncBatch``.

            obj.mibModel = mibModel;
            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};

            % Initialise session settings if not yet present; settings stored
            % by an older version lack the newer fields, which take the defaults
            settings = obj.defaultSessionSettings();
            if isfield(obj.mibModel.sessionSettings, 'ContNorm')
                storedSettings = obj.mibModel.sessionSettings.ContNorm;
                storedFields = fieldnames(storedSettings);
                for fieldIndex = 1:numel(storedFields)
                    settings.(storedFields{fieldIndex}) = storedSettings.(storedFields{fieldIndex});
                end
            end
            obj.mibModel.sessionSettings.ContNorm = settings;

            % Build color-channel list dynamically from the active dataset
            possibleColChannels = arrayfun(@(x) sprintf('ColCh %d', x), 1:dataset.image.colors, 'UniformOutput', false);
            possibleColChannels = [{'All channels', 'Shown channels'}, possibleColChannels];

            [~, ~, depth] = dataset.getDatasetDimensions('image');

            % ---- BatchOpt defaults (restored from session settings where available) ----
            obj.BatchOpt.Target    = {settings.Target};
            obj.BatchOpt.Target{2} = {'Z stack', 'Time series', 'Masked area', 'Background'};
            obj.BatchOpt.Mode    = {settings.Mode};
            obj.BatchOpt.Mode{2} = {'Automatic', 'Manual', 'Mapping', 'BasedOnSlice'};
            obj.BatchOpt.Mean{1} = settings.Mean;
            obj.BatchOpt.Mean{2} = [1, Inf];
            obj.BatchOpt.Mean{3} = 'on';
            obj.BatchOpt.Std{1}  = settings.Std;
            obj.BatchOpt.Std{2}  = [0.1, Inf];
            obj.BatchOpt.Std{3}  = 'off';
            obj.BatchOpt.PerChannelValues = settings.PerChannelValues;
            obj.BatchOpt.ChannelMean = settings.ChannelMean;
            obj.BatchOpt.ChannelStd  = settings.ChannelStd;
            obj.BatchOpt.Gain{1}   = settings.Gain;
            obj.BatchOpt.Gain{2}   = [0.0001, Inf];
            obj.BatchOpt.Gain{3}   = 'off';
            obj.BatchOpt.Offset{1} = settings.Offset;
            obj.BatchOpt.Offset{2} = [-Inf, Inf];
            obj.BatchOpt.Offset{3} = 'off';
            obj.BatchOpt.ChannelGain   = settings.ChannelGain;
            obj.BatchOpt.ChannelOffset = settings.ChannelOffset;
            obj.BatchOpt.ColChannel    = {settings.ColChannel};
            obj.BatchOpt.ColChannel{2} = possibleColChannels;
            obj.BatchOpt.Exculude    = {settings.Exculude};
            obj.BatchOpt.Exculude{2} = {'Whole range', 'Excude blacks', 'Excude whites'};
            obj.BatchOpt.MaskLayer    = {settings.MaskLayer};
            obj.BatchOpt.MaskLayer{2} = {'selection', 'mask'};
            obj.BatchOpt.ReferenceSliceNo{1} = dataset.slices{3}(1);
            obj.BatchOpt.ReferenceSliceNo{2} = [1 depth];
            obj.BatchOpt.ReferenceSliceNo{3} = 'on';
            obj.BatchOpt.TimeSeriesNormalization    = {settings.TimeSeriesNormalization};
            obj.BatchOpt.TimeSeriesNormalization{2} = {'Based on current 2D slice', 'Based on complete 3D stack'};
            obj.BatchOpt.showWaitbar = settings.showWaitbar;
            obj.BatchOpt.id = id;

            obj.BatchOpt.mibBatchSectionName = 'Ribbon -> Image';
            obj.BatchOpt.mibBatchActionName  = 'Contrast -> Normalize layers';
            obj.BatchOpt.mibBatchTooltip.Target = ...
                'Normalize Z stack, frames of the time series, obtain normalization coef. from the masked areas (Masked area) or background normalization from the masked areas';
            obj.BatchOpt.mibBatchTooltip.Mode = ...
                'Automatic and BasedOnSlice: targets from the stack; Manual: the given Mean and Std; Mapping: output = Gain x input + Offset on every slice, Gain and Offset from Measure on marked areas of a reference and a sample image';
            obj.BatchOpt.mibBatchTooltip.Mean = ...
                '[Only for Mode->Manual] Normalize intensities to this mean value';
            obj.BatchOpt.mibBatchTooltip.Std = ...
                '[Only for Mode->Manual] Normalize intensities to this std value';
            obj.BatchOpt.mibBatchTooltip.PerChannelValues = ...
                '[Manual and Mapping] Each color channel gets its own Mean and Std, or Gain and Offset; pick a single channel in the color channel list to see or edit its values';
            obj.BatchOpt.mibBatchTooltip.Gain = ...
                '[Only for Mode->Mapping] Multiply intensities by this value, then add Offset';
            obj.BatchOpt.mibBatchTooltip.Offset = ...
                '[Only for Mode->Mapping] Add this value after multiplying by Gain';
            obj.BatchOpt.mibBatchTooltip.ChannelGain = ...
                '[Only for Mode->Mapping with PerChannelValues] Gain of each color channel, starting from ColCh 1, e.g. "0.94, 0.91, 0.88"';
            obj.BatchOpt.mibBatchTooltip.ChannelOffset = ...
                '[Only for Mode->Mapping with PerChannelValues] Offset of each color channel, starting from ColCh 1, e.g. "-1200, -950, -400"';
            obj.BatchOpt.mibBatchTooltip.ChannelMean = ...
                '[Only for Mode->Manual with PerChannelValues] Target mean of each color channel, starting from ColCh 1, e.g. "128, 110, 95"';
            obj.BatchOpt.mibBatchTooltip.ChannelStd = ...
                '[Only for Mode->Manual with PerChannelValues] Target std of each color channel, starting from ColCh 1, e.g. "21.5, 18, 16.2"';
            obj.BatchOpt.mibBatchTooltip.ColChannel = 'Color channels for normalization';
            obj.BatchOpt.mibBatchTooltip.Exculude = ...
                'Exclude black or white pixels from the calculations of Mean and Std values';
            obj.BatchOpt.mibBatchTooltip.MaskLayer = ...
                '[Masked area and Background only] Specify the layer to obtain the masked areas';
            obj.BatchOpt.mibBatchTooltip.ReferenceSliceNo = ...
                '[BasedOnSlice only] Specify slice number to use as reference for normalization';
            obj.BatchOpt.mibBatchTooltip.TimeSeriesNormalization = ...
                '[Time series only] Calculate mean/std for each 3D stack or only the shown Z-section';

            % BigData: the statistics come from sampled histograms and the result
            % goes to a new store (BigData_* fields, ignored otherwise)
            obj.bigDataOptions = controllers.BigDataOptions(obj, 'normalized');
            obj.BatchOpt = obj.bigDataOptions.addBatchOptFields(obj.BatchOpt);
            obj.BatchOpt.mibBatchTooltip.showWaitbar = 'Show or not the progress bar during execution';

            % ---- Batch-mode dispatch ----
            if nargin == 3
                BatchOptInput = varargin{2};
                if ~isstruct(BatchOptInput)
                    if isnan(BatchOptInput)
                        obj.returnBatchOpt();
                    else
                        utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), ...
                            'A structure as the 3rd parameter is required!', ...
                            'ContrastNormalization: init error');
                    end
                    return;
                end
                obj.BatchOpt = utils.updateBatchOptCombineFields_Shared(obj.BatchOpt, BatchOptInput);
                obj.continueBtn_Callback(true);
                notify(obj, 'CloseEvent');
                return;
            end

            % ---- GUI mode ----
            guiName = 'views.ContrastNormalizationGUI';
            obj.view = core.ChildView(obj, guiName); % initialize the view
            utils.applyThemeColors(obj.view.gui);   % adapt the standard dialog button colors to the light/dark theme
            obj.addCallbacks();

            % update font size
            Font = obj.mibModel.preferences.System.Font;
            if obj.view.handles.continueBtn.FontSize ~= Font.FontSize ...
                    || ~strcmp(obj.view.handles.continueBtn.FontName, Font.FontName)
                utils.fontSizeUpdate(obj.view.gui, Font);
            end
            % position the dialog
            obj.view.gui = utils.moveWindowOutside(obj.view.gui, obj.mibModel.mibGUI, 'left');
            obj.updateWidgets();

            obj.listener{1} = addlistener(obj.mibModel, 'UpdateGuiWidgets', @(src, evnt) obj.ViewListner_Callback2(obj, src, evnt));
            obj.listener{2} = addlistener(obj.mibModel, 'NewDataset', @(src, evnt) obj.ViewListner_Callback2(obj, src, evnt));
            % show gui window
            obj.view.gui.Visible = 'on';
        end

        % ---------------------------------------------------------------
        function closeWindow(obj)
            % CLOSEWINDOW - Close the dialog, save settings, and release listeners.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.closeWindow()

            % Persist current settings for next open
            obj.mibModel.sessionSettings.ContNorm = obj.captureSessionSettings();

            if ~isempty(obj.view) && isvalid(obj.view.gui)
                delete(obj.view.gui);
            end
            for i = 1:numel(obj.listener); delete(obj.listener{i}); end
            notify(obj, 'CloseEvent');
        end

        % ---------------------------------------------------------------
        function returnBatchOpt(obj, BatchOptOut)
            % RETURNBATCHOPT - Forward ``BatchOpt`` to ``mibBatchController`` via ``SyncBatch``.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.returnBatchOpt()
            %      obj.returnBatchOpt(BatchOptOut)
            %
            % Input Arguments:
            %   - **BatchOptOut** *(optional)* - override struct; defaults to ``obj.BatchOpt``.
            if nargin < 2; BatchOptOut = obj.BatchOpt; end
            eventdata = core.ToggleEventData(BatchOptOut);
            notify(obj.mibModel, 'SyncBatch', eventdata);
        end

        % ---------------------------------------------------------------
        function updateBatchOptFromGUI(obj, hObject)
            % UPDATEBATCHOPTFROMGUI - Sync ``obj.BatchOpt`` from a single widget.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateBatchOptFromGUI(hObject)
            %
            % Input Arguments:
            %   - **hObject** - AppDesigner widget whose ``Tag`` matches a ``BatchOpt`` field.
            obj.BatchOpt = utils.updateBatchOptFromGUI_Shared(obj.BatchOpt, hObject);
        end

        % ---------------------------------------------------------------
        function updateWidgets(obj)
            % UPDATEWIDGETS - Refresh all GUI widgets from the current dataset state.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateWidgets()
            %
            % Rebuilds the ``ColChannel`` dropdown to match the active dataset,
            % then applies the current ``BatchOpt`` to all widgets and updates
            % context-sensitive enable states. Shows the BigData output panel
            % for a BigData dataset and removes it otherwise.

            id = obj.mibModel.getActiveId();
            obj.BatchOpt.id = id;
            dataset = obj.mibModel.I{id};
            [~, ~, depth] = dataset.getDatasetDimensions('image');

            % Rebuild ColChannel options for the active dataset
            possibleColChannels = arrayfun(@(x) sprintf('ColCh %d', x), 1:dataset.image.colors, 'UniformOutput', false);
            possibleColChannels = [{'All channels', 'Shown channels'}, possibleColChannels];
            obj.BatchOpt.ColChannel{2} = possibleColChannels;
            if ~ismember(obj.BatchOpt.ColChannel{1}, possibleColChannels)
                obj.BatchOpt.ColChannel{1} = 'All channels';
            end

            % every channel of the dataset needs per-channel values to show
            if obj.BatchOpt.PerChannelValues
                obj.padChannelValues(dataset.image.colors);
            end

            % Update reference slice to the current slice
            obj.BatchOpt.ReferenceSliceNo{1} = dataset.slices{3}(1);
            obj.BatchOpt.ReferenceSliceNo{2} = [1 depth];

            % Apply BatchOpt to all widgets
            utils.updateGUIFromBatchOpt_Shared(obj.view, obj.BatchOpt);

            % Reference container for Measure in the Mapping mode (not a BatchOpt
            % field: Measure does not run in batch). The previous choice is kept,
            % else the first container other than the active one is offered.
            referenceDropdown = obj.view.handles.ReferenceImage;
            containerItems = arrayfun(@(containerId) sprintf('Container %d', containerId), ...
                1:numel(obj.mibModel.I), 'UniformOutput', false);
            previousReference = referenceDropdown.Value;
            referenceDropdown.Items = containerItems;
            if ismember(previousReference, containerItems)
                referenceDropdown.Value = previousReference;
            else
                otherContainer = find((1:numel(containerItems)) ~= id, 1);
                if isempty(otherContainer); otherContainer = 1; end
                referenceDropdown.Value = containerItems{otherContainer};
            end

            % Update context-sensitive enable states
            obj.updateContextualWidgets();
            obj.bigDataOptions.updateWidgets();
        end

        % ---------------------------------------------------------------
        function updateContextualWidgets(obj)
            % UPDATECONTEXTUALWIDGETS - Enable or disable context-sensitive widgets.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateContextualWidgets()
            %
            % Enables ``Mean`` / ``Std`` only in Manual mode and ``Gain`` /
            % ``Offset`` only in Mapping mode; ``PerChannelValues`` and
            % ``measureBtn`` in both. ``ReferenceSliceNo`` is enabled only in
            % BasedOnSlice mode; in Mapping mode it is hidden and
            % ``ReferenceImage`` (the container Measure takes the reference
            % region from) is shown in its place, with ``ReferenceLabel``
            % reading "Reference image" instead of "Reference slice".
            % ``Target`` is disabled in Mapping mode (the mapping is applied to
            % every slice and time point); ``MaskLayer`` is enabled for the
            % Masked area / Background targets and in Mapping mode (the regions
            % Measure compares); ``TimeSeriesNormalization`` only for Time
            % series.
            %
            % Also sets the values of the ``Mean`` / ``Std`` / ``Gain`` /
            % ``Offset`` spinners: with ``PerChannelValues`` and a single
            % channel picked in ``ColChannel`` they show that channel's entry of
            % the per-channel fields; with ``PerChannelValues`` and "All
            % channels" or "Shown channels" they are disabled (a spinner cannot
            % show "several values") and show the common values; otherwise they
            % show the common values. A per-channel value the spinner cannot
            % take (not a number, or outside its limits, e.g. typed in the
            % batch panel) is not shown; :meth:`continueBtn_Callback` reports it.

            if isempty(obj.view) || ~isvalid(obj.view.gui); return; end
            h = obj.view.handles;

            isManual      = strcmp(obj.BatchOpt.Mode{1}, 'Manual');
            isBasedOnSlice = strcmp(obj.BatchOpt.Mode{1}, 'BasedOnSlice');
            isMapping     = strcmp(obj.BatchOpt.Mode{1}, 'Mapping');
            isMasked      = ismember(obj.BatchOpt.Target{1}, {'Masked area', 'Background'});
            isTimeSeries  = strcmp(obj.BatchOpt.Target{1}, 'Time series');
            colorCh       = obj.editedChannel();
            singleValueShown = ~obj.BatchOpt.PerChannelValues || ~isempty(colorCh);

            spinnerNames = {'Mean', 'Std', 'Gain', 'Offset'};
            spinnerModes = [isManual, isManual, isMapping, isMapping];
            for spinnerIndex = 1:numel(spinnerNames)
                spinner = h.(spinnerNames{spinnerIndex});
                value = double(obj.BatchOpt.(spinnerNames{spinnerIndex}){1});
                if ~isempty(colorCh)
                    channelValue = obj.channelSetting(spinnerNames{spinnerIndex}, colorCh);
                    if channelValue >= spinner.Limits(1) && channelValue <= spinner.Limits(2)
                        value = channelValue;
                    end
                end
                spinner.Value = value;
                spinner.Enable = matlab.lang.OnOffSwitchState(spinnerModes(spinnerIndex) && singleValueShown);
            end

            h.PerChannelValues.Enable = matlab.lang.OnOffSwitchState(isManual || isMapping);
            h.measureBtn.Enable = matlab.lang.OnOffSwitchState(isManual || isMapping);
            h.ReferenceSliceNo.Enable = matlab.lang.OnOffSwitchState(isBasedOnSlice);
            h.ReferenceSliceNo.Visible = matlab.lang.OnOffSwitchState(~isMapping);
            h.ReferenceImage.Visible = matlab.lang.OnOffSwitchState(isMapping);
            if isMapping
                h.ReferenceLabel.Text = 'Reference image';
            else
                h.ReferenceLabel.Text = 'Reference slice';
            end
            h.Target.Enable = matlab.lang.OnOffSwitchState(~isMapping);
            h.MaskLayer.Enable = matlab.lang.OnOffSwitchState(isMasked || isMapping);
            h.TimeSeriesNormalization.Enable = matlab.lang.OnOffSwitchState(isTimeSeries && ~isMapping);
        end

        % ---------------------------------------------------------------
        function addCallbacks(obj)
            % ADDCALLBACKS - Wire every widget to the central :meth:`gui_Callbacks` dispatcher.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.addCallbacks()
            %
            % Sets ``CloseRequestFcn`` on the figure, then assigns the
            % ``gui_Callbacks`` anonymous handle to every tagged widget listed
            % in the view contract.  Widgets not yet present in the ``.mlapp``
            % are silently skipped.

            obj.view.gui.CloseRequestFcn = @(~,~) obj.closeWindow();
            h  = obj.view.handles;
            cb = @(src, evt) obj.gui_Callbacks(src, evt);

            buttonTags = {'continueBtn', 'closeBtn', 'helpBtn', 'measureBtn'};
            for k = 1:numel(buttonTags)
                if isfield(h, buttonTags{k})
                    h.(buttonTags{k}).ButtonPushedFcn = cb;
                end
            end

            valueTags = {'Target', 'Mode', 'Mean', 'Std', 'Gain', 'Offset', 'PerChannelValues', 'ReferenceSliceNo', ...
                'ColChannel', 'Exculude', 'MaskLayer', 'TimeSeriesNormalization', ...
                'showWaitbar'};
            for k = 1:numel(valueTags)
                if isfield(h, valueTags{k})
                    h.(valueTags{k}).ValueChangedFcn = cb;
                end
            end
        end
    end

    methods (Access = private)
        % ---------------------------------------------------------------
        function settings = defaultSessionSettings(~)
            % DEFAULTSESSIONSETTINGS - Return the factory-default ContNorm settings struct.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      settings = obj.defaultSessionSettings()
            %
            % Output Arguments:
            %   - **settings** - struct stored in ``mibModel.sessionSettings.ContNorm``.
            settings.Target                  = 'Z stack';
            settings.Mode                    = 'Automatic';
            settings.Mean                    = 30000;
            settings.Std                     = 3000;
            settings.PerChannelValues        = false;
            settings.ChannelMean             = '';
            settings.ChannelStd              = '';
            settings.Gain                    = 1;
            settings.Offset                  = 0;
            settings.ChannelGain             = '';
            settings.ChannelOffset           = '';
            settings.ColChannel              = 'All channels';
            settings.Exculude                = 'Whole range';
            settings.MaskLayer               = 'selection';
            settings.ReferenceSliceNo        = 1;
            settings.TimeSeriesNormalization = 'Based on current 2D slice';
            settings.showWaitbar             = true;
        end

        % ---------------------------------------------------------------
        function settings = captureSessionSettings(obj)
            % CAPTURESESSIONSETTINGS - Snapshot current ``BatchOpt`` into a session settings struct.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      settings = obj.captureSessionSettings()
            %
            % Output Arguments:
            %   - **settings** - struct ready to be written to ``mibModel.sessionSettings.ContNorm``.
            settings.Target                  = obj.BatchOpt.Target{1};
            settings.Mode                    = obj.BatchOpt.Mode{1};
            settings.Mean                    = obj.BatchOpt.Mean{1};
            settings.Std                     = obj.BatchOpt.Std{1};
            settings.PerChannelValues        = obj.BatchOpt.PerChannelValues;
            settings.ChannelMean             = obj.BatchOpt.ChannelMean;
            settings.ChannelStd              = obj.BatchOpt.ChannelStd;
            settings.Gain                    = obj.BatchOpt.Gain{1};
            settings.Offset                  = obj.BatchOpt.Offset{1};
            settings.ChannelGain             = obj.BatchOpt.ChannelGain;
            settings.ChannelOffset           = obj.BatchOpt.ChannelOffset;
            settings.ColChannel              = obj.BatchOpt.ColChannel{1};
            settings.Exculude                = obj.BatchOpt.Exculude{1};
            settings.MaskLayer               = obj.BatchOpt.MaskLayer{1};
            settings.ReferenceSliceNo        = obj.BatchOpt.ReferenceSliceNo{1};
            settings.TimeSeriesNormalization = obj.BatchOpt.TimeSeriesNormalization{1};
            settings.showWaitbar             = obj.BatchOpt.showWaitbar;
        end
    end
end
