function segmentationSAM2(obj, extraOptions, BatchOptIn)
% SEGMENTATIONSAM2 - Perform segmentation using Segment Anything Model 2 (SAM2).
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.segmentationSAM2()
%      obj.segmentationSAM2(extraOptions)
%      obj.segmentationSAM2(extraOptions, BatchOptIn)
%
% Perform segmentation using Segment Anything Model 2. See https://github.com/facebookresearch/segment-anything-2
%
% Input Arguments:
%   - **extraOptions** *(optional)* - [struct] structure with additional options:
%
%     - ``.addNextMaterial`` - [logical] switch to add next material for "add, +next material" mode
%
%   - **BatchOptIn** *(optional)* - [struct|NaN] batch processing mode;
%     when ``NaN``, returns default structure via "syncBatch" event.
%     See Declaration of BatchOpt structure below for details; function
%     variables are preferred over BatchOptIn variables:
%
%     - ``.Method`` - [char] specify how SAM2 should execute:
%
%       - ``'Interactive'`` - add points interactively
%       - ``'Interactive 3D'`` - add points for 3D video segmentation
%       - ``'Landmarks'`` - process placed points all at once
%       - ``'Automatic everything'`` - automatically segment all objects of the
%         slices into an instance model, each object with its own index.
%         The slices are processed in tiles of 1024 x 1024 pixels at the scale
%         of the current zoom (at most 2x upsampling), so large volume-EM slices
%         keep their small objects; in the ROI mode only the area under the ROIs
%         is processed. ``.Destination`` is not used: the result always goes to
%         the labels layer. Run from the panel, a confirmation dialog shows the
%         zoom, area, slices and tiles (localConfirmAutomatic) and, when there
%         is no model, asks for the type of the new one; a batch run is not
%         asked and a Standard dataset without a model gets 4294967295 (a
%         BigData dataset needs a model). An existing model must already be an
%         instance model (16383/65535/4294967295, BigData 16383/1073741823).
%         BigData works in the XY orientation. See localAutomaticEverything
%         for the details
%
%     - ``.Dataset`` - [char] segment current slice (``'2D, Slice'``), stack (``'3D, Stack'``), or whole dataset (``'4D, Dataset'``)
%     - ``.Destination`` - [char] MIB layer for results: ``'selection'``, ``'mask'``, or ``'labels'``
%     - ``.Mode`` - [char] how the result is combined with the destination layer:
%       ``'replace'``, ``'add'`` or ``'subtract'``. For ``'Automatic everything'``,
%       ``'replace'`` replaces the labels of the processed area, ``'add'`` writes the
%       new objects to unlabeled pixels only, and ``'subtract'`` is refused
%     - ``.showWaitbar`` - [logical] show progress bar during execution
%
% Output Arguments:
%   (none)
%
% **Example** - perform segmentation:
%
%   .. code-block:: matlab
%
%      obj.segmentationSAM2(extraOptions);
%

if nargin < 2; extraOptions = []; end

if isempty(extraOptions); extraOptions = struct(); end
if ~isfield(extraOptions, 'addNextMaterial'); extraOptions.addNextMaterial = true; end

%% Declaration of the BatchOpt structure
BatchOpt = struct();
BatchOpt.id = obj.mibModel.getActiveId();   % optional, id
BatchOpt.Method = {obj.mibController.cSegmentation.handles.samMethod.Value};
BatchOpt.Method{2} = {'Interactive', 'Interactive 3D', 'Landmarks', 'Automatic everything'};
BatchOpt.Dataset = {obj.mibController.cSegmentation.handles.samDataset.Value};
BatchOpt.Dataset{2} = {'2D, Slice', '3D, Stack', '4D, Dataset'};
BatchOpt.Destination = {obj.mibController.cSegmentation.handles.samDestination.Value};
BatchOpt.Destination{2} = {'selection', 'mask', 'labels'};
BatchOpt.Mode = {obj.mibController.cSegmentation.handles.samMode.Value};
BatchOpt.Mode{2} = {'replace', 'add', 'subtract'};
BatchOpt.showWaitbar = true;   % show or not the waitbar

BatchOpt.mibBatchSectionName = 'Panel -> Segmentation';    % section name for the Batch
BatchOpt.mibBatchActionName = 'Segment-anything model';

% tooltips that will accompany the BatchOpt
BatchOpt.mibBatchTooltip.Method = sprintf('Specify method how SAM should be executed');
BatchOpt.mibBatchTooltip.Dataset = sprintf('Apply SAM for the current slice (2D, Slice), current stack (3D, Stack) or the whole dataset(4D, Dataset)');
BatchOpt.mibBatchTooltip.Destination = sprintf('Destination layer for the results');

% do backup of the current state
doBackup = true;

%% Batch mode check actions
if nargin == 3  % batch mode
    if isstruct(BatchOptIn) == 0
        if isnan(BatchOptIn)     % when varargin{3} == NaN return possible settings
            % trigger syncBatch event to send BatchOptInOut to mibBatchController
            BatchOpt = rmfield(BatchOpt, 'id');     % remove id field
            eventdata = core.ToggleEventData(BatchOpt);
            notify(obj.mibModel, 'SyncBatch', eventdata);
        else
            utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), sprintf('A structure as the 3rd parameter is required!'), 'Error');
        end
        return;
    else
        % add/update BatchOpt with the provided fields in BatchOptIn
        % combine fields from input and default structures
        BatchOpt = utils.updateBatchOptCombineFields_Shared(BatchOpt, BatchOptIn);
    end
    if ismember(BatchOpt.Method{1}, {'Interactive'})
        dlgOpt.MsgBoxOnly = true;
        header = sprintf('"%s" mode is not available in the batch processing mode!', BatchOpt.Method{1});
        dlgOpt.HeaderLines = 2;
        utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'Error', dlgOpt);
        return;
    end
end

dataset = obj.mibModel.I{BatchOpt.id};
selectedColorChannel = dataset.selectedColorChannel; % 0 - all, otherwise 1,2,3...

% Virtual stacking is browse-only and has no on-disk model - not supported.
% BigData IS supported: the on-demand image reader feeds SAM, and results are
% written through setData2D/setData3D, which route to the disk-backed 63-class
% model store (setData63) - exactly like the brush.
if dataset.datasetType(1) == 'V'
    dlgOpt.MsgBoxOnly = true;
    dlgOpt.Icon = 'puffin_warning';
    header = sprintf('The segment-everything-2 model is not yet available in the virtual stacking mode!\nPlease switch to the memory-resident or BigData mode and try again');
    dlgOpt.HeaderLines = 3;
    utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'Not implemented', dlgOpt);
    return;
end

% BigData-specific restrictions. All methods read the image at the displayed
% pyramid level (via getData2D/getData3D + the injected magFactor) and write
% through setData2D/setData3D, which route to the disk-backed model store
% (setData63) like the brush. 'Automatic everything' reads and writes tile by
% tile in the XY orientation (see localAutomaticEverything).
if dataset.datasetType(1) == 'B'
    if strcmp(BatchOpt.Method{1}, 'Automatic everything') && dataset.orientation ~= 3
        dlgOpt.MsgBoxOnly = true;
        dlgOpt.Icon = 'puffin_warning';
        header = sprintf('"Automatic everything" works on BigData in the XY orientation only.\n\nSwitch to the XY orientation and try again.');
        dlgOpt.HeaderLines = 3;
        utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'Not supported for BigData', dlgOpt);
        return;
    end
    % 'Automatic everything' run from the panel offers to create the model in its
    % confirmation dialog (below); a batch run cannot ask for the model store path
    if ~dataset.modelExist && ~(strcmp(BatchOpt.Method{1}, 'Automatic everything') && nargin < 3)
        % selection / mask / materials all live in the model store, so a model
        % must be created before SAM can write to a BigData dataset.
        dlgOpt.MsgBoxOnly = true;
        dlgOpt.Icon = 'puffin_warning';
        header = sprintf(['A model is required to segment a BigData dataset!\n\n' ...
            'Create a model first (press the "+" in the Segmentation panel), then run SAM again.']);
        dlgOpt.HeaderLines = 3;
        utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'Model required', dlgOpt);
        return;
    end
end

% check for switch that disables segmentation tools
if obj.mibModel.disableSegmentation; return; end

methodToUse = find(ismember(BatchOpt.Method{2}, BatchOpt.Method{1})); % 1, 2, 3, 4: ['Interactive', 'Interactive 3D', 'Landmarks', 'Automatic everything'
modelCreated = false;   % 'Automatic everything': true when the run starts on a new, empty model
% create a new model. if needed
switch BatchOpt.Method{1}
    case 'Automatic everything'
        % every object gets its own index, so an instance model is needed
        % (16383/65535/4294967295 for Standard, 16383/1073741823 for BigData).
        % An existing model is never replaced here: it may hold the user's work.
        if strcmp(BatchOpt.Mode{1}, 'subtract')
            dlgOpt.MsgBoxOnly = true;
            dlgOpt.Icon = 'puffin_warning';
            header = sprintf(['"Automatic everything" cannot subtract.\n\n' ...
                'Use "replace" to replace the model in the processed area, ' ...
                'or "add" to add the objects to the unlabeled pixels only.']);
            dlgOpt.HeaderLines = 4;
            utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'Wrong mode', dlgOpt);
            return;
        end
        % area, scale and tiles of the run; shown in the confirmation and used by the run
        [automaticPlan, planError] = localAutomaticPlan(dataset);
        if ~isempty(planError)
            dlgOpt.MsgBoxOnly = true;
            dlgOpt.Icon = 'puffin_warning';
            dlgOpt.HeaderLines = 3;
            utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), planError, {}, {}, 'Segment anything: automatic', dlgOpt);
            return;
        end
        if dataset.modelExist && dataset.labels.maxMaterials < 16383
            dlgOpt.MsgBoxOnly = true;
            dlgOpt.Icon = 'puffin_warning';
            if dataset.datasetType(1) == 'B'
                modelTypes = '16383 or 1073741823';
            else
                modelTypes = '65535 or 4294967295';
            end
            header = sprintf(['"Automatic everything" gives every object its own index and needs an instance model ' ...
                '(%s).\n\nConvert the current model from Menu->Models->Convert type, or create a new model.'], modelTypes);
            dlgOpt.HeaderLines = 4;
            utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'Wrong model type', dlgOpt);
            return;
        end
        % confirmation with the zoom and the area; it also asks for the type of a
        % new model. A batch run is not asked: a Standard dataset gets 4294967295
        newModelType = [];
        if nargin < 3
            [confirmed, newModelType] = localConfirmAutomatic(obj, dataset, BatchOpt, automaticPlan);
            if ~confirmed; return; end
        elseif ~dataset.modelExist
            newModelType = 4294967295;
        end
        if ~isempty(newModelType)
            obj.mibModel.createModel(newModelType);
            % BigData asks for the model store path; cancelling it leaves no model
            if ~dataset.modelExist; return; end
            modelCreated = true;
            % the objects are found slice by slice: 2D objects, numbered from 1 on
            % every slice (createModel makes a new instance model 3D)
            dataset.labels.objects3D = false;
            obj.mibController.cSegmentation.updateMaterialsTable();     % the "3D objects" checkbox
        end
    otherwise
        if strcmp(BatchOpt.Destination{1}, 'labels')
            if numel(dataset.labels.materialNames) == 0
                dlgOpt.MsgBoxOnly = true;
                dlgOpt.Icon = 'puffin_warning';
                header = sprintf('Please create the Model and add there a material first!\n\nPress the "+" in the Segmentation panel');
                dlgOpt.HeaderLines = 3;
                utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {}, {}, 'The model is missing!', dlgOpt);
                return;
            end
            if dataset.selectedMaterial < 2; return; end
        end
end

