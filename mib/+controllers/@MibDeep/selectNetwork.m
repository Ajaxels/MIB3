function net = selectNetwork(obj, networkName, offerConversion)
% SELECTNETWORK - select a filename for a new network in the Train mode, or.
%
% Syntax:
%   .. code-block:: matlab
%
%       net = obj.selectNetwork(networkName, offerConversion)
%
% select a network to use for the Predict mode
%
% Input Arguments:
%   - **networkName** - optional parameter with the network full filename
%   - **offerConversion** - optional logical, offer to convert an old DeepLab v3+ network when it is loaded,
%     see :func:`convertToTrainNet`, default ``true``
%
% Output Arguments:
%   - **net** - trained network, ``[]`` when cancelled
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.MibDeep.selectNetwork: triggered\n');
end

    if nargin < 3; offerConversion = true; end
    if nargin < 2; networkName = '';  end
    net = [];

    switch obj.BatchOpt.Mode{1}
        case 'Predict'
            if isempty(networkName)
                [file, path] = utils.dlgs.mibUiGetFile({'*.mibDeep;', 'Deep MIB network files (*.mibDeep)';
                    '*.mat', 'Mat files (*.mat)'}, 'Open network file', ...
                    obj.BatchOpt.NetworkFilename);
                if isequal(file , 0); return; end
                networkName = fullfile(path, file{1});
            end
            if exist(networkName, 'file') ~= 2
                mgsOpt.MsgBoxOnly = true;
                header = sprintf('The provided file does not exist!\n\n%s', networkName);
                utils.dlgs.inputUniversalDlg(obj.view.gui, header, {}, {}, 'Wrong network name', mgsOpt);
                
                obj.view.Figure.NetworkFilename.Value = obj.BatchOpt.NetworkFilename;
                % the two following commands are fix of sending the DeepMIB
                % window behind main MIB window
                drawnow;
                figure(obj.view.gui);
                return;
            end

            obj.wb = uiprogressdlg(obj.view.gui, 'Message', sprintf('Loading the network\nPlease wait...'), 'Title', 'Load network');

            res = load(networkName, '-mat');     % loading 'net', 'TrainingOptions', 'classNames' variables
            net = res.net;   % generate output network
            if offerConversion
                obj.keepOldNetworks(strcmp(obj.keepOldNetworks, networkName)) = [];    % ask again at every opening
                net = obj.convertToTrainNet(networkName, net);
            end
            if isempty(net)     % cancelled, keep the current network and settings
                delete(obj.wb);
                obj.view.Figure.NetworkFilename.Value = obj.BatchOpt.NetworkFilename;
                return;
            end

            % update waitbar
            obj.wb.Value = 0.5;

            % add/update BatchOpt with the provided fields in BatchOptIn
            % combine fields from input and default structures
            res.BatchOpt = rmfield(res.BatchOpt, ...
                {'NetworkFilename', 'Mode', 'OriginalTrainingImagesDir', 'OriginalPredictionImagesDir', ...
                'ResultingImagesDir', 'PreprocessingMode', 'CompressProcessedImages', 'showWaitbar', ...
                'mibBatchSectionName', 'mibBatchActionName', 'mibBatchTooltip'});

            % update res.BatchOpt to be compatible with DeepMIB v2.83
            res = obj.correctBatchOpt(res);
            % select the workflow, the architecture and the encoder of the network first, as in loadConfig: otherwise
            % updateWidgets fills the lists for the new workflow, and their first items replace the loaded values
            if ~strcmp(obj.BatchOpt.Workflow{1}, res.BatchOpt.Workflow{1})
                obj.view.handles.Workflow.Value = res.BatchOpt.Workflow{1};
                obj.selectWorkflow();
            end
            if ~strcmp(obj.BatchOpt.Architecture{1}, res.BatchOpt.Architecture{1}) && ...
                    ismember(res.BatchOpt.Architecture{1}, obj.view.handles.Architecture.Items)     % not in the list: no longer available
                obj.view.handles.Architecture.Value = res.BatchOpt.Architecture{1};
                obj.selectArchitecture();
            end
            obj.BatchOpt = utils.updateBatchOptCombineFields_Shared(obj.BatchOpt, res.BatchOpt);
            if ~strcmp(obj.view.handles.T_EncoderNetwork.Value, obj.BatchOpt.T_EncoderNetwork{1}) && ...
                    ismember(obj.BatchOpt.T_EncoderNetwork{1}, obj.view.handles.T_EncoderNetwork.Items)
                obj.view.handles.T_EncoderNetwork.Value = obj.BatchOpt.T_EncoderNetwork{1};
                event.Source = obj.view.handles.T_EncoderNetwork;
                obj.updateBatchOptFromGUI(event);   % remembers the encoder for this architecture
            end
            if isfield(res, 'ImageDownsamplingOpt') && isstruct(res.ImageDownsamplingOpt)   % belongs to P_ImageDownsampling, restored above
                obj.ImageDownsamplingOpt = utils.concatenateStructures(obj.ImageDownsamplingOpt, res.ImageDownsamplingOpt);
            end
            % the merge copies only element {1} of an already existing cell field, so the
            % list in T_StartingWeights{2} never arrives from the file and still describes
            % the previously selected network design; rebuild it for the restored one
            obj.updateStartingWeightsList();
            obj.updateEncoderDepthLimits();

            try
                if isfield(res.AugOpt2DStruct, 'ImageBlur') == 0
                    importFields = fieldnames(res.AugOpt2DStruct);
                    for fieldId = 1:length(importFields)
                        obj.AugOpt2D.(importFields{fieldId}) = res.AugOpt2DStruct.(importFields{fieldId});
                    end
                    mgsOpt.MsgBoxOnly = true;
                    header = sprintf('You are loading an old config file with a smaller number of augmentation options.\nThe loaded settings were merged with the current ones!');
                    utils.dlgs.inputUniversalDlg(obj.view.gui, header, {}, {}, 'Merge augmentation settings', mgsOpt);
                else
                    obj.AugOpt2D = utils.concatenateStructures(obj.AugOpt2D, res.AugOpt2DStruct);
                end
                obj.TrainingOpt = utils.concatenateStructures(obj.TrainingOpt, res.TrainingOptStruct);
                if strcmp(obj.TrainingOpt.Plots, 'training-progress-Matlab'); obj.TrainingOpt.Plots = 'training-progress'; end
                obj.InputLayerOpt = utils.concatenateStructures(obj.InputLayerOpt, res.InputLayerOpt);
                obj.AugOpt3D = utils.concatenateStructures(obj.AugOpt3D, res.AugOpt3DStruct);

                if ~isfield(obj.TrainingOpt, 'GradientDecayFactor')     % add new fields in MIB 2.71
                    obj.TrainingOpt.GradientDecayFactor = 0.9;
                    obj.TrainingOpt.SquaredGradientDecayFactor = 0.9;
                    obj.TrainingOpt.ValidationPatience = Inf;
                end
            catch err
                % when the training was stopped before finish,
                % those structures are not stored
            end

            obj.updateWidgets();

            obj.wb.Value = 1;
            delete(obj.wb);
        case {'Train', 'Preprocess'}
            if isempty(networkName)
                [file, path] = uiputfile({'*.mibDeep', 'mibDeep files (*.mibDeep)';
                    '*.mat', 'Mat files (*.mat)'}, 'Select network file', ...
                    obj.BatchOpt.NetworkFilename);
                if file == 0; return; end
                networkName = fullfile(path, file);
            else
                if exist(networkName, 'file') == 2
                    choice = questdlg(sprintf('!!! Warning !!!\n\nThe provided file already exist!\n\n%s\n\nWould you like to overwrite it for new training?', networkName), 'File exists!', 'Overwrite', 'Cancel', 'Cancel');
                    if strcmp(choice, 'Cancel')
                        obj.view.Figure.NetworkFilename.Value = obj.BatchOpt.NetworkFilename;
                        return;
                    end
                end
            end
    end
    obj.BatchOpt.NetworkFilename = networkName;
    obj.view.Figure.NetworkFilename.Value = obj.BatchOpt.NetworkFilename;
    % the two following commands are fix of sending the DeepMIB
    % window behind main MIB window
    drawnow;
    figure(obj.view.gui);
end

