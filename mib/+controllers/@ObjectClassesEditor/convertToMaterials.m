function convertToMaterials(obj)
% CONVERTTOMATERIALS - Make a 255-material model with one material per object class.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.convertToMaterials()
%
% Every voxel of an object gets the material of the object's class: material
% ``k`` is class ``k`` of the converted classes, named after it and coloured
% with the class colour. Objects without a class become Exterior. One dialog
% asks two things:
%
%   - **Classes** - *Selected: ...* (offered first when some, not all, classes
%     are selected in the classes table) or *All N classes*. Objects of the
%     classes left out become Exterior (``core.ObjectClasses.subset``, which
%     also keeps an object of a left-out class nested in a range of a kept
%     one out of that class).
%   - **Put the result into** - this buffer (the model is converted in place,
%     with a ``'modelLayers'`` undo entry: Ctrl+Z restores the instance model
%     and its classes), or another buffer of the current set: the dataset is
%     copied there (image and model, through
%     ``MibActiveDataset.buffers_ContextMenu('duplicate')``) and the copy is
%     converted; the instance model stays as it is. The first empty buffer is
%     the default; a buffer holding a dataset is marked "overwrite" and
%     confirmed separately.
%
% Buffers are numbered within the current set, as on the buffer buttons.
%
% The mask and selection are kept (``core.MibDataset.convertModel`` moves them
% out of the packed bits of a 16383 model). At most 255 classes. The class map
% is computed before anything is changed: a 65535 or 16383 model through a
% lookup table over all possible indices, a 4294967295 model through the
% unique indices present.
%
% **BigData**: at most 63 classes, since a BigData store has no 255 type. The
% model is copied into a new 63-material store by
% ``models.MibModel.convertModel(63, ..., struct('objectClasses', ...))``, which
% maps index to class strip by strip, asks for the store path, and switches the
% dataset to the new store; the instance store stays on disk unchanged
% (loading it again is the way back, there is no undo and no other buffer).
% The dialog then asks only for the classes, and only when some are selected.
% Virtual datasets are refused.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ObjectClassesEditor.convertToMaterials: triggered\n');
end
[dataset, problem] = obj.activeDataset();
if ~isempty(problem); return; end
allClasses = dataset.labels.objectClasses;
isBigData = dataset.datasetType(1) == 'B';
if ~strcmp(dataset.datasetType, 'Standard') && ~isBigData
    uialert(obj.view.gui, 'Conversion to materials is not available for Virtual datasets', 'To materials');
    return;
end
if ~allClasses.hasClasses()
    uialert(obj.view.gui, 'There are no object classes to convert', 'To materials', 'Icon', 'info');
    return;
end

% the classes selected in the classes table are offered first
selectedNames = {};
selectedCells = obj.view.handles.classesTable.Selection;
if ~isempty(selectedCells)
    selectedRows = unique(selectedCells(:, 1));
    selectedNames = obj.shownClasses(selectedRows(selectedRows <= numel(obj.shownClasses)));
end
classChoices = {sprintf('All %d classes', numel(allClasses.names))};
offerSelected = ~isempty(selectedNames) && numel(selectedNames) < numel(allClasses.names);
if offerSelected
    if numel(selectedNames) <= 3
        classChoices = [{sprintf('Selected: %s', strjoin(selectedNames, ', '))}, classChoices];
    else
        classChoices = [{sprintf('Selected: %d classes', numel(selectedNames))}, classChoices];
    end
end
dialogHeader = sprintf('Each class becomes one material, named and colored after it;\nobjects without a class become Exterior');

sourceId = obj.mibModel.getActiveId();
if isBigData
    % into a new 63-material store, asked by models.MibModel.convertModel
    useSelected = false;
    if offerSelected
        [answer, selectedIndices] = utils.dlgs.inputUniversalDlg(obj.view.gui, dialogHeader, ...
            {'Classes:'}, {[classChoices, {1}]}, 'To materials', struct('WindowWidth', 440));
        if isempty(answer); return; end
        useSelected = selectedIndices(1) == 1;
    end
