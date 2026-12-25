function Prefs = generatePreferences()
% GENERATEPREFERENCES - Generate the default MIB preferences structure.
%
% Syntax:
%   .. code-block:: matlab
%
%      Prefs = generatePreferences()
%
% Output Arguments:
%   - **Prefs** - struct containing all MIB application preferences
%
% These defaults are also the reference for the JSON override file: its values are
% coerced back to the class and shape of the default here, see
% :func:`models.MibModel.initializePreferences`. When adding a setting with a
% restricted set of values, describe it in ``preferenceComments`` of
% :func:`models.MibModel.saveOverridePreferences`, which writes the ``_comment``
% entries of that file.
%
% Usage:
%
%   **Example 1** - initialise preferences at startup
%
%   .. code-block:: matlab
%
%      obj.mibModel.preferences = utils.defaults.generatePreferences();
%


%% ----------- USER INTERFACE PANEL -----------
% type of the mouse wheel action, 'scroll': change slices; 'zoom': zoom in/out
Prefs.System.MouseWheel = 'scroll';

% swap the left and right mouse wheel actions, 
% - 'select': pick or draw with the left mouse button; 
% - 'pan': to move the image with the left mouse button
Prefs.System.LeftMouseButton = 'select';

% image resizing method for zooming: 'auto', 'nearest', 'bicubic'
Prefs.System.ImageResizeMethod = 'auto';

% Hold Alt + mouse scroll wheel to change time points (when true)
% Hold Alt + mouse scroll wheel to return back to the slice when Alt+scroll was triggered (when false)
Prefs.System.AltWithScrollWheel = false;

% enable selection with the mouse
Prefs.System.EnableSelection = 1;

% define font structure
Prefs.System.Font.FontName = 'Helvetica';
Prefs.System.Font.FontSize = 12;
Prefs.System.FontSizeDirView = 12;     

% define number of CPU to use for parallel processing
Prefs.System.cpuParallelLimit = 2; % should be smaller than obj.mibModel.cpuParallelLimitMax, defined in utils.getMaxParpoolWorkers