% init python environment
if isempty(obj.mibModel.pythonEnv)
    % check python requirements
    status = obj.segmentationSAM_requirements('SAM2');
    if ~status; return; end

    if BatchOpt.showWaitbar
        wb = uiprogressdlg(obj.mibModel.getProgressBarParent(), 'Value', 0, 'Message', ...
            sprintf('Initializing Python environment\n%s\nPlease wait...', obj.mibModel.preferences.SegmTools.SAM2.backbone), ...
            'Title', 'SAM2 segmentation');
    end

    checkpointFilename = obj.mibModel.sessionSettings.SAMsegmenter.Links.checkpointFilename;
    modelCfgFilename = obj.mibModel.sessionSettings.SAMsegmenter.Links.modelCfgFilename;
    if ~ispc; modelCfgFilename = strrep(modelCfgFilename, '%2B', '+'); end % swap %2B with + for Linux

    % path to segment-anything package from github
    samPath = obj.mibModel.preferences.SegmTools.SAM2.sam_installation_path;

    if ispc() % for PC the full absolute path is used
        model_cfg = fullfile(obj.mibModel.preferences.ExternalDirs.DeepMIBDir, modelCfgFilename);
    else
        % for linux it is important to copy *.yaml configs to sam2
        % subfolder of segment-anything-2
        % in this case only modelCfgFilename is used to initalize it
        model_cfg = modelCfgFilename;
    end
    checkpoint = fullfile(obj.mibModel.preferences.ExternalDirs.DeepMIBDir, checkpointFilename);

    % Execution mode comes from the preferences (External directories ->
    % Python execution mode), default 'OutOfProcess'.
    %  - OutOfProcess (default): Python/torch runs in a separate process with
    %    its own CUDA context. This isolates SAM2 from MATLAB's GPU: DeepMIB
    %    calls gpuDevice(), which resets MATLAB's primary CUDA context and frees
    %    every allocation in it. When SAM2 shares that process (InProcess), the
    %    reset invalidates SAM2's cached GPU tensors and the next click fails
    %    with "CUDA error: an illegal memory access was encountered". A separate
    %    process is immune. A hard torch/CUDA crash also stays isolated.
    %  - InProcess: fallback for systems where OutOfProcess fails with
    %    "CreateProcessW: Wrong Parameter [system:87]" while launching
    %    MATLABPyHost.exe (seen on some Windows setups, R2025b). That failure is
    %    silent and deferred to the first pyrun() call, surfacing only as an
    %    "Error while evaluating Figure WindowButtonDownFcn" with no stack trace.
    %    InProcess shares MATLAB's process, so it is exposed to the DeepMIB GPU
    %    reset above and a torch/CUDA crash brings down MATLAB too.
    pythonExecutionMode = 'OutOfProcess';
    if isfield(obj.mibModel.preferences.ExternalDirs, 'PythonExecutionMode') && ...
            ~isempty(obj.mibModel.preferences.ExternalDirs.PythonExecutionMode)
        pythonExecutionMode = obj.mibModel.preferences.ExternalDirs.PythonExecutionMode;
    end
    [obj.mibModel.pythonEnv, pythonErrorMessage] = utils.initPythonEnv( ...
        obj.mibModel.preferences.ExternalDirs.PythonInstallationPath, pythonExecutionMode);
    if ~isempty(pythonErrorMessage)
        if BatchOpt.showWaitbar; delete(wb); end
        utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), pythonErrorMessage, 'SAM2 segmentation');
        return;
    end

    if BatchOpt.showWaitbar; wb.Value = 0.5; end
    % Add the SAM folder to the Python search path
    pyPath = py.sys.path;
    if count(pyPath, samPath) == 0     % add to path
        insert(py.sys.path, int64(0), samPath);
    end

    % import required modules
    pyrun('import torch');
    if BatchOpt.showWaitbar; wb.Value = 0.7; end
    pyrun('import numpy as np');
    pyrun('from sam2.build_sam import build_sam2');
    if BatchOpt.showWaitbar; wb.Value = 0.8; end
    pyrun('from sam2.sam2_image_predictor import SAM2ImagePredictor');
    pyrun('from sam2.automatic_mask_generator import SAM2AutomaticMaskGenerator');
    pyrun('from sam2.build_sam import build_sam2_video_predictor');
    if BatchOpt.showWaitbar; wb.Value = 0.9; end

    % bfloat16 autocast only on the GPU. On a CPU without native bfloat16
    % (AVX2 only, e.g. AMD Zen 2/3, most Intel desktop CPUs) torch emulates it:
    % measured 2026-12-07 on a Threadripper PRO 3945WX, sam2.1_hiera_t, one
    % 512 x 512 click: set_image 157 s with bfloat16, 1.0 s in float32
    if strcmp(obj.mibModel.preferences.SegmTools.SAM2.environment, 'cuda')
        pyrun('torch.autocast(device_type="cuda", dtype=torch.bfloat16).__enter__()');

        % turn on tfloat32 for Ampere GPUs
        pyrun(sprintf(['' ...
            'if torch.cuda.is_available() and torch.cuda.get_device_properties(0).major >= 8:\n' ...
            '   torch.backends.cuda.matmul.allow_tf32 = True\n' ...
            '   torch.backends.cudnn.allow_tf32 = True']));
    end

    pyrun(sprintf('checkpoint = "%s"', strrep(checkpoint, '\', '/'))); % checkpoint = "./checkpoints/sam2_hiera_large.pt"
    pyrun(sprintf('model_cfg = "%s"', strrep(model_cfg, '\', '/')));  % model_cfg = "sam2_hiera_tiny.yaml"

    % set predictor status in false state
    pyrun('predictor2D = 0');
    pyrun('predictor3D = 0');
    pyrun('predictorMasks = 0');

    if BatchOpt.showWaitbar; wb.Value = 1; end
    close(wb);
end

% init predictors
try
    switch BatchOpt.Method{1}
        case {'Interactive', 'Landmarks'}
            notInitStatus = pyrun('notInitStatus = predictor2D==0', 'notInitStatus');
            if notInitStatus
                if BatchOpt.showWaitbar
                    wb = uiprogressdlg(obj.mibModel.getProgressBarParent(), 'Value', 0, 'Message', ...
                        sprintf('Initializing SAM2 predictor for %s\n%s\nPlease wait...', BatchOpt.Method{1}, obj.mibModel.preferences.SegmTools.SAM2.backbone), ...
                        'Title', 'SAM2 segmentation');
                    drawnow;
                end
                pyrun(sprintf('sam2_model = build_sam2(model_cfg, checkpoint, device="%s")', obj.mibModel.preferences.SegmTools.SAM2.environment));
                % init predictor for the interactive mode for images
                pyrun('predictor2D = SAM2ImagePredictor(sam2_model)');
            end
        case 'Interactive 3D'
            notInitStatus = pyrun('notInitStatus = predictor3D==0', 'notInitStatus');
            if notInitStatus
                if BatchOpt.showWaitbar
                    wb = uiprogressdlg(obj.mibModel.getProgressBarParent(), 'Value', 0, 'Message', ...
                        sprintf('Initializing SAM2 predictor for %s\n%s\nPlease wait...', BatchOpt.Method{1}, obj.mibModel.preferences.SegmTools.SAM2.backbone), ...
                        'Title', 'SAM2 segmentation');
                    drawnow;
                end
                % init predictor for the interactive mode for video
                pyrun(sprintf('predictor3D = build_sam2_video_predictor(model_cfg, checkpoint, device="%s")', obj.mibModel.preferences.SegmTools.SAM2.environment));
            end
        case 'Automatic everything'
            notInitStatus = pyrun('notInitStatus = predictorMasks==0', 'notInitStatus');
            if notInitStatus
                if BatchOpt.showWaitbar
                    wb = uiprogressdlg(obj.mibModel.getProgressBarParent(), 'Value', 0, 'Message', ...
                        sprintf('Initializing SAM2 predictor for %s\n%s\nPlease wait...', BatchOpt.Method{1}, obj.mibModel.preferences.SegmTools.SAM2.backbone), ...
                        'Title', 'SAM2 segmentation');
                    drawnow;
                end
                % init mask generator for automatic mode
                pyrun(sprintf('sam2_model = build_sam2(model_cfg, checkpoint, device="%s", apply_postprocessing=False)', obj.mibModel.preferences.SegmTools.SAM2.environment));
                pyrun(['predictorMasks = SAM2AutomaticMaskGenerator(' ...
                    'model = sam2_model, ' ...
                    'points_per_side = pnts_p_side, ' ...
                    'points_per_batch = pnts_p_batch, ' ...
                    'pred_iou_thresh = pred_iou_th, ' ...
                    'stability_score_thresh = st_sco_th, ' ...
                    'stability_score_offset = st_sco_offset, ' ...
                    'crop_n_layers = crop_n_l, ' ...
                    'box_nms_thresh = box_nms_thresh, ' ...
                    'crop_n_points_downscale_factor = crop_n_pnts_downsc_f, ' ...
                    'min_mask_region_area = min_mask_reg_area,' ...
                    'use_m2m = bool(use_m2m),)'], ...
                    pnts_p_side = py.numpy.int32(obj.mibModel.preferences.SegmTools.SAM2.points_per_side), ...
                    pnts_p_batch = py.numpy.int32(obj.mibModel.preferences.SegmTools.SAM2.points_per_batch), ...
                    pred_iou_th = py.numpy.float16(obj.mibModel.preferences.SegmTools.SAM2.pred_iou_thresh), ...
                    st_sco_th = py.numpy.float16(obj.mibModel.preferences.SegmTools.SAM2.stability_score_thresh), ...
                    st_sco_offset = py.numpy.float16(obj.mibModel.preferences.SegmTools.SAM2.stability_score_offset), ...
                    crop_n_l = py.numpy.int32(obj.mibModel.preferences.SegmTools.SAM2.crop_n_layers), ...
                    box_nms_thresh = py.numpy.float16(obj.mibModel.preferences.SegmTools.SAM2.box_nms_thresh), ...
                    crop_n_pnts_downsc_f = py.numpy.int32(obj.mibModel.preferences.SegmTools.SAM2.crop_n_points_downscale_factor), ...
                    min_mask_reg_area = py.numpy.int32(obj.mibModel.preferences.SegmTools.SAM2.min_mask_region_area), ...
                    use_m2m = obj.mibModel.preferences.SegmTools.SAM2.use_m2m);
            end
    end
    if BatchOpt.showWaitbar && exist('wb', 'var'); wb.Value = 1; close(wb); end
catch err
    if contains(err.message, 'no kernel image is available')
        % the installed PyTorch has no kernels for the architecture of this GPU, e.g.
        % a cu121 build on RTX 50xx (sm_120). Switching the environment to "cpu" does
        % not help: PositionEmbeddingSine of SAM2 warms up its cache on the GPU
        % whenever torch.cuda.is_available(), regardless of the requested device
        hintText = ['The installed PyTorch does not support this GPU. ' ...
            'Reinstall PyTorch with a CUDA version that supports it: ' ...
            'CUDA 12.8 or newer for NVIDIA RTX 50xx, CUDA 12.6 for GTX 10xx and older'];
    else
        hintText = 'Try to copy yaml configs to the specified SAM2 directory';
    end
    utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), err, 'Problem', '', hintText);
    obj.mibModel.pythonEnv = [];
    if BatchOpt.showWaitbar && exist('wb', 'var'); close(wb); end
    return;
end

% define limits
if strcmp(BatchOpt.Dataset{1}, '4D, Dataset')
    % process all time points
    t1 = 1;
    t2 = dataset.image.time;
else
    t1 = dataset.getCurrentTimePoint();
    t2 = t1;
end

if strcmp(BatchOpt.Dataset{1}, '2D, Slice') && methodToUse ~= 2  % not for Interactive 3D
    z1 = dataset.getCurrentSliceNumber();
    z2 = z1;
else
    switch BatchOpt.Method{1}
        case {'Interactive', 'Interactive 3D'}
            % when click is done on the same slice or when a new click is
            % done with a different value, make 2D segmentation
            if numel(obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(:,3)) > 1 && ...
                    (obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(end,3)-obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(end-1,3) == 0 || ...
                    abs(diff(obj.mibModel.sessionSettings.SAMsegmenter.Points.Value(end-1:end))) == 1)
                z1 = obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(end,3);
                z2 = z1;
            else
                z1 = min(obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(:,3));
                z2 = max(obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(:,3));
            end
        case 'Landmarks'
            z1 = dataset.annotations.getMinValueZ();
            z2 = dataset.annotations.getMaxValueZ();
        otherwise
            z1 = 1;
            z2 = dataset.image.depth;
    end
end
noImages = (z2-z1+1)*(t2-t1+1);

if methodToUse == 4     % 'Automatic everything': tiled, see localAutomaticEverything
    % undo is kept for one slice of a Standard dataset; the run writes the whole
    % processed area of the labels layer of that slice
    if dataset.datasetType(1) == 'S' && noImages == 1 && ~modelCreated
        obj.mibModel.backup('labels', 0, struct('id', BatchOpt.id, 'blockModeSwitch', 0));
    end
    completed = localAutomaticEverything(obj, dataset, BatchOpt, [z1 z2], [t1 t2], automaticPlan);
    notify(obj.mibModel, 'ShowImage');      % also after a cancel: BigData keeps the written tiles
    if ~completed; return; end
    obj.mibModel.preferences.Users.Tiers.numberOfSAMclicks = obj.mibModel.preferences.Users.Tiers.numberOfSAMclicks+1;
    notify(obj.mibModel, 'UpdateUserScore', core.ToggleEventData(2));
    BatchOpt = rmfield(BatchOpt, 'id');     % remove id field
    notify(obj.mibModel, 'SyncBatch', core.ToggleEventData(BatchOpt));
    return;
end

% redefine showing of the progress bar
localWaitbar = BatchOpt.showWaitbar;
if ismember(BatchOpt.Method{1}, {'Interactive', 'Interactive 3D'}) && ~obj.mibModel.preferences.SegmTools.SAM2.showProgressBar && noImages == 1
    localWaitbar = false;
end

if localWaitbar; wb = uiprogressdlg(obj.mibModel.getProgressBarParent(), 'Value', 0, 'Message', sprintf('%s\nPlease wait...', BatchOpt.Method{1}), 'Title', 'Segment anything'); end

getDataOpt.id = BatchOpt.id;

% enable blocked mode switch
getLabelsOpt = struct();
if ismember(BatchOpt.Method{1}, {'Interactive', 'Interactive 3D'})
    getDataOpt.blockModeSwitch = true;

    getLabelsOpt.blockModeSwitch = true;
    getLabelsOpt.shiftCoordinates = true;
    if strcmp(BatchOpt.Mode{1}, 'add, +next material') || (strcmp(BatchOpt.Mode{1}, 'add') && methodToUse ~= 2)
        % gui_WindowButtonDownFcn already stored the backup: for 'add, +next material' in all
        % methods, for 'add' in all methods except Interactive 3D, where the z-range grows with
        % each Shift+click and the backup is therefore done here with the full [z1,z2] range
        doBackup = false;
    end
    if numel(obj.mibModel.sessionSettings.SAMsegmenter.Points.Value) > 1 && z1 == z2
        % same-slice refinement (ctrl-click, or shift-click on same slice): no new backup needed;
        % the backup was already made on the first click or the first shift-click to a new slice
        doBackup = false;
    end
else
    if dataset.blockModeSwitch
        getLabelsOpt.blockModeSwitch = true;
        getLabelsOpt.shiftCoordinates = true;
    end
end

counter = 0;
tic;

% do backup
if t2-t1 == 0 && doBackup
    getDatasetDimensionsOpt.blockModeSwitch = 0;
    [blockHeight, blockWidth] = dataset.getDatasetDimensions('image', [], getDatasetDimensionsOpt);
    [axesX, axesY] = obj.mibModel.getAxesLimits();
    backupOptions.x(1) = max([1 ceil(axesX(1))]);
    backupOptions.x(2) = min([ceil(axesX(2)), blockWidth]);
    backupOptions.y(1) = max([1 ceil(axesY(1))]);
    backupOptions.y(2) = min([ceil(axesY(2)), blockHeight]);
    backupOptions.z(1) = z1;
    backupOptions.z(2) = z2;
    if numel(obj.mibModel.sessionSettings.SAMsegmenter.Points.Value) == 1 %#ok<ISCL>
        backupOptions.LinkedData.Points.Position = [];
        backupOptions.LinkedData.Points.Value = [];
    else
        backupOptions.LinkedData.Points.Position = obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(1:end-1,:);
        backupOptions.LinkedData.Points.Value = obj.mibModel.sessionSettings.SAMsegmenter.Points.Value(1:end-1);
    end
    % MibModel.undo, restores the sessionSettings relative to itself so "obj" is used instead of obj.mibModel
    backupOptions.LinkedVariable.Points = 'obj.sessionSettings.SAMsegmenter.Points'; 
    obj.mibModel.backup(BatchOpt.Destination{1}, 1, backupOptions);  % do backup
end

% define default output data type when generating data by pointsSAM and pointsVideoSAM
castDataType = 'uint8';

% smallest connected component of the predicted mask to keep, see
% utils.sam.removeSmallRegions; 'Automatic everything' is not filtered here
% because SAM2AutomaticMaskGenerator already receives the same preference
minRegionArea = obj.mibModel.preferences.SegmTools.SAM2.min_mask_region_area;

% get current contrast
currViewPort = dataset.image.viewPort;
liveStretch = obj.mibModel.onFlyImageStretch;
colCh = dataset.selectedColorChannel;

try
    for t=t1:t2
        getDataOpt.t = [t, t];
        if methodToUse == 2   % 'Interactive 3D'
            % code below is an adapation of video segmentation from SAM2 for 3D microscopy datasets
            % it requires addition of init_state_from_array function into sam2_video_predictor.py in order to work

            if localWaitbar && t1==t2
                wb.Message = sprintf('%s: preparing data\nPlease wait...', BatchOpt.Method{1});
                wb.Indeterminate = true;
                drawnow;
            end

            getDataOpt.z = [z1 z2];
            % Pyramidal (BigData/Virtual) reads are level-aware: pass the current
            % magFactor so getData3D returns the displayed pyramid level over the
            % seeded z-range (and the subsequent write targets the same level).
            % Z is never downsampled by the pyramid, so only XY is at display res.
            % Standard reads full-resolution and ignores magFactor.
            if any(dataset.datasetType(1) == ['V' 'B']); getDataOpt.magFactor = dataset.magFactor; end
            imgDataset = cell2mat(obj.mibModel.getData3D('image', t, dataset.orientation, selectedColorChannel, getDataOpt));
            % check for correct number of color channels, adjust contast, do image padding and convert to RGB
            [imgDataset, padSize] = checkAndPreprocessImage(imgDataset, methodToUse, currViewPort, colCh, liveStretch, true);
            if isnan(imgDataset(1))
                if localWaitbar; close(wb); end
                return;
            end

            % get positions, x,y,z
            labelPositions = obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(:, 1:3);
            labelValues = obj.mibModel.sessionSettings.SAMsegmenter.Points.Value;

            % shift coordinates; for pyramidal datasets the image is at display
            % resolution, so scale XY seeds by magFactor (Z is never downsampled).
            coef = 1;
            if any(dataset.datasetType(1) == ['V' 'B']); coef = dataset.magFactor; end
            labelPositions(:,1) = ceil((labelPositions(:,1) - max([0 floor(dataset.axesX(1))]))/coef + padSize);
            labelPositions(:,2) = ceil((labelPositions(:,2) - max([0 floor(dataset.axesY(1))]))/coef + padSize);
            labelPositions(:,3) = labelPositions(:,3) - z1;

            % do SAM2 segmentation using the provided list of points using predictor for video

            [h1, w1, d1, c1] = size(imgDataset);
            % use pre-resizing when h1 or w1 > 1024
            % to minimize data exchange between MATLAB and Python
            useResize = false;
            if h1 > 1024 || w1 > 1024; useResize = true; end
            useResize = false;
            if useResize
                dataset2 = zeros([1024 1024 d1 c1], class(imgDataset));
                scaleH = 1024/h1;
                scaleW = 1024/w1;
                % scale coordinates of seeds
                labelPositions(:,2) = labelPositions(:,2)*scaleH;
                labelPositions(:,1) = labelPositions(:,1)*scaleW;
                for z=1:d1
                    dataset2(:,:,z,:) = imresize(imgDataset(:,:,z,:), [1024 1024], 'bicubic');
                end
                if localWaitbar && t1==t2
                    wb.Message = sprintf('%s: starting SAM\nPlease wait...', BatchOpt.Method{1});
                end
                dataset2 = pointsVideoSAM(dataset2, labelPositions, labelValues, castDataType);
                if localWaitbar && t1==t2
                    wb.Message = sprintf('%s: upsampling results\nPlease wait...', BatchOpt.Method{1});
                end
                imgDataset = zeros([h1 w1 d1], class(dataset2));
                sigma = 1/min([scaleH scaleW]);
                for z=1:d1
                    mask = imresize(dataset2(:,:,z), [h1, w1], 'nearest');
                    imgDataset(:,:,z) = imgaussfilt(mask, sigma);
                end
            else
                if localWaitbar && t1==t2
                    wb.Message = sprintf('%s: doing SAM\nPlease wait...', BatchOpt.Method{1});
                    drawnow;
                end
               
                imgDataset = pointsVideoSAM(imgDataset, labelPositions, labelValues, castDataType);
                if localWaitbar && t1==t2
                    wb.Message = sprintf('%s: finalizing\nPlease wait...', BatchOpt.Method{1});
                    drawnow;
                end
            end

            imgDataset = imgDataset(padSize+1:end-padSize, padSize+1:end-padSize, :, :);    % remove padding

            % drop the low-confidence islands returned beside the object
            imgDataset = utils.sam.removeSmallRegions(imgDataset, minRegionArea);

            % auto fill the shape when auto fill is checked
            if obj.mibModel.autoFillSelection
                for z=1:size(imgDataset, 3)
                    imgDataset(:,:,z) = imfill(imgDataset(:,:,z));
                end
            end

            % limit to the selected material of the model
            if dataset.restrictSelectionToMaterial == true
                % The mask is taken as it was before the first click of this object
                % and re-mapped to the current view and z-range. Reading it fresh
                % would exclude the area the object itself already occupies (the
                % previous click moved it out of the restricting material), which
                % erases the object on every second click.
                selectedFixToMaterial = dataset.getSelectedMaterialIndex();
                materialMask3D = utils.sam.initialImage(obj.mibModel, dataset, 'initialImageSelected', 'labels', t, selectedFixToMaterial, getDataOpt, [z1 z2], size(imgDataset));
                imgDataset = bitand(imgDataset, materialMask3D);
            end

            selMaterialIndex = dataset.getSelectedMaterialIndex('AddTo');
            switch BatchOpt.Mode{1}
                case 'replace'
                    obj.mibModel.setData3D(imgDataset, BatchOpt.Destination{1}, t, dataset.orientation, selMaterialIndex, getDataOpt);
                case 'add'
                    % state of the layer before the first click of this object; it is
                    % re-mapped to the current view and z-range when they have changed
                    % since the click that cached it (zoom, pan, seed on a new slice)
                    initialImage = utils.sam.initialImage(obj.mibModel, dataset, 'initialImageAddTo', BatchOpt.Destination{1}, t, selMaterialIndex, getDataOpt, [z1 z2], size(imgDataset));
                    obj.mibModel.setData3D({bitor(initialImage, imgDataset)}, BatchOpt.Destination{1}, t, dataset.orientation, selMaterialIndex, getDataOpt);
                case 'subtract'
                    currLayer = cell2mat(obj.mibModel.getData3D(BatchOpt.Destination{1}, t, NaN, selMaterialIndex, getDataOpt));
                    obj.mibModel.setData3D({currLayer - imgDataset}, BatchOpt.Destination{1}, t, NaN, selMaterialIndex, getDataOpt);
                case 'add, +next material'
                    initialImage = utils.sam.initialImage(obj.mibModel, dataset, 'initialImageAddTo', BatchOpt.Destination{1}, t, selMaterialIndex, getDataOpt, [z1 z2], size(imgDataset));
                    obj.mibModel.setData3D({bitor(initialImage, imgDataset)}, BatchOpt.Destination{1}, t, NaN, selMaterialIndex, getDataOpt);

                    % add next material
                    if extraOptions.addNextMaterial
                        dataset.labels.materialNames = {num2str(selMaterialIndex), num2str(selMaterialIndex+1) };
                        if size(dataset.labels.materialColors, 1) < selMaterialIndex+1  % generate a random color
                            dataset.labels.materialColors(selMaterialIndex+1, :) = rand(1,3);
                        end
                        obj.mibController.cSegmentation.updateMaterialsTable();
                        eventdata2.Indices = [dataset.selectedAddToMaterial, 3];
                        obj.mibController.cSegmentation.materialsTable_CellSelectionCallback(eventdata2.Indices);
                    end
            end
        else   % 'Interactive', 'Landmarks'
            for z=z1:z2
                if methodToUse == 3 % landmark mode
                    [labelsList, labelValues, labelPositions, indices] = dataset.getSliceLabels(z, t, getLabelsOpt);
                    if isempty(labelsList)
                        counter = counter + 1;
                        if localWaitbar; wb.Value = counter/noImages; end
                        continue;
                    end
                end

                % get image
                imgIn = cell2mat(obj.mibModel.getData2D('image', z, dataset.orientation, selectedColorChannel, getDataOpt));
                % check for correct number of color channels, adjust contast, do image padding and convert to RGB
                [imgIn, padSize] = checkAndPreprocessImage(imgIn, methodToUse, currViewPort, colCh, liveStretch);
                imgIn = squeeze(imgIn);  % restore [H,W,C] for 2D processing
                if isnan(imgIn(1))
                    if localWaitbar; close(wb); end
                    return;
                end

                switch methodToUse
                    case 1  % Interactive in-view points
                        % get indices of the points on the current slice
                        pntIndices = obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(:,3) == z;
                        % get positions, keep only x,y
                        labelPositions = obj.mibModel.sessionSettings.SAMsegmenter.Points.Position(pntIndices, 1:2);
                        labelValues = obj.mibModel.sessionSettings.SAMsegmenter.Points.Value(pntIndices);

                        % shift coordinates to the block-mode image. For pyramidal
                        % (BigData/Virtual) datasets getData2D returns the image at the
                        % DISPLAY resolution (downsampled by magFactor) while the click
                        % positions are in full-resolution dataset units, so divide by
                        % magFactor to land on the right image pixel. Standard returns
                        % full-resolution pixels, so coef stays 1.
                        coef = 1;
                        if any(dataset.datasetType(1) == ['V' 'B']); coef = dataset.magFactor; end
                        labelPositions(:,1) = ceil((labelPositions(:,1) - max([0 floor(dataset.axesX(1))]))/coef + padSize);
                        labelPositions(:,2) = ceil((labelPositions(:,2) - max([0 floor(dataset.axesY(1))]))/coef + padSize);

                        % do SAM2 segmentation using the provided list of points
                        [h1, w1, ~] = size(imgIn);
                        % use pre-resizing when h1 or w1 > 1024
                        useResize = false;
                        if h1 > 1024 || w1 > 1024; useResize = true; end
                        if useResize
                            scaleH = 1024/h1;
                            scaleW = 1024/w1;
                            % scale coordinates of seeds
                            labelPositions(:,2) = labelPositions(:,2)*scaleH;
                            labelPositions(:,1) = labelPositions(:,1)*scaleW;

                            imgIn = imresize(imgIn, [1024 1024], 'bicubic');

                            imgOut = pointsSAM(imgIn, labelPositions, labelValues, castDataType);
                            sigma = 1/min([scaleH scaleW]);
                            imgOut = imresize(imgOut, [h1, w1], 'nearest');
                            imgOut = imgaussfilt(imgOut, sigma);
                        else
                            imgOut = pointsSAM(imgIn, labelPositions, labelValues, castDataType);
                        end

                        imgOut = imgOut(padSize+1:end-padSize, padSize+1:end-padSize);    % remove padding

                        % drop the low-confidence islands returned beside the object
                        imgOut = utils.sam.removeSmallRegions(imgOut, minRegionArea);

                        % auto fill the shape when auto fill is checked
                        if obj.mibModel.autoFillSelection
                            imgOut = imfill(imgOut);
                        end

                        % limit to the selected material of the model
                        if dataset.restrictSelectionToMaterial == 1
                            % the mask as it was before the first click of this object,
                            % see the comment in the 'Interactive 3D' branch above
                            selectedFixToMaterial2D = dataset.getSelectedMaterialIndex();
                            materialMask2D = utils.sam.initialImage(obj.mibModel, dataset, 'initialImageSelected', 'labels', t, selectedFixToMaterial2D, getDataOpt, [z z], size(imgOut));
                            imgOut = bitand(imgOut, materialMask2D);
                        end
                        selMaterialIndex = dataset.getSelectedMaterialIndex('AddTo');
                        switch BatchOpt.Mode{1}
                            case 'replace'
                                obj.mibModel.setData2D({imgOut}, BatchOpt.Destination{1}, z, NaN, selMaterialIndex, getDataOpt);
                            case 'add'
                                % state of the layer before the first click of this object,
                                % re-mapped to the current view when it was zoomed or panned
                                % since the click that cached it
                                initialImage = utils.sam.initialImage(obj.mibModel, dataset, 'initialImageAddTo', BatchOpt.Destination{1}, t, selMaterialIndex, getDataOpt, [z z], size(imgOut));
                                obj.mibModel.setData2D({bitor(initialImage, imgOut)}, BatchOpt.Destination{1}, z, NaN, selMaterialIndex, getDataOpt);
                            case 'subtract'
                                currLayer = cell2mat(obj.mibModel.getData2D(BatchOpt.Destination{1}, z, NaN, selMaterialIndex, getDataOpt));
                                obj.mibModel.setData2D({currLayer - imgOut}, BatchOpt.Destination{1}, z, NaN, selMaterialIndex, getDataOpt);
                            case 'add, +next material'
                                initialImage = utils.sam.initialImage(obj.mibModel, dataset, 'initialImageAddTo', BatchOpt.Destination{1}, t, selMaterialIndex, getDataOpt, [z z], size(imgOut));
                                obj.mibModel.setData2D({bitor(initialImage, imgOut)}, BatchOpt.Destination{1}, z, NaN, selMaterialIndex, getDataOpt);

                                % add next material
                                if extraOptions.addNextMaterial
                                    dataset.labels.materialNames = {num2str(selMaterialIndex), num2str(selMaterialIndex+1) };
                                    if size(dataset.labels.materialColors, 1) < selMaterialIndex+1  % generate a random color
                                        dataset.labels.materialColors(selMaterialIndex+1, :) = rand(1,3);
                                    end
                                    obj.mibController.cSegmentation.updateMaterialsTable();
                                    eventdata2.Indices = [dataset.selectedAddToMaterial, 3];
                                    obj.mibController.cSegmentation.materialsTable_CellSelectionCallback(eventdata2.Indices);
                                end
                        end
                    case 3  % Landmarks
                        % get labels, keep only x,y
                        labelPositions = labelPositions(:,2:3);
                        % getSliceLabels(shiftCoordinates) returns block-relative
                        % full-resolution coordinates (it does not divide by the
                        % magnification). For pyramidal (BigData/Virtual) datasets the
                        % image is at display resolution, so scale the seeds to it.
                        if any(dataset.datasetType(1) == ['V' 'B'])
                            labelPositions = labelPositions / dataset.magFactor;
                        end
                        imgOut = pointsSAM(imgIn, labelPositions, labelValues);
                        % drop the low-confidence islands returned beside the object
                        imgOut = utils.sam.removeSmallRegions(imgOut, minRegionArea);
                        % auto fill the shape when auto fill is checked
                        if obj.mibModel.autoFillSelection
                            imgOut = imfill(imgOut);
                        end

                        switch BatchOpt.Mode{1}
                            case 'replace'
                                obj.mibModel.setData2D({imgOut}, BatchOpt.Destination{1}, z, NaN, dataset.selectedAddToMaterial-2, getDataOpt);
                            case 'add'
                                currLayer = cell2mat(obj.mibModel.getData2D(BatchOpt.Destination{1}, z, NaN, dataset.selectedAddToMaterial-2, getDataOpt));
                                obj.mibModel.setData2D({bitor(currLayer, imgOut)}, BatchOpt.Destination{1}, z, NaN, dataset.selectedAddToMaterial-2, getDataOpt);
                            case 'subtract'
                                currLayer = cell2mat(obj.mibModel.getData2D(BatchOpt.Destination{1}, z, NaN, dataset.selectedAddToMaterial-2, getDataOpt));
                                obj.mibModel.setData2D({currLayer - imgOut}, BatchOpt.Destination{1}, z, NaN, dataset.selectedAddToMaterial-2, getDataOpt);
                        end
                end
                counter = counter + 1;
                if localWaitbar; wb.Value = counter/noImages; end
            end
        end
    end
catch err
    utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), err, 'Problem', '', ...
        'You might be running out of GPU memory; try to decrease "Set the number of points run simultaneously by the model in SAM settings"');
    if localWaitbar; close(wb); end
    return;
end
toc

% count user's points
obj.mibModel.preferences.Users.Tiers.numberOfSAMclicks = obj.mibModel.preferences.Users.Tiers.numberOfSAMclicks+1;
eventdata = core.ToggleEventData(2);    % scale scoring by factor 2
notify(obj.mibModel, 'UpdateUserScore', eventdata);

% notify the batch mode
BatchOpt = rmfield(BatchOpt, 'id');     % remove id field
eventdata = core.ToggleEventData(BatchOpt);
notify(obj.mibModel, 'SyncBatch', eventdata);
if strcmp(BatchOpt.Destination{1}, 'mask')
    obj.mibModel.showMask = true;
    notify(obj.mibModel, 'ShowImage');
end

notify(obj.mibModel, 'ShowImage');
if localWaitbar; close(wb); end

end

function [plan, errorText] = localAutomaticPlan(dataset)
% LOCALAUTOMATICPLAN - area, scale and tiles of an 'Automatic everything' run.
%
% Syntax:
%   [plan, errorText] = localAutomaticPlan(dataset)
%
% Computed once before the run, so the confirmation dialog shows exactly what
% localAutomaticEverything then does. See localAutomaticEverything for the
% meaning of the scale, the tiles and the area.
%
% Input Arguments:
%   - **dataset** - core.MibDataset
%
% Output Arguments:
%   - **plan** - struct:
%
%     - ``.orient`` - orientation of the slices
%     - ``.sliceSize`` - [height width] of a slice, dataset pixels
%     - ``.roiIndices`` - area ROIs of the orientation in the ROI mode, [] otherwise
%     - ``.regionY``, ``.regionX`` - [first last] dataset pixels of the processed area
%     - ``.regionHeight``, ``.regionWidth`` - its size, dataset pixels
%     - ``.procMag`` - dataset pixels per processing pixel, ``max(magFactor, 0.5)``
%     - ``.readMag`` - BigData pyramid level to read, ``max(magFactor, 1)``
%     - ``.procHeight``, ``.procWidth`` - size of the area at the processing scale
%     - ``.tileSize``, ``.tileMargin`` - 1024 and 128 processing pixels
%     - ``.rowTiles``, ``.colTiles`` - localTileRanges of the two axes
%     - ``.tilesPerSlice`` - number of tiles of one slice
%
%   - **errorText** - [char] reason the run cannot start (the ROI mode without a
%     ROI area on the slice), or ``''``

errorText = '';
plan.orient = dataset.orientation;
plan.tileSize = 1024;   % input size of SAM2, a tile of this size is not resized by the model
plan.tileMargin = 128;  % overlap on each side of the tile core, in processing pixels
plan.procMag = max(dataset.magFactor, 0.5);
plan.readMag = max(dataset.magFactor, 1);
[sliceHeight, sliceWidth] = dataset.getDatasetDimensions('image', plan.orient, struct('blockModeSwitch', 0));
plan.sliceSize = [sliceHeight, sliceWidth];

% area: the whole slice, or the bounding box of the ROIs in the ROI mode
plan.roiIndices = [];
plan.regionY = [1 sliceHeight];
plan.regionX = [1 sliceWidth];
if dataset.restrictToROI
    [~, plan.roiIndices] = dataset.hROI.getNumberOfROI(plan.orient, true);   % area ROIs of this orientation
    if ~isempty(plan.roiIndices)
        [plan.regionY, plan.regionX] = localRoiBoundingBox(dataset.hROI, plan.roiIndices, sliceHeight, sliceWidth);
    end
    if isempty(plan.roiIndices) || plan.regionY(2) < plan.regionY(1) || plan.regionX(2) < plan.regionX(1)
        errorText = sprintf(['The ROI mode is on, but there is no ROI area on the image in this orientation.\n\n' ...
            'Add a ROI, or turn the ROI mode off to process the whole slice.']);
        return;
    end
end
plan.regionHeight = plan.regionY(2) - plan.regionY(1) + 1;
plan.regionWidth = plan.regionX(2) - plan.regionX(1) + 1;
plan.procHeight = max(1, round(plan.regionHeight / plan.procMag));
plan.procWidth = max(1, round(plan.regionWidth / plan.procMag));
plan.rowTiles = localTileRanges(plan.procHeight, plan.tileSize, plan.tileMargin);
plan.colTiles = localTileRanges(plan.procWidth, plan.tileSize, plan.tileMargin);
plan.tilesPerSlice = size(plan.rowTiles, 1) * size(plan.colTiles, 1);
end

function [confirmed, newModelType] = localConfirmAutomatic(obj, dataset, BatchOpt, plan)
% LOCALCONFIRMAUTOMATIC - confirm an 'Automatic everything' run and choose the type of a new model.
%
% Syntax:
%   [confirmed, newModelType] = localConfirmAutomatic(obj, dataset, BatchOpt, plan)
%
% Shows the zoom the image is segmented at, the area, the number of slices
% and tiles, what the Mode does and whether the run can be undone. When the
% dataset has no model, a dropdown asks for the type of the new model: 65535
% or 4294967295 objects for a Standard dataset (default 4294967295, as a stack
% easily holds more than 65535 objects), 16383 or 1073741823 for BigData
% (default 1073741823; MibModel.createModel then asks for the store path).
%
% Input Arguments:
%   - **obj** - controllers.MibImageDocument
%   - **dataset** - core.MibDataset
%   - **BatchOpt** - BatchOpt of segmentationSAM2; ``.Dataset`` and ``.Mode`` are used
%   - **plan** - from localAutomaticPlan
%
% Output Arguments:
%   - **confirmed** - true when the user pressed Segment
%   - **newModelType** - type of the model to create, or [] when the dataset has a model

confirmed = false;
newModelType = [];
isBigData = dataset.datasetType(1) == 'B';

% zoom: the image is segmented at the size the objects have on the screen
zoomPercent = 100 / dataset.magFactor;
if dataset.magFactor < plan.procMag
    zoomText = sprintf(['%.4g%%; the image is segmented at %.4g%%, the largest magnification used ' ...
        '(1 image pixel = %.4g pixels)'], zoomPercent, 100 / plan.procMag, 1 / plan.procMag);
elseif plan.procMag == 1
    zoomText = sprintf('%.4g%%; the image is segmented at its full resolution', zoomPercent);
else
    zoomText = sprintf('%.4g%%; the image is segmented at this zoom (1 pixel = %.4g image pixels)', ...
        zoomPercent, plan.procMag);
end

if isempty(plan.roiIndices)
    areaText = sprintf('the whole slice, %d x %d pixels', plan.regionWidth, plan.regionHeight);
else
    areaText = sprintf('the ROIs (Restrict to ROI), %d x %d pixels', plan.regionWidth, plan.regionHeight);
end
switch BatchOpt.Dataset{1}
    case '2D, Slice'
        numSlices = 1;
    case '3D, Stack'
        numSlices = dataset.image.depth;
    otherwise
        numSlices = dataset.image.depth * dataset.image.time;
end
if strcmp(BatchOpt.Mode{1}, 'replace')
    modeText = 'replace: the objects already in the model are replaced in this area';
else
    modeText = 'add: the new objects are added where the model is empty';
end
if isBigData || numSlices > 1
    undoText = 'not available';
else
    undoText = 'Ctrl+Z';
end
% numbering, see Indices of localAutomaticEverything; a model created now has 2D objects
if dataset.modelExist && dataset.labels.objects3D
    numberingText = 'continues through the volume ("3D objects" is checked)';
elseif ~isBigData || (strcmp(BatchOpt.Mode{1}, 'replace') && isempty(plan.roiIndices))
    numberingText = 'restarts on every slice (2D objects)';
else
    numberingText = 'continues over the slices (BigData restarts it only when the whole slice is replaced)';
end

% the summary is the plain-text header: inputUniversalDlg renders HTML only
% in its message-box mode, which has no Cancel button and no dropdown
header = sprintf(['Zoom: %s\nZoom in for small objects, zoom out for large ones.\n\n' ...
    'Area: %s\nSlices: %d, tiles per slice: %d\nMode: %s\nNumbering: %s\nUndo: %s'], ...
    zoomText, areaText, numSlices, plan.tilesPerSlice, modeText, numberingText, undoText);
if dataset.modelExist
    prompts = {'Press Segment to start'};
    defAns = {NaN};     % placeholder row: the dialog needs at least one
else
    if isBigData
        modelTypes = [16383, 1073741823];
    else
        modelTypes = [65535, 4294967295];
    end
    prompts = {'New model for'};
    defAns = {[arrayfun(@(type) sprintf('%d objects', type), modelTypes, 'UniformOutput', false), {2}]};
end

dlgOpt.Icon = 'puffin_question';
dlgOpt.OkBtnText = 'Segment';
dlgOpt.WindowWidth = 560;
dlgOpt.HeaderLines = 11;    % 8 lines and room for the long lines to wrap
[answer, selectedIndices] = utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), ...
    header, prompts, defAns, 'Segment anything: automatic', dlgOpt);
