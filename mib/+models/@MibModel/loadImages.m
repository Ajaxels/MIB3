function loadImages(obj, parameter, BatchOptIn)
% LOADIMAGES - Load images and arrange them into a stack.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.loadImages(parameter)
%      obj.loadImages(parameter, BatchOptIn)
%
% Input Arguments:
%   - **parameter** - string specifying the loading mode
%   - ``'Combine datasets'`` - [*default*] combine selected datasets
%   - ``'Load part of dataset'`` - load part of the dataset
%   - ``'Load each N-th dataset'`` - load every N-th dataset
%   - ``'Insert into open dataset'`` - insert into the open dataset
%   - ``'Combine files as color channels'`` - combine files as color channels
%   - ``'Add as new color channel'`` - add as a new color channel
%   - ``'Add each N-th dataset as new color channel'`` - add each N-th dataset as a new color channel
%   - **BatchOptIn** - *(optional)* structure for batch processing mode; when NaN,
%     returns default options via "SyncBatch" event
%   - ``.Mode`` - cell string, desired loading mode (see **parameter** above for valid values)
%   - ``.DirectoryName`` - cell string, directory where files are located
%   - ``.FilenameFilter`` - char, filter for filenames (``'*.*'`` = all files, ``'*.tif'`` = TIF only)
%   - ``.Filenames`` - *(optional)* cell within a cell array of FULL PATH filenames; batch mode only
%   - ``.UseBioFormats`` - logical, use Bio-Formats reader when true
%   - ``.BioFormatsIndices`` - char, *(BioFormats only)* indices of images in file containers; empty = load all
%   - ``.EachNthStep`` - char, step size for every-N-th mode
%   - ``.BackgroundColorIntensity`` - char, background fill intensity when image sizes mismatch
%   - ``.InsertDatasetDimension`` - *(Insert only)* cell string, ``{'depth'}`` | ``{'time'}``
%   - ``.InsertDatasetPosition`` - *(Insert only)* char; ``'1'`` = beginning, ``'0'`` = end, or a numeric position
%   - ``.showWaitbar`` - logical, show progress dialog
%   - ``.id`` - *(optional)* dataset index (default: currently shown dataset)
%
% A single ``.xml`` file is routed by its content, not its extension, before the
% reader is chosen:
%
% - a Thermo Fisher Maps project (root ``PerseusProject``, found by
%   :func:`utils.stitch.findMapsProject`) shows :func:`utils.dlgs.selectMapsTileSetsDlg`
%   in its ``'open'`` mode, and the image files of the chosen tile sets replace
%   ``.Filenames`` (all tiles of each set row by row, or one tile per set); the stack
%   then loads with the readers of those files. The pixel size comes from the project,
%   Z from the section thickness of the dialog (the pixel size when 0, the recorded
%   plane spacing for a single multi-plane tile set), and the dataset is named after
%   the chosen tile set or group, as a .tif in the project folder. The tiles are not
%   stitched - that is Dataset > Stitch. Cancel loads nothing.
% - the header of an HDF5 dataset (MIB or BigDataViewer, recognised by a
%   ``SequenceDescription`` element) keeps the ``hdf5-header`` reader.
% - any other .xml shows an error naming both formats, instead of failing inside
%   the HDF5 reader.
%
% Usage:
%   **Example 1** - load and combine datasets interactively
%
%   .. code-block:: matlab
%
%      obj.mibModel.loadImages('Combine datasets');
%
%   **Example 2** - batch mode: load every 2nd TIF from a folder
%
%   .. code-block:: matlab
%
%      BatchOpt.Mode            = {'Load each N-th dataset'};
%      BatchOpt.DirectoryName   = {'C:\data\tifs'};
%      BatchOpt.FilenameFilter  = '*.tif';
%      BatchOpt.EachNthStep     = '2';
%      BatchOpt.showWaitbar     = false;
%      obj.mibModel.loadImages('Load each N-th dataset', BatchOpt);
%

% Updates
% 

if nargin < 2; parameter = 'Combine datasets'; end

%% Declaration of the BatchOpt structure
BatchOpt = struct();
if ~isempty(parameter)
    BatchOpt.Mode = {parameter};
else
    BatchOpt.Mode = {'Combine datasets'};
end
BatchOpt.Mode{2} = {'Combine datasets', 'Load each N-th dataset', ...
        'Insert into open dataset', 'Combine files as color channels', 'Add as new color channel', ...
        'Add each N-th dataset as new color channel', 'Series-by-series'};
BatchOpt.DirectoryName = {'Current MIB path'};   % specify the target directory
BatchOpt.DirectoryName{2} = {'Current MIB path', 'Selected files in Directory Contents', 'Inherit from Directory/File loop', obj.currentDirectory};  % this option forces the directories to be provided from the Dir/File loops
filter = obj.selectedFileFilter{models.MibModel.readerToIndex(obj.selectedReader)}; % get the selected file filter
if strcmp(filter, 'all known')
    BatchOpt.FilenameFilter = '*.*';
else
    BatchOpt.FilenameFilter = ['*.' filter];
end
% BatchOpt.Filenames -> this is optional parameter, when it is provided the loaded files are taken only from this list box
BatchOpt.UseBioFormats = obj.useBioFormats;
BatchOpt.Reader = {obj.selectedReader};   % selected reader family (supersedes UseBioFormats)
BatchOpt.Reader{2} = {'Default', 'BioFormats', 'OpenSlide'};
BatchOpt.BioFormatsIndices = '';
BatchOpt.EachNthStep = '2'; 
BatchOpt.BackgroundColorIntensity = '65535'; 
BatchOpt.InsertDatasetDimension = {'depth'}; 
BatchOpt.InsertDatasetDimension{2} = {'depth', 'time'};
BatchOpt.InsertDatasetPosition = '0';
BatchOpt.ZarrGroupPath = '';   % [OME-Zarr only] nested image group inside the container
BatchOpt.Region = '';          % [OME-Zarr only] world sub-volume to open, um, edge-based
BatchOpt.ZarrLevel = '';       % [OME-Zarr Standard only] pyramid level to load; empty -> ask
BatchOpt.showWaitbar = true;   % show or not the waitbar
BatchOpt.id = obj.getActiveId();   % optional, id

