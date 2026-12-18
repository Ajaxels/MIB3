function result = loadModel(obj, filenames, options)
% LOADMODEL - Load a segmentation model into this dataset from files or a raw array.
%
% Syntax:
%   .. code-block:: matlab
%
%       result = obj.loadModel(filenames, options)
%
% This is the dataset-level orchestrator for model loading.  It is called
% by MibModel.loadModel after BatchOpt processing, virtual-mode guarding,
% and file browsing have been completed.  It handles:
%
% FILE PATH  - filenames is a cell array of full file paths.
% Dispatches to the loader identified by options.loaderInfo.
%
% IMPORT PATH - options.model contains the raw array (workspace import).
% filenames is empty ([]); the loader is bypassed entirely.
%
% After the array is obtained the method validates dimensions against the
% open image, writes the model layer, and populates all label metadata
% properties. The mask and the selection of the dataset are kept.
%
% MEMORY. A layer of a large dataset takes tens of GB, so as few copies as
% possible exist at a time:
%
% - a ``.model`` file of version 7.3 stays on disk until its size is known and is
%   then read in parts (:meth:`io.loaders.MatModelLoader.readModelBlock`). It is read
%   whole when it has to be cropped or resized in height and width, or when it
%   replaces a model of the same packed type, which a failed or cancelled reading
%   would otherwise leave half overwritten
% - a packed model (types 63 and 16383) is written into the packed layer that the
%   dataset already has; no new layer is allocated
% - the memory needed is compared with the free memory before the model is
%   written. A type-255 model of up to 63 materials that does not fit in the free
%   physical memory can be opened as type 63 instead: the user is asked, without a
%   dialog (batch mode or no parent) it is converted with a warning. When the model
%   does not fit in the page file either, an error is shown and nothing is changed
%
% Input Arguments:
%   - **filenames** - cell array with full file paths, or [] for the import path
%   - **options** - struct with loading parameters
%
%     - ``.loaderInfo`` - struct returned by ExtensionRegistryLoad.resolveLoader
%       (required for the file path; ignored for import)
%     - ``.model`` - raw array to import (import path only)
%     - ``.modelMaterialNames`` - cell array of names for the import path
%     - ``.modelMaterialColors`` - Nx3 RGB matrix for the import path
%     - ``.modelType`` - numeric model type (63/255/16383/65535/4294967295)
%     - ``.boundingBox`` - [1x6] ``[xmin xmax ymin ymax zmin zmax]`` of the
%       imported model (import path only; the file path reads it from the file).
%       On a size mismatch it enables the "Use bounding box" choice of
%       ``promptSizeMismatch``, which places the model in Y, X and Z by the
%       difference between the starts of the two boxes; offered only when the
%       model's pixel size (box span over its dimensions) matches the image
%       within 1%, since the placement does not resample. It is copied to the dataset only when the model
%       matched the image in height, width and depth: after a crop, resize or
%       sub-stack insertion it describes a different grid, and
%       ``updateBoundingBox`` would rescale the image pixel size to it
%     - ``.objectClasses`` - struct ``names`` / ``ranges`` of an instance model
%       (``core.ObjectClasses.toStruct``), import path only; the file path reads
%       the ``modelObjectClasses`` variable of a ``.model`` file
%     - ``.labelText`` - annotation text cell array (or [])
%     - ``.labelPosition`` - annotation positions (or [])
%     - ``.labelValue`` - annotation values (or [])
%     - ``.batchModeSwitch`` - [logical, {false}] suppress interactive dialogs
%     - ``.preferences`` - MIB preferences struct (for color fallback)
%     - ``.ParentFigure`` - parent figure handle for dialogs
%     - ``.mibPath`` - path to MIB installation directory
%     - ``.showWaitbar`` - [logical, {true}] show progress dialog
%     - ``.freeMemory`` - [1x2] free bytes of the physical and of the system memory;
%       measured when missing (Windows only, elsewhere unlimited)
%
% Output Arguments:
%   - **result** - struct with loaded metadata, or [] on error or user cancel
%
%     - ``.materialNames`` - cell array of material names
%     - ``.materialColors`` - Nx3 RGB color matrix
%     - ``.modelType`` - numeric type used
%     - ``.labelsVariable`` - variable name
%
% Usage:
%   **Example 1**
%
%   .. code-block:: matlab
%
%
%     options.loaderInfo = obj.mibModel.extensionRegistryLoad.resolveLoader('file.model','Model','Default');
%     options.preferences = obj.mibModel.preferences;
%     result = obj.mibModel.I{obj.mibModel.id}.loadModel({'C:\data\Labels.model'}, options);
%
%
%   **Example 2** - import path
%
%   .. code-block:: matlab
%
%
%     % import path
%     options.model = myModelArray;
%     options.modelMaterialNames = {'Cell','Nucleus'};
%     result = obj.mibModel.I{obj.mibModel.id}.loadModel([], options);
%