if isempty(answer); return; end
confirmed = true;
if ~dataset.modelExist
    newModelType = modelTypes(selectedIndices(1));
end
end

function completed = localAutomaticEverything(obj, dataset, BatchOpt, zRange, tRange, plan)
% LOCALAUTOMATICEVERYTHING - segment every object of the slices in tiles, at the scale of the current zoom.
%
% Syntax:
%   completed = localAutomaticEverything(obj, dataset, BatchOpt, zRange, tRange, plan)
%
% **Scale.** One processing pixel is ``dataset.magFactor`` dataset pixels,
% limited to at most 2x upsampling (magFactor 0.5). The user zooms until the
% objects are well visible, which is the size SAM2 handles well inside its
% 1024-pixel input. A large slice is therefore never squeezed into one
% 1024-pixel image, which is what SAM2AutomaticMaskGenerator does with a whole
% slice, losing small objects.
%
% **Tiles.** The processed area at that scale is cut into tiles of 1024 x 1024
% pixels, the input size of SAM2, so the model does not resize them (it
% stretches any input to 1024 x 1024 without keeping the aspect ratio); tiles
% at the border are padded symmetrically to that size. The cores of the tiles
% (768 pixels) partition the area and each tile extends 128 pixels beyond its
% core on each side, so neighbouring tiles overlap by 256 pixels. The mask
% generator runs on the whole tile, in the Python helper defined by
% localPythonTileCode; only one label tile crosses from Python to MATLAB per
% tile. Masks are painted from the largest to the smallest, so small objects
% stay on top of the large ones that contain them. Uniform tiles (intensity
% range below 3 grey levels, e.g. EM padding) and tiles outside the ROIs are
% skipped.
%
% **Stitching.** Tiles are processed row by row. In the overlap with the tiles
% segmented before, each mask is compared with the objects already written
% (localStitchTile): a mask that matches an object (IoU above 0.5 inside the
% overlap) takes its index, so an object cut by the tile edges, also one larger
% than a tile, is joined into one object, and an object seen whole by two
% tiles is kept once. Pixels already written stay; a joined object grows into
% the free pixels. A mask that matches nothing but is cut by an edge facing an
% earlier tile is dropped, so the area stays unlabeled instead of ending in a
% straight line; likewise an object of the earlier tiles cut by the edge of
% their area, continued by no mask of this tile and not confirmed by a tile
% that saw beyond one of its edges, is removed
% from the slice: from the slice in memory (Standard), or from the blocks written
% before that hold it (BigData, ``writtenBoxes``/``writtenIds``). The number of
% both is reported. (An earlier rule, keeping a mask only when the centre of
% its bounding box lies in the core, failed on vEM: a cell larger than the
% margin was cut in both tiles, each part centred in its own core, and kept
% twice with a straight border; the background mask of every tile became a
% rectangle.)
%
% **Indices.** Every object gets its own index; the numbering follows
% ``labels.objects3D`` (the "3D objects" checkbox of the Segmentation panel):
%
%   - 2D objects (``objects3D`` false; a model created for the run is set so):
%     the numbering restarts on every slice, from 1 after the highest index
%     of the labels that stay in that slice - in the replace mode those
%     outside the processed area, in the add mode all of them. With no ROI and
%     the replace mode this is 1. On BigData the highest index of a slice
%     would need a full-resolution read of the slice, so there the numbering
%     restarts only when the whole slice is replaced (no ROI, replace mode;
%     the slice is cleared first); otherwise it continues after
%     ``labels.maxIndexUsed``, which cannot collide either
%   - 3D objects (a stitched model): an index names one object through the
%     volume, so the indices continue after the highest index of the model and
%     are unique over slices and time points; restarting would join the new
%     objects to unrelated objects of other slices
%
% The run stops when the next index would exceed
% ``labels.maxMaterials``; what was found until then is written.
%
% **Mode** (``BatchOpt.Mode``):
%
%   - ``'replace'`` - the labels that were in the model before are removed from
%     the processed area, and the new objects are written there. A Standard
%     slice is read before and written once, so all its labels are old. On
%     BigData the slice is cleared first when its numbering restarts;
%     otherwise the labels below the first index of the run are removed tile
%     by tile, so a cancelled run leaves the old labels in the tiles not yet
%     processed. Labels too small to show at the pyramid level of the zoom
%     may stay
%   - ``'add'``, ``'add, +next material'`` - the new objects are written to
%     unlabeled pixels only
%
% **Area.** The whole slice; in the ROI mode (``dataset.restrictToROI``) the
% bounding box of the area ROIs of the current orientation, and only pixels
% inside these ROIs are written.
%
% **Standard** datasets: the slice is read whole, converted to 8-bit RGB with
% the display contrast, downsampled once to the processing scale, tiled in
% memory, upsampled back with nearest neighbour and written once per slice. A
% cancel discards the slice in progress; the slices finished before stay.
%
% **BigData** (XY orientation, checked by the caller): each tile is read at the
% pyramid level of the zoom (never finer than full resolution, ``readMag``)
% and written as soon as it is done, so a slice is never held whole. A cancel
% keeps the written tiles. With the live contrast stretch the contrast is
% stretched per tile, not per slice. There is no undo.
%
% Input Arguments:
%   - **obj** - controllers.MibImageDocument
%   - **dataset** - core.MibDataset to process
%   - **BatchOpt** - BatchOpt of segmentationSAM2; ``.id``, ``.Mode`` and ``.showWaitbar`` are used
%   - **zRange** - [z1 z2] slices to process
%   - **tRange** - [t1 t2] time points to process
%   - **plan** - area, scale and tiles from localAutomaticPlan, as shown in the
%     confirmation dialog
%
% Output Arguments:
%   - **completed** - true when every slice was processed; false after a
%     cancel or an error, when the indices of the model ran out, or when the
%     image cannot be used. What was written is reported in the command window
%     and, when the run did not complete, in a dialog.