BatchOpt.mibBatchSectionName = 'Ribbon -> Home';    % section name for the Batch
BatchOpt.mibBatchActionName = 'Load and combine images';
BatchOpt.mibBatchTooltip.Mode = sprintf('Desired mode to combine the images, use "Series-by-series" to process each dataset in a file-container individually (bio-formats only)');
BatchOpt.mibBatchTooltip.DirectoryName = sprintf('Directory name, where the files are located, use the right mouse click over the Parameters table to modify the directory');
BatchOpt.mibBatchTooltip.FilenameFilter = sprintf('Filter for filenames: *.* - process all files in the directory; *.tif - process only the TIF files; could also be a filename');
BatchOpt.mibBatchTooltip.UseBioFormats = sprintf('When checked the Bio-Formats reader will be used (legacy; superseded by Reader)');
BatchOpt.mibBatchTooltip.Reader = sprintf('File reader family: Default | BioFormats | OpenSlide');
BatchOpt.mibBatchTooltip.BioFormatsIndices = sprintf('[BioFormats only] indices of images to be opened for file containers, when empty load all');
BatchOpt.mibBatchTooltip.EachNthStep = sprintf('Define step to be used for combining images using each N-th option');
BatchOpt.mibBatchTooltip.BackgroundColorIntensity = sprintf('Intensity of the background color for cases, when width/height of combined images mismatch');
BatchOpt.mibBatchTooltip.InsertDatasetDimension = sprintf('[Insert only] Image dimension to insert the dataset');
BatchOpt.mibBatchTooltip.InsertDatasetPosition = sprintf('[Insert only] insert position; 1 - beginning of the open dataset; 0 - end of the open dataset\nor type any number to define position');
BatchOpt.mibBatchTooltip.ZarrGroupPath = sprintf('[OME-Zarr only] image group inside the container, relative to the file/URL\ne.g. recon-1/em/fibsem-uint8; leave empty to search the container and ask');
BatchOpt.mibBatchTooltip.Region = sprintf('[OME-Zarr only] open a sub-volume instead of the whole image\n6 numbers in micrometres: xmin xmax ymin ymax zmin zmax\nleave empty to open the full extent');
BatchOpt.mibBatchTooltip.ZarrLevel = sprintf('[OME-Zarr, Standard mode only] 1-based pyramid level to read\nleave empty to be asked when the store has more than one level');
BatchOpt.mibBatchTooltip.showWaitbar = sprintf('Show or not the waitbar');

batchModeSwitch = 0;    % indicates that the function is running in the gui mode

% define defaults for ErrorDlgOpt
ErrorDlgOpt = struct('optionalPrefix', 'Error in MibModel.loadImages', 'WindowHeight', 160);

%% Batch mode check actions
if nargin == 3  % batch mode 
    if isstruct(BatchOptIn) == 0
        if isnan(BatchOptIn)     % when varargin{3} == NaN return possible settings
            % trigger SyncBatch event to send BatchOptInOut to mibBatchController 
            BatchOpt = rmfield(BatchOpt, 'id');     % remove id field
            eventdata = core.ToggleEventData(BatchOpt);
            notify(obj, 'SyncBatch', eventdata);
        else
            ErrorDlgOpt.winTitle = 'BatchOpt Error';
            ErrorDlgOpt.err = 'A structure as the 3rd parameter is required!';
            eventdata = core.ToggleEventData(ErrorDlgOpt);
            notify(obj, 'ShowErrorDialog', eventdata);
        end
        return;
    else
        % add/update BatchOpt with the provided fields in BatchOptIn
        % combine fields from input and default structures
        BatchOpt = utils.updateBatchOptCombineFields_Shared(BatchOpt, BatchOptIn);
    end

    if strcmp(BatchOpt.DirectoryName{1}, 'Current MIB path')
        BatchOpt.DirectoryName{1} = obj.currentDirectory; 
    end

    if ~isfield(BatchOptIn, 'Filenames')
        if ~strcmp(BatchOpt.DirectoryName{1}, 'Selected files in Directory Contents')
            filename = dir(fullfile(BatchOpt.DirectoryName{1}, BatchOpt.FilenameFilter));   % get list of files
            filename2 = arrayfun(@(filename) fullfile(BatchOpt.DirectoryName{1}, filename.name), filename, 'UniformOutput', false);  % generate full paths
            notDirsIndices = arrayfun(@(filename2) ~isdir(cell2mat(filename2)), filename2);     %#ok<ISDIR> % get indices of not directories
            BatchOpt.Filenames = filename2(notDirsIndices);     % generate full path file names
        else
            if isempty(obj.selectedFiles)
                ErrorDlgOpt.winTitle = 'No files selected!';
                ErrorDlgOpt.err = 'Please select files in the Directory contents panel and try again!';
                eventdata = core.ToggleEventData(ErrorDlgOpt);
                notify(obj, 'ShowErrorDialog', eventdata);
                return;
            end
            BatchOpt.Filenames = arrayfun(@(filename) fullfile(obj.currentDirectory, filename), obj.selectedFiles, 'UniformOutput', true);  % generate full paths
        end
    else
        %BatchOpt.Filenames = BatchOptIn.Filenames{1};   % convert from cell with cell array to cell array
        %if ischar(BatchOpt.Filenames); BatchOpt.Filenames = {BatchOpt.Filenames}; end
    end
    if isfield(BatchOptIn, 'mibBatchTooltip'); batchModeSwitch = 1; end    % indicates that the function is running in the batch mode