else
    % where the result goes: this buffer, or another buffer of the current set
    datasetsInSet = obj.mibModel.Sets.datasetsInSet;
    firstInSet = (obj.mibModel.Sets.selectedSet - 1) * datasetsInSet;
    otherIds = firstInSet + (1:datasetsInSet);
    otherIds(otherIds == sourceId) = [];
    destinationIds = [sourceId, otherIds];
    destinationTexts = cell(1, numel(destinationIds));
    destinationTexts{1} = sprintf('Buffer %d: this model (Ctrl+Z undoes it)', sourceId - firstInSet);
    isEmptyBuffer = false(1, numel(destinationIds));
    for destinationId = 2:numel(destinationIds)
        candidate = obj.mibModel.I{destinationIds(destinationId)};
        localNumber = destinationIds(destinationId) - firstInSet;
        if ~isa(candidate, 'core.MibDataset') || ~isa(candidate.image, 'core.MibImage') || ...
                strcmp(candidate.image.filename, 'none.tif')
            isEmptyBuffer(destinationId) = true;
            destinationTexts{destinationId} = sprintf('Buffer %d: empty, a copy of this dataset', localNumber);
        else
            [~, bufferName, bufferExtension] = fileparts(candidate.image.filename);
            destinationTexts{destinationId} = sprintf('Buffer %d: overwrite %s%s', localNumber, bufferName, bufferExtension);
        end
    end
    defaultDestination = find(isEmptyBuffer, 1);
    if isempty(defaultDestination); defaultDestination = 1; end

    prompts = {'Classes:'; 'Put the result into:'};
    defAns = {[classChoices, {1}]; [destinationTexts, {defaultDestination}]};
    [answer, selectedIndices] = utils.dlgs.inputUniversalDlg(obj.view.gui, dialogHeader, ...
        prompts, defAns, 'To materials', struct('WindowWidth', 440));
    if isempty(answer); return; end
    useSelected = offerSelected && selectedIndices(1) == 1;
    targetId = destinationIds(selectedIndices(2));
    if targetId ~= sourceId && ~isEmptyBuffer(selectedIndices(2))
        confirmation = uiconfirm(obj.view.gui, sprintf('%s.\nThe dataset in this buffer is closed without saving. Continue?', ...
            destinationTexts{selectedIndices(2)}), 'To materials', 'Options', {'Overwrite', 'Cancel'}, ...
            'DefaultOption', 2, 'CancelOption', 2, 'Icon', 'warning');
        if ~strcmp(confirmation, 'Overwrite'); return; end
    end
end

objectClasses = allClasses;
if useSelected; objectClasses = allClasses.subset(selectedNames); end
nClasses = numel(objectClasses.names);
maxClasses = 255;
if isBigData; maxClasses = 63; end    % a BigData store has no 255 type
if nClasses > maxClasses
    uialert(obj.view.gui, sprintf('A model holds up to %d materials, there are %d classes. Select fewer classes', ...
        maxClasses, nClasses), 'To materials');
    return;
end

if isBigData
    % models.MibModel.convertModel explains it, asks for the store path and
    % shows a cancelable progress dialog. The instance store stays on disk unchanged
    obj.mibModel.convertModel(63, struct('id', sourceId), struct('objectClasses', objectClasses));
    return;
end

progressDialog = uiprogressdlg(obj.view.gui, 'Title', 'To materials', ...
    'Message', 'Finding the class of every voxel', 'Cancelable', 'on');

% class of every voxel, before anything is changed
labels = dataset.labels;
if isa(labels, 'core.MibLabels63')
    objectIndices = bitand(labels.data, labels.materialMask);
else
    objectIndices = labels.data;
end
if labels.maxMaterials <= 65535
    lookupTable = uint8([0, objectClasses.classIdOf(1:65535)]);
    classMap = lookupTable(double(objectIndices) + 1);
    classMap = reshape(classMap, size(objectIndices));
else
    classMap = zeros(size(objectIndices), 'uint8');
    occupied = objectIndices > 0;
    [presentIndices, ~, position] = unique(objectIndices(occupied));
    presentClasses = uint8(objectClasses.classIdOf(double(presentIndices)));
    classMap(occupied) = presentClasses(position);
end
clear objectIndices;
if progressDialog.CancelRequested
    delete(progressDialog);
    uialert(obj.view.gui, 'Cancelled: nothing was changed', 'To materials', 'Icon', 'info');
    return;
end
progressDialog.Value = 0.4;

% the last point where Cancel leaves everything as it was; the steps below are
% short and are not interrupted
if targetId == sourceId
    progressDialog.Message = 'Converting the model';
    obj.mibModel.backup('modelLayers', 1, struct('id', sourceId));
else
    progressDialog.Message = sprintf('Copying the dataset to buffer %d', targetId - firstInSet);
    duplicateOptions = struct('Source', {{sprintf('Container %d', sourceId)}}, ...
        'Destination', {{sprintf('Container %d', targetId)}}, 'showWaitbar', false);
    obj.mibModel.mibController.cActiveDataset.buffers_ContextMenu('duplicate', NaN, duplicateOptions);
end
progressDialog.Value = 0.7;

target = obj.mibModel.I{targetId};
target.convertModel(255);
target.labels.data = classMap;
target.labels.materialNames = objectClasses.names;
classColors = objectClasses.toStruct().colors;
otherColors = target.labels.materialColors;
if size(otherColors, 1) < 255 || size(otherColors, 2) ~= 3; otherColors = rand(255, 3); end
target.labels.materialColors = [classColors; otherColors(nClasses+1:end, :)];
target.labels.materialsCount = nClasses;
target.selectedMaterial = 3;
target.selectedAddToMaterial = 3;
delete(progressDialog);

notify(obj.mibModel, 'UpdateGuiWidgets', core.ToggleEventData({'ribbonModel', 'checkboxes'}));
notify(obj.mibModel, 'ShowImage');
if targetId ~= sourceId
    uialert(obj.view.gui, sprintf('The model with %d materials is in buffer %d', nClasses, targetId - firstInSet), ...
        'To materials', 'Icon', 'success');
end
end
