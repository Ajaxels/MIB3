classdef Graphcut < handle
% GRAPHCUT - Controller for graph-cut (max-flow/min-cut) image segmentation.
%
% Provides 2D-per-slice, 2D-all-slices, 3D, and 3D-grid segmentation modes
% using SLIC or Watershed supervoxels combined with maxflow/mincut optimization.
% Available from MIB → Ribbon → Segmentation → Graphcut.

    properties
        mibModel
        % handle to MibModel
        mibGUI
        % shortcut to mibModel.mibGUI (parent figure for dialogs)
        view
        % handle to the view (core.ChildView wrapping views.GraphcutGUI)
        listener
        % cell array with handles to event listeners
        graphcut
        % struct array with graphcut data:
        %   .slic          - superpixel/supervoxel label array
        %   .noPix         - number of superpixels/supervoxels
        %   .Graph         - cell of sparse adjacency graphs for maxflow
        %   .Edges         - cell of edge lists [src dst]
        %   .EdgesValues   - cell of edge values (SLIC: difference of the mean intensities,
        %                    Watershed: mean intensity of the line between the superpixels)
        %   .EdgesArea     - cell of contact sizes per edge (third output of imRichRAG);
        %                    missing in graphs made before 2026-11-21
        %   .weightByContact - logical, the edge weights were multiplied by the contact size
        %   .PixelIdxList  - (optional) pixel index lists per superpixel
        %   .bb            - bounding box [x1 x2 y1 y2 z1 z2]
        %   .grid          - struct with grid tile bounding boxes (mode3dGridRadio)
        %   .version       - graphcut format version (2.2)
        %   .mode          - segmentation mode string
        %   .binVal        - binning factors [xy z]
        %   .colCh         - color channel index
        %   .spSize        - superpixel size parameter
        %   .spCompact     - SLIC compactness parameter
        %   .superPixType  - 'SLIC' or 'Watershed'
        %   .blackOnWhite  - signal polarity flag
        %   .scaleFactor   - edge weight scaling factor
        %   .dilateMode    - 'pre' or 'post' dilation mode
        %   .tilesX/Y/Z    - grid tile counts
        graphcutVersion = 2.2 
        % version of the graphcut structure
        mode
        % active segmentation mode string:
        %   'mode2dCurrentRadio' | 'mode2dRadio' | 'mode3dRadio' | 'mode3dGridRadio'
        realtimeSwitch
        % logical: enable real-time segmentation on model paint
        slicSize
        % size parameter for SLIC superpixels
        watershedSize
        % size parameter for Watershed superpixels
        shownLabelObj
        % cell array: label vectors of currently displayed superpixels
        seedObj
        % cell array: object seeds per slice (3D modes)
        seedBg
        % cell array: background seeds per slice (3D modes)
        timerElapsed
        % elapsed time of last segmentation (seconds); controls waitbar display
        timerElapsedMax
        % threshold (seconds): show waitbar when timerElapsed exceeds this
        mibController
        % handle to MibController (optional); needed to draw the outline of the local window
        localWindowLast = []
        % state of the last segmentation in the local window: struct with
        %   .bounds - [x1 x2 y1 y2 z1 z2] of the window, in pixels of the dataset
        %   .ownIds - ids of the supervoxels that the cut itself put into the object,
        %             not those kept from the mask; in the same window they are not kept
        localWindowOutline = []
        % handle to the line that outlines the local window in the image view
        localWindowCache = []
        % what the local segmentation derives from the window and the graph only, kept
        % while both stay the same (e.g. between real-time strokes): struct with .bounds
        % (as localWindowLast.bounds), .localIds, .localSlic (uint32, window numbering),
        % .isLabelled, .windowVoxels, .localGraph; cleared when the graph changes
    end

    events
        CloseEvent
        % fired when the window is closed, notifies MibController to remove this child
    end

    methods (Static)
        function ViewListner_Callback2(obj, ~, evnt)
        % VIEWLISTNER_CALLBACK2 - React to model events; clean up listeners if the view is gone.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      controllers.Graphcut.ViewListner_Callback2(obj, src, evnt)
        %
        % Input Arguments:
        %   - **obj** - handle to the ``Graphcut`` controller
        %   - **evnt** - event data; ``evnt.EventName`` is inspected for dispatch
            if ~isvalid(obj) || isempty(obj.view) || ~isvalid(obj.view.gui)
                for i = 1:numel(obj.listener); delete(obj.listener{i}); end
                return;
            end
            switch evnt.EventName
                case {'UpdateGuiWidgets', 'NewDataset'}
                    obj.updateWidgets();
                case {'SetData'}
                    if strcmp(evnt.Parameters.type, 'labels') && obj.realtimeSwitch == 1
                        tic
                        obj.doGraphcutSegmentation();
                        obj.timerElapsed = toc;
                        fprintf('Elapsed time is %f seconds.\n', obj.timerElapsed);
                        notify(obj.mibModel, 'ShowMask');
                    end
                case {'ShowImage', 'AxesLimitsChanged'}
                    obj.updateLocalWindowOutline();
            end
        end

        [G, calcCancelled] = calcSupervoxels(Graphcut, img, parLoopOptions, usePrecomputedSlic)
        % declaration - implemented in calcSupervoxels.m
    end

    methods
        function obj = Graphcut(mibModel, mibController)
        % GRAPHCUT - Constructor; creates and shows the Graphcut segmentation window.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      controller = controllers.Graphcut(mibModel)
        %      controller = controllers.Graphcut(mibModel, mibController)
        %
        % Input Arguments:
        %   - **mibModel** - handle to the ``MibModel`` instance
        %   - **mibController** *(optional)* - handle to ``MibController``; without it the
        %     local window of the 3D mode works but is not outlined in the image view
        %
        % Output Arguments:
        %   - **controller** - handle to the constructed ``Graphcut`` object
            obj.mibModel = mibModel;
            if nargin > 1; obj.mibController = mibController; end
            obj.view.gui   = mibModel.mibGUI;

            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};

            % check for virtual stacking mode
            %% Virtual mode guard
            if any(dataset.datasetType(1) == ['V' 'B'])
                dlgOpt.MsgBoxOnly = true;
                dlgOpt.Icon = 'puffin_warning';
                utils.dlgs.inputUniversalDlg(obj.view.gui, '', {''}, ...
                    {'This tool is not available in virtual or BigData mode.\nPlease switch to the memory-resident mode and try again.'}, ...
                    'Not implemented', dlgOpt);
                obj.closeWindow();
                return;
            end

            obj.slicSize      = 500;
            obj.watershedSize = 15;

            obj.graphcut(1).slic    = [];
            obj.graphcut(1).noPix   = [];
            obj.graphcut(1).Graph   = cell(1);
            obj.graphcut(1).grid    = struct;
            obj.graphcut(1).version = obj.graphcutVersion;

            obj.shownLabelObj  = cell(1);
            obj.seedObj        = cell(1);
            obj.seedBg         = cell(1);
            obj.realtimeSwitch = 0;
            obj.timerElapsedMax = .5;
            obj.timerElapsed    = 9999999;
            obj.mode = 'mode2dCurrentRadio';

            obj.view = core.ChildView(obj, 'views.GraphcutGUI');
            utils.applyThemeColors(obj.view.gui);   % adapt the standard dialog button colors to the light/dark theme
            obj.addCallbacks();
            obj.updateWidgets();

            Font = obj.mibModel.preferences.System.Font;
            if obj.view.handles.infoLabel.FontSize ~= Font.FontSize ...
                    || ~strcmp(obj.view.handles.infoLabel.FontName, Font.FontName)
                utils.fontSizeUpdate(obj.view.gui, Font);
            end
            obj.view.gui = utils.moveWindowOutside(obj.view.gui, obj.mibModel.mibGUI, 'left');

            obj.listener{1} = addlistener(obj.mibModel, 'UpdateGuiWidgets', @(s,e) obj.ViewListner_Callback2(obj, s, e));
            obj.listener{2} = addlistener(obj.mibModel, 'NewDataset',       @(s,e) obj.ViewListner_Callback2(obj, s, e));
            obj.listener{3} = addlistener(obj.mibModel, 'SetData',          @(s,e) obj.ViewListner_Callback2(obj, s, e));  % to update graphcut upon adding a seed
            obj.listener{4} = addlistener(obj.mibModel, 'ShowImage',        @(s,e) obj.ViewListner_Callback2(obj, s, e));  % to move the outline of the local window
            obj.listener{5} = addlistener(obj.mibModel, 'AxesLimitsChanged', @(s,e) obj.ViewListner_Callback2(obj, s, e));

            obj.view.gui.Visible = true;
        end

        function addCallbacks(obj)
        % ADDCALLBACKS - Wire all GUI widget callbacks to controller methods.
            obj.view.gui.CloseRequestFcn = @(~,~) obj.closeWindow();
            handles = obj.view.handles;

            % mode selection - wire the ButtonGroup that contains the 4 radios
            handles.modeButtonGroup.SelectionChangedFcn = @(~, evnt) obj.mode2dRadio_Callback(evnt.NewValue);

            % dimension edit fields
            handles.xSubareaEdit.ValueChangedFcn = @(h,~) obj.checkDimensions(h);
            handles.ySubareaEdit.ValueChangedFcn = @(h,~) obj.checkDimensions(h);
            handles.zSubareaEdit.ValueChangedFcn = @(h,~) obj.checkDimensions(h);
            handles.binSubareaEdit.ValueChangedFcn = @(h,~) obj.binSubareaEdit_Callback(h);

            % superpixel controls
            handles.superpixTypePopup.ValueChangedFcn = @(~,~) obj.superpixTypePopup_Callback();
            handles.superpixelEdit.ValueChangedFcn    = @(~,~) obj.clearPreprocessBtn_Callback();

            % checkboxes
            handles.realtimeCheck.ValueChangedFcn     = @(h,~) obj.realtimeCheck_Callback(h);
            handles.parforCheck.ValueChangedFcn       = @(~,~) obj.parforCheck_Callback();
            handles.pixelIdxListCheck.ValueChangedFcn = @(~,~) obj.pixelIdxListCheck_Callback();
            if isfield(handles, 'weightByContactCheck')
                handles.weightByContactCheck.ValueChangedFcn = @(~,~) obj.weightByContactCheck_Callback();
            end

            % buttons
            handles.updateMaterialsBtn.ButtonPushedFcn      = @(~,~) obj.updateMaterialsBtn_Callback();
            handles.clearPreprocessBtn.ButtonPushedFcn       = @(~,~) obj.clearPreprocessBtn_Callback();
            handles.resetDimsBtn.ButtonPushedFcn             = @(~,~) obj.resetDimsBtn_Callback();
            handles.currentViewBtn.ButtonPushedFcn           = @(~,~) obj.currentViewBtn_Callback();
            handles.subAreaFromSelectionBtn.ButtonPushedFcn  = @(~,~) obj.subAreaFromSelectionBtn_Callback();
            handles.superpixelsBtn.ButtonPushedFcn           = @(~,~) obj.superpixelsBtn_Callback();
            handles.superpixelsPreviewBtn.ButtonPushedFcn    = @(~,~) obj.superpixelsPreviewBtn_Callback();
            handles.exportSuperpixelsBtn.ButtonPushedFcn     = @(~,~) obj.exportSuperpixelsBtn_Callback();
            handles.importSuperpixelsBtn.ButtonPushedFcn     = @(~,~) obj.importSuperpixelsBtn_Callback();
            handles.segmentBtn.ButtonPushedFcn               = @(~,~) obj.segmentBtn_Callback();
            handles.segmentAllBtn.ButtonPushedFcn            = @(~,~) obj.segmentAllBtn_Callback();
            handles.closeButton.ButtonPushedFcn              = @(~,~) obj.closeWindow();
            handles.recalculateGraph.ButtonPushedFcn         = @(~,~) obj.recalcGraph_Callback();
            handles.helpBtn.ButtonPushedFcn                  = @(~,~) obj.helpBtn_Callback();
            handles.localWindowCheck.ValueChangedFcn         = @(~,~) obj.updateLocalWindowOutline();
            handles.localWindowSettings.ButtonPushedFcn      = @(~,~) obj.localWindowSettings_Callback();
            handles.localWindowSettings.Tooltip = sprintf('Size of the local window: %d x %d x %d pixels (width x height x depth)', ...
                obj.mibModel.preferences.SegmTools.Graphcut.LocalWindowSize);
        end

        function helpBtn_Callback(obj)
        % HELPBTN_CALLBACK - Open the Graphcut page of the user documentation.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.helpBtn_Callback: triggered\n');
            end
            helpFilPath = fullfile(fileparts(obj.mibModel.mibPath), 'docs', 'html', 'user-interface', 'ribbon', 'tools', 'tools-graphcut.html');
            utils.openHelpPage(helpFilPath, ...
                'http://mib.helsinki.fi/help/main3/user-interface/ribbon/tools/tools-graphcut.html');
        end

        function closeWindow(obj)
        % CLOSEWINDOW - Delete the view and all listeners, then fire ``CloseEvent``.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.closeWindow: triggered\n');
            end
            if isvalid(obj.view.gui); delete(obj.view.gui); end
            for i = 1:numel(obj.listener); delete(obj.listener{i}); end
            if ~isempty(obj.localWindowOutline) && isvalid(obj.localWindowOutline); delete(obj.localWindowOutline); end
            notify(obj, 'CloseEvent');
        end

        function updateWidgets(obj)
        % UPDATEWIDGETS - Refresh all widget states from the current dataset.
            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};

            if dataset.image.depth < 2
                obj.view.handles.mode3dRadio.Enable = 'off';
                obj.view.handles.mode3dGridRadio.Enable = 'off';
                obj.view.handles.mode2dCurrentRadio.Value = true;
            else
                obj.view.handles.mode3dRadio.Enable = 'on';
                obj.view.handles.mode3dGridRadio.Enable = 'on';
            end
            % the local window is cut from the graph of the 3D mode only
            localWindowEnable = strcmp(obj.mode, 'mode3dRadio') && dataset.image.depth > 1;
            obj.view.handles.localWindowCheck.Enable    = localWindowEnable;
            obj.view.handles.localWindowSettings.Enable = localWindowEnable;

            % update color channel dropdown
            colorsNo = dataset.image.colors;
            colCh = arrayfun(@(i) sprintf('Ch %d', i), 1:colorsNo, 'UniformOutput', false);
            obj.view.handles.imageColChPopup.Items = colCh;
            if ~ismember(obj.view.handles.imageColChPopup.Value, colCh)
                obj.view.handles.imageColChPopup.Value = colCh{1};
            end

            obj.updateMaterialsBtn_Callback();

            if isempty(obj.graphcut(1).slic)
                [height, width, depth] = dataset.getDatasetDimensions('selection', 3, []);
                obj.view.handles.xSubareaEdit.Value = sprintf('%d:%d', 1, width);
                obj.view.handles.ySubareaEdit.Value = sprintf('%d:%d', 1, height);
                obj.view.handles.zSubareaEdit.Value = sprintf('%d:%d', 1, depth);
            else
                obj.importSuperpixelsBtn_Callback(1);
            end
        end

        function updateMaterialsBtn_Callback(obj)
        % UPDATEMATERIALSBTN_CALLBACK - Repopulate background/signal material dropdowns.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.updateMaterialsBtn_Callback: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            list = obj.mibModel.I{id}.labels.materialNames;
            if obj.mibModel.I{id}.modelExist == 0 || isempty(list)
                warningMsg = 'Please create a model with 2 materials: background and object and restart the watershed tool';
                % red in the colors of the current theme; utils.applyThemeColors remaps it on a theme switch
                errorColor = utils.themeColors(obj.view.gui).fieldError;
                obj.view.handles.backgroundMaterialPopup.Items = {warningMsg};
                obj.view.handles.backgroundMaterialPopup.Value = warningMsg;
                obj.view.handles.backgroundMaterialPopup.BackgroundColor = errorColor;
                obj.view.handles.signalMaterialPopup.Items = {warningMsg};
                obj.view.handles.signalMaterialPopup.Value = warningMsg;
                obj.view.handles.signalMaterialPopup.BackgroundColor = errorColor;
            else
                obj.view.handles.backgroundMaterialPopup.Items = list;
                obj.view.handles.backgroundMaterialPopup.Value = list{1};
                obj.view.handles.backgroundMaterialPopup.BackgroundColorMode = 'auto';
                obj.view.handles.signalMaterialPopup.Items = list;
                obj.view.handles.signalMaterialPopup.Value = list{end};
                obj.view.handles.signalMaterialPopup.BackgroundColorMode = 'auto';
            end
        end

        function status = clearPreprocessBtn_Callback(obj)
        % CLEARPREPROCESSBTN_CALLBACK - Reset the graphcut struct and update bounding-box from UI.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.clearPreprocessBtn_Callback()
        %      status = obj.clearPreprocessBtn_Callback()
        %
        % Output Arguments:
        %   - **status** - [logical] ``1`` when cleared successfully, ``0`` when cancelled
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.clearPreprocessBtn_Callback: triggered\n');
            end
            status = 0;

            if ~isempty(obj.graphcut(1).noPix)
                button = utils.dlgs.inputQuestDlg(obj.view.gui, ...
                    sprintf('The pre-processed data will be removed!'), ...
                    'Warning!', 'Continue', 'Cancel', 'Cancel');
                if strcmp(button, 'Cancel'); return; end
            end

            obj.graphcut = struct();
            obj.graphcut(1).slic    = [];
            obj.graphcut(1).noPix   = [];
            obj.graphcut(1).Graph   = cell(1);
            obj.graphcut(1).grid    = struct;
            obj.graphcut(1).version = obj.graphcutVersion;
            obj.localWindowLast = [];   % its supervoxel ids belong to the removed graph
            obj.localWindowCache = [];

            superPixType = obj.view.handles.superpixTypePopup.Value;
            if strcmp(superPixType, 'SLIC')
                obj.slicSize = obj.view.handles.superpixelEdit.Value;
            else
                obj.watershedSize = obj.view.handles.superpixelEdit.Value;
            end

            width  = str2num(obj.view.handles.xSubareaEdit.Value); %#ok<ST2NM>
            height = str2num(obj.view.handles.ySubareaEdit.Value); %#ok<ST2NM>
            depth  = str2num(obj.view.handles.zSubareaEdit.Value); %#ok<ST2NM>
            obj.graphcut(1).bb = [min(width) max(width) min(height) max(height) min(depth) max(depth)];

            if strcmp(obj.mode, 'mode3dGridRadio')
                tilesX = obj.view.handles.chopXedit.Value;
                tilesY = obj.view.handles.chopYedit.Value;
                tilesZ = obj.view.handles.chopZedit.Value;
                bb = obj.graphcut(1).bb;
                obj.graphcut(1).grid.stepX = ceil((bb(2)-bb(1)+1)/tilesX);
                obj.graphcut(1).grid.stepY = ceil((bb(4)-bb(3)+1)/tilesY);
                obj.graphcut(1).grid.stepZ = ceil((bb(6)-bb(5)+1)/tilesZ);
                xBoundaries = [bb(1):obj.graphcut(1).grid.stepX:bb(2) bb(2)];
                yBoundaries = [bb(3):obj.graphcut(1).grid.stepY:bb(4) bb(4)];
                zBoundaries = [bb(5):obj.graphcut(1).grid.stepZ:bb(6) bb(6)];

                index = 1;
                for z = 1:tilesZ
                    for y = 1:tilesY
                        for x = 1:tilesX
                            obj.graphcut(1).grid.bb(x,y,z).x      = [xBoundaries(x) xBoundaries(x+1)];
                            obj.graphcut(1).grid.bb(x,y,z).width  = xBoundaries(x+1)-xBoundaries(x)+1;
                            obj.graphcut(1).grid.bb(x,y,z).y      = [yBoundaries(y) yBoundaries(y+1)];
                            obj.graphcut(1).grid.bb(x,y,z).height = yBoundaries(y+1)-yBoundaries(y)+1;
                            obj.graphcut(1).grid.bb(x,y,z).z      = [zBoundaries(z) zBoundaries(z+1)];
                            obj.graphcut(1).grid.bb(x,y,z).depth  = zBoundaries(z+1)-zBoundaries(z)+1;
                            obj.graphcut(1).grid.bb(x,y,z).index  = index;
                            index = index + 1;
                        end
                    end
                end
                obj.graphcut(1).tilesX = tilesX;
                obj.graphcut(1).tilesY = tilesY;
                obj.graphcut(1).tilesZ = tilesZ;
            else
                obj.graphcut(1).grid.bb(1).x      = [min(width) max(width)];
                obj.graphcut(1).grid.bb(1).width   = obj.graphcut(1).grid.bb(1).x(2)-obj.graphcut(1).grid.bb(1).x(1)+1;
                obj.graphcut(1).grid.bb(1).y      = [min(height) max(height)];
                obj.graphcut(1).grid.bb(1).height  = obj.graphcut(1).grid.bb(1).y(2)-obj.graphcut(1).grid.bb(1).y(1)+1;
                obj.graphcut(1).grid.bb(1).z      = [min(depth) max(depth)];
                obj.graphcut(1).grid.bb(1).depth   = obj.graphcut(1).grid.bb(1).z(2)-obj.graphcut(1).grid.bb(1).z(1)+1;
                obj.graphcut(1).grid.bb(1).index   = 1;
                obj.graphcut(1).grid.stepX = obj.graphcut(1).grid.bb(1).width;
                obj.graphcut(1).grid.stepY = obj.graphcut(1).grid.bb(1).height;
                obj.graphcut(1).grid.stepZ = obj.graphcut(1).grid.bb(1).depth;
                obj.graphcut(1).tilesX = 1;
                obj.graphcut(1).tilesY = 1;
                obj.graphcut(1).tilesZ = 1;
            end

            if obj.view.handles.mode2dRadio.Value
                obj.seedObj       = cell(1);
                obj.seedBg        = cell(1);
                obj.shownLabelObj = cell([obj.graphcut(1).grid.bb(1).depth 1]);
            elseif obj.view.handles.mode3dGridRadio.Value
                obj.shownLabelObj = cell([numel(obj.graphcut(1).grid.bb) 1]);
                obj.seedObj       = cell([numel(obj.graphcut(1).grid.bb) 1]);
                obj.seedBg        = cell([numel(obj.graphcut(1).grid.bb) 1]);
            else
                obj.shownLabelObj = cell(1);
                obj.seedObj       = cell(1);
                obj.seedBg        = cell(1);
            end

            obj.view.handles.preprocessBtn.BackgroundColorMode  = 'auto';     % default color of the theme
            obj.view.handles.superpixelsBtn.BackgroundColorMode = 'auto';
            obj.view.handles.superpixelsCountText.Text = 'Superpixels count: 0';

            binVal = str2num(obj.view.handles.binSubareaEdit.Value); %#ok<ST2NM>
            if sum(binVal) ~= 2
                obj.view.handles.realtimeCheck.Value  = false;
                obj.realtimeSwitch = 0;
                obj.view.handles.realtimeCheck.Enable = 'off';
                obj.view.handles.realtimeText.Enable  = 'off';
            else
                obj.view.handles.realtimeCheck.Enable = 'on';
                obj.view.handles.realtimeText.Enable  = 'on';
            end
            status = 1;
        end

        function mode2dRadio_Callback(obj, hObject)
        % MODE2DRADIO_CALLBACK - Handle segmentation mode change from the radio button group.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.mode2dRadio_Callback(hObject)
        %
        % Input Arguments:
        %   - **hObject** - handle to the newly selected radio button
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.mode2dRadio_Callback: triggered\n');
            end
            if ~isempty(obj.graphcut(1).noPix)
                button = utils.dlgs.inputQuestDlg(obj.view.gui, ...
                    sprintf('The pre-processed data will be removed!'), ...
                    'Warning!', 'Continue', 'Cancel', 'Cancel');
                if strcmp(button, 'Cancel')
                    obj.view.handles.(obj.mode).Value = true;
                    return;
                end
                obj.graphcut = struct();
                obj.graphcut(1).noPix = [];
                obj.clearPreprocessBtn_Callback();
            end
            obj.mode = hObject.Tag;
            obj.superpixTypePopup_Callback();
            hObject.Value = true;
        end

        function checkDimensions(obj, hObject)
        % CHECKDIMENSIONS - Validate a dimension edit field value and clear preprocessed data.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.checkDimensions(hObject)
        %
        % Input Arguments:
        %   - **hObject** - handle to ``xSubareaEdit``, ``ySubareaEdit``, or ``zSubareaEdit``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.checkDimensions: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            text = hObject.Value;
            typedValue = str2num(text); %#ok<ST2NM>
            [height, width, depth] = obj.mibModel.I{id}.getDatasetDimensions('selection', 3, []);
            switch hObject.Tag
                case 'xSubareaEdit'; maxVal = width;
                case 'ySubareaEdit'; maxVal = height;
                case 'zSubareaEdit'; maxVal = depth;
            end
            if min(typedValue) < 1 || max(typedValue) > maxVal
                hObject.Value = sprintf('1:%d', maxVal);
                utils.dlgs.showErrorDialog(obj.view.gui, 'Please check the values!', 'Wrong parameters!');
                return;
            end
            obj.clearPreprocessBtn_Callback();
        end

        function resetDimsBtn_Callback(obj)
        % RESETDIMSBTN_CALLBACK - Reset sub-area edit fields to the full dataset extent.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.resetDimsBtn_Callback: triggered\n');
            end
            status = obj.clearPreprocessBtn_Callback();    
            if status==0; return; end
            id = obj.mibModel.getActiveId();
            [height, width, depth] = obj.mibModel.I{id}.getDatasetDimensions('selection', 3, []);
            obj.view.handles.xSubareaEdit.Value    = sprintf('1:%d', width);
            obj.view.handles.ySubareaEdit.Value    = sprintf('1:%d', height);
            obj.view.handles.zSubareaEdit.Value    = sprintf('1:%d', depth);
            obj.view.handles.binSubareaEdit.Value  = '1; 1';
        end

        function currentViewBtn_Callback(obj)
        % CURRENTVIEWBTN_CALLBACK - Set the XY sub-area from the currently visible image region.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.currentViewBtn_Callback: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            [yMin, yMax, xMin, xMax] = obj.mibModel.I{id}.getCoordinatesOfShownImage();
            obj.view.handles.xSubareaEdit.Value = sprintf('%d:%d', xMin, xMax);
            obj.view.handles.ySubareaEdit.Value = sprintf('%d:%d', yMin, yMax);
            obj.clearPreprocessBtn_Callback();
        end

        function subAreaFromSelectionBtn_Callback(obj)
        % SUBAREAFROMBTN_CALLBACK - Set the sub-area from the bounding box of the selection layer.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.subAreaFromSelectionBtn_Callback: triggered\n');
            end
            % red while busy; BackgroundColorMode = 'auto' below restores the default color of the theme
            obj.view.handles.subAreaFromSelectionBtn.BackgroundColor = utils.themeColors(obj.view.gui).dialogStop;
            drawnow;
            if strcmp(obj.mode, 'mode2dCurrentRadio')
                img = cell2mat(obj.mibModel.getData2D('selection'));
                STATS = regionprops(img, 'BoundingBox');
                if numel(STATS) == 0
                    utils.dlgs.showErrorDialog(obj.view.gui, ...
                        sprintf('Selection layer was not found!\nPlease make sure that the Selection layer is shown in the Image View panel'), ...
                        'Missing Selection');
                    obj.resetDimsBtn_Callback();
                    obj.view.handles.subAreaFromSelectionBtn.BackgroundColorMode = 'auto';
                    return;
                end
                obj.view.handles.xSubareaEdit.Value = sprintf('%d:%d', ceil(STATS(1).BoundingBox(1)), ceil(STATS(1).BoundingBox(1))+STATS(1).BoundingBox(3)-1);
                obj.view.handles.ySubareaEdit.Value = sprintf('%d:%d', ceil(STATS(1).BoundingBox(2)), ceil(STATS(1).BoundingBox(2))+STATS(1).BoundingBox(4)-1);
            else
                img = cell2mat(obj.mibModel.getData3D('selection', [], 3));
                STATS = regionprops(img, 'BoundingBox');
                if numel(STATS) == 0
                    utils.dlgs.showErrorDialog(obj.view.gui, ...
                        sprintf('Selection layer was not found!\nPlease make sure that the Selection layer is shown in the Image View panel'), ...
                        'Missing Selection');
                    obj.resetDimsBtn_Callback();
                    obj.view.handles.subAreaFromSelectionBtn.BackgroundColorMode = 'auto';
                    return;
                end
                obj.view.handles.xSubareaEdit.Value = sprintf('%d:%d', ceil(STATS(1).BoundingBox(1)), ceil(STATS(1).BoundingBox(1))+STATS(1).BoundingBox(4)-1);
                obj.view.handles.ySubareaEdit.Value = sprintf('%d:%d', ceil(STATS(1).BoundingBox(2)), ceil(STATS(1).BoundingBox(2))+STATS(1).BoundingBox(5)-1);
                obj.view.handles.zSubareaEdit.Value = sprintf('%d:%d', ceil(STATS(1).BoundingBox(3)), ceil(STATS(1).BoundingBox(3))+STATS(1).BoundingBox(6)-1);
            end
            obj.clearPreprocessBtn_Callback();
            obj.view.handles.subAreaFromSelectionBtn.BackgroundColorMode = 'auto';
        end

        function binSubareaEdit_Callback(obj, hObject)
        % BINSUBAREAEDIT_CALLBACK - Parse and normalise the binning field value.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.binSubareaEdit_Callback(hObject)
        %
        % Input Arguments:
        %   - **hObject** - handle to ``binSubareaEdit``; ``.Value`` is a semicolon-separated
        %     pair of integers, e.g. ``'2; 1'`` (XY bin; Z bin)
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.binSubareaEdit_Callback: triggered\n');
            end
            val = str2num(hObject.Value); %#ok<ST2NM>
            if isempty(val)
                val = [1; 1];
            elseif isnan(val(1)) || min(val) <= .5
                val = [1; 1];
            else
                val = round(val);
            end
            hObject.Value = sprintf('%d; %d', val(1), val(2));
            obj.clearPreprocessBtn_Callback();
        end

        function realtimeCheck_Callback(obj, hObject)
        % REALTIMECHECK_CALLBACK - Sync ``realtimeSwitch`` with the checkbox state.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.realtimeCheck_Callback(hObject)
        %
        % Input Arguments:
        %   - **hObject** - handle to ``realtimeCheck``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.realtimeCheck_Callback: triggered\n');
            end
            obj.realtimeSwitch = hObject.Value;
        end

        function parforCheck_Callback(obj)
        % PARFORCHECK_CALLBACK - Start a parallel pool when the parallel checkbox is ticked.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.parforCheck_Callback: triggered\n');
            end
            if obj.view.handles.parforCheck.Value && isempty(gcp('nocreate'))
                % the dialog keeps the window from starting a calculation while the pool
                % starts: until parpool returns gcp('nocreate') is empty, and a second
                % parpool fails; parpool cannot stop midway, Cancel is checked once it returns
                nWorkers = obj.mibModel.preferences.System.cpuParallelLimit;
                progressBar = uiprogressdlg(obj.view.gui, 'Title', 'Parallel pool', ...
                    'Message', sprintf('Starting a parallel pool of %d workers...', nWorkers), ...
                    'Indeterminate', 'on', 'Cancelable', 'on');
                try
                    pool = parpool(nWorkers);
                    if progressBar.CancelRequested
                        delete(pool);
                        obj.view.handles.parforCheck.Value = false;
                    end
                catch startError
                    delete(progressBar);
                    obj.view.handles.parforCheck.Value = false;
                    utils.dlgs.showErrorDialog(obj.view.gui, startError, 'Parallel pool');
                    return;
                end
                delete(progressBar);
            end
        end

        function doGraphcutSegmentation(obj)
        % DOGRAPHCUTSEGMENTATION - Run maxflow/mincut and write the result to the mask layer.
        %
        % Reads object/background seeds from the labels layer, builds the data term,
        % calls ``maxflow_v222``, and writes the resulting mask - either incrementally
        % (when ``shownLabelObj`` is already set) or in full.
        %
        % **Local window** (3D mode with ``localWindowCheck`` ticked): the cut runs only
        % in the window of :func:`getLocalWindow`, W x H x D pixels around the centre of
        % the view and the current slice, on the graph calculated for the whole sub-area:
        %
        % - the nodes are the supervoxels that have at least one voxel in the window,
        %   renumbered ``1..n``; the graph is ``Graph{1}(localIds, localIds)``, so the
        %   edge weights are those of the whole volume (normalised by its range of edge
        %   values and its mean contact size), not recalculated for the window
        % - the seeds are those of the labels inside the window; seeds outside it are
        %   ignored. Unseeded supervoxels, also those cut by the edge of the window, get
        %   the neutral data term 0.5 / 0.5. Because of that a window **without a
        %   background seed** would become object as a whole: it is refused, the mask
        %   is not changed, and a warning asks to start the segmentation in the window
        %   with a background seed (also in real-time mode, where the first object
        %   stroke triggers it)
        % - a supervoxel with masked voxels inside the window is **kept**: fixed to the
        %   object like a seed, so that a part segmented from another window stays. Any
        %   masked voxel counts, so that a supervoxel cut by the edge of an earlier window
        %   (written only up to that edge) is completed, not cleared: the result has no
        %   notches along old window edges. The mask is read, not a stored state, so an
        %   undo or a manual edit of the mask counts. Not kept:
        %
        %   - in the same window as the previous local cut (``localWindowLast.bounds``),
        %     the supervoxels that this cut itself added (``localWindowLast.ownIds``);
        %     otherwise every result would hold itself, and erasing a seed or a
        %     background seed on a leak would change nothing
        %   - every connected group of kept supervoxels (connected by edges of the
        %     window graph) with a background seed on a supervoxel that is more than
        %     half masked: the whole group is decided by the cut again, so one
        %     background seed on a kept object removes it when it has no object seed in
        %     the window. A background seed on a supervoxel of the rim that is only
        %     partly masked removes that supervoxel only (seeds override the keep)
        %
        %   A soft pull towards the object was tried first and rejected (offline check
        %   ``development/graphcut/checkLocalWindow.m``, 2026-12-01): the edge weights
        %   span many orders of magnitude (``exp(-E / range * factor)``), so no pull
        %   strength both kept an unseeded object and let one background seed remove it
        % - the mask is written inside the window only, the mask outside stays;
        %   ``segmentBtn_Callback`` backs up only the window. Only the voxels that
        %   changed are written (``PixelIdxList``), nothing when none changed
        % - speed: the numbering of the supervoxels of the window, their voxel counts
        %   and the window graph depend only on the window and the graph, and are kept
        %   in ``localWindowCache`` while both stay the same, so a real-time stroke reads
        %   only the labels and the mask of the window. The numbering uses a presence
        %   vector instead of ``unique`` (no sort). With *Developer mode* on, every cut
        %   prints its times (read, prepare, maxflow, write) in the command window
        % - binned graphs: labels and mask are resized to the binned window with
        %   ``'nearest'`` and the result back to the full-resolution window
        % - XY orientation only; a graph whose ``slic`` does not have the size of the
        %   sub-area and binning fields is refused with a message
        %
        % ``shownLabelObj``, ``seedObj``, ``seedBg`` and ``PixelIdxList`` are not used
        % in the local window.
            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};
            bgMaterialId   = find(strcmp(obj.view.handles.backgroundMaterialPopup.Items, obj.view.handles.backgroundMaterialPopup.Value));
            seedMaterialId = find(strcmp(obj.view.handles.signalMaterialPopup.Items, obj.view.handles.signalMaterialPopup.Value));
            noMaterials    = numel(obj.view.handles.signalMaterialPopup.Items);

            if bgMaterialId == seedMaterialId
                utils.dlgs.showErrorDialog(obj.view.gui, ...
                    sprintf('Wrong selection of materials!\nPlease select two different materials in the Background and Object combo boxes.'), ...
                    'Wrong materials');
                return;
            end

            if isempty(obj.graphcut(1).noPix); obj.superpixelsBtn_Callback(); end

            if obj.timerElapsed > obj.timerElapsedMax
                progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, ...
                    'Message', 'Graphcut segmentation...', 'Title', 'Maxflow/Mincut');
            else
                progressBar = [];
            end

            if strcmp(obj.mode, 'mode3dGridRadio')
                [winWidth, winHeight] = obj.mibModel.getAxesLimits();
                centX = mean(winWidth);
                centY = mean(winHeight);
                centZ = dataset.slices{3}(1);

                bbX = mean(vertcat(obj.graphcut(1).grid.bb.x), 2);
                bbY = mean(vertcat(obj.graphcut(1).grid.bb.y), 2);
                bbZ = mean(vertcat(obj.graphcut(1).grid.bb.z), 2);
                bbCenters = [bbX, bbY, bbZ];
                distances = sqrt((bbCenters(:,1)-centX).^2 + (bbCenters(:,2)-centY).^2 + (bbCenters(:,3)-centZ).^2);
                [~, graphId] = min(distances);

                getDataOptions.x = obj.graphcut(1).grid.bb(graphId).x;
                getDataOptions.y = obj.graphcut(1).grid.bb(graphId).y;
                getDataOptions.z = obj.graphcut(1).grid.bb(graphId).z;
            else
                graphId = 1;
                width  = str2num(obj.view.handles.xSubareaEdit.Value); %#ok<ST2NM>
                height = str2num(obj.view.handles.ySubareaEdit.Value); %#ok<ST2NM>
                depth  = str2num(obj.view.handles.zSubareaEdit.Value); %#ok<ST2NM>
                getDataOptions.x = [min(width) max(width)];
                getDataOptions.y = [min(height) max(height)];
                getDataOptions.z = [min(depth) max(depth)];
                getDataOptions.blockModeSwitch = 0;
            end

            % getData2D checks 'if ~isfield(options, "z")' before setting z from slice_no,
            % so a pre-set .z range would cause it to return the whole stack instead of one slice.
            % Use a copy without .z for all getData2D calls in 2D modes.
            get2DOpt = rmfield(getDataOptions, 'z');

            convertPixelOpt.x = getDataOptions.x;
            convertPixelOpt.y = getDataOptions.y;
            convertPixelOpt.z = getDataOptions.z;

            binVal    = str2num(obj.view.handles.binSubareaEdit.Value); %#ok<ST2NM>
            binWidth  = ceil((getDataOptions.x(2)-getDataOptions.x(1)+1) / binVal(1));
            binHeight = ceil((getDataOptions.y(2)-getDataOptions.y(1)+1) / binVal(1));
            binDepth  = ceil((getDataOptions.z(2)-getDataOptions.z(1)+1) / binVal(2));

            if dataset.maskExist == 0
                dataset.clearLayer('mask');
            end

            singleToolScores = 1;

            if obj.view.handles.mode2dCurrentRadio.Value
                negIds = [];
                posIds = [];

                seedImg = cell2mat(obj.mibModel.getData2D('labels', [], [], [], get2DOpt));

                if size(obj.graphcut(1).slic, 3) > 1
                    sliceNo  = dataset.slices{3}(1);
                    currSlic = obj.graphcut(1).slic(:,:,sliceNo);
                else
                    currSlic = obj.graphcut(1).slic;
                    sliceNo  = 1;
                end

                if binVal(1) ~= 1
                    seedImg = imresize(seedImg, [binHeight binWidth], 'nearest');
                end

                labelObj = unique(currSlic(seedImg==seedMaterialId));
                if isempty(labelObj)
                    if ~isempty(progressBar); delete(progressBar); end
                    return;
                end
                labelBg = unique(currSlic(seedImg==bgMaterialId));

                if strcmp(obj.graphcut(1).superPixType, 'Watershed') && strcmp(obj.graphcut(1).dilateMode, 'post')
                    labelObj(labelObj==0) = [];
                    labelBg(labelBg==0)   = [];
                end

                if ~isempty(progressBar); progressBar.Value = 0.45; progressBar.Message = 'Generating data term...'; end

                T = zeros([obj.graphcut(1).noPix(sliceNo), 2]) + 0.5;
                labelObj(ismember(labelObj, labelBg)) = [];
                T(labelObj, 1) = 0;      T(labelObj, 2) = 99999;
                T(labelBg,  1) = 99999;  T(labelBg,  2) = 0;
                T = sparse(T);

                [~, labels] = maxflow_v222(obj.graphcut(1).Graph{sliceNo}, T);

                if isempty(obj.shownLabelObj{1})
                    obj.shownLabelObj{1} = labels;
                    Mask = zeros(size(seedImg), 'uint8');
                else
                    Mask   = cell2mat(obj.mibModel.getData2D('mask', [], [], [], get2DOpt));
                    negIds = obj.shownLabelObj{1} - labels;
                    posIds = labels - obj.shownLabelObj{1};
                    obj.shownLabelObj{1} = labels;
                end

                if isfield(obj.graphcut(1), 'PixelIdxList')
                    if ~isempty(negIds)
                        Mask(vertcat(obj.graphcut(1).PixelIdxList{negIds>0})) = 0;
                        Mask(vertcat(obj.graphcut(1).PixelIdxList{posIds>0})) = 1;
                    else
                        Mask(vertcat(obj.graphcut(1).PixelIdxList{labels>0})) = 1;
                    end
                else
                    if ~isempty(negIds)
                        negIds = find(negIds > 0);
                        posIds = find(posIds > 0);
                        negIds = cast(negIds, class(currSlic));
                        posIds = cast(posIds, class(currSlic));
                        if ~isempty(negIds); Mask(ismember(currSlic, negIds)) = 0; end
                        if ~isempty(posIds); Mask(ismember(currSlic, posIds)) = 1; end
                    else
                        indexLabel = cast(find(labels>0), class(currSlic));
                        Mask(ismember(currSlic, indexLabel)) = 1;
                    end
                end
                Mask(seedImg==bgMaterialId) = 0;

                if strcmp(obj.graphcut(1).superPixType, 'Watershed') && strcmp(obj.graphcut(1).dilateMode, 'post')
                    Mask = imdilate(Mask, ones(3));
                end
                if binVal(1) ~= 1
                    Mask = imresize(Mask, [max(height)-min(height)+1, max(width)-min(width)+1], 'nearest');
                end
                obj.mibModel.setData2D(Mask, 'mask', [], [], [], getDataOptions);

            elseif obj.view.handles.mode2dRadio.Value
                if obj.realtimeSwitch == 0
                    startIndex = getDataOptions.z(1);
                    endIndex   = getDataOptions.z(2);
                    index = 1;
                else
                    startIndex = dataset.slices{3}(1);
                    endIndex   = startIndex;
                    index      = startIndex - getDataOptions.z(1) + 1;
                end
                total = endIndex - startIndex + 1;

                for sliceNo = startIndex:endIndex
                    negIds  = [];
                    seedImg = cell2mat(obj.mibModel.getData2D('labels', sliceNo, [], [], get2DOpt));
                    if binVal(1) ~= 1
                        seedImg = imresize(seedImg, [binHeight binWidth], 'nearest');
                    end
                    currSlic = obj.graphcut(1).slic(:,:,index);
                    labelObj = unique(currSlic(seedImg==seedMaterialId));
                    if isempty(labelObj); index = index + 1; continue; end
                    labelBg = unique(currSlic(seedImg==bgMaterialId));

                    if strcmp(obj.graphcut(1).superPixType, 'Watershed') && strcmp(obj.graphcut(1).dilateMode, 'post')
                        labelObj(labelObj==0) = [];
                        labelBg(labelBg==0)   = [];
                    end

                    labelObj(ismember(labelObj, labelBg)) = [];

                    T = zeros([obj.graphcut(1).noPix(index), 2]) + 0.5;
                    T(labelObj, 1) = 0;      T(labelObj, 2) = 99999;
                    T(labelBg,  1) = 99999;  T(labelBg,  2) = 0;
                    T = sparse(T);
                    [~, labels] = maxflow_v222(obj.graphcut(1).Graph{index}, T);

                    if isempty(obj.shownLabelObj{index})
                        obj.shownLabelObj{index} = labels;
                        Mask = zeros(size(seedImg), 'uint8');
                    else
                        Mask   = cell2mat(obj.mibModel.getData2D('mask', sliceNo, [], [], get2DOpt));
                        negIds = obj.shownLabelObj{index} - labels;
                        posIds = labels - obj.shownLabelObj{index};
                        obj.shownLabelObj{index} = labels;
                    end

                    if isfield(obj.graphcut, 'PixelIdxList')
                        if ~isempty(negIds)
                            Mask(vertcat(obj.graphcut(1).PixelIdxList{index}{negIds>0})) = 0;
                            Mask(vertcat(obj.graphcut(1).PixelIdxList{index}{posIds>0})) = 1;
                        else
                            Mask(vertcat(obj.graphcut(1).PixelIdxList{index}{labels>0})) = 1;
                        end
                    else
                        if ~isempty(negIds)
                            negIds = cast(find(negIds > 0), class(currSlic));
                            posIds = cast(find(posIds > 0), class(currSlic));
                            if ~isempty(negIds); Mask(ismember(currSlic, negIds)) = 0; end
                            if ~isempty(posIds); Mask(ismember(currSlic, posIds)) = 1; end
                        else
                            indexLabel = cast(find(labels>0), class(currSlic));
                            Mask(ismember(currSlic, indexLabel)) = 1;
                        end
                    end

                    Mask(seedImg==bgMaterialId) = 0;
                    if strcmp(obj.graphcut(1).superPixType, 'Watershed') && strcmp(obj.graphcut(1).dilateMode, 'post')
                        Mask = imdilate(Mask, ones(3));
                    end
                    if binVal(1) ~= 1
                        Mask = imresize(Mask, [max(height)-min(height)+1, max(width)-min(width)+1], 'nearest');
                    end
                    obj.mibModel.setData2D(Mask, 'mask', sliceNo, [], [], getDataOptions);

                    if ~isempty(progressBar)
                        progressBar.Value   = index/total;
                        progressBar.Message = 'Calculating...';
                    end
                    index = index + 1;
                end
                singleToolScores = 4;

            elseif strcmp(obj.mode, 'mode3dRadio') && obj.view.handles.localWindowCheck.Value
                % local window: the cut runs only on the supervoxels inside the window,
                % with the part of the graph of the whole volume that links them
                timerStart = tic;
                window = obj.getLocalWindow();
                if isempty(window)
                    if ~isempty(progressBar); delete(progressBar); end
                    utils.dlgs.showErrorDialog(obj.view.gui, ...
                        sprintf('The local window works in the XY orientation only.\nPlease switch to XY or untick "use local window".'), ...
                        'Local window');
                    return;
                end
                if ~isequal(size(obj.graphcut(1).slic, 1:3), window.gridSize)
                    if ~isempty(progressBar); delete(progressBar); end
                    utils.dlgs.showErrorDialog(obj.view.gui, ...
                        sprintf(['The supervoxels do not match the sub-area and binning fields.\n' ...
                        'Please press the Superpixels/Graph button to calculate them again.']), ...
                        'Local window');
                    return;
                end
                windowOptions.x = window.x;
                windowOptions.y = window.y;
                windowOptions.z = window.z;
                windowOptions.blockModeSwitch = 0;
                windowBounds = [window.x window.y window.z];

                if ~isempty(progressBar); progressBar.Value = 0.1; progressBar.Message = 'Reading the local window...'; end
                seedImg = cell2mat(obj.mibModel.getData3D('labels', [], 3, [], windowOptions));
                maskFull = cell2mat(obj.mibModel.getData3D('mask', [], 3, [], windowOptions)) > 0;   % full resolution, to find the changed voxels
                maskImg = maskFull;

                % the supervoxels of the window, numbered 1..numNodes (0, the lines of
                % graphs made with dilation 'post', stays 0), their voxel counts and the
                % part of the graph that links them; they depend only on the window and
                % the graph, so they are kept while both stay the same (real-time strokes)
                cache = obj.localWindowCache;
                if isempty(cache) || ~isequal(cache.bounds, windowBounds)
                    slicWindow = obj.graphcut(1).slic(window.rows(1):window.rows(2), window.columns(1):window.columns(2), ...
                        window.slices(1):window.slices(2));
                    maxLabel = max(double(obj.graphcut(1).noPix), double(max(slicWindow, [], 'all')));
                    isPresent = false(maxLabel + 1, 1);
                    isPresent(double(slicWindow(:)) + 1) = true;    % faster than unique: no sorting
                    isPresent(1) = false;
                    cache.localIds = find(isPresent) - 1;
                    numNodes = numel(cache.localIds);
                    globalToLocal = zeros(maxLabel + 1, 1, 'uint32');
                    globalToLocal(cache.localIds + 1) = 1:numNodes;
                    cache.localSlic = globalToLocal(double(slicWindow) + 1);
                    clear slicWindow globalToLocal isPresent
                    cache.isLabelled = cache.localSlic > 0;
                    cache.windowVoxels = accumarray(double(cache.localSlic(cache.isLabelled)), 1, [numNodes 1]);
                    cache.localGraph = obj.graphcut(1).Graph{1}(cache.localIds, cache.localIds);
                    cache.bounds = windowBounds;
                    obj.localWindowCache = cache;
                end
                localIds   = cache.localIds;
                localSlic  = cache.localSlic;
                isLabelled = cache.isLabelled;
                localGraph = cache.localGraph;
                numNodes   = numel(localIds);
                if numNodes == 0
                    if ~isempty(progressBar); delete(progressBar); end
                    return;
                end
                if binVal(1) ~= 1 || binVal(2) ~= 1
                    resizeOptions.height = size(localSlic, 1);
                    resizeOptions.width  = size(localSlic, 2);
                    resizeOptions.depth  = size(localSlic, 3);
                    resizeOptions.method = 'nearest';
                    seedImg = utils.resizeImage3d(seedImg, [], resizeOptions);
                    maskImg = utils.resizeImage3d(uint8(maskFull), [], resizeOptions) > 0;
                end
                timeRead = toc(timerStart);

                % seeds of the window only
                labelObj = double(unique(localSlic(isLabelled & seedImg == seedMaterialId)));
                if noMaterials == 2
                    labelBg = double(unique(localSlic(isLabelled & seedImg == bgMaterialId)));
                else
                    labelBg = double(unique(localSlic(isLabelled & ~ismember(seedImg, [0 seedMaterialId]))));
                end
                if isempty(labelBg)
                    % with the neutral data term nothing pulls towards the background:
                    % the cut would put the whole window into the object
                    if ~isempty(progressBar); delete(progressBar); end
                    dlgOpt.MsgBoxOnly = true;
                    dlgOpt.WindowHeight = 180;
                    dlgOpt.Icon = 'puffin_warning';
                    utils.dlgs.inputUniversalDlg(obj.view.gui, '', {''}, ...
                        {sprintf(['Please start the segmentation in the local window by placing a background seed.\n\n' ...
                        'Without a background seed the whole window would become the object, so the mask was not changed.'])}, ...
                        'Local window', dlgOpt);
                    return;
                end
                labelObj(ismember(labelObj, labelBg)) = [];

                % supervoxels with masked voxels are kept: fixed to the object, so that a
                % part segmented from another window stays, and one cut by the edge of an
                % earlier window is completed instead of cleared. Not kept: the own result
                % of the previous cut in this same window (erasing a seed or fixing a leak
                % works as in the 3D mode), and every connected group of kept supervoxels
                % with a background seed on a mostly masked supervoxel (the cut decides the
                % group again); a seed just outside the rim releases nothing
                isMaskedVoxel = isLabelled & maskImg;
                maskedVoxels = accumarray(double(localSlic(isMaskedVoxel)), 1, [numNodes 1]);
                isKept = maskedVoxels > 0;
                isMostlyMasked = maskedVoxels > cache.windowVoxels / 2;
                if ~isempty(obj.localWindowLast) && isequal(obj.localWindowLast.bounds, windowBounds)
                    isKept(ismember(localIds, obj.localWindowLast.ownIds)) = false;
                end
                keptNodes = find(isKept);
                if ~isempty(keptNodes)
                    keptGroup = conncomp(graph(localGraph(keptNodes, keptNodes)));
                    isReleasing = ismember(keptNodes, labelBg) & isMostlyMasked(keptNodes);
                    releasedGroups = unique(keptGroup(isReleasing));
                    isKept(keptNodes(ismember(keptGroup, releasedGroups))) = false;
                end

                if ~isempty(progressBar); progressBar.Value = 0.45; progressBar.Message = 'Generating data term...'; end
                T = zeros([numNodes, 2]) + 0.5;
                T(isKept,   1) = 0;       T(isKept,   2) = 999999;
                T(labelObj, 1) = 0;       T(labelObj, 2) = 999999;
                T(labelBg,  1) = 999999;  T(labelBg,  2) = 0;
                timePrepare = toc(timerStart) - timeRead;

                if ~isempty(progressBar); progressBar.Value = 0.55; progressBar.Message = 'Doing maxflow/mincut...'; end
                [~, labels] = maxflow_v222(localGraph, sparse(T));
                timeCut = toc(timerStart) - timeRead - timePrepare;

                if ~isempty(progressBar); progressBar.Value = 0.75; progressBar.Message = 'Generating the mask...'; end
                isObject = [false; labels(:) > 0];
                Mask = isObject(localSlic + 1);
                Mask(seedImg == bgMaterialId) = false;
                if strcmp(obj.graphcut(1).superPixType, 'Watershed') && strcmp(obj.graphcut(1).dilateMode, 'post')
                    Mask = imdilate(Mask, ones([3 3 3]));
                end
                if binVal(1) ~= 1 || binVal(2) ~= 1
                    resizeOptions.width  = window.x(2) - window.x(1) + 1;
                    resizeOptions.height = window.y(2) - window.y(1) + 1;
                    resizeOptions.depth  = window.z(2) - window.z(1) + 1;
                    resizeOptions.method = 'nearest';
                    Mask = utils.resizeImage3d(uint8(Mask), [], resizeOptions) > 0;
                end
                % only the voxels that changed are written, as in the incremental update
                % of the other 3D modes; nothing is written when the result is the same
                changedIndices = find(Mask ~= maskFull);
                if ~isempty(changedIndices)
                    setDataOpt = struct();
                    setDataOpt.PixelIdxList = dataset.convertPixelIdxListCrop2Full(changedIndices, windowOptions);
                    obj.mibModel.setData3D(uint8(Mask(changedIndices)), 'mask', [], [], [], setDataOpt);
                end
                timeWrite = toc(timerStart) - timeRead - timePrepare - timeCut;
                if obj.mibModel.preferences.System.DeveloperMode
                    fprintf(['Graphcut local window: %d supervoxels, %d voxels changed | read %.3f s, prepare %.3f s, ' ...
                        'maxflow %.3f s, write %.3f s\n'], numNodes, numel(changedIndices), timeRead, timePrepare, timeCut, timeWrite);
                end

                obj.localWindowLast.bounds = windowBounds;
                obj.localWindowLast.ownIds = setdiff(localIds(labels(:) > 0), localIds(isKept));
                singleToolScores = 4;

            else    % 3D modes
                negIds = [];
                posIds = [];

                if numel(obj.shownLabelObj{graphId}) == 0
                    obj.seedObj{graphId} = cell([getDataOptions.z(2)-getDataOptions.z(1)+1 1]);
                    obj.seedBg{graphId}  = cell([getDataOptions.z(2)-getDataOptions.z(1)+1 1]);

                    seedImg = cell2mat(obj.mibModel.getData3D('labels', [], 3, [], getDataOptions));
                    if binVal(1) ~= 1 || binVal(2) ~= 1
                        if ~isempty(progressBar); progressBar.Value = 0.05; progressBar.Message = 'Binning the labels...'; end
                        resizeOptions.height = binHeight;
                        resizeOptions.width  = binWidth;
                        resizeOptions.depth  = binDepth;
                        resizeOptions.method = 'nearest';
                        seedImg = utils.resizeImage3d(seedImg, [], resizeOptions);
                    end
                else
                    sliceId = dataset.slices{3}(1) - obj.graphcut(1).grid.bb(graphId).z(1) + 1;
                    if size(obj.graphcut(graphId).slic, 3) < sliceId
                        if ~isempty(progressBar); delete(progressBar); end
                        return;
                    end
                    getDataOptions.z = [sliceId, sliceId];
                    seedImg = cell2mat(obj.mibModel.getData2D('labels', [], 3, [], getDataOptions));
                    if binVal(1) ~= 1 || binVal(2) ~= 1
                        resizeOptions.height = binHeight;
                        resizeOptions.width  = binWidth;
                        resizeOptions.depth  = 1;
                        resizeOptions.method = 'nearest';
                        seedImg = utils.resizeImage3d(seedImg, [], resizeOptions);
                    end
                end

                if ~isempty(progressBar); progressBar.Value = 0.35; progressBar.Message = 'Defining the labels...'; end

                if numel(obj.shownLabelObj{graphId}) == 0
                    for sliceId = 1:size(obj.graphcut(graphId).slic, 3)
                        currSlicImg = obj.graphcut(graphId).slic(:, :, sliceId);
                        currSeedImg = seedImg(:, :, sliceId);
                        obj.seedObj{graphId}{sliceId} = unique(currSlicImg(currSeedImg==seedMaterialId));
                        if noMaterials == 2
                            obj.seedBg{graphId}{sliceId} = unique(currSlicImg(currSeedImg==bgMaterialId));
                        else
                            obj.seedBg{graphId}{sliceId} = unique(currSlicImg(~ismember(currSeedImg, [0 seedMaterialId])));
                        end
                    end
                else
                    currSlicImg = obj.graphcut(graphId).slic(:, :, sliceId);
                    obj.seedObj{graphId}{sliceId} = unique(currSlicImg(seedImg==seedMaterialId));
                    if noMaterials == 2
                        obj.seedBg{graphId}{sliceId} = unique(currSlicImg(seedImg==bgMaterialId));
                    else
                        obj.seedBg{graphId}{sliceId} = unique(currSlicImg(~ismember(seedImg, [0 seedMaterialId])));
                    end
                end

                labelBg = vertcat(obj.seedBg{graphId}{:});
                for sliceId = 1:size(obj.graphcut(graphId).slic, 3)
                    [~, bgIdx] = intersect(obj.seedObj{graphId}{sliceId}, labelBg);
                    obj.seedObj{graphId}{sliceId}(bgIdx) = [];
                end
                labelObj = vertcat(obj.seedObj{graphId}{:});

                if ~isempty(progressBar); progressBar.Value = 0.45; progressBar.Message = 'Generating data term...'; end

                try
                    T = zeros([obj.graphcut(graphId).noPix, 2]) + 0.5;
                    T(labelObj, 1) = 0;       T(labelObj, 2) = 999999;
                    T(labelBg,  1) = 999999;  T(labelBg,  2) = 0;
                catch err
                    dlgOpt.MsgBoxOnly = true; dlgOpt.Icon = 'puffin_warning';
                    utils.dlgs.inputUniversalDlg(obj.view.gui, '!!! Warning !!!', {''}, ...
                        {sprintf('A supervoxel with index 0 likely exists; try recalculating supervoxels\n\n%s\n%s', err.identifier, err.message)}, ...
                        'Error', dlgOpt);
                end
                T = sparse(T);

                if ~isempty(progressBar); progressBar.Value = 0.55; progressBar.Message = 'Doing maxflow/mincut...'; end
                [~, labels] = maxflow_v222(obj.graphcut(graphId).Graph{1}, T);

                if ~isempty(progressBar); progressBar.Value = 0.75; progressBar.Message = 'Generating the mask...'; end

                if isempty(obj.shownLabelObj{graphId})
                    obj.shownLabelObj{graphId} = labels;
                    Mask = zeros(size(seedImg), 'uint8');
                else
                    negIds = obj.shownLabelObj{graphId} - labels;
                    posIds = labels - obj.shownLabelObj{graphId};
                    obj.shownLabelObj{graphId} = labels;
                end

                if isfield(obj.graphcut(graphId), 'PixelIdxList')
                    if ~isempty(negIds)
                        setDataOpt.PixelIdxList = find(negIds>0);
                        if ~isempty(setDataOpt.PixelIdxList)
                            setDataOpt.PixelIdxList = vertcat(obj.graphcut(graphId).PixelIdxList{setDataOpt.PixelIdxList});
                            setDataOpt.PixelIdxList = dataset.convertPixelIdxListCrop2Full(setDataOpt.PixelIdxList, convertPixelOpt);
                            obj.mibModel.setData3D(zeros([numel(setDataOpt.PixelIdxList), 1], 'uint8'), 'mask', [], [], [], setDataOpt);
                        end
                        setDataOpt.PixelIdxList = find(posIds>0);
                        if ~isempty(setDataOpt.PixelIdxList)
                            setDataOpt.PixelIdxList = vertcat(obj.graphcut(graphId).PixelIdxList{setDataOpt.PixelIdxList});
                            setDataOpt.PixelIdxList = dataset.convertPixelIdxListCrop2Full(setDataOpt.PixelIdxList, convertPixelOpt);
                            obj.mibModel.setData3D(ones([numel(setDataOpt.PixelIdxList), 1], 'uint8'), 'mask', [], [], [], setDataOpt);
                        end
                        if ~isempty(progressBar); delete(progressBar); end
                        return;
                    else
                        Mask(vertcat(obj.graphcut(graphId).PixelIdxList{labels>0})) = 1;
                    end
                else
                    if ~isempty(negIds)
                        negIds = cast(find(negIds > 0), class(obj.graphcut(graphId).slic));
                        posIds = cast(find(posIds > 0), class(obj.graphcut(graphId).slic));
                        if ~isempty(negIds)
                            setDataOpt.PixelIdxList = find(ismember(obj.graphcut(graphId).slic, negIds)>0);
                            setDataOpt.PixelIdxList = dataset.convertPixelIdxListCrop2Full(setDataOpt.PixelIdxList, convertPixelOpt);
                            obj.mibModel.setData3D(zeros([numel(setDataOpt.PixelIdxList), 1], 'uint8'), 'mask', [], [], [], setDataOpt);
                        end
                        if ~isempty(posIds)
                            setDataOpt.PixelIdxList = find(ismember(obj.graphcut(graphId).slic, posIds)>0);
                            setDataOpt.PixelIdxList = dataset.convertPixelIdxListCrop2Full(setDataOpt.PixelIdxList, convertPixelOpt);
                            obj.mibModel.setData3D(ones([numel(setDataOpt.PixelIdxList), 1], 'uint8'), 'mask', [], [], [], setDataOpt);
                        end
                        if ~isempty(progressBar); delete(progressBar); end
                        return;
                    else
                        indexLabel = cast(find(labels>0), class(obj.graphcut(graphId).slic));
                        Mask(ismember(obj.graphcut(graphId).slic, indexLabel)) = 1;
                    end
                end

                if strcmp(obj.graphcut(1).superPixType, 'Watershed') && strcmp(obj.graphcut(1).dilateMode, 'post')
                    Mask = imdilate(Mask, ones([3 3 3]));
                end

                if binVal(1) ~= 1 || binVal(2) ~= 1
                    if ~isempty(progressBar); progressBar.Value = 0.95; progressBar.Message = 'Re-binning the mask...'; end
                    resizeOptions.width  = getDataOptions.x(2)-getDataOptions.x(1)+1;
                    resizeOptions.height = getDataOptions.y(2)-getDataOptions.y(1)+1;
                    resizeOptions.depth  = getDataOptions.z(2)-getDataOptions.z(1)+1;
                    resizeOptions.method = 'nearest';
                    Mask = utils.resizeImage3d(Mask, [], resizeOptions);
                end
                obj.mibModel.setData3D(Mask, 'mask', [], 3, [], getDataOptions);
                singleToolScores = 4;
            end

            if ~isempty(progressBar); delete(progressBar); end

            obj.mibModel.preferences.Users.Tiers.numberOfGraphcuts = obj.mibModel.preferences.Users.Tiers.numberOfGraphcuts + 1;
            notify(obj.mibModel, 'UpdateUserScore', core.ToggleEventData(singleToolScores));
        end

        function superpixelsBtn_Callback(obj, usePrecomputedSlic)
        % SUPERPIXELSBTN_CALLBACK - Compute supervoxels and the boundary graph for all modes.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.superpixelsBtn_Callback()
        %      obj.superpixelsBtn_Callback(usePrecomputedSlic)
        %
        % Input Arguments:
        %   - **usePrecomputedSlic** *(optional)* - [logical] when ``1``, skip supervoxel
        %     calculation and rebuild the graph from the existing ``obj.graphcut.slic``;
        %     default: ``0``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.superpixelsBtn_Callback: triggered\n');
            end
            if nargin < 2; usePrecomputedSlic = 0; end
            id = obj.mibModel.getActiveId();
            dataset =  obj.mibModel.I{id};

            if usePrecomputedSlic == 0
                status = obj.clearPreprocessBtn_Callback();
                if status == 0; return; end
            end

            if obj.view.handles.supervoxelsAutosaveCheck.Value
                fn_out = dataset.image.filename;
                dotIndex = strfind(fn_out, '.');
                if ~isempty(dotIndex); fn_out = fn_out(1:dotIndex(end)-1); end
                if isempty(strfind(fn_out,'/')) && isempty(strfind(fn_out,'\'))
                    fn_out = fullfile(obj.mibModel.currentDirectory, fn_out);
                end
                if isempty(fn_out); fn_out = obj.mibModel.currentDirectory; end
                [filename, path] = uiputfile({'*.graph', 'Matlab format (*.graph)'}, 'Save Graph...', fn_out);
                if isequal(filename, 0); return; end
                fn_out = fullfile(path, filename);
            end

            tic
            superPixType = obj.view.handles.superpixTypePopup.Value;
            titleStr = sprintf('%s superpixels/supervoxels', superPixType);
            
            col_channel      = find(strcmp(obj.view.handles.imageColChPopup.Items, obj.view.handles.imageColChPopup.Value));
            superpixelSize   = obj.view.handles.superpixelEdit.Value;
            superpixelCompact = obj.view.handles.superpixelsCompactEdit.Value;
            blackOnWhite     = find(strcmp(obj.view.handles.signalPopup.Items, obj.view.handles.signalPopup.Value));

            getDataOptions.x = obj.graphcut(1).bb(1:2);
            getDataOptions.y = obj.graphcut(1).bb(3:4);
            getDataOptions.z = obj.graphcut(1).bb(5:6);

            binVal    = str2num(obj.view.handles.binSubareaEdit.Value); %#ok<ST2NM>
            binWidth  = ceil((getDataOptions.x(2)-getDataOptions.x(1)+1) / binVal(1));
            binHeight = ceil((getDataOptions.y(2)-getDataOptions.y(1)+1) / binVal(1));
            binDepth  = ceil((getDataOptions.z(2)-getDataOptions.z(1)+1) / binVal(2));

            obj.graphcut(1).dilateMode = 'post';

            tilesX = obj.view.handles.chopXedit.Value;
            tilesY = obj.view.handles.chopYedit.Value;
            tilesZ = obj.view.handles.chopZedit.Value;

            switch obj.mode
                case 'mode2dCurrentRadio'
                    progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Initiating...', 'Title', titleStr, 'Indeterminate', true, 'Cancelable', true);

                    getDataOptions.z = [dataset.slices{3}(1), dataset.slices{3}(1)];   % a pair: stored in graphcut(1).bb(5:6)
                    img = cell2mat(obj.mibModel.getData2D('image', [], [], col_channel, getDataOptions));
                    if binVal(1) ~= 1
                        img = imresize(img, [binHeight binWidth], 'bicubic');
                    end

                    currViewPort = dataset.image.viewPort;
                    if isa(img, 'uint16')
                        if obj.mibModel.onFlyImageStretch
                            img = imadjust(img, stretchlim(img,[0 1]), []);
                        else
                            img = imadjust(img, [currViewPort.min(col_channel)/65535 currViewPort.max(col_channel)/65535], [0 1], currViewPort.gamma(col_channel));
                        end
                        img = uint8(img/255);
                    else
                        if currViewPort.min(col_channel) > 1 || currViewPort.max(col_channel) < 255
                            img = imadjust(img, [currViewPort.min(col_channel)/255 currViewPort.max(col_channel)/255], [0 1], currViewPort.gamma(col_channel));
                        end
                    end

                    dims = size(img);
                    if strcmp(superPixType, 'SLIC')
                        progressBar.Message = 'Calculating SLIC superpixels...';
                        obj.graphcut(1).noPix = ceil(dims(1)*dims(2)/superpixelSize);
                        [obj.graphcut(1).slic, obj.graphcut(1).noPix] = slicmex(img, obj.graphcut(1).noPix, superpixelCompact);
                        obj.graphcut(1).noPix = double(obj.graphcut(1).noPix);
                        obj.graphcut(1).slic  = obj.graphcut(1).slic + 1;
                        STATS = regionprops(obj.graphcut(1).slic, img, 'MeanIntensity');
                        % regions in direct contact (gap 0), with the contact size
                        [edges, ~, obj.graphcut(1).EdgesArea{1}] = imRichRAG(obj.graphcut(1).slic, 0, img);
                        obj.graphcut(1).Edges{1} = double(edges);
                        meanVals = [STATS.MeanIntensity];
                        obj.graphcut(1).EdgesValues{1} = abs(meanVals(obj.graphcut(1).Edges{1}(:,1)) - meanVals(obj.graphcut(1).Edges{1}(:,2)))';
                        progressBar.Message = 'Calculating boundary weights...';
                        obj.recalcGraph_Callback();
                    else
                        progressBar.Message = 'Calculating Watershed superpixels...';
                        if blackOnWhite == 1; img = imcomplement(img); end
                        mask = imextendedmin(img, superpixelSize);
                        mask = imimposemin(img, mask);
                        obj.graphcut(1).slic = watershed(mask);
                        progressBar.Message = 'Calculating connectivity...';
                        [obj.graphcut(1).Edges{1}, obj.graphcut(1).EdgesValues{1}, obj.graphcut(1).EdgesArea{1}] = ...
                            imRichRAG(obj.graphcut(1).slic, 1, img);
                        obj.graphcut(1).Edges{1}   = double(obj.graphcut(1).Edges{1});
                        obj.graphcut(1).noPix      = double(max(obj.graphcut(1).slic(:)));   % before the graph: it gives its size
                        obj.recalcGraph_Callback();
                        obj.graphcut(1).dilateMode = 'pre';
                        if strcmp(obj.graphcut(1).dilateMode, 'pre')
                            obj.graphcut(1).slic = imdilate(obj.graphcut(1).slic, ones(3));
                        end
                    end

                case 'mode2dRadio'
                    progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Initiating...', 'Title', titleStr, 'Indeterminate', true, 'Cancelable', true);

                    img = cell2mat(obj.mibModel.getData3D('image', [], [], col_channel, getDataOptions));
                    if binVal(1) ~= 1
                        progressBar.Value = 0.05; progressBar.Message = 'Binning the images...';
                        img2 = zeros([binHeight, binWidth, 1, size(img,4)], class(img));
                        for sliceId = 1:size(img, 4)
                            img2(:,:,:,sliceId) = imresize(img(:,:,:,sliceId), [binHeight binWidth], 'bicubic');
                        end
                        img = img2;
                        clear img2;
                    end
                    img = squeeze(img);

                    currViewPort = dataset.image.viewPort;
                    if isa(img, 'uint16')
                        if obj.mibModel.onFlyImageStretch
                            for sliceId = 1:size(img, 3)
                                img(:,:,sliceId) = imadjust(img(:,:,sliceId), stretchlim(img(:,:,sliceId),[0 1]), []);
                            end
                        else
                            for sliceId = 1:size(img, 3)
                                img(:,:,sliceId) = imadjust(img(:,:,sliceId), [currViewPort.min(col_channel)/65535 currViewPort.max(col_channel)/65535], [0 1], currViewPort.gamma(col_channel));
                            end
                        end
                        img = uint8(img/255);
                    else
                        if currViewPort.min(col_channel) > 1 || currViewPort.max(col_channel) < 255
                            for sliceId = 1:size(img, 3)
                                img(:,:,sliceId) = imadjust(img(:,:,sliceId), [currViewPort.min(col_channel)/255 currViewPort.max(col_channel)/255], [0 1], currViewPort.gamma(col_channel));
                            end
                        end
                    end

                    dims = size(img);
                    if numel(dims) == 2; dims(3) = 1; end
                    obj.graphcut(1).slic  = zeros(size(img));
                    obj.graphcut(1).noPix = zeros([size(img,3), 1]);
                    
                    progressBar.Indeterminate = false;
                    progressStep = floor(dims(3)/20);

                    if strcmp(superPixType, 'SLIC')
                        noPix = ceil(dims(1)*dims(2)/superpixelSize);
                        for i = 1:dims(3)
                            [obj.graphcut(1).slic(:,:,i), noPixCurrent] = slicmex(img(:,:,i), noPix, superpixelCompact);
                            obj.graphcut(1).noPix(i) = double(noPixCurrent);
                            obj.graphcut(1).slic(:,:,i) = obj.graphcut(1).slic(:,:,i) + 1;
                            STATS = regionprops(obj.graphcut(1).slic(:,:,i), img(:,:,i), 'MeanIntensity');
                            % regions in direct contact (gap 0), with the contact size
                            [Edges, ~, obj.graphcut(1).EdgesArea{i}] = imRichRAG(obj.graphcut(1).slic(:,:,i), 0, img(:,:,i));
                            Edges      = double(Edges);
                            meanVals   = [STATS.MeanIntensity];
                            obj.graphcut(1).Edges{i}      = Edges;
                            obj.graphcut(1).EdgesValues{i} = abs(meanVals(Edges(:,1)) - meanVals(Edges(:,2)))';

                            if progressBar.CancelRequested()
                                delete(progressBar);
                                obj.graphcut = struct();
                                obj.graphcut(1).slic    = [];
                                obj.graphcut(1).noPix   = [];
                                obj.graphcut(1).Graph   = cell(1);
                                obj.graphcut(1).grid    = struct;
                                obj.graphcut(1).version = obj.graphcutVersion;
                                return;
                            end
                            if mod(i, progressStep) == 1
                                progressBar.Value   = i/dims(3);
                                progressBar.Message = sprintf('Calculating (slice %d of %d)\nPlease wait...', i, dims(3));
                            end
                        end
                        obj.recalcGraph_Callback();
                    else
                        if blackOnWhite == 1; img = imcomplement(img); end
                        for i = 1:dims(3)
                            currImg = img(:,:,i);
                            mask = imextendedmin(currImg, superpixelSize);
                            mask = imimposemin(currImg, mask);
                            obj.graphcut(1).slic(:,:,i)    = watershed(mask);
                            [obj.graphcut(1).Edges{i}, obj.graphcut(1).EdgesValues{i}, obj.graphcut(1).EdgesArea{i}] = ...
                                imRichRAG(obj.graphcut(1).slic(:,:,i), 1, currImg);
                            obj.graphcut(1).Edges{i}       = double(obj.graphcut(1).Edges{i});
                            obj.graphcut(1).noPix(i)       = double(max(max(obj.graphcut(1).slic(:,:,i))));
                            obj.graphcut(1).dilateMode     = 'pre';
                            if strcmp(obj.graphcut(1).dilateMode, 'pre')
                                obj.graphcut(1).slic(:,:,i) = imdilate(obj.graphcut(1).slic(:,:,i), ones(3));
                            end
                            if progressBar.CancelRequested()
                                delete(progressBar);
                                obj.graphcut = struct();
                                obj.graphcut(1).slic    = [];
                                obj.graphcut(1).noPix   = [];
                                obj.graphcut(1).Graph   = cell(1);
                                obj.graphcut(1).grid    = struct;
                                obj.graphcut(1).version = obj.graphcutVersion;
                                return;
                            end
                            if mod(i, progressStep) == 1
                                progressBar.Value   = i/dims(3);
                                progressBar.Message = sprintf('Calculating (slice %d of %d)\nPlease wait...', i, dims(3));
                            end
                        end
                        obj.recalcGraph_Callback();
                    end

                case {'mode3dRadio', 'mode3dGridRadio'}
                    if strcmp(obj.mode, 'mode3dGridRadio') && (tilesX + tilesY + tilesZ == 3)
                        utils.dlgs.showErrorDialog(obj.view.gui, 'The grid has not been defined, please use the Chop fields to specify number of grid blocks.', ...
                            'Grid not defined');
                        return;
                    end
                    progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Initiating...', 'Title', titleStr, 'Indeterminate', true, 'Cancelable', true);

                    parLoopOptions.viewPort.min    = dataset.image.viewPort.min(col_channel);
                    parLoopOptions.viewPort.max    = dataset.image.viewPort.max(col_channel);
                    parLoopOptions.viewPort.gamma  = dataset.image.viewPort.gamma(col_channel);
                    parLoopOptions.onFlyImageStretch = obj.mibModel.onFlyImageStretch;
                    parLoopOptions.binVal          = binVal;
                    parLoopOptions.binHeight       = binHeight;
                    parLoopOptions.binWidth        = binWidth;
                    parLoopOptions.binDepth        = binDepth;
                    parLoopOptions.superPixType    = superPixType;
                    parLoopOptions.blackOnWhite    = blackOnWhite;
                    parLoopOptions.superpixelSize  = superpixelSize;
                    parLoopOptions.superpixelCompact = superpixelCompact;
                    parLoopOptions.waitbar         = [];
                    parLoopOptions.tilesX          = tilesX;
                    parLoopOptions.tilesY          = tilesY;
                    % 3D mode, parallel checkbox: the Watershed runs in blocks on the pool
                    % (utils.labelsInBlocks), SLIC as well (without lines between the
                    % blocks), both in calcSupervoxels; the grid mode keeps its parfor over tiles
                    parLoopOptions.pool            = [];
                    if strcmp(obj.mode, 'mode3dRadio') && obj.view.handles.parforCheck.Value
                        parLoopOptions.pool = gcp('nocreate');
                        if isempty(parLoopOptions.pool)
                            progressBar.Message = 'Starting the parallel pool...';
                            try
                                parLoopOptions.pool = parpool(obj.mibModel.preferences.System.cpuParallelLimit);
                            catch startError
                                % for example a pool still starting from the Home ribbon
                                delete(progressBar);
                                utils.dlgs.showErrorDialog(obj.view.gui, startError, 'Parallel pool');
                                return;
                            end
                        end
                    end

                    Graphcut = obj.graphcut;
                    img      = cell([numel(obj.graphcut(1).grid.bb), 1]);
                    for graphId = 1:numel(obj.graphcut(1).grid.bb)
                        getDataOptions = obj.graphcut(1).grid.bb(graphId);
                        img(graphId)   = obj.mibModel.getData3D('image', [], 3, col_channel, getDataOptions);
                        if usePrecomputedSlic == 0
                            Graphcut(graphId).slic  = 0;
                            Graphcut(graphId).noPix = 0;
                        end
                        Graphcut(graphId).Edges      = cell(1);
                        Graphcut(graphId).EdgesValues = cell(1);
                        Graphcut(graphId).EdgesArea  = cell(1);
                    end

                    parallelSwitch = strcmp(obj.mode, 'mode3dGridRadio') && obj.view.handles.parforCheck.Value;

                    if parallelSwitch
                        pw = core.PoolWaitbar(numel(obj.graphcut(1).grid.bb), 'Calculating graphs...', obj.view.gui, 'Calculating graphs', true, true);
                        parfor (graphId = 1:numel(obj.graphcut(1).grid.bb), obj.mibModel.preferences.System.cpuParallelLimit)
                            G = Graphcut(graphId);
                            G = controllers.Graphcut.calcSupervoxels(G, img{graphId}, parLoopOptions);
                            fNames = fieldnames(G);
                            for fieldId = 1:numel(fNames)
                                Graphcut(graphId).(fNames{fieldId}) = G.(fNames{fieldId});
                            end
                            pw.increment();
                        end
                        parCancelled = pw.getCancelState();
                        pw.deletePoolWaitbar(true);
                        if parCancelled
                            delete(progressBar);
                            obj.graphcut = struct();
                            obj.graphcut(1).slic    = [];
                            obj.graphcut(1).noPix   = [];
                            obj.graphcut(1).Graph   = cell(1);
                            obj.graphcut(1).grid    = struct;
                            obj.graphcut(1).version = obj.graphcutVersion;
                            return;
                        end
                        obj.graphcut = Graphcut;
                        clear Graphcut;
                    else
                        if numel(obj.graphcut(1).grid.bb) == 1
                            parLoopOptions.waitbar = progressBar;
                        end
                        parLoopOptions.cancelProgressBar = progressBar;
                        for graphId = 1:numel(obj.graphcut(1).grid.bb)
                            progressBar.Value   = graphId/numel(obj.graphcut(1).grid.bb);
                            progressBar.Message = 'Calculating graphcut...';
                            G = Graphcut(graphId);
                            [G, calcCancelled] = controllers.Graphcut.calcSupervoxels(G, img{graphId}, parLoopOptions, usePrecomputedSlic);
                            if calcCancelled
                                delete(progressBar);
                                obj.graphcut = struct();
                                obj.graphcut(1).slic    = [];
                                obj.graphcut(1).noPix   = [];
                                obj.graphcut(1).Graph   = cell(1);
                                obj.graphcut(1).grid    = struct;
                                obj.graphcut(1).version = obj.graphcutVersion;
                                return;
                            end
                            fNames = fieldnames(G);
                            for fieldId = 1:numel(fNames)
                                Graphcut(graphId).(fNames{fieldId}) = G.(fNames{fieldId});
                            end

                            if progressBar.CancelRequested()
                                delete(progressBar);
                                obj.graphcut = struct();
                                obj.graphcut(1).slic    = [];
                                obj.graphcut(1).noPix   = [];
                                obj.graphcut(1).Graph   = cell(1);
                                obj.graphcut(1).grid    = struct;
                                obj.graphcut(1).version = obj.graphcutVersion;
                                return;
                            end
                        end
                        obj.graphcut = Graphcut;
                        clear Graphcut;
                    end

                    for graphId = 1:numel(obj.graphcut(1).grid.bb)
                        obj.seedObj{graphId} = cell([size(obj.graphcut(graphId).slic, 3), 1]);
                        obj.seedBg{graphId}  = cell([size(obj.graphcut(graphId).slic, 3), 1]);
                    end

                    obj.graphcut(1).mode        = obj.mode;
                    obj.graphcut(1).binVal      = binVal;
                    obj.graphcut(1).colCh       = col_channel;
                    obj.graphcut(1).spSize      = superpixelSize;
                    obj.graphcut(1).spCompact   = superpixelCompact;
                    obj.graphcut(1).superPixType = superPixType;
                    obj.graphcut(1).blackOnWhite = blackOnWhite;
                    obj.recalcGraph_Callback();
            end

            if strcmp(obj.mode, 'mode2dCurrentRadio') || strcmp(obj.mode, 'mode2dRadio')
                for graphId = 1:numel(obj.graphcut)
                    if max(obj.graphcut(graphId).noPix) < 256
                        obj.graphcut(graphId).slic = uint8(obj.graphcut(graphId).slic);
                    elseif max(obj.graphcut(1).noPix) < 65536
                        obj.graphcut(graphId).slic = uint16(obj.graphcut(graphId).slic);
                    else
                        obj.graphcut(graphId).slic = uint32(obj.graphcut(graphId).slic);
                    end
                end
                obj.graphcut(1).bb          = [getDataOptions.x getDataOptions.y getDataOptions.z];
                obj.graphcut(1).mode        = obj.mode;
                obj.graphcut(1).binVal      = binVal;
                obj.graphcut(1).colCh       = col_channel;
                obj.graphcut(1).spSize      = superpixelSize;
                obj.graphcut(1).spCompact   = superpixelCompact;
                obj.graphcut(1).superPixType = superPixType;
                obj.graphcut(1).blackOnWhite = blackOnWhite;
            end

            if exist('fn_out', 'var')
                progressBar.Value = 0.95; progressBar.Message = 'Saving Graphcut to a file...';
                Graphcut = rmfield(obj.graphcut, 'Graph'); %#ok<NASGU>
                save(fn_out, 'Graphcut', '-mat', '-v7.3');
                fprintf('MIB: saving graphcut structure to %s -> done!\n', fn_out);
            end

            if obj.view.handles.pixelIdxListCheck.Value
                progressBar.Value = 0.98; progressBar.Message = 'Calculating PixelIdxList...';
                obj.pixelIdxListCheck_Callback();
            end

            progressBar.Value = 1; progressBar.Message = 'Done!';
            obj.view.handles.superpixelsBtn.BackgroundColor = utils.themeColors(obj.view.gui).dialogAction;
            obj.view.handles.superpixelsCountText.Text = sprintf('Superpixels count: %d', sum([obj.graphcut(:).noPix]));
            obj.view.handles.superpixelsCountText.Tooltip = sprintf('Superpixels count: %d', sum([obj.graphcut(:).noPix]));
            delete(progressBar);
            toc
        end

        function exportSuperpixelsBtn_Callback(obj)
        % EXPORTSUPERPIXELSBTN_CALLBACK - Export the graphcut struct to workspace, file, model, or 3D lines.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.exportSuperpixelsBtn_Callback: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};

            Graphcut = obj.graphcut;
            if isempty(Graphcut(1).noPix); return; end

            dlgOpt.LabelPosition = 'left';
            dlgOpt.WindowHeight = 220;
            answer = utils.dlgs.inputUniversalDlg(obj.view.gui, 'Please select where to export the supervoxels', ...
                {'Export to Matlab'; 'Save to a file'; 'Export to a model'; 'Export to 3DLines'}, ...
                {false; false; false; false}, 'Export supervoxels', dlgOpt);
            if isempty(answer); return; end

            if answer{1} == true
                dlgOpt2.Focus = 1;
                answer2 = utils.dlgs.inputSingleDlg(obj.view.gui, 'A variable for the export to Matlab', 'Graphcut', 'Input variable to export', dlgOpt2);
                if isempty(answer2); return; end
                assignin('base', answer2, Graphcut);
                fprintf('MIB: export superpixel data ("%s") to Matlab -> done!\n', answer2);
            end

            if answer{2} == true
                fn_out = dataset.image.filename;
                dotIndex = strfind(fn_out, '.');
                if ~isempty(dotIndex); fn_out = fn_out(1:dotIndex(end)-1); end
                if isempty(strfind(fn_out,'/')) && isempty(strfind(fn_out,'\'))
                    fn_out = fullfile(obj.mibModel.currentDirectory, fn_out);
                end
                if isempty(fn_out); fn_out = obj.mibModel.currentDirectory; end

                [filename, path] = uiputfile({'*.graph', 'Matlab format (*.graph)'}, 'Save Graph...', fn_out);
                if isequal(filename, 0); return; end
                fn_out = fullfile(path, filename);
                progressBar = uiprogressdlg(obj.view.gui, ...
                    'Message', 'Saving Graphcut to a file...', 'Title', 'Saving to a file', 'Indeterminate', true);
                tic
                if isfield(Graphcut, 'PixelIdxList'); Graphcut = rmfield(Graphcut, 'PixelIdxList'); end
                Graphcut = rmfield(Graphcut, 'Graph'); %#ok<NASGU>
                save(fn_out, 'Graphcut', '-mat', '-v7.3');
                fprintf('MIB: saving graphcut structure to %s -> done!\n', fn_out);
                toc
                delete(progressBar);
            end

            if answer{3} == true
                dlgOpt3.Icon = 'puffin_warning';
                button = utils.dlgs.inputQuestDlg(obj.view.gui, ...
                    sprintf('If you continue the existing model will be removed!'), ...
                    'Export to model', 'Continue', 'Cancel', 'Cancel', dlgOpt3);
                if strcmp(button, 'Cancel'); return; end

                progressBar = uiprogressdlg(obj.view.gui, 'Message', 'Exporting to a model...', 'Title', 'Export', 'Indeterminate', true);

                graphId = 1;
                if strcmp(obj.mode, 'mode3dGridRadio')
                    [winWidth, winHeight] = obj.mibModel.getAxesLimits();
                    centX = mean(winWidth);
                    centY = mean(winHeight);
                    centZ = dataset.slices{3}(1);
                    bbX = mean(vertcat(obj.graphcut(1).grid.bb.x), 2);
                    bbY = mean(vertcat(obj.graphcut(1).grid.bb.y), 2);
                    bbZ = mean(vertcat(obj.graphcut(1).grid.bb.z), 2);
                    bbCenters = [bbX, bbY, bbZ];
                    distances = sqrt((bbCenters(:,1)-centX).^2 + (bbCenters(:,2)-centY).^2 + (bbCenters(:,3)-centZ).^2);
                    [~, graphId] = min(distances);
                    getDataOptions.x = obj.graphcut(1).grid.bb(graphId).x;
                    getDataOptions.y = obj.graphcut(1).grid.bb(graphId).y;
                    getDataOptions.z = obj.graphcut(1).grid.bb(graphId).z;
                end

                if Graphcut(graphId).noPix < 65536
                    modelType = 65535;
                else
                    modelType = 4294967295;
                end

                if dataset.modelExist == 0
                    dataset.createModel(modelType);
                end

                if modelType ~= dataset.labels.maxMaterials
                    dataset.convertModel(modelType);
                end

                if strcmp(Graphcut(1).mode, 'mode2dCurrentRadio')
                    obj.mibModel.setData2D({Graphcut(graphId).slic}, 'labels', [], 3);
                elseif strcmp(Graphcut(1).mode, 'mode3dGridRadio')
                    obj.mibModel.setData3D({Graphcut(graphId).slic}, 'labels', [], 3, [], getDataOptions);
                else
                    obj.mibModel.setData4D({Graphcut(graphId).slic}, 'labels', 3);
                end
                dataset.labels.materialNames = {'1','2'}';
                
                if size(dataset.labels.materialColors, 1) < 65535
                    dataset.labels.materialColors = [dataset.labels.materialColors; rand([65535-Graphcut(graphId).noPix, 3])];
                end
                [pathTemp, fnTemplate] = fileparts(dataset.image.filename);
                dataset.labels.filename       = fullfile(pathTemp, ['Labels_' fnTemplate '.model']);
                dataset.labels.labelsVariable = 'mibModel';
                
                obj.mibModel.showModel = true;
                notify(obj.mibModel, 'ShowImage');
                notify(obj.mibModel, 'UpdateGuiWidgets');
                delete(progressBar);
            end

            if answer{4} == true
                dlgOpt4.Icon = 'puffin_info';
                button = utils.dlgs.inputQuestDlg(obj.view.gui, ...
                    sprintf('Export to 3D lines is only recommended for a relatively small number of supervoxels!'), ...
                    'Export to 3d lines', 'Continue', 'Cancel', 'Cancel', dlgOpt4);
                if strcmp(button, 'Cancel'); return; end

                progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Exporting to 3D lines...', 'Title', 'Exporting to 3D lines', 'Indeterminate', true);

                % grid.bb(1) stores the subarea in full-dataset pixel indices.
                % regionprops Centroid values are 1-indexed within the slic array
                % (local coords), so shift them to full-dataset pixel indices before
                % passing to replaceGraph, which uses dataset.image.boundingBox to
                % convert full-dataset pixels to physical units.
                bb1 = obj.graphcut(1).grid.bb(1);
                xOffset = bb1.x(1) - 1;
                yOffset = bb1.y(1) - 1;
                zOffset = bb1.z(1) - 1;

                switch obj.graphcut.mode
                    case 'mode3dRadio'
                        dataset.lines3D.clearContents();
                        STATS  = regionprops(Graphcut.slic, 'Centroid');
                        points = reshape([STATS.Centroid], [3, numel(STATS)])';
                        points(:,1) = points(:,1) + xOffset;
                        points(:,2) = points(:,2) + yOffset;
                        points(:,3) = points(:,3) + zOffset;
                        NodeTable = table(points, 'VariableNames', {'PointsXYZ'});
                        EdgeTable = table([Graphcut.Edges{1}(:,1), Graphcut.Edges{1}(:,2)], Graphcut.EdgesValues{1}, 'VariableNames', {'EndNodes', 'Weight'});
                        G = graph(EdgeTable, NodeTable);
                        G.Nodes.Properties.VariableUnits = {'pixel'};
                        G.Nodes.Properties.UserData.pixSize      = dataset.image.pixSize;
                        G.Nodes.Properties.UserData.BoundingBox  = dataset.image.boundingBox;
                        dataset.lines3D.replaceGraph(G);

                    case 'mode2dRadio'
                        dataset.lines3D.clearContents();
                        treeNames = {};
                        t = []; s = []; w = []; points = [];
                        maxNodeId = 0;
                        for z = 1:size(Graphcut.slic, 3)
                            STATS  = regionprops(Graphcut.slic(:,:,z), 'Centroid');
                            cPoints = reshape([STATS.Centroid], [2, numel(STATS)])';
                            cPoints(:,3) = repmat(z, [size(cPoints,1) 1]);
                            points    = cat(1, points, cPoints);
                            treeNames = [treeNames; repmat({sprintf('SliceNo_%.4d', z + zOffset)}, [size(cPoints,1) 1])];
                            s = [s; Graphcut.Edges{z}(:,1) + maxNodeId];
                            t = [t; Graphcut.Edges{z}(:,2) + maxNodeId];
                            w = [w; Graphcut.EdgesValues{z}];
                            maxNodeId = maxNodeId + max(Graphcut.Edges{z}(:));
                        end
                        points(:,1) = points(:,1) + xOffset;
                        points(:,2) = points(:,2) + yOffset;
                        points(:,3) = points(:,3) + zOffset;
                        NodeTable = table(points, treeNames, 'VariableNames', {'PointsXYZ', 'TreeName'});
                        EdgeTable = table([s, t], w, 'VariableNames', {'EndNodes', 'Weight'});
                        G = graph(EdgeTable, NodeTable);
                        G.Nodes.Properties.VariableUnits = {'pixel', 'string'};
                        G.Nodes.Properties.UserData.pixSize     = dataset.image.pixSize;
                        G.Nodes.Properties.UserData.BoundingBox = dataset.image.boundingBox;
                        progressBar.Message = 'Submitting the 3D lines object...';
                        dataset.lines3D.replaceGraph(G);

                    case 'mode2dCurrentRadio'
                        % z is the full-dataset current slice - correct as-is; only x/y need offset
                        z = dataset.slices{3}(1);
                        STATS  = regionprops(Graphcut.slic, 'Centroid');
                        points = reshape([STATS.Centroid], [2, numel(STATS)])';
                        points(:,1) = points(:,1) + xOffset;
                        points(:,2) = points(:,2) + yOffset;
                        points(:,3) = repmat(z, [size(points,1) 1]);
                        treeNames   = repmat({sprintf('SliceNo_%.4d', z)}, [size(points,1) 1]);
                        s = Graphcut.Edges{1}(:,1);
                        t = Graphcut.Edges{1}(:,2);
                        w = Graphcut.EdgesValues{1};
                        NodeTable = table(points, treeNames, 'VariableNames', {'PointsXYZ', 'TreeName'});
                        EdgeTable = table([s, t], w, 'VariableNames', {'EndNodes', 'Weight'});
                        G = graph(EdgeTable, NodeTable);
                        G.Nodes.Properties.VariableUnits = {'pixel', 'string'};
                        G.Nodes.Properties.UserData.pixSize     = dataset.image.pixSize;
                        G.Nodes.Properties.UserData.BoundingBox = dataset.image.boundingBox;
                        progressBar.Message = 'Submitting the 3D lines object...';
                        dataset.lines3D.replaceGraph(G);

                    otherwise
                        utils.dlgs.showErrorDialog(obj.view.gui, 'This mode is not yet implemented!', 'Not implemented');
                        delete(progressBar);
                        return;
                end
                % make sure that the showLines3D is checked and enabled
                obj.mibModel.showLines3D = true;
                eventdata = core.ToggleEventData({'checkboxes'});
                notify(obj.mibModel, 'UpdateGuiWidgets', eventdata);
                % render image
                notify(obj.mibModel, 'ShowImage');
                delete(progressBar);
            end
        end

        function importSuperpixelsBtn_Callback(obj, noImportSwitch)
        % IMPORTSUPERPIXELSBTN_CALLBACK - Load a saved graphcut struct or pre-computed clusters.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.importSuperpixelsBtn_Callback()
        %      obj.importSuperpixelsBtn_Callback(noImportSwitch)
        %
        % Input Arguments:
        %   - **noImportSwitch** *(optional)* - [logical] when ``1``, restore the UI from
        %     the current ``obj.graphcut`` without showing the import dialog; default: ``0``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.importSuperpixelsBtn_Callback: triggered\n');
            end
            if nargin < 2; noImportSwitch = 0; end
            id = obj.mibModel.getActiveId();

            if noImportSwitch == 0
                dlgOpt.WindowHeight = 180;
                answer = utils.dlgs.inputUniversalDlg(obj.view.gui, 'Import graphcut structure or precomputed clusters:', ...
                    {'Settings:'}, ...
                    {{'Load from a file', 'Import from Matlab', 'Load precomputed 2D/3D clusters from a file', 1}}, ...
                    'Import graphcut', dlgOpt);
                if isempty(answer); return; end

                switch answer{1}
                    case 'Load from a file'
                        [filename, path] = utils.dlgs.mibUiGetFile( ...
                            {'*.graph;', 'Matlab format (*.graph)'}, ...
                            'Load Graphcut data...', obj.mibModel.currentDirectory);
                        if isequal(filename, 0); return; end

                        progressBar = uiprogressdlg(obj.view.gui, 'Value', 0.05, 'Message', 'Loading preprocessed Graphcut...', 'Title', 'Loading');
                        tic;
                        obj.clearPreprocessBtn_Callback();
                        res = load(fullfile(path, filename{1}), '-mat');
                        Graphcut = res.Graphcut;
                        progressBar.Value = 0.99; progressBar.Message = 'Finishing...';
                        delete(progressBar);
                        toc;

                    case 'Import from Matlab'
                        availableVars = evalin('base', 'whos');
                        idx = ismember({availableVars.class}, {'struct'});
                        if sum(idx) == 0
                            utils.dlgs.showErrorDialog(obj.view.gui, 'Nothing to import...', 'Nothing to import');
                            return;
                        end
                        varNames = {availableVars(idx).name}';
                        idx2 = find(ismember(varNames, 'Graphcut') == 1);
                        if ~isempty(idx2); varNames{end+1} = idx2; end

                        answer2 = utils.dlgs.inputUniversalDlg(obj.view.gui, '', ...
                            {'A variable that contains compatible structure:'}, {varNames}, ...
                            'Input variable for import');
                        if isempty(answer2); return; end

                        tic;
                        obj.clearPreprocessBtn_Callback();
                        try
                            Graphcut = evalin('base', answer2{1});
                        catch exception
                            utils.dlgs.showErrorDialog(obj.view.gui, ...
                                sprintf('The variable was not found in the Matlab base workspace:\n\n%s', exception.message), ...
                                'Missing variable!');
                            return;
                        end
                        toc;

                    case 'Load precomputed 2D/3D clusters from a file'
                        obj.resetDimsBtn_Callback();
                        loadOptions.startDir = obj.mibModel.currentDirectory;

                        dlgOpt2.windowHeight = 300;
                        answer2 = utils.dlgs.inputUniversalDlg(obj.view.gui, 'Import parameters', ...
                            {'Type of clusters:'; 'Clustering mode:'; 'Type of signal (watershed only):'; 'Gaps (watershed only):'; 'Continuous labels:'}, ...
                            {{'Watershed', 'SLIC', 1}; {'2D clusters', '3D clusters', 2}; ...
                             {'black-on-white, dark lines', 'white-on-black, bright lines', 1}; ...
                             {'with gaps', 'without gaps', 1}; {'yes', 'no', 1}}, ...
                            'Import superpixels', dlgOpt2);
                        if isempty(answer2); return; end

                        [filenames, path] = utils.dlgs.mibUiGetFile( ...
                            {'*.tif;*.tiff;*.png;*.jpg;*.jpeg;*.bmp;*.h5;*.hdf5', 'Image files'}, ...
                            'Load precomputed clusters...', loadOptions.startDir);
                        if isequal(filenames, 0); return; end
                        filenames = cellfun(@(f) fullfile(path, f), filenames, 'UniformOutput', false);

                        loaderOptions.waitbar        = true;
                        loaderOptions.mibPath        = obj.mibModel.mibPath;
                        loaderOptions.ParentFigure   = obj.mibGUI;
                        loaderOptions.Font           = obj.mibModel.preferences.System.Font;
                        loaderOptions.silentMode     = false;

                        extReg     = io.ExtensionRegistryLoad();
                        loaderInfo = extReg.resolveLoader(filenames{1}, 'Standard', 'Default');
                        loader     = io.LoaderFactory.create(loaderInfo, loaderOptions);

                        [imginfo, files] = loader.loadMetadata(filenames, loaderOptions);
                        if isempty(imginfo); return; end

                        [img, imginfo] = loader.loadImages(files, imginfo, loaderOptions);
                        if isempty(img); return; end
                        img = squeeze(img(:,:,:,1,1));

                        progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Please wait...', 'Title', 'Processing', 'Indeterminate', true);
                        if strcmp(answer2{5}, 'no')
                            progressBar.Message = 'Squeezing the labels...';
                            [a, ~, c] = unique(img);
                            if a(1) == 0; c = c - 1; end
                            img = reshape(c, size(img));
                            clear c;
                        end

                        if strcmp(answer2{2}, '3D clusters')
                            obj.mode2dRadio_Callback(obj.view.handles.mode3dRadio);
                            if strcmp(answer2{4}, 'without gaps')
                                progressBar.Message = 'Adding gaps...';
                                Gmag = imgradient3(img, 'intermediate');
                                Gmag = imbinarize(Gmag);
                                assignin('base', 'Gaps', uint8(Gmag));
                                img(Gmag==1) = 0;
                            end
                            obj.graphcut.mode = 'mode3dRadio';
                        else
                            obj.mode2dRadio_Callback(obj.view.handles.mode2dRadio);
                            if strcmp(answer2{4}, 'without gaps')
                                progressBar.Message = 'Adding gaps...';
                                depth = size(img, 3);
                                for z = 1:depth
                                    gap  = imbinarize(imgradient(img(:,:,z), 'intermediate'));
                                    img2 = img(:,:,z);
                                    img2(gap==1) = 0;
                                    img(:,:,z) = img2;
                                end
                            end
                            obj.graphcut.mode = 'mode2dRadio';
                        end

                        obj.graphcut.superPixType = answer2{1};
                        if strcmp(answer2{3}, 'black-on-white, dark lines')
                            obj.view.handles.signalPopup.Value = obj.view.handles.signalPopup.Items{1};
                        else
                            obj.view.handles.signalPopup.Value = obj.view.handles.signalPopup.Items{2};
                        end

                        obj.view.handles.superpixTypePopup.Value = answer2{1};  % 'Watershed' or 'SLIC'
                        obj.graphcut.noPix = [];
                        obj.graphcut.slic  = img;
                        obj.superpixTypePopup_Callback('keep');
                        obj.superpixelsBtn_Callback(1);
                        delete(progressBar);
                        return;
                end

                obj.view.handles.xSubareaEdit.Value = sprintf('%d:%d', Graphcut(1).bb(1), Graphcut(1).bb(2));
                obj.view.handles.ySubareaEdit.Value = sprintf('%d:%d', Graphcut(1).bb(3), Graphcut(1).bb(4));
                obj.view.handles.zSubareaEdit.Value = sprintf('%d:%d', Graphcut(1).bb(5), Graphcut(1).bb(6));

                switch Graphcut(1).mode
                    case 'mode2dCurrentRadio'; obj.view.handles.mode2dCurrentRadio.Value = true; obj.mode = 'mode2dCurrentRadio';
                    case 'mode2dRadio';        obj.view.handles.mode2dRadio.Value = true;        obj.mode = 'mode2dRadio';
                    case 'mode3dRadio';        obj.view.handles.mode3dRadio.Value = true;        obj.mode = 'mode3dRadio';
                    case 'mode3dGridRadio';    obj.view.handles.mode3dGridRadio.Value = true;    obj.mode = 'mode3dGridRadio';
                end
                obj.clearPreprocessBtn_Callback();
                obj.graphcut = Graphcut;
                clear Graphcut;
            else
                obj.view.handles.xSubareaEdit.Value = sprintf('%d:%d', obj.graphcut(1).bb(1), obj.graphcut(1).bb(2));
                obj.view.handles.ySubareaEdit.Value = sprintf('%d:%d', obj.graphcut(1).bb(3), obj.graphcut(1).bb(4));
                obj.view.handles.zSubareaEdit.Value = sprintf('%d:%d', obj.graphcut(1).bb(5), obj.graphcut(1).bb(6));

                switch obj.graphcut(1).mode
                    case 'mode2dCurrentRadio'; obj.view.handles.mode2dCurrentRadio.Value = true; obj.mode = 'mode2dCurrentRadio';
                    case 'mode2dRadio';        obj.view.handles.mode2dRadio.Value = true;        obj.mode = 'mode2dRadio';
                    case 'mode3dRadio';        obj.view.handles.mode3dRadio.Value = true;        obj.mode = 'mode3dRadio';
                    case 'mode3dGridRadio';    obj.view.handles.mode3dGridRadio.Value = true;    obj.mode = 'mode3dGridRadio';
                end
            end

            if ~isfield(obj.graphcut(1), 'version') || obj.graphcut(1).version < obj.graphcutVersion
                utils.dlgs.showErrorDialog(obj.view.gui, ...
                    sprintf('Incompatible graphcut structure!\nMost likely from an older MIB version (2.12 or older).'), ...
                    'Wrong Graphcut');
                return;
            end

            obj.view.handles.binSubareaEdit.Value = sprintf('%d;%d', obj.graphcut(1).binVal(1), obj.graphcut(1).binVal(2));
            obj.view.handles.imageColChPopup.Value = obj.view.handles.imageColChPopup.Items{obj.graphcut(1).colCh};

            if isfield(obj.graphcut(1), 'scaleFactor')
                obj.view.handles.edgeFactorEdit.Value = obj.graphcut(1).scaleFactor;
            end
            if isfield(obj.view.handles, 'weightByContactCheck')
                % a graph saved before the checkbox existed was not weighted by contact size
                obj.view.handles.weightByContactCheck.Value = isfield(obj.graphcut(1), 'weightByContact') && ...
                    ~isempty(obj.graphcut(1).weightByContact) && obj.graphcut(1).weightByContact;
            end

            if strcmp(obj.graphcut(1).superPixType, 'SLIC')
                obj.view.handles.superpixTypePopup.Value = 'SLIC';
                obj.slicSize = obj.graphcut(1).spSize;
            else
                obj.view.handles.superpixTypePopup.Value = 'Watershed';
                obj.watershedSize = obj.graphcut(1).spSize;
            end

            obj.view.handles.superpixelEdit.Value         = obj.graphcut(1).spSize;
            obj.view.handles.superpixelsCompactEdit.Value = obj.graphcut(1).spCompact;

            if ~isfield(obj.graphcut(1), 'blackOnWhite'); obj.graphcut(1).blackOnWhite = 1; end
            obj.view.handles.signalPopup.Value = obj.view.handles.signalPopup.Items{obj.graphcut(1).blackOnWhite};

            if ~isfield(obj.graphcut(1), 'Graph')
                obj.recalcGraph_Callback(1);
            end

            if obj.view.handles.pixelIdxListCheck.Value && ~isfield(obj.graphcut, 'PixelIdxList')
                obj.pixelIdxListCheck_Callback();
            end
            if isfield(obj.graphcut, 'PixelIdxList')
                obj.view.handles.pixelIdxListCheck.Value = true;
            end
            if isfield(obj.graphcut, 'tilesX')
                obj.view.handles.chopXedit.Value = obj.graphcut(1).tilesX;
                obj.view.handles.chopYedit.Value = obj.graphcut(1).tilesY;
                obj.view.handles.chopZedit.Value = obj.graphcut(1).tilesZ;
            else
                obj.view.handles.chopXedit.Value = 1;
                obj.view.handles.chopYedit.Value = 1;
                obj.view.handles.chopZedit.Value = 1;
            end

            obj.view.handles.superpixelsBtn.BackgroundColor = utils.themeColors(obj.view.gui).dialogAction;
            obj.view.handles.superpixelsCountText.Text = sprintf('Superpixels count: %d', sum([obj.graphcut.noPix]));
            obj.superpixTypePopup_Callback('keep');
        end

        function superpixelsPreviewBtn_Callback(obj)
        % SUPERPIXELSPREVIEWBTN_CALLBACK - Show supervoxel boundaries in the selection layer.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.superpixelsPreviewBtn_Callback: triggered\n');
            end
            if isempty(obj.graphcut(1).noPix); return; end
            id = obj.mibModel.getActiveId();

            progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Please wait...', 'Title', 'Generating superpixels');

            if strcmp(obj.mode, 'mode3dGridRadio')
                [winWidth, winHeight] = obj.mibModel.getAxesLimits();
                centX = mean(winWidth);
                centY = mean(winHeight);
                centZ = obj.mibModel.I{id}.slices{3}(1);
                bbX = mean(vertcat(obj.graphcut(1).grid.bb.x), 2);
                bbY = mean(vertcat(obj.graphcut(1).grid.bb.y), 2);
                bbZ = mean(vertcat(obj.graphcut(1).grid.bb.z), 2);
                distances = sqrt((bbX-centX).^2 + (bbY-centY).^2 + (bbZ-centZ).^2);
                [~, graphId] = min(distances);
                width  = obj.graphcut(1).grid.bb(graphId).width;
                height = obj.graphcut(1).grid.bb(graphId).height;
                depth  = obj.graphcut(1).grid.bb(graphId).depth; %#ok<NASGU>
                getDataOptions.x = obj.graphcut(1).grid.bb(graphId).x;
                getDataOptions.y = obj.graphcut(1).grid.bb(graphId).y;
                getDataOptions.z = obj.graphcut(1).grid.bb(graphId).z;
            else
                width  = str2num(obj.view.handles.xSubareaEdit.Value); %#ok<ST2NM>
                height = str2num(obj.view.handles.ySubareaEdit.Value); %#ok<ST2NM>
                depth  = str2num(obj.view.handles.zSubareaEdit.Value); %#ok<ST2NM>
                getDataOptions.x = [min(width) max(width)];
                getDataOptions.y = [min(height) max(height)];
                getDataOptions.z = [min(depth) max(depth)];
                graphId = 1;
            end
            progressBar.Value = 0.05;

            binVal = str2num(obj.view.handles.binSubareaEdit.Value); %#ok<ST2NM>

            switch obj.mode
                case 'mode2dCurrentRadio'
                    if size(obj.graphcut(1).slic, 3) > 1
                        currSlic = obj.graphcut(graphId).slic(:,:,obj.mibModel.I{id}.slices{3}(1));
                    else
                        currSlic = obj.graphcut(graphId).slic;
                    end
                    progressBar.Value = 0.5;
                    if binVal(1) ~= 1
                        L2 = imresize(currSlic, [max(height)-min(height)+1, max(width)-min(width)+1], 'nearest');
                        L2 = imdilate(L2, ones([3,3])) > L2;
                    else
                        L2 = imdilate(currSlic, ones([3,3])) > currSlic;
                    end
                    progressBar.Value = 0.9;
                    obj.mibModel.setData2D(L2, 'selection', [], [], [], getDataOptions);

                case 'mode2dRadio'
                    if binVal(1) ~= 1
                        resizeOptions.height = max(height)-min(height)+1;
                        resizeOptions.width  = max(width)-min(width)+1;
                        resizeOptions.depth  = max(depth)-min(depth)+1;
                        resizeOptions.method = 'nearest';
                        L2 = utils.resizeImage3d(obj.graphcut(graphId).slic, [], resizeOptions);
                    else
                        L2 = obj.graphcut(graphId).slic;
                    end
                    progressBar.Value = 0.5;
                    for i = 1:size(L2,3)
                        L2(:,:,i) = imdilate(L2(:,:,i), ones([3,3], class(L2))) > L2(:,:,i);
                    end
                    progressBar.Value = 0.9;
                    obj.mibModel.setData3D(uint8(L2), 'selection', [], 3, [], getDataOptions);

                case {'mode3dRadio', 'mode3dGridRadio'}
                    if binVal(1) ~= 1 || binVal(2) ~= 1
                        resizeOptions.height = max(height)-min(height)+1;
                        resizeOptions.width  = max(width)-min(width)+1;
                        resizeOptions.depth  = max(depth)-min(depth)+1;
                        resizeOptions.method = 'nearest';
                        L2 = utils.resizeImage3d(obj.graphcut(graphId).slic, [], resizeOptions);
                    else
                        L2 = obj.graphcut(graphId).slic;
                    end
                    progressBar.Value = 0.5;
                    L2 = imdilate(L2, ones([3,3,3])) > L2;
                    progressBar.Value = 0.9;
                    obj.mibModel.setData3D(L2, 'selection', [], 3, [], getDataOptions);
            end

            progressBar.Value = 1;
            notify(obj.mibModel, 'ShowImage');
            delete(progressBar);
        end

        function superpixTypePopup_Callback(obj, parameter)
        % SUPERPIXTYPE_CALLBACK - Update UI controls when the superpixel type changes.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.superpixTypePopup_Callback()
        %      obj.superpixTypePopup_Callback(parameter)
        %
        % Input Arguments:
        %   - **parameter** *(optional)* - [char] pass ``'keep'`` to suppress clearing
        %     the preprocessed data after UI update; default: ``'clear'``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.superpixTypePopup_Callback: triggered\n');
            end
            if nargin < 2; parameter = 'clear'; end

            obj.view.handles.chopXedit.Enable    = 'off';
            obj.view.handles.chopYedit.Enable    = 'off';
            obj.view.handles.chopZedit.Enable    = 'off';
            obj.view.handles.parforCheck.Enable  = 'off';
            obj.view.handles.segmentAllBtn.Enable = 'off';
            % the local window is cut from the graph of the 3D mode only
            obj.view.handles.localWindowCheck.Enable    = obj.view.handles.mode3dRadio.Value;
            obj.view.handles.localWindowSettings.Enable = obj.view.handles.mode3dRadio.Value;
            obj.updateLocalWindowOutline();

            if strcmp(obj.view.handles.superpixTypePopup.Value, 'SLIC')
                obj.view.handles.superpixelEdit.Value           = obj.slicSize;
                obj.view.handles.compactnessText.Enable         = 'on';
                obj.view.handles.superpixelsCompactEdit.Enable  = 'on';
                if obj.view.handles.mode3dRadio.Value
                    obj.view.handles.chopXedit.Enable = 'on';
                    obj.view.handles.chopYedit.Enable = 'on';
                    % 3D mode: SLIC and the graph run in blocks on the parallel pool
                    obj.view.handles.parforCheck.Enable = 'on';
                end
                obj.view.handles.superpixelSize.Text    = sprintf('Size of superpixels');
                obj.view.handles.superpixelSize.Tooltip = 'set approximate size of each superpixel (2D) or supervoxel (3D); smaller gives better segmentation but slower';
                obj.view.handles.superpixelEdit.Tooltip = 'set approximate size of each superpixel (2D) or supervoxel (3D); smaller gives better segmentation but slower';
            else
                obj.view.handles.superpixelEdit.Value           = obj.watershedSize;
                obj.view.handles.compactnessText.Enable         = 'off';
                obj.view.handles.superpixelsCompactEdit.Enable  = 'off';
                obj.view.handles.superpixelSize.Text    = sprintf('Reduce superpixels number');
                obj.view.handles.superpixelSize.Tooltip = 'reduce oversegmentation; higher number gives bigger superpixels';
                obj.view.handles.superpixelEdit.Tooltip = 'reduce oversegmentation; higher number gives bigger superpixels';
                % 3D mode: the watershed runs in blocks on the parallel pool
                if obj.view.handles.mode3dRadio.Value
                    obj.view.handles.parforCheck.Enable = 'on';
                end
            end

            if obj.view.handles.mode3dGridRadio.Value
                obj.view.handles.chopXedit.Enable    = 'on';
                obj.view.handles.chopYedit.Enable    = 'on';
                obj.view.handles.chopZedit.Enable    = 'on';
                obj.view.handles.parforCheck.Enable  = 'on';
                obj.view.handles.segmentAllBtn.Enable = 'on';
                obj.view.handles.parforCheck.Tooltip = 'Calculate the subvolumes of the grid at the same time on the parallel pool';
            else
                obj.view.handles.parforCheck.Tooltip = ['Calculate superpixels and graph in blocks on the parallel pool: ' ...
                    'several times faster, a few superpixels at the block borders differ'];
            end

            if ~strcmp(parameter, 'keep')
                obj.clearPreprocessBtn_Callback();
            end
        end

        function recalcGraph_Callback(obj, showWaitbar)
        % RECALCGRAPH_CALLBACK - Rebuild the sparse boundary graph from stored edges and scale factor.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.recalcGraph_Callback()
        %      obj.recalcGraph_Callback(showWaitbar)
        %
        % Input Arguments:
        %   - **showWaitbar** *(optional)* - [logical] show a progress dialog; default: ``0``
        %
        % Every graph is a symmetric ``[noPix x noPix]`` sparse matrix (``noPix`` of the
        % graph, or of the slice in 2D; larger only if an edge names a higher label), so
        % that it matches the data term ``T`` of ``doGraphcutSegmentation``, which has
        % ``noPix`` rows, also when the superpixel with the largest label has no edge. The
        % caller must therefore set ``noPix`` before calling this method. A graph that can
        % not be built is reported in the command window and keeps its previous value.
        %
        % Edge weight: ``w = exp(-E / (max(E) - min(E)) * scaleFactor)``, ``E`` being
        % ``EdgesValues{i}`` and ``scaleFactor`` the *Edge factor* field. When all values
        % of a graph are equal (``max(E) = min(E)``: a slice with one edge, or a flat
        % image) every edge gets ``w = 1``; the formula would give NaN or Inf. With *Weight by
        % contact size* ticked (``weightByContactCheck``, stored as ``.weightByContact``)
        % it is multiplied by ``EdgesArea{i} / mean(EdgesArea{i})``, per graph (per slice
        % in 2D, per block in the 3D grid): cutting a large contact then costs more than
        % cutting a touch of a few voxels, while the average edge keeps its weight. A graph
        % without ``EdgesArea`` (made before 2026-11-21) keeps the plain weights, and a
        % dialog asks to press *Calculate Superpixels*.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.recalcGraph_Callback: triggered\n');
            end
            if nargin < 2; showWaitbar = 0; end

            if ~isfield(obj.graphcut(1), 'EdgesValues')
                utils.dlgs.showErrorDialog(obj.view.gui, ...
                    sprintf('The edges are missing!\nPlease press the Superpixels/Graph button to calculate them.'), ...
                    'Missing edges');
                return;
            end

            if showWaitbar
                progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Calculating boundary weights...', 'Title', 'Recalculating graph', 'Indeterminate', true);
            end

            obj.localWindowCache = [];   % holds a part of the graph that is rebuilt here
            weightByContact = isfield(obj.view.handles, 'weightByContactCheck') && obj.view.handles.weightByContactCheck.Value;
            missingArea = false;
            for graphId = 1:numel(obj.graphcut)
                obj.graphcut(graphId).scaleFactor = obj.view.handles.edgeFactorEdit.Value;
                obj.graphcut(graphId).weightByContact = weightByContact;

                for i = 1:numel(obj.graphcut(graphId).EdgesValues)
                    edgeMax = max(obj.graphcut(graphId).EdgesValues{i});
                    edgeMin = min(obj.graphcut(graphId).EdgesValues{i});
                    edgeVar = edgeMax - edgeMin;
                    if isempty(edgeVar) || edgeVar == 0
                        % all edges equal (one edge, or a flat image): no boundary is stronger
                        % than another, every edge gets weight 1 instead of NaN from 0/0 or E/0
                        normE = zeros(size(obj.graphcut(graphId).EdgesValues{i}));
                    else
                        normE = obj.graphcut(graphId).EdgesValues{i} / edgeVar;
                    end
                    EdgesValues = exp(-normE * obj.graphcut(graphId).scaleFactor);
                    if weightByContact
                        % the cost of a cut grows with the contact it separates; divided by the
                        % mean contact, so that the average edge keeps its weight and the edge
                        % factor keeps its range
                        if isfield(obj.graphcut(graphId), 'EdgesArea') && numel(obj.graphcut(graphId).EdgesArea) >= i && ...
                                numel(obj.graphcut(graphId).EdgesArea{i}) == numel(EdgesValues)
                            contactSize = double(obj.graphcut(graphId).EdgesArea{i}(:));
                            EdgesValues = EdgesValues(:) .* (contactSize / mean(contactSize));
                        else
                            missingArea = true;
                        end
                    end

                    Edges2 = fliplr(obj.graphcut(graphId).Edges{i});
                    Edges  = double([obj.graphcut(graphId).Edges{i}; Edges2]);
                    % one node per superpixel, also when the largest has no edge, so that the
                    % matrix matches the data term T of noPix rows in doGraphcutSegmentation
                    numNodes = 0;
                    if ~isempty(obj.graphcut(graphId).noPix)
                        numNodes = obj.graphcut(graphId).noPix(min(i, numel(obj.graphcut(graphId).noPix)));
                    end
                    numNodes = max([double(numNodes); Edges(:)]);
                    try
                        obj.graphcut(graphId).Graph{i} = sparse(Edges(:,1), Edges(:,2), [EdgesValues(:); EdgesValues(:)], numNodes, numNodes);
                    catch err
                        fprintf('Graphcut: the graph %d of part %d could not be built: %s\n', i, graphId, err.message);
                    end
                end
            end
            if showWaitbar; delete(progressBar); end
            if missingArea
                utils.dlgs.showErrorDialog(obj.view.gui, ...
                    sprintf(['The graph has no contact sizes: it was calculated with an older version of MIB.\n' ...
                    'The edges are not weighted by contact size. Press Calculate Superpixels to calculate them.']), ...
                    'Contact sizes missing');
            end
        end

        function localWindowSettings_Callback(obj)
        % LOCALWINDOWSETTINGS_CALLBACK - Ask for the size of the local window of the 3D mode.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.localWindowSettings_Callback()
        %
        % Opens a dialog with the width, height and depth of the window, in pixels of
        % the dataset at full resolution (before binning), and stores them in
        % ``obj.localWindowSize`` as ``[width height depth]``. Each value is limited to
        % ``1`` .. the size of the dataset in that dimension; a stored size larger than
        % the current dataset is shown clipped to it. Cancel keeps the previous size.
        % The tooltip of the settings button shows the size.
        %
        % Changing the size does not touch the superpixels or the graph: the window is
        % cut from the graph of the 3D mode at every segmentation, when
        % ``localWindowCheck`` is ticked.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.localWindowSettings_Callback: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            [height, width, depth] = obj.mibModel.I{id}.getDatasetDimensions('selection', 3, []);
            datasetSize = [width height depth];
            windowSize = min(obj.mibModel.preferences.SegmTools.Graphcut.LocalWindowSize, datasetSize);

            prompts = {'Width (X), pixels:'; 'Height (Y), pixels:'; 'Depth (Z), slices:'};
            defAns = cell(3, 1);
            for dimension = 1:3
                defAns{dimension} = struct('Spinner', true, 'Value', windowSize(dimension), ...
                    'Limits', [1 datasetSize(dimension)], 'Step', 1, 'Round', true);
            end
            dlgOpt.LabelPosition = 'left';
            dlgOpt.Focus = 1;
            dlgOpt.HeaderLines = 2;
            answer = utils.dlgs.inputUniversalDlg(obj.view.gui, ...
                'Size of the local window, centred on the middle of the view and the current slice', ...
                prompts, defAns, 'Local window', dlgOpt);
            if isempty(answer); return; end

            obj.mibModel.preferences.SegmTools.Graphcut.LocalWindowSize = round([answer{:}]);
            obj.view.handles.localWindowSettings.Tooltip = ...
                sprintf('Size of the local window: %d x %d x %d pixels (width x height x depth)', ...
                obj.mibModel.preferences.SegmTools.Graphcut.LocalWindowSize);
            obj.updateLocalWindowOutline();
        end

        function window = getLocalWindow(obj)
        % GETLOCALWINDOW - Position of the local window of the 3D mode around the centre of the view.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      window = obj.getLocalWindow()
        %
        % Output Arguments:
        %   - **window** - ``[]`` when the view is not in the XY orientation, otherwise a
        %     struct with:
        %
        %     - ``.x``, ``.y``, ``.z`` - ``[first last]`` of the window in pixels of the
        %       dataset (full resolution), for ``getData3D``, ``setData3D`` and ``backup``
        %     - ``.columns``, ``.rows``, ``.slices`` - ``[first last]`` of the window in
        %       the supervoxel array ``obj.graphcut(1).slic`` (binned)
        %     - ``.gridSize`` - ``[height width depth]`` that ``slic`` must have for the
        %       current sub-area and binning
        %
        % The window has the size of ``preferences.SegmTools.Graphcut.LocalWindowSize``
        % (``[width height depth]``, full-resolution pixels) and is centred on the centre
        % of the view (``getAxesLimits``) and the current slice. It is placed inside the
        % sub-area of the graph (the X / Y / Z fields): near its edge the window is
        % shifted inwards so that it keeps its size, and it is clipped only when the
        % sub-area is smaller than the window. The centre of the view may lie outside
        % the sub-area; the window is then the part of the sub-area nearest to it.
        %
        % The window is placed on the binned grid of ``slic`` first and the
        % full-resolution range is derived from it, so that the two describe the same
        % region. The grid has ``ceil(size / bin)`` elements per dimension, as in
        % ``superpixelsBtn_Callback``; when the size is not a multiple of the bin, one
        % element covers ``size / ceil(size / bin)`` pixels, and the full-resolution
        % edges are rounded down from that, which can differ by one pixel from the
        % resizing of the whole volume.
        %
        % Needs no graph: it reads the sub-area and binning fields, so the outline can
        % be shown before the supervoxels are calculated.
            window = [];
            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};
            if dataset.orientation ~= 3; return; end

            areaX  = str2num(obj.view.handles.xSubareaEdit.Value); %#ok<ST2NM>
            areaY  = str2num(obj.view.handles.ySubareaEdit.Value); %#ok<ST2NM>
            areaZ  = str2num(obj.view.handles.zSubareaEdit.Value); %#ok<ST2NM>
            binVal = str2num(obj.view.handles.binSubareaEdit.Value); %#ok<ST2NM>
            areaFirst = [min(areaX) min(areaY) min(areaZ)];
            areaSize  = [max(areaX) max(areaY) max(areaZ)] - areaFirst + 1;
            gridSize  = ceil(areaSize ./ [binVal(1) binVal(1) binVal(2)]);   % [width height depth] of slic
            pixelsPerCell = areaSize ./ gridSize;    % full-resolution pixels per element of slic

            [axesX, axesY] = obj.mibModel.getAxesLimits();
            centre = [mean(axesX), mean(axesY), dataset.slices{3}(1)] - areaFirst + 1;    % in the sub-area
            windowCells = round(obj.mibModel.preferences.SegmTools.Graphcut.LocalWindowSize ./ pixelsPerCell);
            windowCells = min(gridSize, max(1, windowCells));
            firstCell = floor(centre ./ pixelsPerCell - windowCells / 2) + 1;
            firstCell = min(max(firstCell, 1), gridSize - windowCells + 1);    % shifted inside the sub-area
            lastCell  = firstCell + windowCells - 1;
            firstPixel = floor((firstCell - 1) .* pixelsPerCell) + areaFirst;
            lastPixel  = floor(lastCell .* pixelsPerCell) + areaFirst - 1;

            window.x = [firstPixel(1) lastPixel(1)];
            window.y = [firstPixel(2) lastPixel(2)];
            window.z = [firstPixel(3) lastPixel(3)];
            window.columns = [firstCell(1) lastCell(1)];
            window.rows    = [firstCell(2) lastCell(2)];
            window.slices  = [firstCell(3) lastCell(3)];
            window.gridSize = gridSize([2 1 3]);
        end

        function updateLocalWindowOutline(obj)
        % UPDATELOCALWINDOWOUTLINE - Draw, move or hide the outline of the local window in the image view.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.updateLocalWindowOutline()
        %
        % The outline is a dashed yellow line (tag ``hideDuringPan``) on the image
        % axes of the active panel, around the window of :func:`getLocalWindow`. It is
        % shown while the 3D mode is selected, ``localWindowCheck`` is ticked and the view
        % is in the XY orientation, and hidden otherwise. Called on ``ShowImage`` and
        % ``AxesLimitsChanged`` (the axes coordinates change with zoom and pan), on a mode
        % change, from the checkbox and after the size dialog. The line takes no mouse
        % clicks (``PickableParts = 'none'``), so the brush works through it, and
        % ``showImage`` does not delete it, because it removes only the overlays tagged
        % ``roi`` and ``measurements``. A pan changes the coordinate system of the axes
        % without an event: ``MibImageDocument.gui_WindowButtonDownFcn`` hides every
        % object tagged ``hideDuringPan`` when the pan starts, and the
        % ``AxesLimitsChanged`` notified after the pan shows it again at the new
        % position. Without ``obj.mibController`` nothing is drawn.
            if isempty(obj.mibController) || ~isvalid(obj.mibController); return; end
            window = [];
            if strcmp(obj.mode, 'mode3dRadio') && obj.view.handles.localWindowCheck.Value
                window = obj.getLocalWindow();
            end
            imViewAxes = [];
            selectedSet = obj.mibModel.Sets.selectedSet;
            if numel(obj.mibController.cImageDoc) >= selectedSet && ~isempty(obj.mibController.cImageDoc{selectedSet})
                imViewAxes = obj.mibController.cImageDoc{selectedSet}.handles.imViewAxes;
            end
            if isempty(window) || isempty(imViewAxes) || ~isgraphics(imViewAxes)
                if ~isempty(obj.localWindowOutline) && isvalid(obj.localWindowOutline)
                    obj.localWindowOutline.Visible = 'off';
                end
                return;
            end

            % the first and last pixel of the window; their outer edges are at first-1 and last
            [edgeX, edgeY] = obj.mibModel.convertDataToMouseCoordinates(window.x - [1 0], window.y - [1 0], 'shown');
            outlineX = edgeX([1 2 2 1 1]);
            outlineY = edgeY([1 1 2 2 1]);
            if isempty(obj.localWindowOutline) || ~isvalid(obj.localWindowOutline) || obj.localWindowOutline.Parent ~= imViewAxes
                if ~isempty(obj.localWindowOutline) && isvalid(obj.localWindowOutline); delete(obj.localWindowOutline); end
                obj.localWindowOutline = line(imViewAxes, outlineX, outlineY, 'Color', [1 1 0], 'LineStyle', '--', ...
                    'LineWidth', 1.5, 'HitTest', 'off', 'PickableParts', 'none', 'Tag', 'hideDuringPan');
            else
                obj.localWindowOutline.XData = outlineX;
                obj.localWindowOutline.YData = outlineY;
                obj.localWindowOutline.Visible = 'on';
            end
        end

        function weightByContactCheck_Callback(obj)
        % WEIGHTBYCONTACTCHECK_CALLBACK - Rebuild the graph after the *Weight by contact size* checkbox changed.
        %
        % The weights are made in ``recalcGraph_Callback``; without a calculated graph
        % there is nothing to rebuild, and the checkbox is used at the next calculation.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.weightByContactCheck_Callback: triggered\n');
            end
            if isempty(obj.graphcut(1).noPix) || ~isfield(obj.graphcut(1), 'EdgesValues'); return; end
            obj.recalcGraph_Callback(1);
        end

        function pixelIdxListCheck_Callback(obj)
        % PIXELIDXLISTCHECK_CALLBACK - Compute or remove ``PixelIdxList`` from the graphcut struct.
        %
        % When ticked, calls ``regionprops`` for each graphcut element and stores
        % ``PixelIdxList`` to accelerate incremental mask updates during segmentation.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.pixelIdxListCheck_Callback: triggered\n');
            end
            if isempty(obj.graphcut(1).noPix); return; end

            if ~obj.view.handles.pixelIdxListCheck.Value
                if isfield(obj.graphcut, 'PixelIdxList')
                    obj.graphcut = rmfield(obj.graphcut, 'PixelIdxList');
                end
                return;
            end

            progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Calculating PixelIdxList...', 'Title', 'PixelIdxList');
            if obj.view.handles.mode2dCurrentRadio.Value
                STATS = regionprops(obj.graphcut(1).slic, 'PixelIdxList');
                obj.graphcut(1).PixelIdxList = struct2cell(STATS);
            elseif obj.view.handles.mode2dRadio.Value
                depth = size(obj.graphcut(1).slic, 3);
                for sliceId = 1:depth
                    STATS = regionprops(obj.graphcut(1).slic(:,:,sliceId), 'PixelIdxList');
                    obj.graphcut(1).PixelIdxList{sliceId} = struct2cell(STATS);
                    progressBar.Value = sliceId/depth;
                end
            elseif obj.view.handles.mode3dRadio.Value
                STATS = regionprops(obj.graphcut(1).slic, 'PixelIdxList');
                progressBar.Value = 0.8;
                obj.graphcut(1).PixelIdxList = struct2cell(STATS);
            else
                for graphId = 1:numel(obj.graphcut)
                    STATS = regionprops(obj.graphcut(graphId).slic, 'PixelIdxList');
                    obj.graphcut(graphId).PixelIdxList = struct2cell(STATS);
                end
            end
            progressBar.Value = 1;
            delete(progressBar);
        end

        function segmentBtn_Callback(obj)
        % SEGMENTBTN_CALLBACK - Back up the mask, run one segmentation pass, and show the result.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.segmentBtn_Callback: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            tic
            window = [];
            if strcmp(obj.mode, 'mode3dRadio') && obj.view.handles.localWindowCheck.Value
                window = obj.getLocalWindow();
            end
            if ~isempty(window)
                % the local segmentation writes only the window: store only the window
                backupOptions.x = window.x;
                backupOptions.y = window.y;
                backupOptions.z = window.z;
                obj.mibModel.backup('mask', 1, backupOptions);
            elseif ~strcmp(obj.mode, 'mode2dCurrentRadio')
                obj.mibModel.backup('mask', 1);
            else
                obj.mibModel.backup('mask', 0);
            end

            if strcmp(obj.mode, 'mode3dGridRadio')
                obj.shownLabelObj = cell([numel(obj.graphcut(1).grid.bb) 1]);
                obj.seedObj       = cell([numel(obj.graphcut(1).grid.bb) 1]);
                obj.seedBg        = cell([numel(obj.graphcut(1).grid.bb) 1]);
            elseif strcmp(obj.mode, 'mode2dRadio')
                obj.shownLabelObj = cell([obj.graphcut(1).grid.bb(1).depth 1]);
                obj.seedObj       = cell(1);
                obj.seedBg        = cell(1);
            else
                obj.shownLabelObj = cell(1);
                obj.seedObj       = cell(1);
                obj.seedBg        = cell(1);
            end

            realtimeSwitchLocal = obj.realtimeSwitch;
            obj.realtimeSwitch  = 0;
            obj.doGraphcutSegmentation();
            obj.realtimeSwitch = realtimeSwitchLocal;

            obj.mibModel.I{id}.maskExist = 1;
            obj.mibModel.showMask = true;
            notify(obj.mibModel, 'ShowImage');
            obj.timerElapsed = toc;
            fprintf('Elapsed time: %f seconds\n', obj.timerElapsed);
        end

        function segmentAllBtn_Callback(obj)
        % SEGMENTALLBTN_CALLBACK - Segment every grid tile sequentially and show the result.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.Graphcut.segmentAllBtn_Callback: triggered\n');
            end
            id = obj.mibModel.getActiveId();
            dataset = obj.mibModel.I{id};
            tic
            progressBar = uiprogressdlg(obj.view.gui, 'Value', 0, 'Message', 'Segmenting dataset...', 'Title', 'Segmenting');

            if ~strcmp(obj.mode, 'mode2dCurrentRadio')
                obj.mibModel.backup('mask', 1);
            else
                obj.mibModel.backup('mask', 0);
            end

            obj.shownLabelObj = cell([numel(obj.graphcut(1).grid.bb) 1]);
            obj.seedObj       = cell([numel(obj.graphcut(1).grid.bb) 1]);
            obj.seedBg        = cell([numel(obj.graphcut(1).grid.bb) 1]);

            realtimeSwitchLocal = obj.realtimeSwitch;
            obj.realtimeSwitch  = 0;
            for areaId = 1:numel(obj.shownLabelObj)
                posX = round(mean(obj.graphcut(1).grid.bb(areaId).x));
                posY = round(mean(obj.graphcut(1).grid.bb(areaId).y));
                posZ = round(mean(obj.graphcut(1).grid.bb(areaId).z));
                dataset.moveView(posX, posY, 3);
                dataset.slices{3} = [posZ, posZ];
                notify(obj.mibModel, 'SliceChanged');
                drawnow;
                obj.doGraphcutSegmentation();
                progressBar.Value = areaId/numel(obj.shownLabelObj);
            end
            obj.realtimeSwitch = realtimeSwitchLocal;

            dataset.maskExist = 1;
            obj.mibModel.showMask = true;
            notify(obj.mibModel, 'ShowImage');
            obj.timerElapsed = toc;
            fprintf('Elapsed time: %f seconds\n', obj.timerElapsed);
            progressBar.Value = 1;
            delete(progressBar);
        end

    end
end