% Updates

result = [];

if nargin < 3; options = struct(); end
if nargin < 2; filenames = {}; end

if ~isfield(options, 'batchModeSwitch');   options.batchModeSwitch = false; end
if ~isfield(options, 'showWaitbar');       options.showWaitbar = true; end
if ~isfield(options, 'model');             options.model = []; end
if ~isfield(options, 'modelMaterialNames'); options.modelMaterialNames = {}; end
if ~isfield(options, 'modelMaterialColors'); options.modelMaterialColors = []; end
if ~isfield(options, 'modelType');         options.modelType = []; end
if ~isfield(options, 'labelText');         options.labelText = []; end
if ~isfield(options, 'labelPosition');     options.labelPosition = []; end
if ~isfield(options, 'labelValue');        options.labelValue = []; end
if ~isfield(options, 'objects3D');         options.objects3D = []; end
if ~isfield(options, 'objectClasses');     options.objectClasses = []; end

%% Get raw array and metadata

rawModel         = [];
modelSource      = [];   % set instead of rawModel while the array is still in the file
materialNames    = {};
materialColors   = [];
modelType        = [];
labelsVariable   = 'mibModel';
labelText        = options.labelText;
labelPosition    = options.labelPosition;
labelValue       = options.labelValue;
boundingBox      = [];
objects3D        = options.objects3D;
objectClasses    = options.objectClasses;

if ~isempty(options.model)
    % ---- IMPORT PATH --------------------------------------------------------
    rawModel = options.model;
    if ~isempty(options.modelMaterialNames)
        materialNames = options.modelMaterialNames;
    end
    if ~isempty(options.modelMaterialColors)
        materialColors = options.modelMaterialColors;
    end
    if ~isempty(options.modelType)
        modelType = options.modelType;
    end
    if isfield(options, 'boundingBox') && numel(options.boundingBox) == 6
        boundingBox = options.boundingBox;
    end
    labelsVariable = 'mibModel';

else
    % ---- FILE PATH ----------------------------------------------------------
    if isempty(filenames)
        warning('MibDataset:loadModel', 'No filenames provided and no model array in options');
        return;
    end

    if ~isfield(options, 'loaderInfo') || ~isstruct(options.loaderInfo)
        warning('MibDataset:loadModel', 'options.loaderInfo is required for file loading');
        return;
    end

    % Create the loader
    loaderOpts = struct();
    if isfield(options, 'ParentFigure'); loaderOpts.ParentFigure = options.ParentFigure; end
    if isfield(options, 'mibPath');      loaderOpts.mibPath      = options.mibPath; end
    % [OME-Zarr] nested labels group inside the container, honoured by the
    % Zarr2/Zarr3 setup loaders to skip the container search and its picker
    if isfield(options, 'ZarrGroupPath'); loaderOpts.ZarrGroupPath = options.ZarrGroupPath; end
    loaderOpts.showWaitbar = options.showWaitbar;
    % [IMOD contours] drawn straight onto the grid of this dataset
    loaderOpts.targetDataset = obj;
    loaderOpts.batchModeSwitch = options.batchModeSwitch;
    % [.model] keep the array in the file, see MEMORY above
    loaderOpts.deferModel = true;

    try
        loader = io.LoaderFactory.create(options.loaderInfo, loaderOpts);
    catch ME
        warning('MibDataset:loadModel', 'Failed to create loader: %s', ME.message);
        return;
    end

    % Load metadata
    [imginfo, files] = loader.loadMetadata(filenames, loaderOpts);

    % Check success; a loader that failed or was cancelled returns an empty, unconfigured
    % dictionary (isKey throws on it) after reporting the problem itself
    if ~isConfigured(imginfo); return; end
    if ~isKey(imginfo, 'numEntries') || imginfo{"numEntries"} == 0
        parentFig = [];
        if isfield(loaderOpts, 'ParentFigure'); parentFig = loaderOpts.ParentFigure; end
        utils.dlgs.showErrorDialog(parentFig, sprintf('Loader returned no entries for: %s', filenames{1}), 'MibDataset:loadModel');
        return;
    end

    % Load image data, unless it waits in the file
    if isfield(files, 'source') && ~isempty(files(1).source)
        modelSource = files(1).source;
    else
        [rawModel, ~] = loader.loadImages(files, imginfo, loaderOpts);
        files = [];     % a loader may keep the array in there
    end

    % Extract model-specific metadata from imginfo
    if isKey(imginfo, 'modelMaterialNames') && ~isempty(imginfo{"modelMaterialNames"})
        materialNames = imginfo{"modelMaterialNames"};
    end
    if isKey(imginfo, 'modelMaterialColors') && ~isempty(imginfo{"modelMaterialColors"})
        materialColors = imginfo{"modelMaterialColors"};
    end
    if isKey(imginfo, 'modelType') && ~isempty(imginfo{"modelType"})
        modelType = imginfo{"modelType"};
    end
    if isKey(imginfo, 'labelsVariable') && ~isempty(imginfo{"labelsVariable"})
        labelsVariable = imginfo{"labelsVariable"};
    end
    if isKey(imginfo, 'labelText') && ~isempty(imginfo{"labelText"})
        labelText = imginfo{"labelText"};
    end
    if isKey(imginfo, 'labelPosition') && ~isempty(imginfo{"labelPosition"})
        labelPosition = imginfo{"labelPosition"};
    end
    if isKey(imginfo, 'labelValue') && ~isempty(imginfo{"labelValue"})
        labelValue = imginfo{"labelValue"};
    end
    if isKey(imginfo, 'modelObjects3D') && ~isempty(imginfo{"modelObjects3D"})
        objects3D = imginfo{"modelObjects3D"};
    end
    if isKey(imginfo, 'modelObjectClasses') && ~isempty(imginfo{"modelObjectClasses"})
        objectClasses = imginfo{"modelObjectClasses"};
    end
    if isKey(imginfo, 'BoundingBox') && ~isempty(imginfo{"BoundingBox"})
        boundingBox = imginfo{"BoundingBox"};
    end

    % Extract Amira material info from imginfo (Materials_N_Name / Materials_N_Color)
    if isempty(materialNames)
        idx = 1;
        while true
            nameKey  = sprintf('Materials_%d_Name', idx);
            colorKey = sprintf('Materials_%d_Color', idx);
            if isKey(imginfo, nameKey)
                materialNames{idx} = imginfo{nameKey}; %#ok<AGROW>
                if isKey(imginfo, colorKey)
                    materialColors(idx, :) = imginfo{colorKey}; %#ok<AGROW>
                end
                idx = idx + 1;
            else
                break;
            end
        end
    end