else
    if strcmp(BatchOpt.DirectoryName{1}, 'Current MIB path'); BatchOpt.DirectoryName{1} = obj.currentDirectory; end
    % generate a dataset from the selected files    % generate list of files
    
    if isempty(obj.selectedFiles)
        ErrorDlgOpt.winTitle = 'Files were not selected!';
        ErrorDlgOpt.err = 'Please select files to open in the Directory contents panel!';
        eventdata = core.ToggleEventData(ErrorDlgOpt);
        notify(obj, 'ShowErrorDialog', eventdata);
        return;
    end

    % handle ome-zarr
    if numel(obj.selectedFiles) == 1 && obj.selectedFiles{1}(1) == '[' %#ok<ISCL> % trying to open a folder
        filename{1} = obj.selectedFiles{1}(2:end-1); % remove '['  and ']'
        BatchOpt.Filenames = fullfile(BatchOpt.DirectoryName{1}, filename);
    else
        % remove folders
        filenames = obj.selectedFiles(~contains(obj.selectedFiles, '['));
        
        if isempty(filenames)
            ErrorDlgOpt.winTitle = 'No files selected!';
            ErrorDlgOpt.err = 'Please select files in the Directory contents panel and try again!';
            eventdata = core.ToggleEventData(ErrorDlgOpt);
            notify(obj, 'ShowErrorDialog', eventdata);
            return; 
        end
        BatchOpt.Filenames = arrayfun(@(filename) fullfile(BatchOpt.DirectoryName{1}, cell2mat(filename)), filenames, 'UniformOutput', false);  % generate full paths
    end

    if strcmp(BatchOpt.Mode{1}, 'Load each N-th dataset') || strcmp(BatchOpt.Mode{1}, 'Add each N-th dataset as new color channel')
        % get the name for a new set
        options.Type = 'spinner';
        options.WindowHeight = 170;
        options.mibPath = obj.mibPath;
        defAns = struct('Value', 2, 'Limits', [1 Inf], 'ValueDisplayFormat', '%d');
        dlgText = sprintf('There are %d file selected; please enter the loading step:\n\nFor example when step is 2 \nMIB loads each second dataset', numel(BatchOpt.Filenames));
        answer = utils.dlgs.inputSingleDlg(obj.getProgressBarParent(), dlgText, defAns, 'Enter the step', options);
        if isempty(answer); return; end

        BatchOpt.EachNthStep = num2str(answer);
    end
end

if numel(BatchOpt.Filenames) < 1
    ErrorDlgOpt.winTitle = 'Wrong selection!';
    ErrorDlgOpt.err = sprintf('No files were selected!!!\nPlease select desired files and try again!\nYou can use Ctrl and Shift for the selection.');
    eventdata = core.ToggleEventData(ErrorDlgOpt);
    notify(obj, 'ShowErrorDialog', eventdata);
    notify(obj, 'StopProtocol');
    return; 
end

tic

%% Define additional options
options.UseBioFormats = BatchOpt.UseBioFormats;
options.waitbar = BatchOpt.showWaitbar;
options.mibPath = obj.mibPath;
options.id = BatchOpt.id;   % id of the current dataset
options.bioFormatsMemoizerMemoDir = obj.preferences.ExternalDirs.BioFormatsMemoizerMemoDir;  % path to temp folder for Bioformats
options.customSections = false; % load a part from datasets
if batchModeSwitch == 1    % batch mode is used
    options.BackgroundColorIntensity = str2double(BatchOpt.BackgroundColorIntensity);   % add background color intensity, for cases when size of the combined slices mismatch; see more in mibLoadImages 
    options.silentMode = true;  % do not ask any questions in the subfunctions, i.e. insertSlice
    options.BioFormatsIndices = str2num(BatchOpt.BioFormatsIndices);    %#ok<ST2NM> % get indices of images to load using bioformats
end
if isfield(BatchOpt, 'verbose'); options.verbose = BatchOpt.verbose; end

% [OME-Zarr] point the setup loader straight at a nested image group, skipping
% the container search and its picker dialog. Accepts a path relative to the
% container (recon-1/em/fibsem-uint8) or an absolute one; see
% io.loaders.Zarr2VirtualSetupLoader.resolveMultiscalesGroupV2. Only forwarded
% when set, so an empty value leaves the interactive behaviour untouched.
if isfield(BatchOpt, 'ZarrGroupPath') && ~isempty(BatchOpt.ZarrGroupPath)
    options.ZarrGroupPath = BatchOpt.ZarrGroupPath;
end

% [OME-Zarr] open only a world sub-volume of the group - the route that makes an
% OpenOrganelle ground-truth crop usable, since the matching EM region and the
% labels then have identical dimensions. Six numbers in MICROMETRES,
% [xmin xmax ymin ymax zmin zmax], describing the OUTER extent (voxel faces, not
% voxel centres). Micrometres because the label and image pyramids are on
% different scales and in the same store may declare different units, so a
% voxel-index region would have to name which level it meant; outer extent
% because grid alignment between two pyramids is only decided correctly in edge
% space - see io.loaders.OmeZarrMetadataUtils.outerBoundingBox.
% Accepted as text so a recorded protocol replays, or as a numeric vector.
% Only forwarded when set, so an empty value is a literal no-op.
% [OME-Zarr] Standard mode normally asks which pyramid level to read. An explicit
% level skips that - needed whenever the dataset has to line up with something
% else, where the level is already decided and a different pick would break the
% match. Accepted as text so a recorded protocol replays.
if isfield(BatchOpt, 'ZarrLevel') && ~isempty(BatchOpt.ZarrLevel)
    if ischar(BatchOpt.ZarrLevel) || isstring(BatchOpt.ZarrLevel)
        options.ZarrLevel = str2double(BatchOpt.ZarrLevel);
    else
        options.ZarrLevel = double(BatchOpt.ZarrLevel);
    end
