function classesFromLayer(obj)
% CLASSESFROMLAYER - Give a class to every object under the Selection or the Mask.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.classesFromLayer()
%
% One dialog asks for the layer (Selection or Mask; Selection only when the
% dataset has the selection layer, ``enableSelection``) and the class name
% (default: the class selected in the classes table). The layer chosen last
% is offered first next time (``lastLayer``). Each object that has at least
% one voxel inside the layer, on any slice and in any time point, gets the
% class (``core.ObjectClasses.assignIndices``, which writes consecutive
% indices as one range). An empty name removes the class of these objects.
% Meant for models whose indices carry no meaning (after a watershed,
% DeepMIB or "Objects to a new model"): select or paint the objects of one
% kind, then run this. The layer itself is left as it is.
%
% Standard datasets read each time point whole. BigData models are scanned
% tile by tile from the store (``core.MibBigDataLabels.indicesUnderLayer``,
% which also says what happens where the model and the layer were drawn at
% different zoom levels); the layer counts as present when any tile of it
% was written. Virtual datasets are refused. The scan is cancelable; a
% cancelled scan changes nothing.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ObjectClassesEditor.classesFromLayer: triggered\n');
end
[dataset, problem] = obj.activeDataset();
if ~isempty(problem); return; end
isBigData = dataset.datasetType(1) == 'B';
if isBigData
    if ~isa(dataset.labels, 'core.MibBigDataLabels') || isempty(dataset.labels.matLevel)
        uialert(obj.view.gui, 'Classes from a layer are not available for this BigData model', 'Classes from a layer');
        return;
    end
elseif ~strcmp(dataset.datasetType, 'Standard')
    uialert(obj.view.gui, 'Classes from a layer are not available for Virtual datasets', 'Classes from a layer');
    return;
end

layerNames = {'Selection', 'Mask'};
if dataset.enableSelection == 0; layerNames = {'Mask'}; end
defaultLayer = find(strcmp(layerNames, obj.lastLayer), 1);
if isempty(defaultLayer); defaultLayer = 1; end
defaultClass = '';
selectedCell = obj.view.handles.classesTable.Selection;
if ~isempty(selectedCell) && selectedCell(1, 1) <= numel(obj.shownClasses)
    defaultClass = obj.shownClasses{selectedCell(1, 1)};
end
answer = utils.dlgs.inputUniversalDlg(obj.view.gui, ...
    'Every object with at least one voxel in the layer, on any slice, gets this class', ...
    {'Objects under:'; 'Object class (empty = no class):'}, {[layerNames, {defaultLayer}]; defaultClass}, ...
    'Classes from a layer', struct('WindowWidth', 400, 'HeaderLines', 2, 'Focus', 2));
if isempty(answer); return; end
layerName = answer{1};
className = strtrim(answer{2});
obj.lastLayer = layerName;

if isBigData
    layerGroup = 2 + strcmp(layerName, 'Selection');      % matLevel planes: labels, mask, selection
    layerPresent = any(dataset.labels.matLevel(:, :, :, layerGroup) > 0, 'all');
elseif strcmp(layerName, 'Mask')
    layerPresent = dataset.maskExist;
else
    layerPresent = true;        % the selection always exists; an empty one finds no objects below
end
if ~layerPresent
    uialert(obj.view.gui, sprintf('There is no %s. Paint or select the objects into it first', layerName), ...
        'Classes from a layer');
    return;
end

id = obj.mibModel.getActiveId();
getDataOptions = struct('id', id, 'blockModeSwitch', 0);
progressDialog = uiprogressdlg(obj.view.gui, 'Title', 'Classes from a layer', ...
    'Message', sprintf('Finding the objects under the %s', layerName), 'Cancelable', 'on');
if isBigData
    % streamed tile by tile from the store; nothing is read into memory whole
    [indices, cancelled] = dataset.labels.indicesUnderLayer(lower(layerName), ...
        @(fraction) reportProgress(progressDialog, fraction));
    if cancelled
        delete(progressDialog);
        uialert(obj.view.gui, 'Cancelled: no classes were changed', 'Classes from a layer', 'Icon', 'info');
        return;
    end
else
    nTimePoints = dataset.image.time;
    indices = cell(nTimePoints, 1);
    for timePoint = 1:nTimePoints
        if progressDialog.CancelRequested
            delete(progressDialog);
            uialert(obj.view.gui, 'Cancelled: no classes were changed', 'Classes from a layer', 'Icon', 'info');
            return;
        end
        labels = obj.mibModel.getData3D('labels', timePoint, 3, NaN, getDataOptions);   % XY, all materials
        layer = obj.mibModel.getData3D(lower(layerName), timePoint, 3, NaN, getDataOptions);
        underLayer = labels{1}(layer{1} > 0);
        indices{timePoint} = unique(underLayer(underLayer > 0));
        progressDialog.Value = timePoint / nTimePoints;
    end
    indices = unique(double(cat(1, indices{:})));
end
delete(progressDialog);
if isempty(indices)
    uialert(obj.view.gui, sprintf('No objects are under the %s', layerName), 'Classes from a layer', 'Icon', 'info');
    return;
end

newClasses = dataset.labels.objectClasses.assignIndices(indices, className);
if obj.applyClasses(newClasses)
    if isempty(className)
        fprintf('MIB: the class was removed from %d objects under the %s\n', numel(indices), layerName);
    else
        fprintf('MIB: %d objects under the %s got the class "%s"\n', numel(indices), layerName, className);
    end
end
end

function cancel = reportProgress(progressDialog, fraction)
% progress callback of core.MibBigDataLabels.indicesUnderLayer
progressDialog.Value = fraction;
cancel = progressDialog.CancelRequested;
end