completed = false;
isBigData = dataset.datasetType(1) == 'B';
replaceMode = strcmp(BatchOpt.Mode{1}, 'replace');
maxIndex = double(dataset.labels.maxMaterials);
selectedColorChannel = dataset.selectedColorChannel;
currViewPort = dataset.image.viewPort;
liveStretch = obj.mibModel.onFlyImageStretch;
dialogTitle = 'Segment anything: automatic';
dlgOpt.MsgBoxOnly = true;

% area, scale and tiles, as confirmed by the user (localAutomaticPlan)
orient = plan.orient;
tileSize = plan.tileSize;
procMag = plan.procMag;
readMag = plan.readMag;
roiIndices = plan.roiIndices;
regionY = plan.regionY;
regionX = plan.regionX;
regionHeight = plan.regionHeight;
regionWidth = plan.regionWidth;
procHeight = plan.procHeight;
procWidth = plan.procWidth;
rowTiles = plan.rowTiles;
colTiles = plan.colTiles;
tilesPerSlice = plan.tilesPerSlice;

% numbering: from 1 on every slice for 2D objects, through the volume for 3D
% objects; see Indices above
perSlice = ~dataset.labels.objects3D;
bigDataClearSlice = isBigData && perSlice && replaceMode && isempty(roiIndices);
if isBigData
    runFirstIndex = dataset.labels.maxIndexUsed + 1;