end

if isempty(rawModel) && isempty(modelSource)
    warning('MibDataset:loadModel', 'No model data returned');
    return;
end

%% Auto-detect modelType if still empty

if isempty(modelType)
    switch class(rawModel)
        case 'uint8'
            if max(rawModel(:)) <= 63
                modelType = 63;
            else
                modelType = 255;
            end
        case 'uint16'
            modelType = 65535;
        case {'uint32', 'double', 'single'}
            modelType = 4294967295;
        otherwise
            modelType = 255;
    end
end

% Handle double/single: prompt in GUI mode, auto-convert in batch
if isempty(modelSource) && (isa(rawModel, 'double') || isa(rawModel, 'single'))
    if ~options.batchModeSwitch && ~isempty(options.ParentFigure)
        header = 'Convert to uint32?';
        dlgOpt.HeaderLines = 1;
        dlgOpt.Icon = 'puffin_question';
        dlgOpt.WindowHeight = 160;
        if isfield(options, 'mibPath'); dlgOpt.mibPath = options.mibPath; end
        answer = utils.dlgs.inputUniversalDlg(options.ParentFigure, header, ...
            {sprintf('The model array is class "%s".\nIt will be converted to uint32.\nContinue?', class(rawModel))}, ...
            {{'Yes','No',1}}, 'Convert model', dlgOpt);
        if isempty(answer) || strcmp(answer{1}, 'No'); return; end
    end
    rawModel = uint32(rawModel);
    modelType = 4294967295;
end

%% Dimension validation

imgH = obj.image.height;
imgW = obj.image.width;
imgD = obj.image.depth;

imgT = obj.image.time;

% Squeeze to remove singleton dims from on-disk 3D format
if isempty(modelSource)
    rawModel = squeeze(rawModel);
    sz = size(rawModel);
else
    sz = modelSource.size;
end
modelH = sz(1);
modelW = sz(2);
modelD = 1;
modelT = 1;
if numel(sz) >= 3; modelD = sz(3); end
if numel(sz) >= 4; modelT = prod(sz(4:end)); end
if modelT > 1 && modelT ~= imgT
    utils.dlgs.showErrorDialog(parentFigureOf(options), ...
        sprintf('The model has %d time points, while the image has %d.', modelT, imgT), 'Load model');
    return;
end
% the model's own bounding box describes the dataset only when nothing below
% has to crop, resize or pad the model
modelMatchesImage = modelH == imgH && modelW == imgW && modelD == imgD;