end

if isfield(BatchOpt, 'Region') && ~isempty(BatchOpt.Region)
    if ischar(BatchOpt.Region) || isstring(BatchOpt.Region)
        requestedRegion = str2num(char(BatchOpt.Region)); %#ok<ST2NM>
    else
        requestedRegion = double(BatchOpt.Region);
    end
    if numel(requestedRegion) == 6
        options.Region = reshape(requestedRegion, 1, 6);
    else
        ErrorDlgOpt.winTitle = 'Region Error';
        ErrorDlgOpt.err = sprintf(['BatchOpt.Region needs 6 numbers in micrometres\n' ...
            '[xmin xmax ymin ymax zmin zmax], but %d were given.'], numel(requestedRegion));
        notify(obj, 'ShowErrorDialog', core.ToggleEventData(ErrorDlgOpt));
        notify(obj, 'StopProtocol');
        return;
    end
end

if strcmp(BatchOpt.Mode{1}, 'Load each N-th dataset') || strcmp(BatchOpt.Mode{1}, 'Add each N-th dataset as new color channel')
    step = str2double(BatchOpt.EachNthStep);
    BatchOpt.Filenames = BatchOpt.Filenames(1:step:end);
end

% add mibPath to options for io.loadImages
options.mibPath = obj.mibPath;
options.ParentFigure = obj.mibGUI; % handle to mibGUI window to be a parent for progress dialog

% An .xml is either the header of an HDF5 dataset, which the extension routes to,
% or a Thermo Fisher Maps project, which lists image files: ask which of them to
% open, and load those as a plain stack instead (mapsProjectTiles below).
mapsInfo = [];
if isscalar(BatchOpt.Filenames) && endsWith(BatchOpt.Filenames{1}, '.xml', 'IgnoreCase', true)
    xmlError = '';
    if ~isempty(utils.stitch.findMapsProject(BatchOpt.Filenames{1}))
        [mapsFiles, mapsInfo, xmlError] = mapsProjectTiles(BatchOpt.Filenames{1}, obj.mibGUI);
        if isempty(mapsFiles) && isempty(xmlError)    % cancelled
            notify(obj, 'StopProtocol');
            return;
        end
        BatchOpt.Filenames = mapsFiles;
    elseif ~isDatasetHeader(BatchOpt.Filenames{1})
        xmlError = sprintf(['%s\nis neither the header of an HDF5 dataset nor a Thermo Fisher ' ...
            'Maps project, so MIB has no reader for it.'], BatchOpt.Filenames{1});
    end
    if ~isempty(xmlError)
        ErrorDlgOpt.winTitle = 'XML file';
        ErrorDlgOpt.err = xmlError;
        notify(obj, 'ShowErrorDialog', core.ToggleEventData(ErrorDlgOpt));
        notify(obj, 'StopProtocol');
        return;
    end
end
%options.Font = obj.preferences.System.Font; % add font to render dialogs
% init the extension registry
%extReg = io.ExtensionRegistryLoad();
%ext = extReg.getAllowedExtensions('Standard', 'BioFormats', true);

% reader family: prefer the explicit BatchOpt.Reader; fall back to the legacy
% UseBioFormats boolean for back-compatible batch protocols.
if isfield(BatchOpt, 'Reader') && ~isempty(BatchOpt.Reader)
    reader = BatchOpt.Reader;
    if iscell(reader); reader = reader{1}; end
else
    reader = 'Default';
    if BatchOpt.UseBioFormats; reader = 'BioFormats'; end
end

if obj.preferences.System.DeveloperMode
    % report dataset type, reader (+ BioFormats engine) and the first file loaded
    switch reader
        case 'BioFormats'; readerStr = sprintf('BioFormats-%s', io.BioFormats.Config.library());  % mib | matlab
        case 'OpenSlide';  readerStr = 'OpenSlide';
        otherwise;         readerStr = reader;   % 'Default'
    end
    fprintf('models.MibModel.loadImages: [%s/%s] -> %s\n', ...
        obj.I{obj.id}.datasetType, readerStr, BatchOpt.Filenames{1});
end

% find a loader that should be used for this specific dataset mode, selected reader and filename extension
loaderInfo = obj.extensionRegistryLoad.resolveLoader(BatchOpt.Filenames{1}, obj.I{obj.id}.datasetType, reader);
if ischar(loaderInfo)
    ErrorDlgOpt.winTitle = 'io:ExtensionRegistryLoad:NotAllowed';
    ErrorDlgOpt.err = loaderInfo;
    eventdata = core.ToggleEventData(ErrorDlgOpt);
    notify(obj, 'ShowErrorDialog', eventdata);
    notify(obj, 'StopProtocol');
    return;
end

% Bio-Formats readers need Java, which MATLAB R2026b and newer do not bundle;
% check it before the loader is created, as its constructor would otherwise
% throw into the UI callback
if startsWith(string(loaderInfo.loaderId), "BioFormats")
    try
        utils.ensureJavaLibraries({'bioformats'});
    catch err
        ErrorDlgOpt.winTitle = 'Java is missing';
        ErrorDlgOpt.err = err.message;
        ErrorDlgOpt.WindowHeight = 300;
        notify(obj, 'ShowErrorDialog', core.ToggleEventData(ErrorDlgOpt));
        notify(obj, 'StopProtocol');
        return;
    end
end

%% Main loading loop -------------