else
    runFirstIndex = double(max(dataset.labels.data, [], 'all')) + 1;
end
nextIndex = runFirstIndex;   % continues over the slices unless the numbering restarts
% BigData: lowest index of the objects of this run, to tell them from the
% labels that were there before; a cleared slice holds only objects of the run
runFloor = runFirstIndex;
if bigDataClearSlice; runFloor = 1; end
highestIndex = 0;            % highest index written

% the Python helper; defined on every run, as the Python process may have been restarted
pyrun(localPythonTileCode());

wb = [];
if BatchOpt.showWaitbar
    wb = uiprogressdlg(obj.mibModel.getProgressBarParent(), 'Title', dialogTitle, ...
        'Message', 'Starting...', 'Value', 0, 'Cancelable', 'on');
end

getDataOpt = struct('id', BatchOpt.id, 'blockModeSwitch', 0);
numSlices = (zRange(2) - zRange(1) + 1) * (tRange(2) - tRange(1) + 1);
totalTiles = numSlices * tilesPerSlice;
tileCounter = 0;
sliceCounter = 0;
slicesDone = 0;
objectsFound = 0;       % new indices given; an object in add mode may still be hidden by existing labels
objectsDropped = 0;     % masks cut by a tile edge that matched nothing (localStitchTile)
objectsRetracted = 0;   % objects of earlier tiles removed because a later tile cut them off
anyWritten = false;
stopReason = '';        % '', 'cancelled', 'full', 'image', 'error'
stoppedAt = [NaN NaN];  % [z t] of the slice in progress when the run stopped
caughtError = [];
runTimer = tic;