% Resolve a size mismatch. offsetY/X/Z follow core.MibDataset.applySizeMismatch:
% where the kept part starts in the model when the model is bigger on that
% axis, where the model starts in the image when it is smaller.
% Without a dialog the model goes to the top-left corner, and a thinner model
% to the current slice (a thicker one is cut from its first slice).
offsetY = 0;
offsetX = 0;
offsetZ = 0;
if modelD < imgD; offsetZ = obj.slices{3}(1) - 1; end
xyAction = 'Crop';
if ~modelMatchesImage && ~options.batchModeSwitch && ~isempty(options.ParentFigure)
    % "Use bounding box" maps the model by coordinates on the image grid, which
    % is only right when both share the pixel size; otherwise it is not offered
    if isempty(boundingBox) || ~pixelSizeMatches(boundingBox, [modelH modelW modelD], obj.image.pixSize)
        promptBoundingBox = [];
    else
        promptBoundingBox = boundingBox;
    end
    promptOptions = options;
    promptOptions.defaultOffsetZ = offsetZ;
    choice = obj.promptSizeMismatch('Model', [modelH modelW modelD], [imgH imgW imgD], promptBoundingBox, promptOptions);
    if choice.cancelled; return; end
    switch choice.action
        case 'Use bounding box'
            % offsets come from the model's own BoundingBox rather than user
            % entry - both bounding boxes are normalized to micrometres by
            % MibImage.updateBoundingBox, which is how the current image's
            % own boundingBox was set in the first place
            imageBoundingBox = obj.image.boundingBox;
            pixSize = obj.image.pixSize;
            offsetY = boundingBoxOffset(boundingBox(3), imageBoundingBox(3), pixSize.y, modelH, imgH);
            offsetX = boundingBoxOffset(boundingBox(1), imageBoundingBox(1), pixSize.x, modelW, imgW);
            offsetZ = boundingBoxOffset(boundingBox(5), imageBoundingBox(5), pixSize.z, modelD, imgD);
        case 'Crop / Place'
            [offsetY, offsetX, offsetZ] = deal(choice.offsetY, choice.offsetX, choice.offsetZ);
        otherwise   % 'Resize' scales height and width only; depth still uses the Z offset
            xyAction = 'Resize';
            offsetZ = choice.offsetZ;
    end
end

if modelH ~= imgH || modelW ~= imgW
    if ~isempty(modelSource)
        rawModel = loader.loadImages(files, imginfo, loaderOpts);
        modelSource = [];
    end
    rawModel = core.MibDataset.applySizeMismatch(rawModel, imgH, imgW, xyAction, offsetY, offsetX);
end

% Slices: cut imgD slices from offsetZ when the model has too many, insert it at
% offsetZ when too few. A model of one time point goes to the shown one.
placement = struct('modelFirst', 1, 'imageFirst', 1, 'numSlices', imgD, 'timePoints', 1:imgT);
if modelD > imgD
    placement.modelFirst = offsetZ + 1;
elseif modelD < imgD
    placement.imageFirst = offsetZ + 1;
    placement.numSlices  = min(modelD, imgD - offsetZ);
end
if modelT < imgT; placement.timePoints = min(obj.slices{5}(1), imgT); end
isPartialImport = placement.numSlices < imgD || modelT < imgT;

% A 1073741823 model (packed uint32, BigData only) saved from a BigData store is
% its index map; a Standard dataset holds it as the 4294967295 type
if modelType == 1073741823; modelType = 4294967295; end

%% Write the model