% define GUI scaling settings for guide apps
Prefs.System.GUI.scaling = 1;   % scaling factor
Prefs.System.GUI.systemscaling = 1;   % scaling factor for the operating system (on Windows->Screen resolution->Make text and other items larger or smaller->
Prefs.System.GUI.uipanel = 1;   % scaling uipanel
Prefs.System.GUI.uibuttongroup = 1;   % scaling uibuttongroup
Prefs.System.GUI.uitab = 1;   % scaling uitab
Prefs.System.GUI.uitabgroup = 1;   % scaling uitabgroup
Prefs.System.GUI.axes = 1;   % scaling axes
Prefs.System.GUI.uitable = 1;   % scaling uicontrol
Prefs.System.GUI.uicontrol = 1;   % scaling uicontrol

% last used path from previous session
Prefs.System.Dirs.LastPath = '';

% ------- List of recent dirs from where images were loaded
Prefs.System.Dirs.RecentDirs = {};
Prefs.System.Dirs.RecentDirsNumber = 14;

% time in days since the previous update check
Prefs.System.Update.SinceLastCheck = 0; 
% Recheck period for the update, in days
Prefs.System.Update.RecheckPeriod = 30; 

Prefs.System.RenderingEngine = 'Viewer3d, R2022b';   % default rendering engine from R2022b, alternative is "Volshow, R2018b"
% Developer mode
Prefs.System.DeveloperMode = false;   % logical switch to turn on the developer mode, in this mode, the tooltip starts with the handle of the widget

% Path to this workstation's user statistics file.
% Statistics are stored as one file per machine (mib_user_<COMPUTERNAME>.mat)
% so that several workstations can share one folder without overwriting each
% other; the folder part of this path is what actually matters, and the shards
% found in it are summed by utils.loadUserStats.
% The default is machine-local: %APPDATA% only travels between workstations when
% an administrator configured a roaming profile, which is rarely the case. MIB
% asks once per workstation (see controllers.MibController.initialize) whether to
% use a shared folder instead, and the choice can be revisited via
% Help > Your personal stats > Set stats file...
userStatsDirDefault = utils.getUserStatsDir();
if isempty(userStatsDirDefault)
    userStatsDirDefault = utils.getPrefDir();
end
Prefs.System.UserStatsProfile = fullfile(userStatsDirDefault, ...
    sprintf('mib_user_%s.mat', utils.identifyComputerName()));
clear userStatsDirDefault;

% Whether the one-time "where should the statistics live" question was already
% asked on this workstation. Stored in mib3.mat, which is machine-local, so the
% question is asked once per computer - which is what is needed, since every
% computer has to be pointed at the shared folder independently.
Prefs.System.UserStatsPromptShown = false;

%% ----------- COLORS PANEL -----------

% default colors for the materials of models
Prefs.Colors.ModelMaterialColors = ...
    [0.6510    0.2627    0.1294;
     0.3098    0.4196    0.6706;
     1.0000    0.8000    0.4000;
     0.5882    0.6627    0.8353;
     0.2784    0.6980    0.4941;
     0.1020    0.2000    0.4353];

% Default LUT for color channels
Prefs.Colors.LUTColors = [
    1 0 0     % red
    0 1 0     % green
    0 0 1     % blue
    1 0 1     % purple
    1 1 0     % yellow
    1 .65 0]; % orange

% color for the selection layer
Prefs.Colors.SelectionColor = [0 1 0];

% color for the mask layer
Prefs.Colors.MaskColor = [1 0 1];    % color for the mask layer

% when true, the brush cursor is drawn in the color of the material the brush
% stroke is added to; when false, in the default dark green
Prefs.Colors.CursorMaterialColor = true;

% color for annotations, see below in the preferences.SegmTools.Annotations

% theme of MIB: 'System' - follow the MATLAB theme, 'Light', 'Dark'; set from
% Home ribbon -> Theme and applied with utils.setMibTheme
Prefs.Colors.Theme = 'System';

% Transparency
Prefs.Colors.SelectionTransparency = 0.75;  % Selection layer transparency
Prefs.Colors.MaskTransparency = 0;          % Mask layer transparency
Prefs.Colors.ModelTransparency = 0.75;      % Model layer transparency

% ---------- Contours settings ----------
% fast or slow method for generating contours, 
% in the "performance" method when two objects are touching each other the contour is rendered using color of an earlier material
Prefs.Styles.Contour.ThicknessRendering = 'quality'; % 'performance' or 'quality'
Prefs.Styles.Contour.ThicknessModels = 1;  % thickness of contour lines for materials of the model
Prefs.Styles.Contour.ThicknessMasks = 1;  % thickness of contour lines for masks 
Prefs.Styles.Contour.ThicknessMethodMasks = 'inwards';  % mode for making the thicker contours, 'inwards' and 'outwards'

Prefs.Styles.Labels.ShowAsContours = false;  % show labels as contours, when false as filled shapes
Prefs.Styles.Masks.ShowAsContours = true;  % show masks as contours, when false as filled shapes
Prefs.Styles.Masks.Downsampling = 'nearest';  % mask shown zoomed out: 'nearest' or 'max' (max pooling, thin lines stay visible)

%% ----------- BACKUP AND UNDO PANEL -----------

% enable undo
Prefs.Undo.Enable = 1;

% total number of steps for the Undo history
Prefs.Undo.MaxUndoHistory = 8;

% number of steps for the Undo history for whole dataset
Prefs.Undo.Max3dUndoHistory = 3;

%% ----------- EXTERNAL DIRECTORIES PANEL -----------
% these paths should be updated on each workstation individually
Prefs.ExternalDirs.FijiInstallationPath = [];       % Fiji
Prefs.ExternalDirs.OmeroInstallationPath = [];      % Omero
Prefs.ExternalDirs.ImarisInstallationPath = [];     % Imaris
Prefs.ExternalDirs.bm3dInstallationPath = [];       % BM3D
Prefs.ExternalDirs.DeepMIBDir = tempdir;            % DeepMIB network architectures
Prefs.ExternalDirs.PythonInstallationPath = [];     % Python environment
Prefs.ExternalDirs.JavaInstallationPath = [];       % Java (MATLAB R2026b+ come without it), see utils.JavaSetup
Prefs.ExternalDirs.PythonExecutionMode = 'OutOfProcess';  % type Execution Mode for pyenv
Prefs.ExternalDirs.BioFormatsMemoizerMemoDir = [];  % Bioformats Memoizer
% setting up directory for memoizer
Prefs.ExternalDirs.BioFormatsMemoizerMemoDir = fullfile(tempdir, 'mibVirtual'); 
% override default directory to c:\temp to easier find it later
if ispc
    if isfolder('c:\temp')
        if ~isfolder('c:\temp\mibVirtual')
            try
                mkdir('c:\temp\mibVirtual');
                Prefs.ExternalDirs.BioFormatsMemoizerMemoDir = 'c:\temp\mibVirtual';
            catch
                
            end
        else
            Prefs.ExternalDirs.BioFormatsMemoizerMemoDir = 'c:\temp\mibVirtual';
        end
    end
else
    Prefs.ExternalDirs.BioFormatsMemoizerMemoDir = fullfile(tempdir, 'mibVirtual');
    if ~isfolder(Prefs.ExternalDirs.BioFormatsMemoizerMemoDir)
        mkdir(Prefs.ExternalDirs.BioFormatsMemoizerMemoDir);
    end
end

%% ----------- IO (input/output) PANEL -----------
% Settings for OME-Zarr v3 (zarr3) I/O used by the io.zarr facade.
%   Library - backend for read/write:
%       'native' - bundled zarrMex engine (no external dependency, default)
%       'python' - zarr-python (v3) via the interpreter in
%                  Prefs.ExternalDirs.PythonInstallationPath
%   Smoothing - when true (default), the BigData label pyramid smooths boundaries
%       when a coarse (zoomed-out) edit is propagated up into finer levels,
%       instead of a blocky nearest-neighbour upsample.
%   ChunkCacheMB - memory budget for io.zarr.ChunkCache, which keeps decoded
%       chunks so that scrubbing and panning do not re-fetch them. Chunks are
%       often tens of slices deep, so this is what makes a remote store usable:
%       0 disables the cache.
Prefs.IO.Zarr.Library      = 'native';
Prefs.IO.Zarr.Smoothing    = false;
Prefs.IO.Zarr.ChunkCacheMB = 512;

% Settings for BioFormats / WSI image reading used by the io.bioformats facade.
%   Library - reader engine for microscopy / whole-slide files:
%       'mib'    - bundled OME Bio-Formats Java reader (default)
%       'matlab' - MATLAB built-in bioformatsread / openslideread (lazy blockedImage)
Prefs.IO.BioFormats.Library = 'mib';

%% ----------- KEY SHORTCUTS PANEL -----------
Prefs.KeyShortcuts = utils.defaults.generateKeyShortcuts();

%% ----------- FINE-TUNING PANEL -----------
% small settings without a widget of their own, edited in Preferences -> Fine-tuning;
% each of them must also be described in utils.defaults.generateTweaks
Prefs.Tweaks.Zoom.KeyFactor = 2;       % magnification factor of Zoom in/out (Q/W keys in the zoom mode)
Prefs.Tweaks.Zoom.WheelFactor = 1.1;   % magnification factor of one mouse wheel step in the zoom mode
Prefs.Tweaks.Navigation.SliceStep = 1;         % slices per arrow, Q/W or mouse wheel step
Prefs.Tweaks.Navigation.SliceShiftStep = 10;   % the same with Shift
Prefs.Tweaks.Navigation.FrameStep = 1;         % time points per Alt + mouse wheel step
Prefs.Tweaks.Navigation.FrameShiftStep = 10;   % the same with Shift
Prefs.Tweaks.Segmentation.ToolSizeWheelStep = 1;       % tool size change per Ctrl + mouse wheel step
Prefs.Tweaks.Segmentation.ToolSizeWheelShiftStep = 5;  % the same with Shift

%% ----------- SEGMENTATION TOOLS PANEL -------

% ---------- Annotations ----------
% Annotations color
Prefs.SegmTools.Annotations.Color = [1 1 0];
% Annotations font size
Prefs.SegmTools.Annotations.FontSize = 2;
Prefs.SegmTools.Annotations.ShownExtraDepth = 0;    % show annotation of previous and following slices, when above 0
Prefs.SegmTools.Annotations.FocusOnValue = false;    % focus on value when entering annotations
Prefs.SegmTools.Annotations.Precision = 3;    % precision of annotation values, an integer from 0 and above
Prefs.SegmTools.Annotations.DisplayAs = 'Label + Value';    % default visualization of annotations

% ---------- Interpolation ----------
% Interpolation type
Prefs.SegmTools.Interpolation.Type = 'shape';     % 'shape', 'line'
% Interpolation number of points
Prefs.SegmTools.Interpolation.NoPoints = 200;
% Interpolation line width for the line type
Prefs.SegmTools.Interpolation.LineWidth = 4;

% ---------- Previous segmentation tool ----------
% fast access to the selection type tools with the 'd' shortcut
Prefs.SegmTools.FavoriteTools = [3, 4];

% ----------  Brush tool   ----------
% Brush eraser factor
Prefs.SegmTools.Brush.EraserRadiusFactor = 1.6;

% ---------- Superpixels preferences ----------
Prefs.SegmTools.Superpixels.NoWatershed = 15;
Prefs.SegmTools.Superpixels.InvertWatershed = 1;
Prefs.SegmTools.Superpixels.NoSLIC = 230;
Prefs.SegmTools.Superpixels.CompactSLIC = 99;

% ---------- Graphcut preferences ----------
% [width height depth] in pixels of the local window of the 3D mode, centred on the view
Prefs.SegmTools.Graphcut.LocalWindowSize = [768 768 128];

% ---------- Segment-anything preferences ----------
Prefs.SegmTools.SAM.samVersion = 'SAM2'; % use "SAM1" or "SAM2"
Prefs.SegmTools.SAM1.linksFile = ['assets', filesep, 'json', filesep, 'sam_links.json'];     % location of sam_links.json file with SAM links settings, relative to MIB path!
Prefs.SegmTools.SAM1.backbone = 'vit_b (0.4Gb)';     % 'vit_h (2.5Gb)', 'vit_l (1.2Gb)', 'vit_b (0.4Gb)'
Prefs.SegmTools.SAM1.environment = 'cuda';     % 'cuda', 'cpu'
Prefs.SegmTools.SAM1.points_per_side = 32;
Prefs.SegmTools.SAM1.points_per_batch = 64;
Prefs.SegmTools.SAM1.pred_iou_thresh =  0.88;
Prefs.SegmTools.SAM1.stability_score_thresh = 0.95;
Prefs.SegmTools.SAM1.box_nms_thresh = 0.7;
Prefs.SegmTools.SAM1.crop_n_layers = 0;
Prefs.SegmTools.SAM1.crop_nms_thresh = 0.7;
Prefs.SegmTools.SAM1.crop_overlap_ratio = 0.3413; % 512/1500
Prefs.SegmTools.SAM1.crop_n_points_downscale_factor = 1;
% Prefs.SegmTools.SAM1.point_grids: Optional[List[np.ndarray]] = None;
Prefs.SegmTools.SAM1.min_mask_region_area = 0;
% The form masks are returned in. Can be 'binary_mask', 'uncompressed_rle', or 'coco_rle'. 
% 'coco_rle' requires pycocotools. For large resolutions, 'binary_mask' may consume 
% large amounts of memory
% Prefs.SegmTools.SAM1.output_mode = "binary_mask";
Prefs.SegmTools.SAM1.sam_installation_path = [];
Prefs.SegmTools.SAM1.showProgressBar = false;     % show or not the progress bar dialog when doing SAM segmentation with points

% define separate settings for SAM2
Prefs.SegmTools.SAM2.linksFile = ['assets', filesep, 'json', filesep, 'sam2_links.json'];     % location of sam_links.json file with SAM links settings, relative to MIB path!
Prefs.SegmTools.SAM2.backbone = 'sam2_hiera_t (0.15Gb)';     % 'sam2_hiera_t (0.15Gb), sam2_hiera_s (0.18Gb), sam2_hiera_base_plus (0.32Gb), sam2_hiera_l (0.90Gb)'
Prefs.SegmTools.SAM2.environment = 'cuda';     % 'cuda', 'cpu'
Prefs.SegmTools.SAM2.sam_installation_path = [];
Prefs.SegmTools.SAM2.showProgressBar = false;     

Prefs.SegmTools.SAM2.points_per_side = 32;
Prefs.SegmTools.SAM2.points_per_batch = 64;
Prefs.SegmTools.SAM2.pred_iou_thresh = 0.8;
Prefs.SegmTools.SAM2.stability_score_thresh = 0.95;
Prefs.SegmTools.SAM2.stability_score_offset = 1.0;
Prefs.SegmTools.SAM2.crop_n_layers = 0;
Prefs.SegmTools.SAM2.box_nms_thresh = 0.7;
Prefs.SegmTools.SAM2.crop_n_points_downscale_factor = 1;
Prefs.SegmTools.SAM2.min_mask_region_area = 0;
Prefs.SegmTools.SAM2.use_m2m = false;

% ------------- Presets -------------
Prefs.SegmTools.Presets.Annotations.Set1.ShowPrompt = true;
Prefs.SegmTools.Presets.Annotations.Set1.FocusOnValue = false;
Prefs.SegmTools.Presets.Annotations.Set1.Size = 2;     % '1 (pt 8)', '2 (pt 10)', '3 (pt 12)', '4 (pt 14)', '5 (pt 16)', '6 (pt 18)', '7 (pt 20)'
Prefs.SegmTools.Presets.Annotations.Set1.Color = [1 1 0];
Prefs.SegmTools.Presets.Annotations.Set1.ExtraSlices = 0;
Prefs.SegmTools.Presets.Annotations.Set1.DisplayAs = 'Label + Value'; % 'Label + Value', 'Marker', 'Label', 'Value'
Prefs.SegmTools.Presets.Annotations.Set2.ShowPrompt = true;
Prefs.SegmTools.Presets.Annotations.Set2.FocusOnValue = false;
Prefs.SegmTools.Presets.Annotations.Set2.Size = 4;
Prefs.SegmTools.Presets.Annotations.Set2.Color = [1 1 0];
Prefs.SegmTools.Presets.Annotations.Set2.ExtraSlices = 0;
Prefs.SegmTools.Presets.Annotations.Set2.DisplayAs = 'Label + Value'; % 'Label + Value', 'Marker', 'Label', 'Value'
Prefs.SegmTools.Presets.Annotations.Set3.ShowPrompt = true;
Prefs.SegmTools.Presets.Annotations.Set3.FocusOnValue = false;
Prefs.SegmTools.Presets.Annotations.Set3.Size = 7;
Prefs.SegmTools.Presets.Annotations.Set3.Color = [1 1 0];
Prefs.SegmTools.Presets.Annotations.Set3.ExtraSlices = 0;
Prefs.SegmTools.Presets.Annotations.Set3.DisplayAs = 'Label + Value'; % 'Label + Value', 'Marker', 'Label', 'Value'

Prefs.SegmTools.Presets.Lines3D.Set1.Click = 'Add node';
Prefs.SegmTools.Presets.Lines3D.Set1.ShiftClick = 'New tree';
Prefs.SegmTools.Presets.Lines3D.Set1.CtrlClick = 'Assign active node';
Prefs.SegmTools.Presets.Lines3D.Set1.AltClick = 'Modify active node';
Prefs.SegmTools.Presets.Lines3D.Set2.Click = 'Add node';
Prefs.SegmTools.Presets.Lines3D.Set2.ShiftClick = 'New tree';
Prefs.SegmTools.Presets.Lines3D.Set2.CtrlClick = 'Assign active node';
Prefs.SegmTools.Presets.Lines3D.Set2.AltClick = 'Modify active node';
Prefs.SegmTools.Presets.Lines3D.Set3.Click = 'Add node';
Prefs.SegmTools.Presets.Lines3D.Set3.ShiftClick = 'New tree';
Prefs.SegmTools.Presets.Lines3D.Set3.CtrlClick = 'Assign active node';
Prefs.SegmTools.Presets.Lines3D.Set3.AltClick = 'Modify active node';

Prefs.SegmTools.Presets.Brush.Set1.Radius = 2;
Prefs.SegmTools.Presets.Brush.Set1.Watershed = false;
Prefs.SegmTools.Presets.Brush.Set1.SLIC = false;
Prefs.SegmTools.Presets.Brush.Set1.Eraser = 1.5;
Prefs.SegmTools.Presets.Brush.Set1.FixBrushToScreen = false;
Prefs.SegmTools.Presets.Brush.Set2.Radius = 8;
Prefs.SegmTools.Presets.Brush.Set2.Watershed = false;
Prefs.SegmTools.Presets.Brush.Set2.SLIC = false;
Prefs.SegmTools.Presets.Brush.Set2.Eraser = 1.5;
Prefs.SegmTools.Presets.Brush.Set2.FixBrushToScreen = false;
Prefs.SegmTools.Presets.Brush.Set3.Radius = 50;
Prefs.SegmTools.Presets.Brush.Set3.Watershed = false;
Prefs.SegmTools.Presets.Brush.Set3.SLIC = false;
Prefs.SegmTools.Presets.Brush.Set3.Eraser = 1.5;
Prefs.SegmTools.Presets.Brush.Set3.FixBrushToScreen = false;

Prefs.SegmTools.Presets.BWThresholding.Set1.Adaptive = false;
Prefs.SegmTools.Presets.BWThresholding.Set1.BlackOnWhite = 'black-on-white';
Prefs.SegmTools.Presets.BWThresholding.Set1.Switch3D = false;
Prefs.SegmTools.Presets.BWThresholding.Set1.Invert = false;
Prefs.SegmTools.Presets.BWThresholding.Set1.ParameterLo = 0;
Prefs.SegmTools.Presets.BWThresholding.Set1.ParameterHi = 255;
Prefs.SegmTools.Presets.BWThresholding.Set1.SliderStep = 3;
Prefs.SegmTools.Presets.BWThresholding.Set2.Adaptive = false;
Prefs.SegmTools.Presets.BWThresholding.Set2.BlackOnWhite = 'black-on-white';
Prefs.SegmTools.Presets.BWThresholding.Set2.Switch3D = false;
Prefs.SegmTools.Presets.BWThresholding.Set2.Invert = false;
Prefs.SegmTools.Presets.BWThresholding.Set2.ParameterLo = 0;
Prefs.SegmTools.Presets.BWThresholding.Set2.ParameterHi = 128;
Prefs.SegmTools.Presets.BWThresholding.Set2.SliderStep = 3;
Prefs.SegmTools.Presets.BWThresholding.Set3.Adaptive = false;
Prefs.SegmTools.Presets.BWThresholding.Set3.BlackOnWhite = 'black-on-white';
Prefs.SegmTools.Presets.BWThresholding.Set3.Switch3D = false;
Prefs.SegmTools.Presets.BWThresholding.Set3.Invert = false;
Prefs.SegmTools.Presets.BWThresholding.Set3.ParameterLo = 128;
Prefs.SegmTools.Presets.BWThresholding.Set3.ParameterHi = 255;
Prefs.SegmTools.Presets.BWThresholding.Set3.SliderStep = 3;

Prefs.SegmTools.Presets.DragNDrop.Set1.Shift = 1;
Prefs.SegmTools.Presets.DragNDrop.Set1.Layer= 'selection'; % 'selection', 'mask', 'model'
Prefs.SegmTools.Presets.DragNDrop.Set2.Shift = 4;
Prefs.SegmTools.Presets.DragNDrop.Set2.Layer= 'selection';
Prefs.SegmTools.Presets.DragNDrop.Set3.Shift = 10;
Prefs.SegmTools.Presets.DragNDrop.Set3.Layer= 'selection';

Prefs.SegmTools.Presets.MagicWand.Set1.Method= 'Magic Wand'; % 'Magic Wand' or 'Region Grow'
Prefs.SegmTools.Presets.MagicWand.Set1.VariationLo = 6;
Prefs.SegmTools.Presets.MagicWand.Set1.VariationHi = 6;
Prefs.SegmTools.Presets.MagicWand.Set1.Radius = 0;
Prefs.SegmTools.Presets.MagicWand.Set1.Connect = 8; % 8 or 4
Prefs.SegmTools.Presets.MagicWand.Set2.Method = 'Magic Wand'; % 'Magic Wand' or 'Region Grow'
Prefs.SegmTools.Presets.MagicWand.Set2.VariationLo = 12;
Prefs.SegmTools.Presets.MagicWand.Set2.VariationHi = 12;
Prefs.SegmTools.Presets.MagicWand.Set2.Radius = 0;
Prefs.SegmTools.Presets.MagicWand.Set2.Connect = 8; % 8 or 4
Prefs.SegmTools.Presets.MagicWand.Set3.Method = 'Region Grow'; % 'Magic Wand' or 'Region Grow'
Prefs.SegmTools.Presets.MagicWand.Set3.VariationLo = 24;
Prefs.SegmTools.Presets.MagicWand.Set3.VariationHi = 24;
Prefs.SegmTools.Presets.MagicWand.Set3.Radius = 0;
Prefs.SegmTools.Presets.MagicWand.Set3.Connect = 8; % 8 or 4

Prefs.SegmTools.Presets.MembraClickTracker.Set1.Scale = 0.2;
Prefs.SegmTools.Presets.MembraClickTracker.Set1.Width = 2;
Prefs.SegmTools.Presets.MembraClickTracker.Set1.StraightLine = false;
Prefs.SegmTools.Presets.MembraClickTracker.Set1.BlackSignal = true;
Prefs.SegmTools.Presets.MembraClickTracker.Set1.RecenterView= true;
Prefs.SegmTools.Presets.MembraClickTracker.Set2.Scale = 0.2;
Prefs.SegmTools.Presets.MembraClickTracker.Set2.Width = 4;
Prefs.SegmTools.Presets.MembraClickTracker.Set2.StraightLine = false;
Prefs.SegmTools.Presets.MembraClickTracker.Set2.BlackSignal = true;
Prefs.SegmTools.Presets.MembraClickTracker.Set2.RecenterView= true;
Prefs.SegmTools.Presets.MembraClickTracker.Set3.Scale = 0.2;
Prefs.SegmTools.Presets.MembraClickTracker.Set3.Width = 4;
Prefs.SegmTools.Presets.MembraClickTracker.Set3.StraightLine = true;
Prefs.SegmTools.Presets.MembraClickTracker.Set3.BlackSignal = true;
Prefs.SegmTools.Presets.MembraClickTracker.Set3.RecenterView= true;

Prefs.SegmTools.Presets.ObjectPicker.Set1.lassoType = 'Click';
Prefs.SegmTools.Presets.ObjectPicker.Set1.lassoMode = 'Add';
Prefs.SegmTools.Presets.ObjectPicker.Set1.Objects3D = false;
Prefs.SegmTools.Presets.ObjectPicker.Set2.lassoType = 'Rectangle';
Prefs.SegmTools.Presets.ObjectPicker.Set2.lassoMode = 'Add';
Prefs.SegmTools.Presets.ObjectPicker.Set2.Objects3D = false;
Prefs.SegmTools.Presets.ObjectPicker.Set3.lassoType = 'Lasso';
Prefs.SegmTools.Presets.ObjectPicker.Set3.lassoMode = 'Add';
Prefs.SegmTools.Presets.ObjectPicker.Set3.Objects3D = false;

Prefs.SegmTools.Presets.SAM.Set1.Method = 'Interactive';
Prefs.SegmTools.Presets.SAM.Set1.Dataset = '2D, Slice'; % '2D, Slice', '3D, Stack', 4D, Dataset'
Prefs.SegmTools.Presets.SAM.Set1.Destination = 'selection'; % 'selection', 'mask', 'labels'
Prefs.SegmTools.Presets.SAM.Set1.Mode = 'replace'; % 'replace', 'add', 'subtract', 'add, +next material'
Prefs.SegmTools.Presets.SAM.Set2.Method = 'Interactive';
Prefs.SegmTools.Presets.SAM.Set2.Dataset = '3D, Stack'; % '2D, Slice', '3D, Stack', 4D, Dataset'
Prefs.SegmTools.Presets.SAM.Set2.Destination = 'labels'; % 'selection', 'mask', 'labels'
Prefs.SegmTools.Presets.SAM.Set2.Mode = 'add'; % 'replace', 'add', 'subtract', 'add, +next material'
Prefs.SegmTools.Presets.SAM.Set3.Method = 'Landmarks';
Prefs.SegmTools.Presets.SAM.Set3.Dataset = '3D, Stack'; % '2D, Slice', '3D, Stack', 4D, Dataset'
Prefs.SegmTools.Presets.SAM.Set3.Destination = 'selection'; % 'selection', 'mask', 'labels'
Prefs.SegmTools.Presets.SAM.Set3.Mode = 'replace'; % 'replace', 'add', 'subtract', 'add, +next material'

% two favorite tools available via Ctrl+D and Shift+D key shortcuts
Prefs.SegmTools.FavoriteToolA = 'Brush';    % Shift+D, one of tools within the Segmentation panel
Prefs.SegmTools.FavoriteToolB = 'Segment-anything model'; % Ctrl+D, one of tools within the Segmentation panel

%% -------------  IMAGE PROCESSING TOOLS ----------

% ---------  Image Arithmetics ---------------------
% a cell array with the recent image arithmetic functions
Prefs.ImageArithmetic.Actions = {'I = I*2'};
% a cell array with the input variables for the corresponding operation
Prefs.ImageArithmetic.InputVars = {'I'};
% a cell array with the output variables for the corresponding operation
Prefs.ImageArithmetic.OutputVars = {'I'};
% Number of stored actions
Prefs.ImageArithmetic.NoStoredActions = 10;

%% ------------- VolRen -------------
Prefs.VolRen.Viewer.backgroundColor = [0 0.329 0.529]; 
Prefs.VolRen.Viewer.gradientColor = [0 0.561 1];
Prefs.VolRen.Viewer.backgroundGradient = 'on';
Prefs.VolRen.Viewer.lighting = 'on';
Prefs.VolRen.Viewer.lightColor = [1 1 1];
Prefs.VolRen.Viewer.showScaleBar = true;
Prefs.VolRen.Viewer.scaleBarUnits = 'um';
Prefs.VolRen.Viewer.showOrientationAxes = true;
Prefs.VolRen.Viewer.showBox = true;
Prefs.VolRen.Viewer.AmbientLight = 0.4;
Prefs.VolRen.Viewer.DiffuseLight = 0.4;

% 'orbit' - rotation is done around the center of the volume
% 'cursor' - rotation around the clicked object
Prefs.VolRen.Viewer.rotationMode = 'orbit'; 

Prefs.VolRen.Volume.renderer = 'VolumeRendering';
Prefs.VolRen.Volume.gradientOpacityValue = 0.3;
Prefs.VolRen.Volume.volumeAlphaCurve.x = [0 .3 .7 1];
Prefs.VolRen.Volume.volumeAlphaCurve.y = [1 1 0 0];
Prefs.VolRen.Volume.isosurfaceValue = 0.5;
Prefs.VolRen.Volume.colormapName = 'gray';
Prefs.VolRen.Volume.colormapInvert = true;
Prefs.VolRen.Volume.colormapBlackPoint = 0;
Prefs.VolRen.Volume.colormapWhitePoint = 255;
Prefs.VolRen.Volume.markerSize = 15;

Prefs.VolRen.Animation.noFrames = 120;  % default number of frames
Prefs.VolRen.Animation.fps = 24;        % default frames per second of a new animation
Prefs.VolRen.Animation.timeline = struct();   % animation of the last 3D viewer, core.AnimationTimeline.toStruct

%% ------------- DeepMIB -------------
Prefs.Deep.OriginalTrainingImagesDir = '';
Prefs.Deep.OriginalPredictionImagesDir = '';
Prefs.Deep.ImageFilenameExtension = {'AM'};
Prefs.Deep.ResultingImagesDir = '';
Prefs.Deep.CompressProcessedImages = false;
Prefs.Deep.CompressProcessedModels = true;
Prefs.Deep.ValidationFraction = 0.25;
Prefs.Deep.MiniBatchSize = 1;
Prefs.Deep.RandomGeneratorSeed = 2;
Prefs.Deep.RelativePaths = false;

Prefs.Deep.TrainingOpt.solverName = 'adam';
Prefs.Deep.TrainingOpt.MaxEpochs = 500;
Prefs.Deep.TrainingOpt.MaxTime = 0;     % new in MIB3, maximal training time in hours, 0 - not used
Prefs.Deep.TrainingOpt.Shuffle = 'every-epoch';
Prefs.Deep.TrainingOpt.InitialLearnRate = 0.001;
Prefs.Deep.TrainingOpt.LearnRateSchedule = 'piecewise';
Prefs.Deep.TrainingOpt.LearnRateDropPeriod = 50;
Prefs.Deep.TrainingOpt.LearnRateDropFactor = 0.9;
Prefs.Deep.TrainingOpt.L2Regularization = 0.0001;
Prefs.Deep.TrainingOpt.Momentum = 0.9;
Prefs.Deep.TrainingOpt.GradientDecayFactor = 0.9;    % new in version 2.71
Prefs.Deep.TrainingOpt.SquaredGradientDecayFactor = 0.999; % new in version 2.71
Prefs.Deep.TrainingOpt.GradientThreshold = Inf;  % new in MIB3, decrease to limit oscillations in dice
Prefs.Deep.TrainingOpt.GradientThresholdMethod = 'l2norm';  % new in MIB3; l2norm, global-l2norm, absolute-value
Prefs.Deep.TrainingOpt.ValidationFrequency = 0.2;
Prefs.Deep.TrainingOpt.ValidationPatience = Inf;   % new in version 2.71
Prefs.Deep.TrainingOpt.Plots = 'training-progress';  
Prefs.Deep.TrainingOpt.OutputNetwork = 'last-iteration';     % new in v 2.82, requires R2021b
Prefs.Deep.TrainingOpt.CheckpointFrequency = 200;              % new in v 2.83, requires R2022a

Prefs.Deep.InputLayerOpt.Normalization = 'none';
Prefs.Deep.InputLayerOpt.Mean = [];
Prefs.Deep.InputLayerOpt.StandardDeviation = [];
Prefs.Deep.InputLayerOpt.Min = [];
Prefs.Deep.InputLayerOpt.Max = [];

Prefs.Deep.ActivationLayerOpt.clippedReluLayer.Ceiling = 10;
Prefs.Deep.ActivationLayerOpt.leakyReluLayer.Scale = 0.01;
Prefs.Deep.ActivationLayerOpt.eluLayer.Alpha = 1;

Prefs.Deep.SegmentationLayerOpt.focalLossLayer.Alpha = 0.25;
Prefs.Deep.SegmentationLayerOpt.focalLossLayer.Gamma = 2;
Prefs.Deep.SegmentationLayerOpt.dicePixelCustom.ExcludeExerior = false;     % exclude exterior class from calculation of the loss function

Prefs.Deep.AugOpt2D = deepmib.generateDefaultAugmentations('2D');
Prefs.Deep.AugOpt3D = deepmib.generateDefaultAugmentations('3D');

Prefs.Deep.ScoreExportOpt.Precision = 8;   % define precision for the output scores, '8' or '16' bit
Prefs.Deep.ScoreExportOpt.IncludeExterior = true;  % when false scores for exterior material are excluded from file output

% settings of the "Zarr3 (BigData)" score files of prediction (updateScoreExportSettings)
Prefs.Deep.ScoreExportOpt.ZarrFormat = 'v3';   % 'v3' or 'v2', zarr format of the score stores
Prefs.Deep.ScoreExportOpt.Location = 'Next to images';  % destination: 'Next to images', 'ResultsScores' or 'Ask' (folder asked at Predict)
Prefs.Deep.ScoreExportOpt.Levels = 0;   % number of pyramid levels, 0 = the levels of the image below the predicted one (automatic for non-zarr images)
Prefs.Deep.ScoreExportOpt.ChunkSize = [0 0 0];   % chunk [y x z], 0s = the chunks of the image ([256 256 16] for non-zarr images)
Prefs.Deep.ScoreExportOpt.ShardSize = [0 0 0];   % chunks per shard [y x z], 0s = no sharding (zarr v3 only)
Prefs.Deep.ScoreExportOpt.DownsampleMethod = 'cubic';   % coarser levels of the scores: 'cubic', 'bilinear', 'nearest' or 'max' (max pooling)
Prefs.Deep.ScoreExportOpt.DownsampleStrategy = 'Auto';   % pyramid of images that are not zarr: 'Auto' (Anisotropy-preserving for Z voxel >= 1.5 x XY voxel, else XY only), 'XY only', 'Anisotropy-preserving' or 'Anisotropy-preserving + isotropic level'; zarr images always follow the pyramid of the image
Prefs.Deep.ScoreExportOpt.Compressors = 'zstd';   % 'zstd', 'gzip' or 'none'
Prefs.Deep.ScoreExportOpt.CompressionLevel = 7;   % zstd 1-22, gzip 1-9

% settings of the "Zarr3 (BigData model)" output of prediction (updateModelOutputSettings)
Prefs.Deep.ZarrModelOpt.ZarrFormat = 'v3';   % 'v3' or 'v2', zarr format of the model stores
Prefs.Deep.ZarrModelOpt.Location = 'Next to images';  % destination: 'Next to images', 'ResultsModels' or 'Ask' (folder asked at Predict)
Prefs.Deep.ZarrModelOpt.Levels = 0;   % number of pyramid levels, 0 = as many as the image
Prefs.Deep.ZarrModelOpt.ChunkSize = [0 0 0];   % chunk [y x z], 0s = the chunks of the image
Prefs.Deep.ZarrModelOpt.ShardSize = [0 0 0];   % chunks per shard [y x z], 0s = no sharding (zarr v3 only)
Prefs.Deep.ZarrModelOpt.DownsampleMethod = 'nearest';   % coarser levels: 'nearest' or 'mode' (majority vote)
Prefs.Deep.ZarrModelOpt.DownsampleStrategy = 'Auto';   % pyramid of images that are not zarr: 'Auto', 'XY only', 'Anisotropy-preserving' or 'Anisotropy-preserving + isotropic level'; zarr images always follow the pyramid of the image
Prefs.Deep.ZarrModelOpt.Compressors = 'zstd';   % 'zstd', 'gzip' or 'none'
Prefs.Deep.ZarrModelOpt.CompressionLevel = 7;   % zstd 1-22, gzip 1-9; 7 compresses labels 15-25% better than the zstd default 3 at similar speed

Prefs.Deep.DynamicMaskOpt.Method = 'Keep above threshold';  % 'Keep above threshold' or 'Keep below threshold'
Prefs.Deep.DynamicMaskOpt.ThresholdValue = 0;
Prefs.Deep.DynamicMaskOpt.InclusionThreshold = 0;     % Inclusion threshold for mask blocks

% settings for resizing of images before prediction (updateImageDownsamplingSettings)
Prefs.Deep.ImageDownsamplingOpt.Mode = 'Downsampling factor';   % 'Downsampling factor' or 'Image size'
Prefs.Deep.ImageDownsamplingOpt.KeepAspectRatio = true;     % same scale for all dimensions
Prefs.Deep.ImageDownsamplingOpt.Factor = [2 2 2];     % factors for [x y z]
Prefs.Deep.ImageDownsamplingOpt.ImageSize = [];     % [width height] in pixels, [] = not specified yet

% settings for stitching of instances across tiles during 2D Instance prediction
Prefs.Deep.OverlapInstancesOpt.DetectionThreshold = 0.5;    % confidence threshold of segmentObjects [both overlap modes]
Prefs.Deep.OverlapInstancesOpt.MergeIoU = 0.5;      % in-band intersection-over-union to merge detections ['IoU merge' mode]
Prefs.Deep.OverlapInstancesOpt.MergeIoA = 0.8;      % in-band intersection-over-smaller-area to merge detections ['IoU merge' mode]
Prefs.Deep.OverlapInstancesOpt.MinSplitArea = 100;  % min area, px, of a component when splitting a stitched label into separate objects [both overlap modes]

Prefs.Deep.Metrics.Accuracy = true;  % parameters for metrics evaluation
Prefs.Deep.Metrics.BFscore = false;
Prefs.Deep.Metrics.GlobalAccuracy = true;
Prefs.Deep.Metrics.IOU = true;
Prefs.Deep.Metrics.WeightedIOU = true;
Prefs.Deep.Metrics.InstanceIoUThresholds = '0.1:0.1:0.9';    % IoU thresholds of the 2D Instance evaluation, a MATLAB expression

% Settings for sending 
Prefs.Deep.SendReports.T_SendReports = false;   % main switch send or not the reports
Prefs.Deep.SendReports.TO_email = 'user@gmail.com';
Prefs.Deep.SendReports.SMTP_server = 'smtp-relay.brevo.com';
Prefs.Deep.SendReports.SMTP_port = '587';
Prefs.Deep.SendReports.SMTP_auth = true;
Prefs.Deep.SendReports.SMTP_starttls = true;
Prefs.Deep.SendReports.SMTP_username = 'user@gmail.com';
Prefs.Deep.SendReports.SMTP_password = '';
Prefs.Deep.SendReports.sendWhenFinished = false;
Prefs.Deep.SendReports.sendDuringRun = false;

%% ----------- "DO NOT SHOW AGAIN" DIALOGS --------------
% Persistent registry of one-time informational dialogs the user has dismissed
% with a "Do not show again" checkbox. Each field is a logical keyed by a dialog
% name, e.g. Prefs.DoNotShowDialogs.BigDataModelCreated = true. Stored in
% preferences (not sessionSettings) so the choice survives across sessions.
Prefs.DoNotShowDialogs = struct();

%% ----------- TIP OF THE DAY --------------
% index of the next tip to show
Prefs.Tips.CurrentTipIndex = 1;

% show or not the tips during startup
Prefs.Tips.ShowTips = false;

% List of files with tips, have to be initiated on the target workstation
Prefs.Tips.Files = [];

%%  ----------- USER SETTINGS --------------
Prefs.Users.Tiers.logStartDate = datetime('now');
Prefs.Users.Tiers.collectedPoints = 0;    % user points accumulated to unlock tiers in MIB
Prefs.Users.Tiers.mouseTravelDistance = 0;    % in meters, movement of mouse over the screen without painting in meters, directly translated into points
Prefs.Users.Tiers.brushTravelDistance = 0;    % in meters, movement of mouse during use of brush tool, translated into points as distance x10
Prefs.Users.Tiers.tierLevel = 1;

% specific tools counts
Prefs.Users.Tiers.numberOfLoadedDatasets = 0;   
Prefs.Users.Tiers.numberOfImageFilterings = 0;  
Prefs.Users.Tiers.numberOfBatchProcessings = 0; 
Prefs.Users.Tiers.numberOfSnapAndMovies = 0; 
Prefs.Users.Tiers.numberOfBall3D = 0;   
Prefs.Users.Tiers.numberOfLine3D = 0;   
Prefs.Users.Tiers.numberOfAnnotations = 0; 
Prefs.Users.Tiers.numberOfBWThresholdings = 0; 
Prefs.Users.Tiers.numberOfDragDropMaterials = 0;    
Prefs.Users.Tiers.numberOfLassos = 0;   
Prefs.Users.Tiers.numberOfMagicWands = 0; 
Prefs.Users.Tiers.numberOfObjectPickers = 0;    
Prefs.Users.Tiers.numberOfMembraneClickTrackers = 0; 
Prefs.Users.Tiers.numberOfSAMclicks = 0;    
Prefs.Users.Tiers.numberOfSpots = 0;    
Prefs.Users.Tiers.numberOfGraphcuts = 0;    
Prefs.Users.Tiers.numberOfTrainedDeepNetworks = 0; 
Prefs.Users.Tiers.numberOfInferencedDeepNetworks = 0; 
Prefs.Users.Tiers.numberOfMeasurements = 0; 
Prefs.Users.Tiers.numberOfGetStats = 0;    
Prefs.Users.Tiers.numberOfKeyShortcuts = 0; % key shortcuts
Prefs.Users.Tiers.numberOfAlignments = 0; 
Prefs.Users.Tiers.numberOfStitchings = 0;
Prefs.Users.Tiers.numberOfRenameShuffles = 0;   % rename and shuffle, restore
Prefs.Users.Tiers.numberOfSavedDatasets = 0;
Prefs.Users.Tiers.numberOfSavedLayers = 0;  % saved models and masks
Prefs.Users.Tiers.numberOfCrops = 0;
Prefs.Users.Tiers.numberOfResamplings = 0;
Prefs.Users.Tiers.numberOfTransformations = 0;  % flip, rotate, transpose, reslice
Prefs.Users.Tiers.numberOfInterpolations = 0;
Prefs.Users.Tiers.numberOfContrastAdjustments = 0;  % CLAHE, normalization, white balance
Prefs.Users.Tiers.numberOfImageArithmetics = 0;
Prefs.Users.Tiers.numberOfMorphOps = 0;     % morphological operations, content-aware fill, image frame
Prefs.Users.Tiers.numberOfGlobalThresholdings = 0;
Prefs.Users.Tiers.numberOfObjectSeparations = 0;
Prefs.Users.Tiers.numberOfDebrisRemovals = 0;
Prefs.Users.Tiers.numberOfInstanceEdits = 0;
Prefs.Users.Tiers.numberOfPixelClassifiers = 0;     % trained and applied pixel classifiers
Prefs.Users.Tiers.numberOfStereologies = 0;
Prefs.Users.Tiers.numberOfCroppedObjects = 0;   % crop objects to files
Prefs.Users.Tiers.numberOfChunkings = 0;    % chunking export and import
Prefs.Users.Tiers.numberOfWoundHealings = 0;

Prefs.Users.singleToolScores = 0.5;   % score awarded for a single standard tool use (i.e. Ball3D or spot)
Prefs.Users.tierPointsCoef = 500;  % for points calculations, as nextTier = tierPointsCoef * 2^[userTier];
% requires to move brush for
% (500*2^1)/10 meters to reach level 2, i.e. 1 brush meter is equeal to 10 mouse move meters
% requires to move mouse for (500*2^1)/1 meters to reach level 2
Prefs.Users.tierLevelRanks = {...
    '1 - Microbe Enthusiast', ...
    '2 - Bacterial Boss', ...
    '3 - Organelle Magician', ...
    '4 - Mitochondria Navigator', ...
    '5 - Nucleus Ninja', ...
    '6 - Synapse Surfer', ...
    '7 - Cell Explorer', ...
    '8 - Magnification Maestro', ...
    '9 - Microscopy Mastermind', ...
    '10 - MIB Guru' };

%% ------------  SAVE TO MAT FILE   ------------
% outputPath = fileparts(which('mib3.m'));
% outputPath = fullfile(outputPath, 'assets', 'mibDefaultPrefs.mat');
% save(outputPath, 'Prefs');

end