try
    for t = tRange(1):tRange(2)
        getDataOpt.t = [t t];
        for z = zRange(1):zRange(2)
            sliceCounter = sliceCounter + 1;
            stoppedAt = [z t];
            if ~isBigData
                % the processed area of the slice, at the processing scale
                if ~isempty(wb)
                    if wb.CancelRequested; stopReason = 'cancelled'; break; end
                    wb.Message = sprintf('Slice %d (%d of %d): reading', z, sliceCounter, numSlices);
                end
                imageSlice = cell2mat(obj.mibModel.getData2D('image', z, orient, selectedColorChannel, getDataOpt));
                imageSlice = localToRGB8(imageSlice(regionY(1):regionY(2), regionX(1):regionX(2), :), ...
                    currViewPort, selectedColorChannel, liveStretch);
                if isempty(imageSlice); stopReason = 'image'; break; end
                if procHeight ~= regionHeight || procWidth ~= regionWidth
                    imageSlice = imresize(imageSlice, [procHeight procWidth]);
                end
                roiProc = true;
                writableRegion = true;  % pixels of the area that may be written, dataset resolution
                if ~isempty(roiIndices)
                    roiProc = localRoiMask(dataset.hROI, roiIndices, regionY, regionX, [procHeight procWidth]);
                    writableRegion = localRoiMask(dataset.hROI, roiIndices, regionY, regionX, [regionHeight regionWidth]);
                end
                newLabels = zeros(procHeight, procWidth, 'uint32');    % objects of this slice
                % the labels of the slice; read before any write, so all of them are old
                labelsSlice = cell2mat(obj.mibModel.getData2D('labels', z, orient, NaN, getDataOpt));
                if perSlice
                    % 2D objects: number from 1 after the labels that stay in the slice
                    keptLabels = labelsSlice;
                    if replaceMode
                        keptRegion = keptLabels(regionY(1):regionY(2), regionX(1):regionX(2));
                        keptRegion(writableRegion & true(size(keptRegion))) = 0;
                        keptLabels(regionY(1):regionY(2), regionX(1):regionX(2)) = keptRegion;
                    end
                    nextIndex = double(max(keptLabels, [], 'all')) + 1;
                end
            elseif bigDataClearSlice
                % 2D objects, whole slice replaced: clear the slice first, so the
                % numbering can restart from 1. The tile cores partition the slice
                nextIndex = 1;
                if ~isempty(wb)
                    if wb.CancelRequested; stopReason = 'cancelled'; break; end
                    wb.Message = sprintf('Slice %d (%d of %d): clearing the model', z, sliceCounter, numSlices);
                end
                for rowTile = 1:size(rowTiles, 1)
                    for colTile = 1:size(colTiles, 1)
                        rows = rowTiles(rowTile, :);
                        cols = colTiles(colTile, :);
                        clearOpt = getDataOpt;
                        clearOpt.y = [regionY(1) + floor((rows(3)-1)*procMag), min(regionY(2), regionY(1) + ceil(rows(4)*procMag) - 1)];
                        clearOpt.x = [regionX(1) + floor((cols(3)-1)*procMag), min(regionX(2), regionX(1) + ceil(cols(4)*procMag) - 1)];
                        clearOpt.magFactor = readMag;
                        labelsBlock = cell2mat(obj.mibModel.getData2D('labels', z, 3, NaN, clearOpt));
                        if any(labelsBlock, 'all')
                            obj.mibModel.setData2D({zeros(size(labelsBlock), 'like', labelsBlock)}, 'labels', z, 3, NaN, clearOpt);
                            anyWritten = true;
                        end
                    end
                end
            end

            tileIndex = 0;
            segmentedWindows = zeros(0, 4);     % [rowStart rowEnd colStart colEnd] of the tiles segmented in this slice
            writtenBoxes = zeros(0, 4);         % BigData: [y1 y2 x1 x2] dataset pixels of the blocks written in this slice
            writtenIds = {};                    % BigData: indices of this run written to each of these blocks
            confirmedIds = zeros(0, 1);         % objects of this slice confirmed beyond an edge by a later tile (localStitchTile)
            for rowTile = 1:size(rowTiles, 1)
                for colTile = 1:size(colTiles, 1)
                    tileIndex = tileIndex + 1;
                    tileCounter = tileCounter + 1;
                    if ~isempty(wb)
                        if wb.CancelRequested; stopReason = 'cancelled'; break; end
                        etaText = '';
                        if tileCounter > 1
                            secondsLeft = toc(runTimer) / (tileCounter - 1) * (totalTiles - tileCounter + 1);
                            etaText = sprintf('\nabout %s left', char(duration(0, 0, secondsLeft, 'Format', 'hh:mm:ss')));
                        end
                        wb.Message = sprintf('Slice %d (%d of %d), tile %d of %d%s', ...
                            z, sliceCounter, numSlices, tileIndex, tilesPerSlice, etaText);
                        wb.Value = (tileCounter - 1) / totalTiles;
                    end
                    rows = rowTiles(rowTile, :);    % [inStart inEnd coreStart coreEnd], processing pixels of the area
                    cols = colTiles(colTile, :);
                    tileHW = [rows(2)-rows(1)+1, cols(2)-cols(1)+1];

                    if isBigData
                        % dataset pixels covered by the tile
                        tileOpt = getDataOpt;
                        tileOpt.y = [regionY(1) + floor((rows(1)-1)*procMag), min(regionY(2), regionY(1) + ceil(rows(2)*procMag) - 1)];
                        tileOpt.x = [regionX(1) + floor((cols(1)-1)*procMag), min(regionX(2), regionX(1) + ceil(cols(2)*procMag) - 1)];
                        tileOpt.magFactor = readMag;
                        roiTile = true;
                        if ~isempty(roiIndices)
                            roiTile = localRoiMask(dataset.hROI, roiIndices, tileOpt.y, tileOpt.x, tileHW);
                            if ~any(roiTile, 'all'); continue; end
                        end
                        tileImage = cell2mat(obj.mibModel.getData2D('image', z, 3, selectedColorChannel, tileOpt));
                        tileImage = localToRGB8(tileImage, currViewPort, selectedColorChannel, liveStretch);
                        if isempty(tileImage); stopReason = 'image'; break; end
                        if size(tileImage, 1) ~= tileHW(1) || size(tileImage, 2) ~= tileHW(2)
                            tileImage = imresize(tileImage, tileHW);
                        end
                    else
                        if ~isscalar(roiProc) && ~any(roiProc(rows(1):rows(2), cols(1):cols(2)), 'all'); continue; end
                        tileImage = imageSlice(rows(1):rows(2), cols(1):cols(2), :);
                    end

                    % segment the tile; a uniform tile holds no objects
                    tileLabels = [];
                    labelsBlock = [];
                    blockRetracted = false;     % BigData: objects removed from labelsBlock in memory
                    if max(tileImage, [], 'all') - min(tileImage, [], 'all') >= 3
                        tileLabels = localSegmentTile(tileImage, tileSize);

                        % stitch: masks that continue objects of the tiles segmented
                        % before take their indices (localStitchTile)
                        if isBigData
                            labelsBlock = cell2mat(obj.mibModel.getData2D('labels', z, 3, NaN, tileOpt));
                            runLabels = labelsBlock;
                            runLabels(runLabels < runFloor) = 0;    % labels from before the run
                            if size(runLabels, 1) ~= tileHW(1) || size(runLabels, 2) ~= tileHW(2)
                                runLabels = imresize(runLabels, tileHW, 'nearest');
                            end
                        else
                            runLabels = newLabels(rows(1):rows(2), cols(1):cols(2));
                        end
                        seen = false(tileHW);
                        for windowIndex = 1:size(segmentedWindows, 1)
                            window = segmentedWindows(windowIndex, :);
                            overlapRows = [max(rows(1), window(1)), min(rows(2), window(2))] - rows(1) + 1;
                            overlapCols = [max(cols(1), window(3)), min(cols(2), window(4))] - cols(1) + 1;
                            if overlapRows(1) <= overlapRows(2) && overlapCols(1) <= overlapCols(2)
                                seen(overlapRows(1):overlapRows(2), overlapCols(1):overlapCols(2)) = true;
                            end
                        end
                        innerEdges = [rows(1) > 1, rows(2) < procHeight, cols(1) > 1, cols(2) < procWidth];
                        [tileLabels, numNew, numDropped, retracted, extendedIds] = localStitchTile(tileLabels, runLabels, ...
                            seen, innerEdges, nextIndex, confirmedIds);
                        confirmedIds = union(confirmedIds, extendedIds);
                        if nextIndex + numNew - 1 > maxIndex
                            stopReason = 'full';
                            break;
                        end
                        objectsDropped = objectsDropped + numDropped;

                        % remove the objects of the earlier tiles that this tile cut off (localStitchTile)
                        if ~isempty(retracted)
                            objectsRetracted = objectsRetracted + numel(retracted);
                            if isBigData
                                % this block in memory; the blocks written before that hold them on disk
                                retractPixels = ismember(labelsBlock, retracted);
                                if any(retractPixels, 'all')
                                    labelsBlock(retractPixels) = 0;
                                    blockRetracted = true;
                                end
                                for writtenIndex = 1:numel(writtenIds)
                                    if ~any(ismember(writtenIds{writtenIndex}, retracted)); continue; end
                                    writtenOpt = getDataOpt;
                                    writtenOpt.y = writtenBoxes(writtenIndex, 1:2);
                                    writtenOpt.x = writtenBoxes(writtenIndex, 3:4);
                                    writtenOpt.magFactor = readMag;
                                    writtenBlock = cell2mat(obj.mibModel.getData2D('labels', z, 3, NaN, writtenOpt));
                                    retractPixels = ismember(writtenBlock, retracted);
                                    if any(retractPixels, 'all')
                                        writtenBlock(retractPixels) = 0;
                                        obj.mibModel.setData2D({writtenBlock}, 'labels', z, 3, NaN, writtenOpt);
                                    end
                                    writtenIds{writtenIndex} = setdiff(writtenIds{writtenIndex}, retracted);
                                end
                            else
                                % the part of the slice segmented so far
                                doneRows = [min(segmentedWindows(:, 1)), max(segmentedWindows(:, 2))];
                                doneCols = [min(segmentedWindows(:, 3)), max(segmentedWindows(:, 4))];
                                doneLabels = newLabels(doneRows(1):doneRows(2), doneCols(1):doneCols(2));
                                doneLabels(ismember(doneLabels, retracted)) = 0;
                                newLabels(doneRows(1):doneRows(2), doneCols(1):doneCols(2)) = doneLabels;
                            end
                        end
                        if numNew > 0
                            nextIndex = nextIndex + numNew;
                            highestIndex = max(highestIndex, nextIndex - 1);
                            objectsFound = objectsFound + numNew;
                        end
                        segmentedWindows(end+1, :) = [rows(1) rows(2) cols(1) cols(2)]; %#ok<AGROW>
                    end
                    hasObjects = ~isempty(tileLabels) && any(tileLabels, 'all');

                    if isBigData
                        % write the tile now; in the replace mode also a tile
                        % without objects, to remove the old labels from it,
                        % unless the slice was cleared before
                        replaceTile = replaceMode && ~bigDataClearSlice;
                        if ~hasObjects && ~replaceTile && ~blockRetracted; continue; end
                        if isempty(labelsBlock)
                            labelsBlock = cell2mat(obj.mibModel.getData2D('labels', z, 3, NaN, tileOpt));
                        end
                        blockSize = [size(labelsBlock, 1), size(labelsBlock, 2)];
                        if ~hasObjects
                            newBlock = zeros(blockSize, 'uint32');
                        elseif isequal(blockSize, tileHW)
                            newBlock = tileLabels;
                        else
                            newBlock = imresize(tileLabels, blockSize, 'nearest');
                        end
                        writable = roiTile;
                        if ~isscalar(writable) && ~isequal(blockSize, tileHW)
                            writable = imresize(writable, blockSize, 'nearest');
                        end
                        % labels below the first index of the run are old; the
                        % objects of this run written by an overlapping tile stay
                        [labelsBlock, changed] = localMergeLabels(labelsBlock, newBlock, writable, replaceTile, runFirstIndex);
                        if changed || blockRetracted
                            obj.mibModel.setData2D({labelsBlock}, 'labels', z, 3, NaN, tileOpt);
                            anyWritten = true;
                        end
                        if hasObjects
                            % where the objects of this tile are, in case a later tile cuts them off
                            writtenBoxes(end+1, :) = [tileOpt.y tileOpt.x]; %#ok<AGROW>
                            writtenIds{end+1} = unique(double(newBlock(newBlock > 0))); %#ok<AGROW>
                        end
                    elseif hasObjects
                        % collect the objects of the slice; in the overlaps the pixels
                        % of the tiles segmented before stay, a stitched object grows
                        % into the free pixels
                        target = newLabels(rows(1):rows(2), cols(1):cols(2));
                        free = target == 0 & tileLabels > 0;
                        target(free) = tileLabels(free);
                        newLabels(rows(1):rows(2), cols(1):cols(2)) = target;
                    end
                end
                if ~isempty(stopReason); break; end
            end

            % Standard: write the slice; the objects found before the indices ran out are kept,
            % a cancelled slice is discarded
            if ~isBigData && ismember(stopReason, {'', 'full'})
                if ~isempty(wb); wb.Message = sprintf('Slice %d (%d of %d): writing', z, sliceCounter, numSlices); end
                regionLabels = labelsSlice(regionY(1):regionY(2), regionX(1):regionX(2));
                if procHeight ~= regionHeight || procWidth ~= regionWidth
                    newLabels = imresize(newLabels, [regionHeight regionWidth], 'nearest');
                end
                % every label read at the start of the slice is old (oldBelow = Inf)
                [regionLabels, changed] = localMergeLabels(regionLabels, newLabels, writableRegion, replaceMode, Inf);
                if changed
                    labelsSlice(regionY(1):regionY(2), regionX(1):regionX(2)) = regionLabels;
                    obj.mibModel.setData2D({labelsSlice}, 'labels', z, orient, NaN, getDataOpt);
                    anyWritten = true;
                end
            end
            if ~isempty(stopReason); break; end
            slicesDone = slicesDone + 1;
        end
        if ~isempty(stopReason); break; end
    end
catch caughtError
    stopReason = 'error';
end
if ~isempty(wb); delete(wb); end

% model bookkeeping
if anyWritten
    if isBigData
        labels = dataset.labels;
        labels.materialsCount = labels.maxIndexUsed;
        labels.writeMaterialMetadata();
        labels.saveLevelMap();
    else
        dataset.labels.materialsCount = max(dataset.labels.materialsCount, highestIndex);
        dataset.instanceIndex = [];     % the instance editor rebuilds it
    end
end

% report
if perSlice && (~isBigData || bigDataClearSlice)
    numberingText = 'numbered on every slice';
else
    numberingText = sprintf('numbered from %d', runFirstIndex);
end
summary = sprintf(['SAM2 automatic: %d of %d slice(s) completed, %d object(s) found, %s, highest index %d; ' ...
    '%d partial object(s) at tile edges dropped; ' ...
    '%d tile(s) of %d px per slice, %.3g dataset px per processing px; %.1f s'], ...
    slicesDone, numSlices, objectsFound - objectsRetracted, numberingText, highestIndex, objectsDropped + objectsRetracted, ...
    tilesPerSlice, tileSize, procMag, toc(runTimer));
fprintf('%s\n', summary);

switch stopReason
    case ''
        completed = true;
        return;
    case 'cancelled'
        header = 'The segmentation was cancelled';
        if isBigData
            details = sprintf(['Slices completed: %d of %d.\nSlice %d (time point %d) holds the tiles ' ...
                'processed before the cancel'], slicesDone, numSlices, stoppedAt(1), stoppedAt(2));
            if bigDataClearSlice
                details = sprintf('%s; it was cleared before, so the rest of it is empty', details);
            elseif replaceMode
                details = sprintf('%s; the rest of it keeps its previous labels', details);
            end
            details = sprintf('%s.\nThere is no undo for BigData.', details);
        else
            details = sprintf('Slices completed: %d of %d.\nSlice %d (time point %d) was not changed.', ...
                slicesDone, numSlices, stoppedAt(1), stoppedAt(2));
        end
    case 'full'
        header = 'The model has no free indices left';
        details = sprintf(['Highest index of this model: %d.\nSlices completed: %d of %d; ' ...
            'slice %d (time point %d) holds the objects found until then.\n' ...
            'Convert the model to a type with more indices (Menu->Models->Convert type) and run the rest again.'], ...
            maxIndex, slicesDone, numSlices, stoppedAt(1), stoppedAt(2));
    case 'image'
        return;     % localToRGB8 has shown the reason
    case 'error'
        utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), caughtError, 'Problem', '', ...
            sprintf(['Slices completed: %d of %d. You might be running out of GPU memory; try to decrease ' ...
            '"Set the number of points run simultaneously by the model" in SAM settings'], slicesDone, numSlices));
        return;
end
dlgOpt.Icon = 'puffin_warning';
dlgOpt.HeaderLines = 1;
utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), header, {''}, {details}, dialogTitle, dlgOpt);
end

function code = localPythonTileCode()
% LOCALPYTHONTILECODE - Python source of mib_sam2_tile, the per-tile step of localAutomaticEverything.
%
% Syntax:
%   code = localPythonTileCode()
%
% ``mib_sam2_tile(image)`` runs ``predictorMasks.generate`` (the
% SAM2AutomaticMaskGenerator built by segmentationSAM2) on ``image`` (uint8
% [H, W, 3]) and returns ``(labels, count)``:
%
%   - **labels** - uint32 [H, W], the masks numbered 1..count, painted from
%     the largest to the smallest so small objects stay on top of the large
%     ones that contain them; a mask completely covered by smaller ones leaves
%     no pixels
%   - **count** - number of masks
%
% All masks are returned, also those cut by the edge of the tile:
% localStitchTile joins them to the objects of the neighbouring tiles.
%
% Output Arguments:
%   - **code** - [char] Python source to run with pyrun

