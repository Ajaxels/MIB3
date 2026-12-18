function initialize(obj, img, meta, datasetType, modelType, enableSelection)
    % INITIALIZE - init MibDataset class and set all elements of the class to default values.
    %
    % Syntax:
    %   .. code-block:: matlab
    %
    %       obj.initialize(img, meta, datasetType, modelType, enableSelection)
    %
    % Input Arguments:
    %   - **img** - matrix with the image to initialize the class, can be empty
    %   - **meta** - a dictionary with default settings for the class, can be empty;
    %     the following fields are used:
    %
    %     - ``.filename`` - full path to the dataset
    %     - ``.sliceName`` - cell array with slice names, can be empty
    %     - ``.lutColors`` - matrix with LUT colors (colChannel × R G B) in range 0-1
    %     - ``.pixSize`` - structure with physical voxel size:
    %
    %       - ``.x`` - physical width of a pixel
    %       - ``.y`` - physical height of a pixel
    %       - ``.z`` - physical thickness of a pixel
    %       - ``.t`` - time between the frames for 2D movies
    %       - ``.tunits`` - time units
    %       - ``.units`` - physical units for x, y, z; possible values: ``m``, ``cm``, ``mm``, ``um``, ``nm``
    %
    %     - ``.viewPort`` - structure with viewing parameters:
    %
    %       - ``.min`` - vector with minimal value for intensity stretching per color channel
    %       - ``.max`` - vector with maximal value for intensity stretching per color channel
    %       - ``.gamma`` - vector with gamma factor for contrast adjustment per color channel
    %
    %   - **datasetType** - [char] type of the dataset, one of:
    %
    %     - ``'Standard'`` - *(default)* standard image loaded to memory completely
    %     - ``'Virtual'`` - virtual dataset loaded upon demand
    %     - ``'BigData'`` - big-data compatible dataset
    %
    %   - **modelType** - type of the labels layer; when empty, ``'imageOnly'`` is used:
    %
    %     - ``'imageOnly'`` - *(default)* init with the provided image, keep other layers as NaN
    %     - ``'labels'`` - init with model with 255 materials; ``obj.mask``, ``obj.selection`` have the same dimensions as labels
    %     - ``'labels63'`` - init with model with 63 materials; ``obj.mask``, ``obj.selection`` are NaN
    %     - ``'labels16383'`` - init with the packed uint16 instance model (16383 objects); ``obj.mask``, ``obj.selection`` are NaN
    %
    %   - **enableSelection** - a logical (true/false) switch to enable/disable
    %     the selection layer; when ``false`` the labels container is left empty
    %     (``obj.labels.exists == false``) and no memory is allocated for it, so a
    %     browse-only dataset costs only the image itself. Turning the layer back
    %     on (Preferences -> Enable selection) allocates ``labels.data`` then
    %

    if nargin < 6 || isempty(enableSelection); enableSelection = true; end
    if nargin < 5; modelType = []; end
    if nargin < 4 || isempty(datasetType); datasetType = obj.datasetType; end
    if nargin < 3; meta = []; end
    if nargin < 2; img = []; end
    
    if isempty(modelType); modelType = 'imageOnly'; end

    % init meta as empty dictionary
    if isempty(meta)
        meta = core.MibImage.initializeImgInfo();
    else
        % update meta dictionary, filling any missing keys with defaults
        metaDefault = core.MibImage.initializeImgInfo();
        meta = utils.concatenateDictionaries(metaDefault, meta);
    end

    % close open bio-format / virtual readers (Virtual and BigData both use
    % on-demand readers), otherwise the files stay locked
    if ~isempty(obj.datasetType) && any(obj.datasetType(1)==['V' 'B']); obj.closeVirtualDataset();  end

    % Build the image and labels layers into local variables and install them
    % only after every constructor has succeeded. Assigning obj.image = NaN up
    % front (as it was done before) left the container permanently broken when
    % the image layer failed to build or when datasetType was not recognised:
    % obj.image stayed a double and every later obj.image.<...> access threw
    % "Dot indexing is not supported for variables of type double", which also
    % broke unrelated tools scanning all containers (link views, sync, duplicate)
    newLabels = NaN;    % stays NaN for an unrecognized modelType, as before

    switch datasetType
        case 'Standard'
            newImage = core.MibImage(img, meta);
            % Build metadata matching the image dimensions for label layers
            labelsMeta = core.MibImage.initializeImgInfo( ...
                'pixSize',   newImage.pixSize, ...
                'Height',    newImage.height, ...
                'Width',     newImage.width,  ...
                'Depth',     newImage.depth,  ...
                'Time',      newImage.time,   ...
                'Colors',    1, ...
                'SliceSize', newImage.sliceSize);
            labelsDims = [newImage.height, newImage.width, newImage.depth, 1, newImage.time];
            % A zero-filled labels layer costs as much memory as a single-color copy
            % of the image, so a browse-only dataset (enableSelection == false) gets
            % an empty container instead: same class, obj.labels.exists == false, no
            % allocation. That is what switching the selection layer off is for, and
            % on a large stack the saving decides whether the image fits at all.
            % MIB2 did the same - mibImage.clearContents left model/selection/maskImg
            % as NaN whenever enableSelection was 0. The layer is allocated later by
            % createModel, or by Preferences when selection is switched back on.
            if enableSelection
                % one array only: even an unused one is reserved, tens of GB for a large image
                switch modelType
                    case 'labels';      labelsData = zeros(size(img), 'uint8');
                    case 'labels16383'; labelsData = zeros(labelsDims, 'uint16');
                    otherwise;          labelsData = zeros(labelsDims, 'uint8');
                end
            else
                labelsData = [];
            end
            switch modelType
                case 'imageOnly'
                    % Allocate a zero-filled MibLabels63 so that selection/mask
                    % layers are immediately usable (e.g. brush tool) without
                    % requiring an explicit createModel call first.
                    newLabels = core.MibLabels63(labelsData, labelsMeta);
                case 'labels'
                    newLabels = core.MibLabels(labelsData, meta);
                case 'labels63'
                    newLabels = core.MibLabels63(labelsData, labelsMeta);
                case 'labels16383'
                    % packed uint16 instance model; an empty container still gets the layout
                    newLabels = core.MibLabels63(cast(labelsData, 'uint16'), labelsMeta);
                    newLabels.setLayout('uint16');
                    newLabels.materialNames  = {'1'; '2'};
                    newLabels.materialColors = rand(65535, 3);
            end
        case 'Virtual'
            newImage = core.MibVirtualImage(img, meta);
            newLabels = core.MibLabels63(zeros([], 'uint8'), meta);

        case 'BigData'
            % BigData reads on demand from a pyramidal OME-Zarr v3 dataset.
            % The image reader reuses the Virtual zarr path (MibBigDataImage
            % subclasses MibVirtualImage). The labels layer is a placeholder
            % empty MibLabels63; a disk-backed pyramidal model is created on
            % demand when the user starts segmentation (Phase 2).
            newImage = core.MibBigDataImage(img, meta);
            % the source store is opened locked: browsing and segmenting do not
            % write to it, only the voxel-size and bounding-box updates do, and
            % those ask first while it is locked (see core.MibImage.lockedState)
            newImage.lockedState = true;
            newLabels = core.MibLabels63(zeros([], 'uint8'), meta);
            % BigData opens browse-only: there is no in-memory selection/model
            % layer until a disk-backed model is created (createModel) or loaded
            % (loadModel), both of which set enableSelection = true. Forcing it
            % false here (regardless of the caller / preferences) prevents the
            % segmentation tools from acting on a non-existent selection layer.
            enableSelection = false;
        otherwise
            error('MIB:MibDataset:unknownDatasetType', ...
                'core.MibDataset.initialize: unknown dataset type "%s"! Expected "Standard", "Virtual", or "BigData"', ...
                string(datasetType));
    end

    % install the new layers; from here on the container is fully consistent
    obj.image = newImage;
    obj.labels = newLabels;
    obj.mask = core.MibLabels([], meta);
    obj.selection = core.MibLabels([], meta);

    % update the dataset type
    obj.datasetType = datasetType;

    % Initialise mask filename from the image filename so that saveMask /
    % loadMask can resolve a sensible default path without extra logic.
    % Use 'Mask_<stem>.mask' alongside the image file; skip for the
    % placeholder 'none.tif' that represents an empty dataset slot.
    if ~strcmp(obj.image.filename, 'none.tif')
        [imgPath, imgStem] = fileparts(obj.image.filename);
        derivedMaskFilename = fullfile(imgPath, ['Mask_' imgStem '.mask']);
        obj.image.maskFilename = derivedMaskFilename;
        if isprop(obj.labels, 'maskFilename')
            obj.labels.maskFilename = derivedMaskFilename;
        end
        obj.mask.filename = derivedMaskFilename;
    end

    % ---------- main layers ----------
    obj.annotations = core.Annotations;     % handle to class for keeping annotations
    obj.lines3D = core.Lines3D;             % handle to class for keeping 3D Lines and skeletons
    obj.measure = core.Measurements(obj);   % handle to class to keep measurements
    obj.hROI = core.RoiRegion(obj);         % handle to ROI class, core.RoiRegion
    
    % ---------- other properties ----------
    % a vector [min, max] with minimal and maximal coordinates of
    % the axes X of the 'obj.cImageDoc{setId}.handles.imViewAxes' axes; use @code obj.mibModel.getAxesLimits() @endcode to read this property
    obj.axesX = NaN;    
    
    % a vector [min, max] with minimal and maximal coordinates of
    % the axes Y of the 'obj.cImageDoc{setId}.handles.imViewAxes' axes; use @code obj.mibModel.getAxesLimits() @endcode to read this property
    obj.axesY = NaN;    
    
    % a variable to hold a status of the block mode (obj.handles.qab.blockMode), true - enabled, false - disabled
    obj.blockModeSwitch = false;

    % a vector to remember last selected slice number of each 'yx', 'zx', 'zy' planes,
    % @note dimensions: @code [1 1 1] @endcode
    obj.current_yxz = [1 1 1];  

    % switch (0/1) to enable or not the selection, mask, model layers
    obj.enableSelection = enableSelection;
                        
    % a vector with 2 elements of two previously selected materials for use with the 'e' key shortcut
    obj.lastSegmSelection = [2 1];
                        
    % magnification factor for the datasets, 1=100%, 1.5 = 150%; use @code mibModel.getMagFactor() @endcode to read this property
    obj.magFactor = 1;  

    % a switch to indicate presence of the 'Mask' layer. Can be 0 (no mask) or 1 (mask exist)
    obj.maskExist = false;

    % Statistics for the 'Mask' layer with the 'PixelList' info returned by 'regionprops' Matlab function
    obj.maskStats = []; 
    
    % a switch to indicate presence of the 'Model' layer. Can be 0 (no model) or 1 (model exist)
    obj.modelExist = false; 
    
    % Orientation of the currently shown dataset,
    % @li @b 3 = the 'yz' plane, @b default
    % @li @b 1 = the 'zx' plane
    % @li @b 2 = the 'zy' plane
    obj.orientation = 3;    

    % a switch indicating the value of the obj.view.handles.panels.segmentation.handles.restrictMask
    obj.restrictSelectionToMask = false;
                        
    % a switch indicating the value of the obj.view.handles.panels.segmentation.handles.restrictMaterial
    obj.restrictSelectionToMaterial = false;
          
    % show or not ROI on the image axes
    obj.roiShow = false;

    % limit operations to the selected ROI(s); independent of roiShow
    obj.restrictToROI = false;

    % index of selected Add to Material, where the Selection layer
    % should be targeted, assigned in the AddTo column of the obj.view.handles.panels.segmentation.handles.materialsTable
    % @b 1 - Mask; @b 2 - Exterior; @b 3 - first material of the model, @b 4 - second material etc
    obj.selectedAddToMaterial = 1;
                        
    % color channel selected in the Color channel dropdown (obj.view.handles.panels.selection.handles.colChannel) of the
    % Selection panel. 0 - all colors, 1, 2 - 1st, 2nd ...
    obj.selectedColorChannel = 1;
                        
    obj.selectedMaterial = 1;   % index of material selected in the obj.view.handles.panels.segmentation.handles.materialsTable: @b 1 - Mask; @b 2 - Exterior; @b 3 - first material of the model, @b 4 - second material etc
    
    % index into hROI.Data of the ROI to display; 0 -> show all ROIs,
    % >0 -> show only that specific ROI index
    obj.selectedROI = 0;
    
    % Allocate slices
    % coordinates of the shown part of the dataset
    % @note dimensions are @code ([height, width, depth, color, time],[min max]) @endcode
    % @li (1,[min max]) - height
    % @li (2,[min max]) - width
    % @li (3,[min max]) - depth
    % @li (4,[min max]) - colors , array of color channels to show, for example [1, 3, 4]
    % @li (5,[min max]) - t - time point
    obj.slices{1} = [1, 1];
    obj.slices{2} = [1, 1];
    obj.slices{3} = [1, 1];
    obj.slices{4} = 1:obj.image.colors;
    obj.slices{5} = [1 1];
    
    obj.showAllMaterials = true; % show all materials of the model in the image view axes

    % use or not LUT for visualization of image, a number @b false - do not use; @b true - use a status of obj.view.handles.panels.selection.handles.lutColors
    obj.useLUT = false;
                        
    % update additional properties
    obj.setPixSize(meta{'pixSize'});
    obj.dim_yxzct  = obj.image.dim_yxzct;
    % boundingBox and actionLog are owned by obj.image (core.MibImage).
    % They are parsed from meta{'ImageDescription'} inside MibImage.initialize()
    % and accessed here as obj.image.boundingBox / obj.image.actionLog.

end
