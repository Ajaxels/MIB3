function net = convertToTrainNet(obj, networkFilename, net)
% CONVERTTOTRAINNET - offer to convert a DeepLab v3+ network of an earlier MIB version to the new format.
%
% Syntax:
%   .. code-block:: matlab
%
%       net = obj.convertToTrainNet(networkFilename, net)
%
% Until December 2026 DeepLab v3+ and Z2C + DLv3 were trained with ``trainNetwork`` and saved as a
% ``DAGNetwork``, or as a ``LayerGraph`` after transfer learning. Now they are trained with ``trainnet`` and
% saved as a ``dlnetwork``. The old networks still work, so the conversion is the choice of the user.
%
% The conversion removes the output layer, because ``trainnet`` gets the loss as a function; the weights and
% the predictions do not change. The new network replaces ``net`` in the file, the other variables are kept.
% The original file is renamed to ``<networkFilename>.old``; the new one is completely written under a
% temporary name before that, so an interrupted write does not damage the original. When the file can not be
% written, for example in a read-only directory, an error is shown and the converted network is still returned.
%
% Networks are recognized by the 2D convolutional layer "scorer" and not by the name of the architecture, which
% was different in earlier versions and is missing in the checkpoints. "3DC + DLv3 Resnet18" has no such
% layer; new networks of that architecture are still trained with ``trainNetwork``.
%
% The answer "Keep the old format" is remembered in ``obj.keepOldNetworks``, so that prediction and training
% do not ask again. It is forgotten when the network is opened or its config is loaded again
% (selectNetwork, loadConfig), or when the DeepMIB window is closed.
%
% Input Arguments:
%   - **networkFilename** - full path to the file (``*.mibDeep`` or a checkpoint ``*.mat``) that ``net`` was loaded from
%   - **net** - the loaded network
%
% Output Arguments:
%   - **net** - ``dlnetwork`` after the conversion; the input network when it is not an old DeepLab v3+ network or the
%     user decided to keep it; ``[]`` when the user pressed Cancel, the caller should then stop without changing anything
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.MibDeep.convertToTrainNet: triggered\n');
end

if ~isa(net, 'DAGNetwork') && ~isa(net, 'nnet.cnn.LayerGraph'); return; end
scorerLayer = net.Layers(strcmp({net.Layers.Name}, 'scorer'));
if isempty(scorerLayer) || ~isa(scorerLayer, 'nnet.cnn.layer.Convolution2DLayer'); return; end
if ismember(networkFilename, obj.keepOldNetworks); return; end

[~, filename, extension] = fileparts(networkFilename);
dlgOpt.WindowWidth = 560;
dlgOpt.WindowHeight = 290;
selection = utils.dlgs.inputQuestDlg(obj.view.gui, ...
    sprintf(['This DeepLab v3+ network was made with an earlier version of MIB:\n%s\n\n' ...
    'Would you like to convert it to the new format?\n\n' ...
    'Convert: the predictions stay the same, and further training uses the new training engine. ' ...
    'The original file is kept as %s\n\n' ...
    'Keep the old format: the network can still be used for prediction and further training, as before'], ...
    [filename extension], [filename extension '.old']), ...
    'Old network format', 'Convert', 'Keep the old format', 'Cancel', 'Convert', dlgOpt);
switch selection
    case 'Keep the old format'
        obj.keepOldNetworks = [obj.keepOldNetworks, {networkFilename}];
        return;
    case 'Cancel'
        net = [];
        return;
end

if isa(net, 'DAGNetwork'); net = layerGraph(net); end
net = dlnetwork(removeLayers(net, net.OutputNames));

temporaryFilename = [networkFilename '.tmp'];
try
    networkStruct = load(networkFilename, '-mat');
    networkStruct.net = net;
    save(temporaryFilename, '-struct', 'networkStruct', '-mat', '-v7.3');
    movefile(networkFilename, [networkFilename '.old'], 'f');
    movefile(temporaryFilename, networkFilename, 'f');
    fprintf('The network was converted to the new format:\n%s\n', networkFilename);
catch err
    if isfile(temporaryFilename); delete(temporaryFilename); end
    if ~isfile(networkFilename) && isfile([networkFilename '.old']); movefile([networkFilename '.old'], networkFilename); end
    utils.dlgs.showErrorDialog(obj.view.gui, err, 'Network was not saved', ...
        'The converted network is used now, but the file could not be updated');
end
end
