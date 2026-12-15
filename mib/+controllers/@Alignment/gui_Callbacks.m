function gui_Callbacks(obj, source, event)
% GUI_CALLBACKS - Dispatcher for every Alignment widget callback.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.gui_Callbacks(source, event)
%
% Routes by ``source.Tag`` to the appropriate action method. Widgets that
% only need to keep ``BatchOpt`` in sync fall through the ``otherwise``
% branch.
%
% Input Arguments:
%   - **obj** - :class:`controllers.Alignment` instance.
%   - **source** - widget handle that fired the event.
%   - **event** - event data; for ``Algorithm`` its ``PreviousValue`` is put
%     back when the divider item (``obj.algorithmSeparator``) is picked.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.Alignment.gui_Callbacks/%s: triggered\n', source.Tag);
end
switch source.Tag
    case 'continueBtn'
        obj.continueBtn_Callback();
    case 'closeBtn'
        if isempty(obj.manual)
            obj.closeWindow();
        elseif manualConfirmDiscard(obj)    % during a Manual session the button reads Cancel
            obj.manualStop();
        end
    case 'helpBtn'
        helpFilPath = fullfile(fileparts(obj.mibModel.mibPath), 'docs', 'html', 'user-interface', 'ribbon', 'dataset', 'dataset-alignment.html');
        utils.openHelpPage(helpFilPath, 'http://mib.helsinki.fi/help/main3/user-interface/ribbon/dataset/dataset-alignment.html');

    case 'Algorithm'
        if strcmp(source.Value, obj.algorithmSeparator)     % the divider of the list is not an algorithm
            source.Value = event.PreviousValue;
            return;
        end
        obj.algorithm_Callback();
        obj.updateBatchOptFromGUI(source);
    case 'BackgroundColor'
        if strcmp(source.Value, 'Custom')
            obj.view.handles.CustomColorValue.Enable = true;
        else
            obj.view.handles.CustomColorValue.Enable = false;
        end
        obj.updateBatchOptFromGUI(source);

    case 'CorrelateWith'
        if strcmp(source.Value, 'Relative to')
            obj.view.handles.CorrelateStep.Enable = true;
        else
            obj.view.handles.CorrelateStep.Enable = false;
        end
        obj.updateBatchOptFromGUI(source);

    case {'minX','minY','maxX','maxY'}
        obj.subwindowEdit_Callback(source);
        obj.updateBatchOptFromGUI(source);

    case 'getSearchWindow'
        obj.getSearchWindow_Callback();

    case 'loadShiftsCheck'
        obj.loadShiftsCheck_Callback();
        obj.updateBatchOptFromGUI(source);

    case 'previewFeaturesBtn'
        if manualIsAlgorithm(obj.BatchOpt.Algorithm{1})
            obj.manualSettingsDlg();    % the button is the settings button of the Manual mode
        else
            obj.previewFeaturesBtn_Callback();
        end

    case 'TransformationType'
        obj.updateBatchOptFromGUI(source);
        if ~isempty(obj.manual); obj.manualRender(false); end   % new instructions of a running session

    case 'Subarea'
        if strcmp(source.Value, 'Manually specified')
            obj.view.handles.minX.Enable = true;
            obj.view.handles.maxX.Enable = true;
            obj.view.handles.minY.Enable = true;
            obj.view.handles.maxY.Enable = true;
            obj.view.handles.getSearchWindow.Enable = true;
        else
            obj.view.handles.minX.Enable = false;
            obj.view.handles.maxX.Enable = false;
            obj.view.handles.minY.Enable = false;
            obj.view.handles.maxY.Enable = false;
            obj.view.handles.getSearchWindow.Enable = false;
        end
        obj.updateBatchOptFromGUI(source);
    case 'SaveShiftsToFile'
        if source.Value
            startingPath = obj.view.handles.saveShiftsXYpath.Value;
            [FileName, PathName] = uiputfile({'*.coefXY', '*.coefXY (Matlab format)'; '*.*', 'All Files'}, 'Select file...', startingPath);
            if FileName == 0; source.Value = false; return; end
            obj.view.handles.saveShiftsXYpath.Value = fullfile(PathName, FileName);
            obj.view.handles.saveShiftsXYpath.Tooltip = fullfile(PathName, FileName);
            obj.view.handles.saveShiftsXYpath.Enable = 'on';
        else
            obj.view.handles.saveShiftsXYpath.Enable = 'off';
        end
        obj.updateBatchOptFromGUI(source);

    case 'HDD_BioformatsReader'
        if isfield(obj.view.handles, 'HDD_BioformatsIndex')
            obj.view.handles.HDD_BioformatsIndex.Enable = ...
                matlab.lang.OnOffSwitchState(source.Value);
        end
        obj.updateBatchOptFromGUI(source);
    case 'HDD_Mode'
        if source.Value
            obj.view.handles.HDD_Panel.Enable = true;
        else
            obj.view.handles.HDD_Panel.Enable = false;
        end
        obj.updateBatchOptFromGUI(source);
    case 'HDD_SelectDirBtn'
        startingPath = obj.view.handles.HDD_InputDir.Value;
        newDir = uigetdir(startingPath, 'Select directory with images');
        if isequal(newDir, 0); return; end
        obj.view.handles.HDD_InputDir.Value = newDir;
        obj.updateBatchOptFromGUI(obj.view.handles.HDD_InputDir);

    case 'BigData_SelectOutputBtn'
        startingPath = obj.BatchOpt.BigData_OutputPath;
        [outputFilename, outputFolder] = uiputfile({'*.zarr3', 'OME-Zarr v3 (*.zarr3)'}, ...
            'Select the output aligned store...', startingPath);
        if isequal(outputFilename, 0); return; end
        obj.BatchOpt.BigData_OutputPath = fullfile(outputFolder, outputFilename);
        if isfield(obj.view.handles, 'BigData_OutputPath')
            obj.view.handles.BigData_OutputPath.Value = obj.BatchOpt.BigData_OutputPath;
            obj.view.handles.BigData_OutputPath.Tooltip = obj.BatchOpt.BigData_OutputPath;
        end

    otherwise
        obj.updateBatchOptFromGUI(source);
end

end