code = strjoin({ ...
    'def mib_sam2_tile(image):'
    '    import numpy as np'
    '    masks = predictorMasks.generate(image)'
    '    labels = np.zeros(image.shape[:2], dtype=np.uint32)'
    '    masks.sort(key=lambda m: m["area"], reverse=True)'
    '    for count, m in enumerate(masks, start=1):'
    '        labels[m["segmentation"]] = count'
    '    return labels, len(masks)'
    }, newline);
end

function [tileLabels, numMasks] = localSegmentTile(tileImage, tileSize)
% LOCALSEGMENTTILE - run mib_sam2_tile on one tile, padding it to the input size of SAM2.
%
% Syntax:
%   [tileLabels, numMasks] = localSegmentTile(tileImage, tileSize)
%
% Input Arguments:
%   - **tileImage** - uint8 [h, w, 3], at most tileSize x tileSize
%   - **tileSize** - input size of SAM2; a smaller tile is padded symmetrically at the
%     bottom and right, which keeps the scale (SAM2 would stretch it); the padding is
%     cropped from the result
%
% Output Arguments:
%   - **tileLabels** - uint32 [h, w], masks 1..numMasks (some may have no pixels)
%   - **numMasks** - number of masks

[validHeight, validWidth, ~] = size(tileImage);
padding = [tileSize - validHeight, tileSize - validWidth];
if any(padding > 0)
    tileImage = padarray(tileImage, max(padding, 0), 'symmetric', 'post');
end
[labelsPy, countPy] = pyrun('labels, count = mib_sam2_tile(image)', ["labels", "count"], ...
    image=py.numpy.array(tileImage));
tileLabels = uint32(labelsPy);
tileLabels = tileLabels(1:validHeight, 1:validWidth);
numMasks = double(countPy);
end

function [tileLabels, numNew, numDropped, retracted, extendedIds] = localStitchTile(tileLabels, runLabels, seen, innerEdges, firstNewIndex, confirmedIds)
% LOCALSTITCHTILE - give the masks of a tile the indices of the objects they continue, new indices to the rest.
%
% Syntax:
%   [tileLabels, numNew, numDropped, retracted, extendedIds] = localStitchTile(tileLabels, runLabels, seen, innerEdges, firstNewIndex, confirmedIds)
%
% Tiles overlap by twice the margin, and an object larger than the margin is
% cut by the edge of every tile that holds a part of it. Where the tile
% overlaps tiles processed before (``seen``), each mask is compared with the
% objects of the run already there: when the two agree in that area, with an
% intersection over union above 0.5, the mask takes the index of the object,
% so the object grows by the part this tile adds. Comparing only inside the
% overlap makes a cut part match the whole object it belongs to, and an
% object that crosses several tiles is joined step by step. The IoU above 0.5
% pairs a mask with at most one object and an object with at most one mask, so
% a small object lying on a large one (an organelle in a cell) never takes the
% index of the large one.
%
% A mask that matches nothing and reaches an inner edge of the tile (within 3
% pixels: SAM2 masks often stop a pixel or two short of the tile edge) where the
% tile overlaps an earlier tile is dropped: it is cut by that edge, and the
% earlier tile, which saw the area beyond the edge, found no object to join it
% to. Kept, it would end in a straight line along the tile edge; dropped, the
% area stays unlabeled. This removes mostly parts of the background (resin)
% that SAM2 returns as one mask per tile. The edges at the border of the
% processed area are not cuts and never cause a drop.
%
% The same holds the other way round: an object of the earlier tiles that
% reaches the edge of the area segmented so far (``seen``, within 3 pixels)
% inside this tile is cut by the edge of an earlier tile. When no mask of this
% tile continues it and no tile has confirmed it (``confirmedIds``), the
% object is returned in ``retracted`` for the caller to remove from the whole
% slice. A tile confirms an object when its mask continues the object and adds
% to it at least 1 % of the mask outside the area seen before
% (``extendedIds``): that tile saw beyond an edge of the object and agreed. A
% second tile with the same cut edge (two tiles side by side, both cut at the
% same row) only repeats the first one and confirms nothing. A confirmed object
% is kept: one tile that misses it, which happens with a sparse point grid,
% must not remove an object found across tiles. The masks of this tile cannot
% tell a miss from a disagreement, as SAM2 often returns no mask at all for the
% area beyond a fragment. The index of a retracted object stays unused, so the
% numbering has a gap.
%
% All other masks with pixels get new indices from ``firstNewIndex``, in the
% order of the tile labels; masks without pixels get none.
%
% Input Arguments:
%   - **tileLabels** - uint32 [h, w], masks of the tile, 1..n (localSegmentTile)
%   - **runLabels** - [h, w], the objects of this run already written in the
%     area of the tile, 0 elsewhere; same scale as tileLabels
%   - **seen** - logical [h, w], pixels of the tile segmented by an earlier tile
%     of the slice
%   - **innerEdges** - logical [top bottom left right], true for an edge of the
%     tile inside the processed area
%   - **firstNewIndex** - first free index
%   - **confirmedIds** - indices of the objects of the slice confirmed by an
%     earlier tile (the ``extendedIds`` of the tiles before), never retracted
%
% Output Arguments:
%   - **tileLabels** - uint32 [h, w], the masks with their final indices; 0 for
%     the dropped masks
%   - **numNew** - number of new indices used, firstNewIndex..firstNewIndex+numNew-1
%   - **numDropped** - number of dropped masks
%   - **retracted** - [n x 1] double, indices of the objects of the earlier tiles
%     to remove
%   - **extendedIds** - [n x 1] double, indices of the objects of the earlier
%     tiles that this tile confirmed

edgeBand = 3;   % pixels; a mask within this distance of a cutting edge reaches it
numMasks = double(max(tileLabels, [], 'all'));
numNew = 0;
numDropped = 0;
retracted = zeros(0, 1);
extendedIds = zeros(0, 1);
maskPixels = accumarray(double(tileLabels(tileLabels > 0)), 1, [max(numMasks, 1) 1]);
present = maskPixels > 0;
newIndex = zeros(numMasks, 1);
matchedIds = zeros(0, 1);