switch BatchOpt.Mode{1}
    %% 'Combine datasets', 'Load each N-th dataset', 'Load part of dataset', 'Combine files as color channels'
    case {'Combine datasets', 'Load each N-th dataset', 'Load part of dataset', 'Combine files as color channels'}
        if obj.I{BatchOpt.id}.datasetType(1) == 'V' && strcmp(BatchOpt.Mode{1}, 'Combine files as color channels')
            ErrorDlgOpt.winTitle = 'Not implemented!';
            ErrorDlgOpt.WindowHeight = 170;
            toolname = 'The colors can not be combined in the virtual stacking mode.';
            ErrorDlgOpt.err = sprintf('%s\nPlease switch to the memory-resident mode and try again', toolname);
            eventdata = core.ToggleEventData(ErrorDlgOpt);
            notify(obj, 'ShowErrorDialog', eventdata);
            notify(obj, 'StopProtocol');
            return;
        end

        if obj.I{obj.id}.modelExist == 1 && nargin < 3
            dlgText = sprintf(['!!! Warning !!!\nYou are going to load a new dataset!\n\nMeanwhile you have an open model\n' ...
                'would you like to continue?']);
            selection = uiconfirm(obj.mibGUI, ...
                dlgText, 'Load dataset', ...
                'Options', ["Load dataset", "Cancel"], 'DefaultOption', 2, 'CancelOption', 2, ...
                'Icon', 'warning');
            if strcmp(selection, 'Cancel'); return; end
        end

        if strcmp(BatchOpt.Mode{1}, 'Load part of dataset')
            %% 'Load part of dataset' -------------
            options.customSections = 1;     % to load part of the dataset, for AM, TIF and MRC only
            % check for correct extensions
            [~,~,extList] = fileparts(BatchOpt.Filenames);
            if sum(~ismember(lower(unique(extList)), {'.tif', '.tiff', '.am', '.mrc', '.rec', '.st', '.ali', '.preali'})) > 0 && ~options.UseBioFormats
                ErrorDlgOpt.winTitle = 'Wrong format!';
                ErrorDlgOpt.err = 'It is only possible to load part of the dataset for AM, TIF and MRC formats!';
                eventdata = core.ToggleEventData(ErrorDlgOpt);
                notify(obj, 'ShowErrorDialog', eventdata);

                notify(obj, 'StopProtocol');
                return;
            end
        end

        if ~isempty(BatchOpt.BioFormatsIndices)
            options.BioFormatsIndices = str2num(BatchOpt.BioFormatsIndices); %#ok<ST2NM>
        else
            if batchModeSwitch == 1    % batch mode is used
                options.BioFormatsIndices = BatchOpt.BioFormatsIndices;
            end
        end

        % Create file loader
        loader = io.LoaderFactory.create(loaderInfo, options);
        if isempty(loader); notify(obj, 'StopProtocol'); return; end

        % Load metadata (img_info dictionary) and populate structure array with files information (files)
        [img_info, files] = loader.loadMetadata(BatchOpt.Filenames, options);
        if img_info.numEntries == 0
            notify(obj, 'StopProtocol');
            return;
        end

        % main loader for z-stacks
        if strcmp(BatchOpt.Mode{1}, 'Combine files as color channels')
            %% Combine files as color channels ----------------------------
            nFiles = numel(BatchOpt.Filenames);
            [img_temp, img_info] = loader.loadImages(files(1), img_info, options);
            if isempty(img_temp)
                ErrorDlgOpt.winTitle = 'Wrong file!';
                ErrorDlgOpt.err = sprintf('It is not possible to load the dataset as color channels...\nDimensions mismatch or cancelled?');
                eventdata = core.ToggleEventData(ErrorDlgOpt);
                notify(obj, 'ShowErrorDialog', eventdata);
                notify(obj, 'StopProtocol');
                return;
            end

            noColorsInFile = img_info{'Colors'}; % number of color channels in the first file
            noColorsInResult = img_info{'Colors'}*numel(BatchOpt.Filenames); % total number of color channels in the combined file

            img = zeros([img_info{'Height'}, img_info{'Width'}, img_info{'Depth'}, noColorsInResult, img_info{'Time'}], img_info{'imgClass'});
            img(:, :, :, 1:noColorsInFile, :) = img_temp;

            % correct lutColors
            lutColors = zeros(noColorsInResult, 3);
            if isKey(img_info, 'lutColors')
                lutTemp = img_info{'lutColors'};
                lutColors(1:noColorsInFile, :) = lutTemp(1:noColorsInFile);
            end
            % grab view port
            viewPort = struct();
            viewPort.min(1:noColorsInFile) = img_info{"viewPort"}.min;
            viewPort.max(1:noColorsInFile) = img_info{"viewPort"}.max;
            viewPort.gamma(1:noColorsInFile) = img_info{"viewPort"}.gamma; %#ok<STRNU>

            % loop other color channels
            for colChannelId = 2:nFiles
                [img_temp, img_info_temp] = loader.loadImages(files(colChannelId), img_info, options);
                if isempty(img_temp)
                    ErrorDlgOpt.winTitle = 'Wrong file!';
                    ErrorDlgOpt.err = sprintf('It is not possible to load the dataset as color channels...\nDimensions mismatch or cancelled?');
                    eventdata = core.ToggleEventData(ErrorDlgOpt);
                    notify(obj, 'ShowErrorDialog', eventdata);
                    notify(obj, 'StopProtocol');
                    return;
                end

                if img_info{'Height'} ~= img_info_temp{'Height'} || img_info{'Width'} ~= img_info_temp{'Width'} || ...
                        img_info{'Depth'} ~= img_info_temp{'Depth'} || img_info{'Time'} ~= img_info_temp{'Time'}

                    ErrorDlgOpt.winTitle = 'Dimensions mismatch!';
                    ErrorDlgOpt.err = sprintf('Dimensions mismatch!\nWhen combining colors please make sure that your images have the same Height, Width, Depth and Time dimensions');
                    eventdata = core.ToggleEventData(ErrorDlgOpt);
                    notify(obj, 'ShowErrorDialog', eventdata);

                    notify(obj, 'StopProtocol');
                    return;
                end

                startChannel = (colChannelId - 1) * noColorsInFile + 1;
                endChannel   = colChannelId * noColorsInFile;

                img(:, :, :, startChannel:endChannel,:) = img_temp;
                if isKey(img_info_temp, 'lutColors')
                    lutTemp = img_info_temp{'lutColors'};
                    lutColors(startChannel:endChannel, :) = lutTemp(1:noColorsInFile);
                end
                % update viewport
                viewPort.min(startChannel:endChannel) = img_info{"viewPort"}.min;
                viewPort.max(startChannel:endChannel) = img_info{"viewPort"}.max;
                viewPort.gamma(startChannel:endChannel) = img_info{"viewPort"}.gamma; %#ok<STRNU>
            end

            % update img_info
            img_info{'ColorType'} = 'multichannel';
            if isKey(img_info, 'lutColors')
                img_info{'lutColors'} = lutColors;
            end
            img_info{'Colors'} = noColorsInResult;
            img_info{'viewPort'} = viewPort;
        else
            %% Combine datasets
            if options.customSections && isfield(obj.sessionSettings, 'customSections')
                % obj.sessionSettings.customSections - has the previously defined subvolume to load
                options.customSectionsSettings = obj.sessionSettings.customSections;
            end

            % Show background color dialog if images have different XY dimensions or color count
            if numel(unique([files.height])) > 1 || numel(unique([files.width])) > 1 || numel(unique([files.color])) > 1
                if ~isfield(options, 'BackgroundColorIntensity')
                    switch files(1).imgClass
                        case {'single', 'double'}
                            % floating point datasets are converted to uint16 during loading
                            maxInt = double(intmax('uint16'));
                        otherwise
                            maxInt = double(intmax(files(1).imgClass));
                    end
                    dlgOpt.Icon = 'puffin_warning';
                    dlgOpt.HeaderLines = 5;
                    dlgOpt.WindowHeight = 200;
                    answer = utils.dlgs.inputSingleDlg(obj.getProgressBarParent(), ...
                        sprintf('The XY dimensions or number of color channels mismatch!\nContinue anyway?\n\nEnter the background color intensity (0-%d):', maxInt), ...
                         struct('Value', maxInt, 'Limits', [0 maxInt], 'Step', 1, 'Round', true, 'ValueDisplayFormat', '%d'), ...
                         'Dimensions mismatch', dlgOpt);
                    if isempty(answer)
                        notify(obj, 'StopProtocol');
                        return;
                    end
                    [files.backgroundColor] = deal(answer);
                else
                    [files.backgroundColor] = deal(options.BackgroundColorIntensity);
                end
            end

            % Load images
            [img, img_info] = loader.loadImages(files, img_info, options);
            if isempty(img)
                ErrorDlgOpt.winTitle = 'Wrong file!';
                ErrorDlgOpt.err = sprintf('It is not possible to load the dataset...\nDimensions mismatch or cancelled?');
                eventdata = core.ToggleEventData(ErrorDlgOpt);
                notify(obj, 'ShowErrorDialog', eventdata);
                
                notify(obj, 'StopProtocol');
                return;
            end

            % store the selection for subvolume to load to reuse next time
            if options.customSections && isfield(files, 'xMin')
                obj.sessionSettings.customSections.xMin = files(1).xMin;
                obj.sessionSettings.customSections.xMax = files(1).xMax;
                obj.sessionSettings.customSections.yMin = files(1).yMin;
                obj.sessionSettings.customSections.yMax = files(1).yMax;
                obj.sessionSettings.customSections.zMin = files(1).zMin;
                obj.sessionSettings.customSections.zMax = files(1).zMax;
                obj.sessionSettings.customSections.xyStep = files(1).xyStep;
            end
        end

        % % check that Zarr is opened in correct mode
        % if isscalar(BatchOpt.Filenames) && isfolder(BatchOpt.Filenames{1})
        %     [~, ~, ext] = fileparts(BatchOpt.Filenames{1}); % get extension
        %     if ismember(ext, {'.zarr', '.zarr2', '.zarr3'}) 
        %         % init python environment
        %         if isempty(obj.pythonEnv)
        %             try
        %                 obj.pythonEnv = pyenv( ...
        %                     'Version', obj.preferences.ExternalDirs.PythonInstallationPath, ...
        %                     'ExecutionMode', 'OutOfProcess');     % InProcess or OutOfProcess
        %             catch err
        %                 if strcmp(err.identifier, 'MATLAB:Pyenv:PythonLoaded')
        %                     terminate(pyenv);
        %                     obj.pythonEnv = pyenv( ...
        %                         'Version', obj.preferences.ExternalDirs.PythonInstallationPath, ...
        %                         'ExecutionMode', 'OutOfProcess');     % InProcess or OutOfProcess
        %                 end
        %             end
        %         end
        %     end
        % end

        %options.virtual = strcmp(obj.I{BatchOpt.id}.datasetType, 'Virtual');
        
        % enable fast panning mode for ome-zarr
        if isKey(img_info, 'Pyramid')
            % set the pan mode to the fast-pan
            Options.button = 'fastpan';
            Options.state = true;
            eventdata = core.ToggleEventData(Options);
            notify(obj, 'UpdateToolbar', eventdata);
            %obj.mibView.handles.toolbarFastPanMode.State = 'on'; 
        end

        % Maps keeps the scale in the project, not in the tiles.
        if ~isempty(mapsInfo)
            pixSize = utils.defaults.initializePixSize();
            if isKey(img_info, 'pixSize'); pixSize = img_info{'pixSize'}; end
            pixSize.x = mapsInfo.pixelSizeUm;
            pixSize.y = mapsInfo.pixelSizeUm;
            pixSize.z = mapsInfo.zSizeUm;
            pixSize.units = 'um';
            img_info{'pixSize'} = pixSize;
            img_info{'Filename'} = mapsInfo.filename;
        end

        % Honour preferences.System.EnableSelection, as MIB2 did in
        % mibFilesListbox_Callback. Omitting the argument here made every file load
        % default to true, which left the preference doing nothing on the only path
        % most users take and allocated the labels layer even for browse-only work.
        % The empty datasetType keeps the current one, as before.
        obj.I{BatchOpt.id}.initialize(img, img_info, [], [], obj.preferences.System.EnableSelection);

        % Pass BioFormats memoizer path to virtual image so BioFormatsVirtualLoader
        % can open readers without access to MibDataset.bioFormatsMemoizerMemoDir
        if obj.I{BatchOpt.id}.datasetType(1) == 'V'
            obj.I{BatchOpt.id}.image.bioFormatsMemoizerMemoDir = options.bioFormatsMemoizerMemoDir;
        end

        % explicitly sync slices{4} to the new image color count before
        % notifying, so that getRGBimage never indexes lutColors out of bounds
        % when the previously loaded dataset had more color channels
        if obj.I{BatchOpt.id}.useLUT
            obj.I{BatchOpt.id}.slices{4} = 1:obj.I{BatchOpt.id}.image.colors;
        else
            obj.I{BatchOpt.id}.slices{4} = 1:min([obj.I{BatchOpt.id}.image.colors 3]);
        end

        notify(obj, 'NewDataset');   % notify mibController about a new dataset; see function obj.Listner2_Callback for details
        
        obj.I{BatchOpt.id}.lastSegmSelection = [2 1];  % last selected contour for use with the 'e' button
        
        % update list of recent directories
        dirPos = ismember(obj.preferences.System.Dirs.RecentDirs, BatchOpt.DirectoryName{1});
        if sum(dirPos) == 0
            % add directory to the list
            obj.preferences.System.Dirs.RecentDirs = [obj.currentDirectory obj.preferences.System.Dirs.RecentDirs];    % add the new folder to the list of folders
            if numel(obj.preferences.System.Dirs.RecentDirs) > obj.preferences.System.Dirs.RecentDirsNumber    % trim the list
                obj.preferences.System.Dirs.RecentDirs = obj.preferences.System.Dirs.RecentDirs(1:obj.preferences.System.Dirs.RecentDirsNumber);
            end
            notify(obj, 'UpdateRecentDirsList'); % update the list of recent directories under Open Image button
        elseif dirPos(1) ~= 1
            % re-sort the list and put the opened folder to the top of the list
            obj.preferences.System.Dirs.RecentDirs = [obj.preferences.System.Dirs.RecentDirs(dirPos==1) obj.preferences.System.Dirs.RecentDirs(dirPos==0)];
            notify(obj, 'UpdateRecentDirsList'); % update the list of recent directories under Open Image button
        end
        
        % count user's points
        obj.preferences.Users.Tiers.numberOfLoadedDatasets = obj.preferences.Users.Tiers.numberOfLoadedDatasets+1;
        notify(obj, 'UpdateUserScore');     % update score using default obj.preferences.Users.singleToolScores increase
    case 'Insert into open dataset'
        %% Insert into open dataset -------------
        virtualMode = obj.I{BatchOpt.id}.datasetType(1) == 'V';
        if batchModeSwitch == 0
            dlgOptions = struct;
            header = 'Where the new dataset should be inserted?';
            dlgOptions.HeaderLines = 1;
            prompts = {'Dimension:'; ...
                sprintf('Position\n1 - beginning of the open dataset\n0 - end of the open dataset\nor type any number to define position')};
            defAns = {{'depth', 'time', 1}; struct('Spinner', true, 'Value', 0, 'Limits', [0 obj.I{obj.id}.dim_yxzct(3)], 'Step', 1, 'Round', true)};
            dlgOptions.LabelPosition = 'top';
            dlgOptions.WindowHeight = 230;
            dlgOptions.mibPath = obj.mibPath;
            dlgOptions.Focus = 2; % focus on the edit field
            answer = utils.dlgs.inputUniversalDlg(options.ParentFigure, header, ...
                            prompts, defAns, 'Insert dataset', dlgOptions);
            if isempty(answer); return; end
            options.dim = answer{1};
            insertPosition = answer{2};
        else
            insertPosition = str2double(BatchOpt.InsertDatasetPosition);
            options.dim = BatchOpt.InsertDatasetDimension{1};
            options.bgColor = str2double(BatchOpt.InsertDatasetPosition);
        end
        
        % Create file loader
        loader = io.LoaderFactory.create(loaderInfo, options);
        if isempty(loader); notify(obj, 'StopProtocol'); return; end
        % options.virtual = virtualMode;
        [img_info, files] = loader.loadMetadata(BatchOpt.Filenames, options);
        [img, img_info] = loader.loadImages(files, img_info, options);
        obj.I{obj.id}.insertSlice(img, insertPosition, img_info, options);
        
        if obj.I{BatchOpt.id}.useLUT
            obj.I{BatchOpt.id}.slices{4} = 1:obj.I{BatchOpt.id}.image.colors;
        else
            obj.I{BatchOpt.id}.slices{4} = 1:min([obj.I{BatchOpt.id}.image.colors 3]);
        end
        notify(obj, 'NewDataset');   % notify MibController about a new dataset; see function MibController.listener_newDataset for details
    case {'Add as new color channel', 'Add each N-th dataset as new color channel'}
        %% Add as new color channel / Add each N-th dataset as new color channel
        if obj.I{BatchOpt.id}.datasetType(1) == 'V'
            ErrorDlgOpt.winTitle = 'Not implemented!';
            ErrorDlgOpt.WindowHeight = 170;
            ErrorDlgOpt.err = sprintf('The color channels can not be added in the virtual stacking mode.\nPlease switch to the memory-resident mode and try again');
            eventdata = core.ToggleEventData(ErrorDlgOpt);
            notify(obj, 'ShowErrorDialog', eventdata);
            notify(obj, 'StopProtocol');
            return;
        end

        % Create file loader and load images
        loader = io.LoaderFactory.create(loaderInfo, options);
        if isempty(loader); notify(obj, 'StopProtocol'); return; end
        [img_info, files] = loader.loadMetadata(BatchOpt.Filenames, options);
        if img_info.numEntries == 0; notify(obj, 'StopProtocol'); return; end
        [img, img_info] = loader.loadImages(files, img_info, options);
        if isempty(img); notify(obj, 'StopProtocol'); return; end

        lutColors = NaN;
        if isKey(img_info, 'lutColors')
            lutTemp = img_info{'lutColors'};
            lutColors = lutTemp(1:img_info{'Colors'}, :);
        end

        addOpts.ParentFigure = options.ParentFigure;
        addOpts.showWaitbar  = options.waitbar;
        result = obj.I{BatchOpt.id}.image.addColorChannel(img, NaN, lutColors, addOpts);
        if result == 0; notify(obj, 'StopProtocol'); return; end

        % update displayed color channels
        if obj.I{BatchOpt.id}.useLUT
            obj.I{BatchOpt.id}.slices{4} = 1:obj.I{BatchOpt.id}.image.colors;
        else
            obj.I{BatchOpt.id}.slices{4} = 1:min([obj.I{BatchOpt.id}.image.colors 3]);
        end
        notify(obj, 'NewDataset');