% maximum index, filled when the array is examined below
maxIndex = [];
numMaterials = numel(materialNames);
while true
    isPacked = modelType == 63 || modelType == 16383;
    switch modelType
        case {16383, 65535}; layerClass = 'uint16';
        case 4294967295;     layerClass = 'uint32';
        otherwise;           layerClass = 'uint8';
    end

    % an index above the capacity would land in the mask and selection bits of a
    % packed layer, or be clipped by the class; the file then opens as the next type
    if isempty(modelSource) && (isPacked || ~isa(rawModel, layerClass))
        maxIndex = double(max(rawModel, [], 'all'));
        if maxIndex > modelType
            modelType = nextModelType(maxIndex);
            continue;
        end
    end

    sameTypeLayer = obj.labels.exists && obj.labels.maxMaterials == modelType && ...
        isequal(size(obj.labels.data, 1:5), [imgH imgW imgD 1 imgT]);
    writesInPlace = isPacked && sameTypeLayer && isa(obj.labels, 'core.MibLabels63') && ~strcmp(obj.datasetType, 'BigData');
    keepsOtherSlices = isPartialImport && obj.modelExist && sameTypeLayer;
    % the whole array of the right class becomes the layer as it is
    adoptsArray = ~writesInPlace && ~isPartialImport && modelD == imgD && isempty(modelSource) && isa(rawModel, layerClass);

    % Memory for the arrays that do not exist yet
    layerBytes = imgH * imgW * imgD * imgT;
    if writesInPlace
        newBytes = 0;
        if ~isempty(modelSource) && obj.modelExist
            newBytes = prod(modelSource.size) * bytesPerVoxel(modelSource.imgClass);
        end
    else
        newBytes = layerBytes * bytesPerVoxel(layerClass) * ~adoptsArray;
        if ~isPacked && isa(obj.labels, 'core.MibLabels63') && obj.labels.exists
            newBytes = newBytes + layerBytes * (1 + obj.maskExist);     % selection and mask get layers of their own
        end
    end
    [physicalBytes, systemBytes] = freeMemory(options);

    if modelType == 255 && newBytes > physicalBytes && isa(obj.labels, 'core.MibLabels63') && ...
            numMaterials > 0 && numMaterials <= 63 && (isempty(maxIndex) || maxIndex <= 63)
        if isempty(modelSource) && isempty(maxIndex); maxIndex = double(max(rawModel, [], 'all')); end
        if isempty(maxIndex) || maxIndex <= 63
            openAs = askForPackedType(options, numMaterials, newBytes, physicalBytes, newBytes <= systemBytes);
            if isempty(openAs); return; end
            if openAs == 63
                modelType = 63;
                continue;
            end
        end
    end
    if newBytes > systemBytes
        utils.dlgs.showErrorDialog(parentFigureOf(options), sprintf(['There is not enough memory to load this model: ' ...
            'it needs %.1f GB, while %.1f GB are free.\n\nClose other datasets or programs, or crop the dataset and ' ...
            'try again. The dataset was not changed.'], newBytes / 1e9, systemBytes / 1e9), 'Load model');
        return;
    end

    if adoptsArray
        modelData = reshape(rawModel, [imgH, imgW, imgD, 1, imgT]);
        obj.createModel(modelType, [], modelData);
        break;
    end

    % Where the voxels come from
    if ~isempty(modelSource) && writesInPlace && obj.modelExist
        rawModel = loader.loadImages(files, imginfo, loaderOpts);
        modelSource = [];
        continue;   % the array is examined at the top of the loop
    end
    if isempty(modelSource)
        reader = struct('read', @(columns, slices, timePoint) rawModel(:, columns(1):columns(2), slices(1):slices(2), timePoint), ...
            'splitDimension', 3, 'splitChunk', 1, 'voxelBytes', bytesPerVoxel(class(rawModel)));
        isRemovable = false;    % nothing can go wrong half way
    else
        reader = struct('read', @(columns, slices, ~) loader.readModelBlock(modelSource, columns, slices), ...
            'splitDimension', modelSource.splitDimension, 'splitChunk', modelSource.splitChunk, ...
            'voxelBytes', bytesPerVoxel(modelSource.imgClass));
        isRemovable = writesInPlace;
    end

    % Where they go: the packed layer of the dataset, or a new array that createModel
    % puts in place when it is complete
    if writesInPlace
        targetLayer = obj.labels;
    else
        layerMeta = core.MibImage.initializeImgInfo('pixSize', obj.image.pixSize, ...
            'Height', imgH, 'Width', imgW, 'Depth', imgD, 'Time', imgT, 'Colors', 1);
        if keepsOtherSlices
            targetLayer = core.MibLabels(obj.labels.data, layerMeta);
        else
            targetLayer = core.MibLabels(zeros([imgH, imgW, imgD, 1, imgT], layerClass), layerMeta);
        end
    end

    [status, maxIndex, ME] = writeModelBlocks(targetLayer, layerClass, reader, placement, modelType, isRemovable, options);
    switch status
        case 'cancelled'
            return;
        case 'failed'
            utils.dlgs.showErrorDialog(parentFigureOf(options), ME, 'Load model');
            return;
        case 'overflow'
            modelType = nextModelType(maxIndex);
            continue;
    end

    if writesInPlace
        % what createModel resets for a new model
        obj.modelExist = true;
        obj.labels.objectClasses = core.ObjectClasses();
        obj.labels.maskFilename  = obj.image.maskFilename;
        obj.selectedMaterial      = 2 + (modelType > 255);
        obj.selectedAddToMaterial = obj.selectedMaterial;
    else
        modelData = targetLayer.data;
        clear targetLayer reader;
        rawModel = [];      % copied; createModel may need the memory
        obj.createModel(modelType, [], modelData);
    end
    break;
end
if strcmp(obj.datasetType, 'BigData')
    % createModel makes an empty store on disk; an imported array is kept in memory
    layerMeta = core.MibImage.initializeImgInfo('pixSize', obj.image.pixSize, ...
        'Height', imgH, 'Width', imgW, 'Depth', imgD, 'Time', imgT, 'Colors', 1);
    if isPacked
        obj.labels = core.MibLabels63(modelData, layerMeta);
        obj.labels.maskFilename = obj.image.maskFilename;
    else
        obj.labels = core.MibLabels(modelData, layerMeta);
        obj.labels.maxMaterials = modelType;
    end
end
if isempty(filenames); obj.labels.filename = 'Labels_none.model'; end   % an imported model is not saved yet