compared = seen & tileLabels > 0;
existing = seen & runLabels > 0;
both = compared & existing;
if any(both, 'all')
    [existingIds, ~, existingPos] = unique(runLabels(existing));
    maskArea = accumarray(double(tileLabels(compared)), 1, [numMasks 1]);
    objectArea = accumarray(existingPos, 1, [numel(existingIds) 1]);
    [~, pairObject] = ismember(runLabels(both), existingIds);
    intersection = accumarray([double(tileLabels(both)), pairObject], 1, [numMasks numel(existingIds)]);
    iou = intersection ./ max(maskArea + objectArea.' - intersection, 1);
    [bestIou, bestObject] = max(iou, [], 2);
    matched = bestIou > 0.5;
    newIndex(matched) = double(existingIds(bestObject(matched)));
    matchedIds = newIndex(matched);
    % confirmed: the mask adds at least 1 % of its pixels outside the area seen before
    outsidePixels = accumarray(double(tileLabels(~seen & tileLabels > 0)), 1, [numMasks 1]);
    extended = matched & outsidePixels >= 0.01 * maskPixels(1:numMasks);
    extendedIds = newIndex(extended);
end

% objects of the earlier tiles cut by the edge of the seen area and not continued here;
% the erosion pads with true, so the edge of this tile is not part of that edge
if any(seen, 'all')
    seenEdge = seen & ~imerode(seen, true(2*edgeBand + 1));
    cutIds = unique(double(runLabels(seenEdge & runLabels > 0)));
    retracted = setdiff(cutIds, [matchedIds; confirmedIds(:)]);
    retracted = retracted(:);
end
if numMasks == 0; return; end

% masks cut by an inner edge facing an earlier tile; newIndex stays 0
seenEdges = false(size(seen));
if innerEdges(1); seenEdges(1:edgeBand, :) = seen(1:edgeBand, :); end
if innerEdges(2); seenEdges(end-edgeBand+1:end, :) = seen(end-edgeBand+1:end, :); end
if innerEdges(3); seenEdges(:, 1:edgeBand) = seen(:, 1:edgeBand); end
if innerEdges(4); seenEdges(:, end-edgeBand+1:end) = seen(:, end-edgeBand+1:end); end
onSeenEdge = seenEdges & tileLabels > 0;
cutByEdge = accumarray(double(tileLabels(onSeenEdge)), 1, [numMasks 1]) > 0;
numDropped = nnz(newIndex == 0 & present & cutByEdge);

unmatched = find(newIndex == 0 & present & ~cutByEdge);
numNew = numel(unmatched);
newIndex(unmatched) = firstNewIndex - 1 + (1:numNew)';
objectPixels = tileLabels > 0;
tileLabels(objectPixels) = uint32(newIndex(tileLabels(objectPixels)));
end

function ranges = localTileRanges(len, tileSize, margin)
% LOCALTILERANGES - tiles along one axis: [inStart inEnd coreStart coreEnd] per row, 1-based.
%
% Syntax:
%   ranges = localTileRanges(len, tileSize, margin)
%
% The cores (``tileSize - 2*margin`` long) partition ``1..len``. Each tile is
% ``tileSize`` long when the axis allows it and holds its core with at least
% ``margin`` pixels on each side that is not the end of the axis; the last
% tile is shifted back to stay full length.
%
% Input Arguments:
%   - **len** - length of the axis
%   - **tileSize** - tile length
%   - **margin** - overlap on each side of the core
%
% Output Arguments:
%   - **ranges** - [numTiles x 4] ``[inStart inEnd coreStart coreEnd]``

coreSize = tileSize - 2*margin;
coreStarts = 1:coreSize:len;
ranges = zeros(numel(coreStarts), 4);
for i = 1:numel(coreStarts)
    coreStart = coreStarts(i);
    coreEnd = min(coreStart + coreSize - 1, len);
    inStart = max(1, coreStart - margin);
    inEnd = min(len, inStart + tileSize - 1);
    inStart = max(1, inEnd - tileSize + 1);
    ranges(i, :) = [inStart inEnd coreStart coreEnd];
end
end

function [labelsBlock, changed] = localMergeLabels(labelsBlock, newBlock, writable, replaceMode, oldBelow)
% LOCALMERGELABELS - put the new objects of a run into a block of the labels layer.
%
% Syntax:
%   [labelsBlock, changed] = localMergeLabels(labelsBlock, newBlock, writable, replaceMode, oldBelow)
%
% In the replace mode, the labels that were there before the run (index below
% ``oldBelow``) are removed from the writable pixels first. The new objects
% then go to writable pixels that are still 0, so an object of this run
% already written by an overlapping tile is never overwritten.
%
% Input Arguments:
%   - **labelsBlock** - [h, w] labels as read from the model
%   - **newBlock** - uint32 [h, w] new objects, 0 = none
%   - **writable** - logical [h, w] or scalar true; false outside the ROIs
%   - **replaceMode** - logical, remove the previous labels
%   - **oldBelow** - labels with a lower index are old: the first index of the
%     run when the block may already hold objects of this run (BigData tiles,
%     indices unique over the run), ``Inf`` when the block was read before
%     anything of the run was written to it (a Standard slice)
%
% Output Arguments:
%   - **labelsBlock** - updated labels, class of the input
%   - **changed** - true when any pixel changed

changed = false;
if replaceMode
    oldLabels = labelsBlock > 0 & labelsBlock < oldBelow & writable;
    if any(oldLabels, 'all')
        labelsBlock(oldLabels) = 0;
        changed = true;
    end
end
put = newBlock > 0 & labelsBlock == 0 & writable;
if any(put, 'all')
    labelsBlock(put) = cast(newBlock(put), class(labelsBlock));
    changed = true;
end
end

function imageRGB = localToRGB8(imageIn, currViewPort, colCh, liveStretch)
% LOCALTORGB8 - 8-bit RGB [h, w, 3] with the display contrast, or [] for an unsupported image.
%
% Syntax:
%   imageRGB = localToRGB8(imageIn, currViewPort, colCh, liveStretch)
%
% Wraps checkAndPreprocessImage for the automatic mode (no padding) and
% keeps the [h, w, 3] shape also for a one-pixel-high block, which squeeze
% would break. checkAndPreprocessImage shows the error for an image that is
% neither grayscale nor RGB.

imageRGB = checkAndPreprocessImage(imageIn, 4, currViewPort, colCh, liveStretch);
if isnan(imageRGB(1)); imageRGB = []; return; end
imageRGB = reshape(imageRGB, size(imageRGB, 1), size(imageRGB, 2), 3);
end

function [rangeY, rangeX] = localRoiBoundingBox(hROI, roiIndices, height, width)
% LOCALROIBOUNDINGBOX - bounding box [min max] of the vertices of the ROIs, clipped to the slice.
%
% Syntax:
%   [rangeY, rangeX] = localRoiBoundingBox(hROI, roiIndices, height, width)
%
% Taken from ``Data(i).X/Y`` directly, as ``core.RoiRegion.getBoundingBox(0)``
% would include the ROIs of the other orientations. The result is empty
% (end < start) when the ROIs lie outside the slice.

xs = [];
ys = [];
for roiIndex = roiIndices
    xs = [xs; double(hROI.Data(roiIndex).X(:))]; %#ok<AGROW>
    ys = [ys; double(hROI.Data(roiIndex).Y(:))]; %#ok<AGROW>
end
rangeX = [max(1, floor(min(xs))), min(width, ceil(max(xs)))];
rangeY = [max(1, floor(min(ys))), min(height, ceil(max(ys)))];
end

function mask = localRoiMask(hROI, roiIndices, rangeY, rangeX, outSize)
% LOCALROIMASK - mask of the ROIs over a block of the slice, at any scale.
%
% Syntax:
%   mask = localRoiMask(hROI, roiIndices, rangeY, rangeX, outSize)
%
% The block covers the slice pixels ``rangeY`` x ``rangeX`` with ``outSize``
% pixels, so a downsampled BigData tile gets its mask without a full-size
% mask of the slice, which ``core.RoiRegion.returnMask`` would allocate. A
% pixel is inside when its centre is inside a ROI. A rectangle (and a ROI
% with fewer than 3 vertices) covers its first and last pixels in full.
%
% Input Arguments:
%   - **hROI** - core.RoiRegion
%   - **roiIndices** - indices of the area ROIs to combine
%   - **rangeY**, **rangeX** - [first last] slice pixels covered by the block
%   - **outSize** - [h w] of the block
%
% Output Arguments:
%   - **mask** - logical [h w]

mask = false(outSize);
scaleY = (rangeY(2) - rangeY(1) + 1) / outSize(1);
scaleX = (rangeX(2) - rangeX(1) + 1) / outSize(2);
for roiIndex = roiIndices
    X = double(hROI.Data(roiIndex).X(:));
    Y = double(hROI.Data(roiIndex).Y(:));
    roiType = hROI.Data(roiIndex).type;
    if iscell(roiType); roiType = roiType{1}; end
    if ismember(char(roiType), {'imrect', 'rectangle'}) || numel(X) < 3
        X = [min(X)-0.5; max(X)+0.5; max(X)+0.5; min(X)-0.5];
        Y = [min(Y)-0.5; min(Y)-0.5; max(Y)+0.5; max(Y)+0.5];
    end
    % slice pixel centre x lies at block column (x - rangeX(1) + 0.5)/scaleX + 0.5
    mask = mask | poly2mask((X - rangeX(1) + 0.5) / scaleX + 0.5, (Y - rangeY(1) + 0.5) / scaleY + 0.5, ...
        outSize(1), outSize(2));
end
end

function [imgIn, padSize] = checkAndPreprocessImage(imgIn, methodToUse, currViewPort, colCh, liveStretch, is3Ddata)
% CHECKANDPREPROCESSIMAGE - check for correct number of color channels, adjust.
%
% Syntax:
%   function [imgIn, padSize] = checkAndPreprocessImage(imgIn, methodToUse, currViewPort, colCh, liveStretch, is3Ddata)
%
% contast, do image padding and convert to RGB
%
% Input Arguments:
%   - **imgIn** - matrix [height, width, depth, colors] to check and process
%   - **methodToUse** - index of the SAM2 method that was used, 1-Interactive, 2-Interactive 3D, 3-Landmarks, 4-Automatic
%   - **currViewPort** - current viewport settings, comes from dataset.image.viewPort as
%     .min
%     .max
%     .gamma
%   - **colCh** - selected color channels
%   - **liveStretch** - [logical] switch to automatically stretch the contrast
%   - **is3Ddata** - *(optional)* logical, when true the input is a 3D dataset
%     where dim3=depth; when false (default) dim3=colors (2D image)
%
% Output Arguments:
%   - **imgIn** - converted image as [height, width, depth, colors]
%   - **padSize** - size of padding used for the Interactive mode
%

if nargin < 6; is3Ddata = false; end

padSize = 0;
% ensure 4D [H,W,D,C] layout for uniform processing
% 2D input [H,W,C]: dim3 is colors  -> reshape to [H,W,1,C]
% 3D input [H,W,D]: dim3 is depth   -> reshape to [H,W,D,1]
% 2D input [H,W]:   no colors/depth -> reshape to [H,W,1,1]
if ndims(imgIn) <= 3
    if is3Ddata
        % [H,W,D] grayscale volume -> [H,W,D,1]
        imgIn = reshape(imgIn, size(imgIn,1), size(imgIn,2), size(imgIn,3), 1);
    else
        % [H,W,C] or [H,W] 2D image -> [H,W,1,C]
        imgIn = reshape(imgIn, size(imgIn,1), size(imgIn,2), 1, size(imgIn,3));
    end
end

if size(imgIn, 4) ~= 1 && size(imgIn, 4) ~= 3
    errorOpts.WindowHeight = 150;
    utils.dlgs.showErrorDialog([], sprintf('Segmentation using segment-everything model is only available for grayscale and RGB images\nFor multi-channel images select a single channel in the Colors table and try again!'), ...
        'Error', 'SAM segmentation error', '', errorOpts);
    imgIn = NaN;
    return;
end

% convert to 8bit
if ~isa(imgIn, 'uint8')
    max_int = double(intmax(class(imgIn)));
    if liveStretch
        for z=1:size(imgIn, 3)
            for i=1:size(imgIn, 4)
                imgIn(:,:,z,i) = imadjust(imgIn(:,:,z,i), stretchlim(imgIn(:,:,z,i), [0 1]), []);
            end
        end
        imgIn = uint8(imgIn/256);
    else
        % convert to the 8bit image
        if size(imgIn, 4) == 1
            if currViewPort.min(colCh) ~= 0 || currViewPort.max(colCh) ~= max_int || currViewPort.gamma(colCh) ~= 1
                for z=1:size(imgIn, 3)
                    imgIn(:,:,z) = imadjust(imgIn(:,:,z), [currViewPort.min(colCh)/max_int currViewPort.max(colCh)/max_int], [0 1], currViewPort.gamma(colCh));
                end
            end
        else
            if max(currViewPort.min) > 0 || min(currViewPort.max) ~= max_int || sum(currViewPort.gamma) ~= 3
                for z=1:size(imgIn, 3)
                    for colCh2=1:3
                        imgIn(:,:,z,colCh2) = imadjust(imgIn(:,:,z,colCh2), [currViewPort.min(colCh2)/max_int currViewPort.max(colCh2)/max_int], [0 1], currViewPort.gamma(colCh2));
                    end
                end
            end
        end
        imgIn = uint8(imgIn/256);
    end
end

% add padding to minimize edge artefacts
if methodToUse == 1 || methodToUse == 2  % 'Interactive', 'Interactive 3D'
    padSize = ceil(size(imgIn, 2)/256);
    imgIn = padarray(imgIn, [padSize padSize], 'symmetric', 'both');
end

% convert to RGB
if size(imgIn, 4) == 1 %#ok<ISMAT>
    imgIn = repmat(imgIn, [1 1 1 3]);
end
end

function imgOut = pointsSAM(imgIn, labelPositions, labelIndices, castDataType)
% POINTSSAM - do interactive prediction of 2D image in imgIn using seeds in.
%
% Syntax:
%   function imgOut = pointsSAM(imgIn, labelPositions, labelIndices, castDataType)
%
% labelPositions and labelIndices
%
% Input Arguments:
%   - **imgIn** - image to segment (height, width, colors)
%   - **labelPositions** - matrix of coordinates for seeds ([seedId; x,y])
%   - **labelIndices** - matrix positive (1) and negative seeds (0)
%   - **castDataType** - string with class to cast output imgOut
%
% Output Arguments:
%   - **imgOut** - results of the segmentation, 2D image (height, width)
%

if nargin < 4; castDataType = 'uint8'; end

% send image to predictor
pyrun('predictor2D.set_image(image)', image=py.numpy.array(imgIn))

% duplicate the coordinate to preserve dimension
if size(labelPositions,1) == 1
    labelPositions = [labelPositions; labelPositions];
    labelIndices = [labelIndices labelIndices];
end

labelPositions = py.numpy.array(labelPositions);
pyrun('input_point = np.array(pointCoordinates)', pointCoordinates=labelPositions);
%  transpose to have labelIndices in a row:
if size(labelIndices,1)>size(labelIndices,2); labelIndices = labelIndices'; end
labelIndices = py.numpy.array(labelIndices);
pyrun('input_label = np.array(labelIndices)', labelIndices=labelIndices);

multipleMasks = false;
if multipleMasks
    pyrun(['masks, scores, logits = predictor2D.predict(', ...
        'point_coords=input_point,', ...
        'point_labels=input_label,', ...
        'multimask_output=True)']);
    pyrun('sorted_ind = np.argsort(scores)[::-1]');
    imgOut = pyrun('masks = masks[sorted_ind]', 'masks');
    pyrun('scores = scores[sorted_ind]');
    pyrun('logits = logits[sorted_ind]');
else
    imgOut = pyrun([...
        ['with torch.no_grad():' ...
        '   masks, scores, logits = predictor2D.predict('], ...
        '   point_coords=input_point,', ...
        '   point_labels=input_label,', ...
        '   multimask_output=False)'] ...
    , 'masks');
end
imgOut = cast(squeeze(imgOut), castDataType);

% clear GPU memory
pyrun([
    "import torch", ...
    "import gc", ...
    "torch.cuda.empty_cache()", ...
    "torch.cuda.synchronize()", ...
    "gc.collect()"
]);

end

function dataset = pointsVideoSAM(dataset, labelPositions, labelValues, castDataType)
% POINTSVIDEOSAM - do SAM2 segmentation using the provided list of points using predictor for video.
%
% Syntax:
%   function dataset = pointsVideoSAM(dataset, labelPositions, labelValues, castDataType)
%
% Input Arguments:
%   - **dataset** - 3D dataset to predict as [height, width, depth, colors]
%   - **labelPositions** - list of seeds from the first slice of the dataset
%   - **labelValues** - values of the seeds: 1-positiva, 0-negative
%   - **castDataType** - string with class to cast output imgOut
%
% Output Arguments:
%   - **dataset** - results of the segmentation, 3D image (height, width, depth)
%

[height, width, depth, colors] = size(dataset);

% permute from [height, width, depth, colors] to [depth, height, width, colors]
dataset = permute(dataset, [3 1 2 4]);

% get indices of the points on the slice where seeds were placed
pntIndices = ~isnan(labelValues);
start_frame_idx = labelPositions(pntIndices, 3);
% flip z of the dataset as the propagation of slices goes forward
use_reverse = false; % reverse the dataset for propagation backwards
if start_frame_idx ~= 0
    use_reverse = true;
    dataset = flip(dataset, 1);
end
% get positions, keep only x,y,z
labelPositions = labelPositions(pntIndices, 1:2);
labelValues = labelValues(pntIndices);

% initialize predictor with dataset
pyrun('inference_state = predictor3D.init_state_from_array(image_array=image)', image=py.numpy.array(dataset))
% reset the state of the predictor
pyrun('predictor3D.reset_state(inference_state)')
% get dimensions of the dataset to allocate space for output
pyrun('num_frames, height, width = image.shape[0], image.shape[1], image.shape[2]')

pyrun('ann_frame_idx = 0');
pyrun('ann_obj_id = 1')  % give a unique id to each object we interact with
pyrun('reverse_mode = use_reverse', 'use_reverse', use_reverse);

% duplicate the coordinate to preserve dimension
if size(labelPositions, 1) == 1
    labelPositions = [labelPositions; labelPositions];
    labelValues = [labelValues labelValues];
end

% send coordinates to python
pyrun('points = np.array(pointCoordinates, dtype=np.float32)', pointCoordinates=labelPositions);
% send seeds to python, '1' means positive click and '0' means negative click
pyrun('labels = np.array(labelValues, np.int32)', labelValues=labelValues);

if depth == 1  % when only a single slice provided
    pyrun(['with torch.no_grad():' ...
           '    _, out_obj_ids, out_mask_logits = predictor3D.add_new_points_or_box(', ...
           '        inference_state=inference_state,', ...
           '        frame_idx=ann_frame_idx,', ...
           '        obj_id=ann_obj_id,', ...
           '        points=points,', ...
           '        labels=labels)'   ]);

    dataset = pyrun('mask = (out_mask_logits[0] > 0.0).cpu().numpy()', 'mask');
    dataset = squeeze(dataset); % squeeze dimensions
else
    % propagate the prompts to get the masklet across the video
    pyrun(['with torch.no_grad():' ...
           '    predictor3D.add_new_points_or_box(', ...
           '        inference_state=inference_state,', ...
           '        frame_idx=ann_frame_idx,', ...
           '        obj_id=ann_obj_id, ', ...
           '        points=points,', ...
           '        labels=labels,', ...
           '        clear_old_points=True)']);

    % allocate space for the output
    pyrun('video_masks = np.zeros((height, width, num_frames), dtype=np.bool_)');
    pyrun(sprintf([...
        'for out_frame_idx, out_obj_ids, out_mask_logits in predictor3D.propagate_in_video(inference_state):\n' ...
        '   masks = (out_mask_logits > 0.0).cpu().numpy()\n' ...
        '   masks = masks.squeeze(1)\n' ...
        '   if reverse_mode:\n' ...
        '       video_masks[:, :, num_frames - 1 - out_frame_idx] = masks[0, :, :]\n' ...
        '   else:\n' ...
        '       video_masks[:, :, out_frame_idx] = masks[0, :, :]\n' ...
        ]));

    % Retrieve the numpy matrix and convert to MATLAB array
    dataset = pyrun('video_masks', 'video_masks');
end
dataset = cast(dataset, castDataType); % Shape: [height, width, depth]

% clear GPU memory
pyrun([
    "del inference_state", ...
    "import torch", ...
    "import gc", ...
    "gc.collect()", ...
    "torch.cuda.empty_cache()", ...
    "torch.cuda.synchronize()" ...
]);

end