end

toc
end

% =========================================================================
function [filenames, mapsInfo, errorText] = mapsProjectTiles(projectFile, parentFigure)
% MAPSPROJECTTILES - Image files of a Maps project chosen to open as a stack.
%
% Shows utils.dlgs.selectMapsTileSetsDlg in its 'open' mode and lists the image
% files of the choice in stack order: tile set by tile set, then tile by tile in
% the order of utils.stitch.readMapsProject (row by row), and for a multi-plane
% tile set each tile's planes in turn. With one tile per tile set, only the tile
% at the chosen row and column; tile sets without it are left out (the dialog
% says how many).
%
% Output Arguments:
%   - **filenames** - [cell] full paths, ``{}`` when cancelled or on an error
%   - **mapsInfo** - [struct] ``.pixelSizeUm``, ``.zSizeUm`` and ``.filename``,
%     the name the dataset gets: the chosen tile set or group, as a .tif in the
%     project folder (a tile's own name would invite saving over the tile)
%   - **errorText** - [char] why nothing can be opened, '' otherwise: the project
%     cannot be read, or images are missing from the disk
filenames = {};
mapsInfo = [];
errorText = '';
try
    project = utils.stitch.readMapsProject(projectFile);
catch readError
    errorText = readError.message;
    return;
end
[chosenTileSets, sectionThickness, tileChoice] = utils.dlgs.selectMapsTileSetsDlg( ...
    parentFigure, project, struct('purpose', 'open'));
if isempty(chosenTileSets); return; end

tileSetIdx = utils.stitch.matchMapsTileSets(project, chosenTileSets);
fileLists = cell(numel(tileSetIdx), 1);
for listIdx = 1:numel(tileSetIdx)
    tileSet = project.tileSets(tileSetIdx(listIdx));
    tiles = tileSet.tiles;
    if strcmp(tileChoice.mode, 'single')
        tiles = tiles([tiles.row] == tileChoice.row & [tiles.col] == tileChoice.col);
    end
    if isempty(tiles); continue; end
    names = vertcat(tiles.files).';      % planes x tiles: each tile's planes in turn
    names = names(:);
    names = names(~cellfun(@isempty, names));
    % One folder listing finds missing files without touching each of them.
    folderContents = dir(tileSet.folder);
    isMissing = ~ismember(names, {folderContents.name});
    if any(isMissing)
        errorText = sprintf(['%d of the %d images of "%s" are missing, for example:\n  %s\n' ...
            'They are looked up relative to the folder holding the project file.'], ...
            nnz(isMissing), numel(isMissing), tileSet.path, fullfile(tileSet.folder, names{find(isMissing, 1)}));
        return;
    end
    fileLists{listIdx} = fullfile(tileSet.folder, names);
end
filenames = vertcat(fileLists{:});

firstSet = project.tileSets(tileSetIdx(1));
mapsInfo.pixelSizeUm = firstSet.pixelSizeUm;
if isscalar(tileSetIdx) && numel(firstSet.planes) > 1
    mapsInfo.zSizeUm = firstSet.planeSpacingUm;     % a volume records its spacing
elseif sectionThickness > 0
    mapsInfo.zSizeUm = sectionThickness;
else
    mapsInfo.zSizeUm = firstSet.pixelSizeUm;
end
selectionLines = strsplit(chosenTileSets, newline);
selectionParts = strsplit(selectionLines{1}, '\\');
mapsInfo.filename = fullfile(project.folder, [selectionParts{end}, '.tif']);
end

% =========================================================================
function tf = isDatasetHeader(xmlFile)
% ISDATASETHEADER - Is this .xml the header of an HDF5 dataset (MIB or
% BigDataViewer)? Both describe the data in a SequenceDescription element near the
% top; only the start of the file is read.
tf = false;
fileId = fopen(xmlFile, 'r');
if fileId < 0; return; end
closeFile = onCleanup(@() fclose(fileId));
headText = fread(fileId, [1, 65536], '*char');
tf = contains(headText, '<SequenceDescription');
end