if isempty(maxIndex) && modelType <= 255 && (isempty(materialColors) || isempty(materialNames))
    maxIndex = double(max(rawModel, [], 'all'));
end

%% Assign material metadata

% Fill material colors if missing
if isempty(materialColors)
    if modelType > 255
        % >255-material models pick the colour directly by material index, so the
        % palette has to span the whole range (same as core.MibDataset.createModel)
        materialColors = rand(65535, 3);
    elseif modelType <= 255 && isfield(options, 'preferences') && ...
            isfield(options.preferences, 'Colors') && ...
            isfield(options.preferences.Colors, 'ModelMaterialColors') && ...
            ~isempty(options.preferences.Colors.ModelMaterialColors)
        palette = options.preferences.Colors.ModelMaterialColors;
        nMat    = numel(materialNames);
        if nMat == 0
            nMat = max(0, maxIndex);
        end
        nPalette = size(palette, 1);
        if nMat > 0
            materialColors = palette(mod((0:nMat-1), nPalette) + 1, :);
        end
    else
        % Large model, no preferences, or an empty preference palette: random colors
        nMat = numel(materialNames);
        if nMat == 0; nMat = max(0, maxIndex); end
        if nMat > 0
            materialColors = rand(nMat, 3);
        end
    end
end

% Auto-generate material names if none provided
if isempty(materialNames)
    nMat = size(materialColors, 1);
    if nMat == 0; nMat = max(0, maxIndex); end
    if modelType <= 255
        materialNames = arrayfun(@(x) sprintf('mat%d', x), 1:nMat, 'UniformOutput', false);
    else
        % >255-material models: the segmentation table offers only two material
        % slots and the plain numeric name of each slot carries the material index
        % currently shown there (see "How to work with models having more than 255
        % materials" in docs/user-interface/ribbon/model/index.md). Generating one
        % name per material index instead would desynchronise the slots from the
        % table rows and break renaming of materials.
        materialNames = {'1'; '2'};
    end
end

% Large models address colours by material index, so the palette must always
% cover the full range even when the file supplied a shorter one
if modelType > 255 && size(materialColors, 1) < 65535
    nExistingColors = size(materialColors, 1);
    materialColors(nExistingColors+1:65535, :) = rand(65535 - nExistingColors, 3);
end

obj.labels.materialNames  = materialNames;
obj.labels.materialColors = materialColors;
obj.labels.labelsVariable = labelsVariable;
obj.labels.countMaterials();

% An instance model numbers its objects either through the volume or afresh on
% every slice, and nothing in the array tells the two apart. Files written
% before the flag existed, and every format other than .model, do not carry it,
% so the user is asked. Without a dialog - batch mode or no parent - the answer
% is 3D: its next free index is unused on every slice, while a per-slice one can
% repeat the number of an object elsewhere in a stitched model.
if modelType > 255
    if isempty(objects3D)
        objects3D = true;
        if ~options.batchModeSwitch && isfield(options, 'ParentFigure') && ~isempty(options.ParentFigure)
            dlgOpt = struct('HeaderLines', 1, 'Icon', 'puffin_question', 'WindowHeight', 200);
            if isfield(options, 'mibPath'); dlgOpt.mibPath = options.mibPath; end
            answer = utils.dlgs.inputUniversalDlg(options.ParentFigure, ...
                'Are the objects of this model 2D or 3D?', ...
                {sprintf(['3D: each index is one object through the whole volume (a stitched model)\n' ...
                          '2D: the numbering restarts on every slice'])}, ...
                {{'3D objects', '2D objects', 1}}, 'Instance model', dlgOpt);
            if ~isempty(answer)
                objects3D = strcmp(answer{1}, '3D objects');
            end
        end
    end
    obj.labels.objects3D = logical(objects3D);
    % object classes of the instances (core.ObjectClasses); a damaged table
    % warns and loads empty instead of stopping the model from loading
    obj.labels.objectClasses = core.ObjectClasses(objectClasses);
end

% Set model filename (first file or empty for import)
if ~isempty(filenames) && iscell(filenames) && ~isempty(filenames{1})
    obj.labels.filename = filenames{1};
end

% Apply bounding box if present; skipped for an adjusted model - its box spans
% another grid and updateBoundingBox would rescale the image pixel size to it
if modelMatchesImage && ~isempty(boundingBox) && numel(boundingBox) == 6
    obj.updateBoundingBox(boundingBox);
end

obj.modelExist = true;
obj.lastSegmSelection = [2 1];

%% Handle annotations

obj.annotations.clearContents();
if ~isempty(labelText) && ~isempty(labelPosition)
    try
        obj.annotations.addLabels(labelText, labelPosition, labelValue);
    catch ME
        warning('MibDataset:loadModel', 'Could not import annotations: %s', ME.message);
    end
end

%% Return result struct

result.materialNames  = materialNames;
result.materialColors = materialColors;
result.modelType      = modelType;
result.labelsVariable = labelsVariable;
end

% =========================================================================
function offset = boundingBoxOffset(modelStart, imageStart, pixelSize, modelSize, imageSize)
% BOUNDINGBOXOFFSET - Offset on one axis from the starts of two bounding boxes.
%
% The signed shift is the model pixel (0-based) that lies under the first
% image pixel. A bigger model is cut from there, a smaller one is placed at
% minus that shift. Clamped to [0, abs(imageSize - modelSize)] as
% core.MibDataset.applySizeMismatch requires; a model only partly overlapping
% the image therefore ends at the nearest edge. Equal sizes give 0.
shift = round((imageStart - modelStart) / pixelSize);
if modelSize < imageSize; shift = -shift; end
offset = min(max(shift, 0), abs(imageSize - modelSize));
end

% =========================================================================
function matches = pixelSizeMatches(boundingBox, modelSize, pixSize)
% PIXELSIZEMATCHES - True when the model box spans its pixels at the image pixel size.
%
% A bounding box runs from the first to the last pixel centre, as in
% core.MibImage.updateBoundingBox, so a model of n pixels spans (n - 1)
% pixel sizes. Only axes with more than one pixel can be checked; 1% allows
% for the rounding of the box written to file.
tolerance = 0.01;
imagePixelSizes = [pixSize.y, pixSize.x, pixSize.z];
modelSpans = [boundingBox(4) - boundingBox(3), boundingBox(2) - boundingBox(1), boundingBox(6) - boundingBox(5)];
matches = true;
for axisIndex = 1:3
    if modelSize(axisIndex) > 1
        modelPixelSize = modelSpans(axisIndex) / (modelSize(axisIndex) - 1);
        if abs(modelPixelSize - imagePixelSizes(axisIndex)) > tolerance * imagePixelSizes(axisIndex)
            matches = false;
        end
    end
end
end

% =========================================================================
function [status, maxIndex, ME] = writeModelBlocks(targetLayer, layerClass, reader, placement, modelType, isRemovable, options)
% WRITEMODELBLOCKS - Copy the model into a layer, about 512 MB at a time.
%
% targetLayer is a handle (core.MibLabels or core.MibLabels63): its setData method
% writes a part of the layer in place and, when packed, keeps the mask and selection
% bits. status is 'done', 'cancelled', 'failed' (ME holds the error) or 'overflow':
% an index above modelType was met and maxIndex is the highest index so far. Unless
% done, the blocks already written are zeroed when isRemovable is true.
status = 'done';
maxIndex = 0;
ME = [];
blockBytes = 512e6;

modelSlices = placement.modelFirst + [0, placement.numSlices - 1];
sliceShift  = placement.imageFirst - placement.modelFirst;
columns     = [1, targetLayer.width];

% blocks along the dimension that is the cheapest to divide, in whole file chunks
if reader.splitDimension == 2; range = columns; otherCount = placement.numSlices; else; range = modelSlices; otherCount = columns(2); end
unitBytes  = targetLayer.height * otherCount * reader.voxelBytes;
blockSize  = reader.splitChunk * max(1, floor(blockBytes / unitBytes / reader.splitChunk));
blockEdges = unique([range(1), (floor((range(1) - 1) / blockSize) + 1) * blockSize + 1 : blockSize : range(2), range(2) + 1]);
numBlocks  = numel(blockEdges) - 1;
numTotal   = numBlocks * numel(placement.timePoints);

waitbarHandle = [];
parentFigure = parentFigureOf(options);
if options.showWaitbar && numTotal > 1 && ~isempty(parentFigure)
    waitbarHandle = uiprogressdlg(parentFigure, 'Title', 'Load model', 'Message', 'Loading the model...', 'Cancelable', 'on');
end
waitbarCleanup = onCleanup(@() delete(waitbarHandle));

numWritten = 0;
try
    for counter = 1:numTotal
        if ~isempty(waitbarHandle)
            drawnow limitrate;
            if waitbarHandle.CancelRequested; status = 'cancelled'; break; end
        end
        [blockIndex, timeIndex] = ind2sub([numBlocks, numel(placement.timePoints)], counter);
        blockRange = [blockEdges(blockIndex), blockEdges(blockIndex + 1) - 1];
        if reader.splitDimension == 2; columns = blockRange; else; modelSlices = blockRange; end

        block = reader.read(columns, modelSlices, timeIndex);
        maxIndex = max(maxIndex, double(max(block, [], 'all')));
        if maxIndex > modelType; status = 'overflow'; break; end
        numWritten = counter;   % before writing: a write that fails is removed too
        targetLayer.setData(cast(block, layerClass), 'labels', 3, [], struct('x', columns, ...
            'z', modelSlices + sliceShift, 't', placement.timePoints([timeIndex timeIndex])));
        if ~isempty(waitbarHandle); waitbarHandle.Value = counter / numTotal; end
    end
catch ME
    status = 'failed';
end
if strcmp(status, 'done') || ~isRemovable; return; end

if ~isempty(waitbarHandle); waitbarHandle.Message = 'Removing the loaded part...'; end
for counter = 1:numWritten
    [blockIndex, timeIndex] = ind2sub([numBlocks, numel(placement.timePoints)], counter);
    blockRange = [blockEdges(blockIndex), blockEdges(blockIndex + 1) - 1];
    if reader.splitDimension == 2; columns = blockRange; else; modelSlices = blockRange; end
    targetLayer.setData(zeros([targetLayer.height, diff(columns) + 1, diff(modelSlices) + 1], layerClass), 'labels', 3, [], ...
        struct('x', columns, 'z', modelSlices + sliceShift, 't', placement.timePoints([timeIndex timeIndex])));
end
end

% =========================================================================
function openAs = askForPackedType(options, numMaterials, newBytes, physicalBytes, fitsSystemMemory)
% ASKFORPACKEDTYPE - Choose how to open a type-255 model that does not fit in the free memory.
%
% Returns 63, 255 or [] when cancelled. 255 is offered only when fitsSystemMemory is
% true, i.e. the page file can take what the physical memory cannot. Without a dialog
% the answer is 63, reported as a warning.
openAs = 63;
parentFigure = parentFigureOf(options);
if options.batchModeSwitch || isempty(parentFigure)
    warning('MibDataset:loadModel:openedAs63', ['The 255-material model needs %.1f GB, while %.1f GB of memory are free. ' ...
        'It has %d materials and was opened as a 63-material model.'], newBytes / 1e9, physicalBytes / 1e9, numMaterials);
    return;
end

packedButton = '63 materials';
buttons = {packedButton, '255 materials', 'Cancel'};
slowText = ' Opening it with 255 materials is possible, but MIB will be very slow.';
if ~fitsSystemMemory
    buttons(2) = [];
    slowText = '';
end
dlgOpt = struct('Icon', 'puffin_question', 'WindowWidth', 500, 'WindowHeight', 220);
if isfield(options, 'mibPath'); dlgOpt.mibPath = options.mibPath; end
answer = utils.dlgs.inputQuestDlg(parentFigure, ...
    sprintf(['Open this model with 63 materials?\n\nThe model is saved as a 255-material model. It needs %.1f GB of ' ...
    'memory, while %.1f GB are free.%s\n\nThe model has only %d materials, so nothing is lost when it is opened ' ...
    'with 63 materials. The file is not changed.'], newBytes / 1e9, physicalBytes / 1e9, slowText, numMaterials), ...
    'Not enough memory', buttons{:}, packedButton, dlgOpt);
switch answer
    case packedButton;    openAs = 63;
    case '255 materials'; openAs = 255;
    otherwise;            openAs = [];
end
end

% =========================================================================
function [physicalBytes, systemBytes] = freeMemory(options)
% FREEMEMORY - Memory that new arrays can take, in bytes.
%
% physicalBytes is the installed memory minus everything MATLAB has reserved. The
% free physical memory reported by Windows is larger: the pages of an array made by
% zeros, such as the selection layer of a new dataset, are not counted until they are
% written. systemBytes also counts the page file; arrays above it cannot be made.
if isfield(options, 'freeMemory') && ~isempty(options.freeMemory)
    physicalBytes = options.freeMemory(1);
    systemBytes   = options.freeMemory(2);
    return;
end
try
    [userView, systemView] = memory();
    systemBytes   = systemView.SystemMemory.Available;
    physicalBytes = min(systemView.PhysicalMemory.Total - userView.MemUsedMATLAB, systemBytes);
catch
    physicalBytes = Inf;    % memory() is available only on Windows
    systemBytes   = Inf;
end
end

% =========================================================================
function modelType = nextModelType(maxIndex)
% NEXTMODELTYPE - Type of an unpacked model that holds maxIndex.
modelTypes = [255 65535 4294967295];
modelType = modelTypes(find(modelTypes >= maxIndex, 1));
end

% =========================================================================
function numBytes = bytesPerVoxel(className)
% BYTESPERVOXEL - Bytes of one element of a numeric class.
numBytes = numel(typecast(cast(0, className), 'uint8'));
end

% =========================================================================
function parentFigure = parentFigureOf(options)
% PARENTFIGUREOF - options.ParentFigure, or [] when missing or deleted.
parentFigure = [];
if isfield(options, 'ParentFigure') && ~isempty(options.ParentFigure) && isvalid(options.ParentFigure)
    parentFigure = options.ParentFigure;
end
end
