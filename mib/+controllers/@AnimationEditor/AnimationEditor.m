classdef AnimationEditor < handle
    % ANIMATIONEDITOR - Timeline editor for animations of the 3D viewer (``controllers.VolRenApp``).
    %
    % Opened from *3D Controls -> Tools -> Animation editor*. Edits the
    % ``core.AnimationTimeline`` of the viewer (``VolRenApp.animation``), so the
    % animation survives closing the editor. The window (``views.AnimationEditorGUI``)
    % has a toolbar with the transport buttons and *Record*, the timeline panel, in
    % which this controller draws a time ruler, the camera track (row 1) and one row
    % per property track, and an inspector (tab group) for the selected item.
    %
    % - The timeline is in **seconds**: frame ``f`` is shown at ``(f - 1) / fps``. The
    %   ruler is labelled in ``m:ss.s`` and every time field of the window is in seconds,
    %   snapped to the nearest frame; changing the frames per second keeps every key at
    %   its time (``AnimationTimeline.changeFps``). *Start* / *End* limit the part that
    %   is played and recorded (``AnimationTimeline.renderRange``), shown as a bar on
    %   the ruler.
    % - **Camera keys** are taken from the current view of the viewer at the playhead
    %   (*Add camera key*); **rotation blocks** are inserted at the playhead
    %   (*Add rotation*, angle, direction, axis and duration asked in a dialog), the
    %   following items move right by the block duration.
    % - **Property tracks** are created by *Record*: while it is on, every animatable
    %   property changed in *3D Controls* (``VolRenApp.AnimationPropertyChanged``) gets a
    %   key at the playhead. A new track starting after frame 1 also gets a key at
    %   frame 1 with the value the property had before, so the change happens at the
    %   playhead instead of from the first frame.
    % - Moving the playhead (click on the tracks or the ruler, toolbar, arrow keys)
    %   applies the frame to the viewer (``VolRenApp.animationApplyFrame``). Outside the
    %   camera path (before its first item, after its last) the camera is left as it
    %   is, so a click there does not move the view the user is setting up. *Play*
    %   plays the frames at ``timeline.fps``; there the camera holds the first/last key.
    % - Keys and rotation blocks are dragged with the mouse, the right end of a block
    %   changes its duration; dragging on empty space or on the ruler scrubs. A right
    %   click opens a context menu for the item under the pointer.
    % - The mouse wheel over the timeline zooms, keeping the playhead in view (centred at
    %   the deepest zoom), Shift+wheel pans, Ctrl+wheel (or the wheel over the track
    %   names) scrolls the rows; *Fit* shows the whole animation.
    % - Every edit pushes a copy of the timeline onto the undo stack (:attr:`maxUndo`
    %   steps). Repeated recording of one property at one frame (a dragged slider) is
    %   one undo step.
    % - The animation is saved as JSON (``core.AnimationTimeline.saveJson``); *Load*
    %   also imports the ``.animation`` files of the old Animation tab.
    %
    % Keyboard (while the focus is not in an input field): Left / Right - one frame,
    % Shift+Left / Shift+Right - previous / next key, Home / End - first frame / last key,
    % Space - play / stop, A - keyframe at the playhead (in the row of the selection:
    % the selected property, otherwise the camera), Delete - remove the selected
    % item, Ctrl+Z / Ctrl+Y - undo / redo, Ctrl+S - save (asks for a file name only
    % the first time), Ctrl+Shift+S - save as, + / - zoom in / out around the playhead,
    % Page Up / Page Down - scroll the rows.
    %
    % Syntax:
    %   .. code-block:: matlab
    %
    %      utils.startController(volRenApp, 'controllers.AnimationEditor', volRenApp);
    %
    % See also: core.AnimationTimeline, controllers.VolRenApp.animationApplyFrame

    % Updates
    %

    properties
        mibModel
        % handle to MibModel
        view
        % handle to the view, ``views.AnimationEditorGUI``
        listener
        % cell array of listener handles
        volRen
        % ``controllers.VolRenApp`` that owns the animation and the viewer
        playhead = 1
        % current frame of the editor
        selection
        % selected item, struct:
        %
        % - ``.kind`` - ``''`` (nothing), ``'cameraKey'``, ``'rotation'``, ``'segment'``
        %   (segment after camera item ``.index``), ``'propertyKey'``, ``'propertySegment'``
        %   (segment after key ``.keyIndex`` of the property), ``'track'``
        % - ``.index`` - index of the camera item in ``timeline.cameraItems``
        % - ``.trackId`` - id of the property track
        % - ``.keyIndex`` - index of the key in the property track
        undoStack = {}
        % cell array of ``core.AnimationTimeline`` copies, the last one is the state before the last edit
        redoStack = {}
        % cell array of ``core.AnimationTimeline`` states undone by :meth:`undo`
        filename = ''
        % JSON file the animation was loaded from or saved to; empty for a new animation
        playing = false
        % ``true`` while :meth:`play` runs; cleared to stop the playback
        propertyList
        % cached ``VolRenApp.animationPropertyList``; refreshed by :meth:`updateWidgets` and on Record
        recordBaseline
        % ``dictionary`` (property id -> ``{value}``) of the property values before the
        % change being recorded; gives the frame-1 key of a new track
        lastRecordedKey = ''
        % ``'id@frame'`` of the last recorded key; recording it again replaces the key
        % without a new undo step
        rotationSettings = struct('angle', 360, 'direction', 'clockwise', 'axis', 'cameraUp', 'duration', 3)
        % last settings of the *Add rotation* dialog: angle in degrees (positive), direction
        % in which the dataset turns, axis, duration in seconds
        visibleFrames = []
        % ``[first last]`` frame range shown on the timeline (axes ``XLim``); empty = the whole animation
        timelineAxes
        % axes with the tracks
        rulerAxes
        % axes with the time ruler, above :attr:`timelineAxes`; shares its frame range
        headerAxes
        % axes with the track names, left of :attr:`timelineAxes`
        playheadLine
        % ``ConstantLine`` of the playhead in :attr:`timelineAxes`
        rulerPlayheadLine
        % ``ConstantLine`` of the playhead in :attr:`rulerAxes`
        rowOffset = 0
        % number of track rows scrolled out of view at the top (vertical scroll)
        dragState = []
        % empty, or a struct of the mouse drag in progress, set by :meth:`timelineButtonDown`
        % and :meth:`rulerButtonDown`: ``.kind`` (``'scrub'``, ``'moveItem'``,
        % ``'resizeBlock'``, ``'moveKey'``), ``.axes`` (axes whose ``CurrentPoint`` is
        % followed); for items also ``.startFrame`` (pointer frame at the press),
        % ``.itemIndex`` (camera item moved or resized; the rotation before a dragged
        % block-end key), ``.itemFrame``, ``.itemDuration``, ``.snapshot`` (timeline copy
        % for undo) and ``.moved``
        isScrubApplying = false
        % ``true`` while a frame is applied during scrubbing; further pointer moves skip applying
        timelineMenu
        % struct of the context menu of the timeline: ``.menu`` (``uicontextmenu``) and its items
        menuFrame = 1
        % frame under the pointer when the context menu was opened
        menuEasingParameter = 'easingOut'
        % parameter the *Easing* submenu of the context menu sets (:meth:`setSelectedParameter`):
        % ``'easingOut'`` (a segment, or the segment after a keyframe) or ``'easing'``
        % (inside a rotation)
    end

    properties (Dependent)
        timeline
        % ``core.AnimationTimeline`` being edited; stored in ``volRen.animation``
    end

    properties (Constant)
        maxUndo = 50
        % number of undo steps
        headerWidth = 170
        % width of the track names column in pixels
        rulerHeight = 26
        % height of the time ruler above the tracks in pixels
        rowHeight = 24
        % height of one track row in pixels
        minVisibleFrames = 4
        % the smallest frame range zooming in can show; there the playhead is centred
    end

    events
        CloseEvent
        % fired when the window is closed
    end

    methods (Static)
        function ViewListner_Callback2(obj, ~, evnt)
            % VIEWLISTNER_CALLBACK2 - Listener of the VolRenApp events.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      controllers.AnimationEditor.ViewListner_Callback2(obj, src, evnt)
            %
            % Input Arguments:
            %   - **obj** - handle to AnimationEditor
            %   - **evnt** - event data; ``AnimationPropertyChanged`` carries the property id
            %     in ``evnt.Parameters``
            if ~isvalid(obj) || isempty(obj.view) || ~isvalid(obj.view.gui)
                for listenerId = 1:numel(obj.listener); delete(obj.listener{listenerId}); end
                return;
            end
            switch evnt.EventName
                case 'AnimationPropertyChanged'
                    obj.recordProperty(evnt.Parameters);
            end
        end

        function selection = emptySelection()
            % EMPTYSELECTION - Selection with nothing selected.
            selection = struct('kind', '', 'index', [], 'trackId', '', 'keyIndex', []);
        end

        function timeText = formatTime(seconds, decimals)
            % FORMATTIME - Time as ``m:ss`` with the given number of decimals of the seconds.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      timeText = controllers.AnimationEditor.formatTime(seconds, decimals)
            %
            % Input Arguments:
            %   - **seconds** - [numeric] time, ``>= 0``
            %   - **decimals** *(optional)* - [numeric] decimals of the seconds (default: ``2``)
            %
            % Output Arguments:
            %   - **timeText** - [char] e.g. ``'0:02.50'``, ``'1:05'``
            if nargin < 2; decimals = 2; end
            seconds = round(seconds * 10^decimals) / 10^decimals;   % 59.996 s -> 1:00.00, not 0:60.00
            minutes = floor(seconds / 60);
            fieldWidth = 2 + (decimals > 0) + decimals;
            timeText = sprintf('%d:%0*.*f', minutes, fieldWidth, decimals, seconds - 60 * minutes);
        end
    end

    methods
        % declaration of methods in external files
        redrawTimeline(obj)                 % draw the tracks, the selection and the playhead
        drawRuler(obj)                      % draw the time ruler and the time grid for the shown frame range
        [hit, isBlockEnd, frame, rowId] = hitTestTimeline(obj, isHeader)    % item under the mouse pointer
        timelineButtonDown(obj, isHeader)   % select an item, start a drag or move the playhead
        timelinePointerMoved(obj)           % drag in progress, or the pointer shape over items
        timelineButtonUp(obj)               % finish a drag as one undo step
        createTimelineMenu(obj)             % create the context menu of the timeline
        timelineMenuOpening(obj, event)     % show the context menu items that fit the item under the pointer
        updateInspector(obj)                % show the selected item in the inspector tabs

        function obj = AnimationEditor(mibModel, volRen)
            % ANIMATIONEDITOR - Open the animation editor of a 3D viewer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = controllers.AnimationEditor(mibModel, volRen)
            %
            % Input Arguments:
            %   - **mibModel** - handle to MibModel
            %   - **volRen** - handle to the ``controllers.VolRenApp`` whose animation is edited

            obj.mibModel = mibModel;
            obj.volRen = volRen;
            obj.selection = obj.emptySelection();
            obj.recordBaseline = dictionary(string.empty, {});
            obj.listener = {};

            obj.view = core.ChildView(obj, 'views.AnimationEditorGUI');
            utils.applyThemeColors(obj.view.gui);
            obj.view.gui.ThemeChangedFcn = @(~, ~) obj.redrawTimeline();
            Font = obj.mibModel.preferences.System.Font;
            if obj.view.handles.fpsEdit.FontSize ~= Font.FontSize ...
                    || ~strcmp(obj.view.handles.fpsEdit.FontName, Font.FontName)
                utils.fontSizeUpdate(obj.view.gui, Font);
            end
            obj.addCallbacks();
            obj.createTimelineAxes();
            % open the window on the right hand side of the 3D Controls window
            obj.view.gui = utils.moveWindowOutside(obj.view.gui, volRen.view.gui, 'right');

            obj.updateWidgets();
            
            obj.listener{1} = addlistener(obj.volRen, 'AnimationPropertyChanged', ...
                @(src, evnt) controllers.AnimationEditor.ViewListner_Callback2(obj, src, evnt));
            
            obj.view.gui.Visible = 'on';
        end

        function value = get.timeline(obj)
            value = obj.volRen.animation;
        end

        function set.timeline(obj, value)
            obj.volRen.animation = value;
        end

        function closeWindow(obj)
            % CLOSEWINDOW - Stop the playback and close the window; the animation stays in VolRenApp.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.closeWindow()
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.closeWindow: triggered\n');
            end
            obj.playing = false;
            for listenerId = 1:numel(obj.listener); delete(obj.listener{listenerId}); end
            obj.listener = {};
            if ~isempty(obj.view) && isvalid(obj.view.gui)
                delete(obj.view.gui);
            end
            notify(obj, 'CloseEvent');
        end

        function addCallbacks(obj)
            % ADDCALLBACKS - Assign the callbacks and the fixed settings of the widgets.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.addCallbacks()
            handles = obj.view.handles;
            obj.view.gui.CloseRequestFcn = @(~, ~) obj.closeWindow();
            obj.view.gui.WindowKeyPressFcn = @(~, event) obj.keyPress(event);
            obj.view.gui.WindowScrollWheelFcn = @(~, event) obj.scrollWheel(event);
            % the motion callback also makes the axes update CurrentPoint while the mouse
            % moves, which the scroll wheel and the context menu need
            obj.view.gui.WindowButtonMotionFcn = @(~, ~) obj.timelinePointerMoved();
            obj.view.gui.WindowButtonUpFcn = @(~, ~) obj.timelineButtonUp();

            % file and edit buttons
            handles.newButton.ButtonPushedFcn = @(~, ~) obj.newAnimation();
            handles.loadButton.ButtonPushedFcn = @(~, ~) obj.loadAnimation();
            handles.saveButton.ButtonPushedFcn = @(~, ~) obj.saveAnimation(false);
            handles.makemovieButton.ButtonPushedFcn = @(~, ~) obj.makeMovie();
            handles.closeButton.ButtonPushedFcn = @(~, ~) obj.closeWindow();
            handles.undoButton.ButtonPushedFcn = @(~, ~) obj.undo();
            handles.redoButton.ButtonPushedFcn = @(~, ~) obj.redo();
            handles.clearCameraButton.ButtonPushedFcn = @(~, ~) obj.clearTimeline(true, false);

            % transport buttons; prevKeyButton / nextKeyButton are the one-frame buttons and
            % prevFrameButton / nextFrameButton the keyframe buttons, as their icons show
            handles.firstFrameButton.ButtonPushedFcn = @(~, ~) obj.goToFrame(1);
            handles.prevKeyButton.ButtonPushedFcn = @(~, ~) obj.stepFrame(-1);
            handles.prevFrameButton.ButtonPushedFcn = @(~, ~) obj.goToKey(-1);
            handles.playButton.ButtonPushedFcn = @(~, ~) obj.togglePlay();
            handles.nextFrameButton.ButtonPushedFcn = @(~, ~) obj.goToKey(1);
            handles.nextKeyButton.ButtonPushedFcn = @(~, ~) obj.stepFrame(1);
            handles.lastFrameButton.ButtonPushedFcn = @(~, ~) obj.goToLastKey();
            handles.recordButton.ValueChangedFcn = @(src, ~) obj.setRecord(src.Value);

            % timeline settings and editing buttons; all times are in seconds and are
            % snapped to the nearest frame, the field then shows the time of that frame
            timeFields = {'playheadTimeEdit', 'durationEdit', 'startTimeEdit', 'endTimeEdit', 'keyTimeEdit', ...
                'rotationStartEdit', 'rotationDurationEdit', 'propertyKeyTimeEdit'};
            for fieldId = 1:numel(timeFields)
                handles.(timeFields{fieldId}).Limits = [0 Inf];
                handles.(timeFields{fieldId}).RoundFractionalValues = 'off';
                handles.(timeFields{fieldId}).ValueDisplayFormat = '%.2f';
            end
            handles.playheadEdit.Limits = [1 Inf];      % the playhead as a frame number
            handles.playheadEdit.RoundFractionalValues = 'on';
            handles.playheadEdit.ValueDisplayFormat = '%d';
            handles.fpsEdit.Limits = [1 240];
            handles.playheadEdit.ValueChangedFcn = @(src, ~) obj.goToFrame(src.Value);
            handles.playheadTimeEdit.ValueChangedFcn = @(src, ~) obj.goToFrame(obj.timeline.timeToFrame(src.Value));
            handles.durationEdit.ValueChangedFcn = @(src, ~) obj.setNoFrames(max(1, round(src.Value * obj.timeline.fps)));
            handles.startTimeEdit.ValueChangedFcn = @(~, ~) obj.setRenderRange();
            handles.endTimeEdit.ValueChangedFcn = @(~, ~) obj.setRenderRange();
            handles.fpsEdit.ValueChangedFcn = @(src, ~) obj.setFps(src.Value);
            handles.addCameraKeyButton.ButtonPushedFcn = @(~, ~) obj.addCameraKey();
            handles.addRotationButton.ButtonPushedFcn = @(~, ~) obj.addRotation();
            handles.zoomFitButton.ButtonPushedFcn = @(~, ~) obj.zoomFit();
            handles.Help.ButtonPushedFcn = @(~, ~) obj.showHelp();

            % inspector: camera key
            handles.keyTimeEdit.ValueChangedFcn = @(src, ~) obj.moveSelected(obj.timeline.timeToFrame(src.Value));
            handles.jumpToKeyButton.ButtonPushedFcn = @(~, ~) obj.jumpToSelected();
            handles.updateKeyButton.ButtonPushedFcn = @(~, ~) obj.updateSelectedKey();
            % inspector: segment
            % (the interpolation items depend on the selection, see updateInspector)
            handles.segmentEasingDropDown.Items = core.AnimationTimeline.easingLabels;
            handles.segmentEasingDropDown.ItemsData = core.AnimationTimeline.easingModes;
            handles.segmentInterpolationDropDown.ValueChangedFcn = @(src, ~) obj.setSelectedParameter('interpolationOut', src.Value);
            handles.segmentEasingDropDown.ValueChangedFcn = @(src, ~) obj.setSelectedParameter('easingOut', src.Value);
            % inspector: rotation block
            handles.rotationAxisDropDown.Items = {'Camera up', 'X', 'Y', 'Z'};
            handles.rotationAxisDropDown.ItemsData = core.AnimationTimeline.rotationAxes;
            handles.rotationEasingDropDown.Items = core.AnimationTimeline.easingLabels;
            handles.rotationEasingDropDown.ItemsData = core.AnimationTimeline.easingModes;
            handles.rotationStartEdit.ValueChangedFcn = @(src, ~) obj.moveSelected(obj.timeline.timeToFrame(src.Value));
            handles.rotationDurationEdit.ValueChangedFcn = @(src, ~) obj.resizeSelected(max(1, round(src.Value * obj.timeline.fps)));
            handles.rotationAxisDropDown.ValueChangedFcn = @(src, ~) obj.setSelectedParameter('axis', src.Value);
            handles.rotationAngleEdit.ValueChangedFcn = @(src, ~) obj.setSelectedParameter('angle', src.Value);
            handles.rotationEasingDropDown.ValueChangedFcn = @(src, ~) obj.setSelectedParameter('easing', src.Value);
            % inspector: property key (its interpolation is on the Segment tab)
            handles.propertyKeyTimeEdit.ValueChangedFcn = @(src, ~) obj.moveSelected(obj.timeline.timeToFrame(src.Value));
            handles.propertyValueEdit.ValueChangedFcn = @(src, ~) obj.setSelectedKeyValue(src.Value);
            handles.propertyValueDropDown.ValueChangedFcn = @(src, ~) obj.setSelectedKeyValue(src.Value);
            handles.propertyValueCheck.ValueChangedFcn = @(src, ~) obj.setSelectedKeyValue(src.Value);
            handles.propertyValueColorButton.ButtonPushedFcn = @(~, ~) obj.pickSelectedKeyColor();
            handles.propertyFromViewerButton.ButtonPushedFcn = @(~, ~) obj.setSelectedKeyValue([], true);
            % inspector: track
            handles.propertyEnabledCheck.ValueChangedFcn = @(src, ~) obj.setSelectedTrackEnabled(src.Value);
            handles.deletePropertyButton.ButtonPushedFcn = @(~, ~) obj.deleteSelectedTrack();
        end

        function createTimelineAxes(obj)
            % CREATETIMELINEAXES - Create the header, ruler and timeline axes in the timeline panel.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.createTimelineAxes()
            %
            % The axes are positioned in pixels by :meth:`layoutTimelineAxes` (panel
            % ``SizeChangedFcn``), so that the rows of the header and the tracks stay
            % aligned, the ruler keeps :attr:`rulerHeight` and the rows :attr:`rowHeight`
            % when the window is resized. The ruler is an axes of its own, so a click on
            % it (also on its labels) reaches :meth:`rulerButtonDown`. Clicks are handled
            % by the axes (``ButtonDownFcn``); everything drawn in them has ``HitTest`` off.
            panel = obj.view.handles.timelinePanel;
            panel.AutoResizeChildren = 'off';
            obj.headerAxes = axes(panel, 'Units', 'pixels');
            obj.rulerAxes = axes(panel, 'Units', 'pixels');
            obj.timelineAxes = axes(panel, 'Units', 'pixels');
            for axesHandle = [obj.headerAxes, obj.rulerAxes, obj.timelineAxes]
                disableDefaultInteractivity(axesHandle);
                axesHandle.Toolbar.Visible = 'off';
                axesHandle.XTick = [];
                axesHandle.YTick = [];
                axesHandle.Box = 'on';
                axesHandle.PickableParts = 'all';
                axesHandle.HitTest = 'on';
                hold(axesHandle, 'on');
            end
            obj.headerAxes.YDir = 'reverse';
            obj.timelineAxes.YDir = 'reverse';
            obj.headerAxes.XLim = [0 1];
            obj.rulerAxes.YLim = [0 1];
            obj.headerAxes.ButtonDownFcn = @(~, ~) obj.timelineButtonDown(true);
            obj.timelineAxes.ButtonDownFcn = @(~, ~) obj.timelineButtonDown(false);
            obj.rulerAxes.ButtonDownFcn = @(~, ~) obj.rulerButtonDown();
            panel.SizeChangedFcn = @(~, ~) obj.layoutTimelineAxes();
            obj.createTimelineMenu();
            obj.layoutTimelineAxes();
        end

        function layoutTimelineAxes(obj)
            % LAYOUTTIMELINEAXES - Fit the header, ruler and timeline axes into the timeline panel.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.layoutTimelineAxes()
            if isempty(obj.timelineAxes) || ~isvalid(obj.timelineAxes); return; end
            panel = obj.view.handles.timelinePanel;
            panelSize = panel.InnerPosition(3:4);
            height = max(panelSize(2) - obj.rulerHeight - 4, 10);
            width = max(panelSize(1) - obj.headerWidth - 8, 10);
            obj.headerAxes.InnerPosition = [2, 2, obj.headerWidth - 2, height];
            obj.timelineAxes.InnerPosition = [obj.headerWidth + 2, 2, width, height];
            obj.rulerAxes.InnerPosition = [obj.headerWidth + 2, height + 2, width, obj.rulerHeight];
            obj.updateAxesLimits();
        end

        function updateAxesLimits(obj)
            % UPDATEAXESLIMITS - Set the frames and rows shown in the timeline and redraw the ruler.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateAxesLimits()
            %
            % :attr:`visibleFrames` is clamped to the animation (``0.5 .. noFrames + 0.5``);
            % a range covering it all is stored as empty (= fit). Rows keep :attr:`rowHeight`
            % pixels; when there are more rows than fit, :attr:`rowOffset` rows are scrolled
            % out at the top (clamped so that the last row stays at the bottom) and a grey
            % bar at the right of the track names shows the part of the rows in view.
            if isempty(obj.timelineAxes) || ~isvalid(obj.timelineAxes); return; end
            fullRange = [0.5, obj.timeline.noFrames + 0.5];
            if ~isempty(obj.visibleFrames)
                span = diff(obj.visibleFrames);
                if span >= diff(fullRange)
                    obj.visibleFrames = [];
                else
                    firstFrame = min(max(obj.visibleFrames(1), fullRange(1)), fullRange(2) - span);
                    obj.visibleFrames = [firstFrame, firstFrame + span];
                end
            end
            if isempty(obj.visibleFrames)
                xLimits = fullRange;
            else
                xLimits = obj.visibleFrames;
            end
            obj.timelineAxes.XLim = xLimits;
            obj.rulerAxes.XLim = xLimits;
            noRows = 1 + numel(obj.timeline.tracks);
            fittingRows = max(1, obj.timelineAxes.InnerPosition(4) / obj.rowHeight);
            obj.rowOffset = min(max(obj.rowOffset, 0), max(0, noRows - fittingRows));
            yLimits = [0.5, fittingRows + 0.5] + obj.rowOffset;
            obj.timelineAxes.YLim = yLimits;
            obj.headerAxes.YLim = yLimits;
            delete(findobj(obj.headerAxes, 'Tag', 'rowScrollBar'));
            if noRows > fittingRows
                barTop = yLimits(1) + diff(yLimits) * obj.rowOffset / noRows;
                barBottom = yLimits(1) + diff(yLimits) * (obj.rowOffset + fittingRows) / noRows;
                patch(obj.headerAxes, [0.96 1 1 0.96], [barTop barTop barBottom barBottom], [0.55 0.55 0.55], ...
                    'EdgeColor', 'none', 'Tag', 'rowScrollBar', 'HitTest', 'off', 'PickableParts', 'none');
            end
            obj.drawRuler();
        end

        function scrollRows(obj, rowShift)
            % SCROLLROWS - Scroll the track rows up (``rowShift < 0``) or down; clamped in :meth:`updateAxesLimits`.
            obj.rowOffset = round(obj.rowOffset + rowShift);
            obj.updateAxesLimits();
        end

        function updateWidgets(obj)
            % UPDATEWIDGETS - Show the timeline in the toolbar, the timeline panel and the inspector.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateWidgets()
            if isempty(obj.view) || ~isvalid(obj.view.gui); return; end
            handles = obj.view.handles;
            timeline = obj.timeline;
            obj.playhead = min(max(round(obj.playhead), 1), timeline.noFrames);
            obj.propertyList = obj.volRen.animationPropertyList();
            obj.validateSelection();

            handles.playheadEdit.Value = obj.playhead;
            handles.playheadTimeEdit.Value = timeline.frameToTime(obj.playhead);
            handles.durationEdit.Value = timeline.noFrames / timeline.fps;
            handles.durationLabel.Text = sprintf('%d frames', timeline.noFrames);
            handles.fpsEdit.Value = timeline.fps;
            range = timeline.playRange();
            handles.startTimeEdit.Value = timeline.frameToTime(range(1));
            handles.endTimeEdit.Value = range(2) / timeline.fps;    % the end of the last frame
            handles.undoButton.Enable = matlab.lang.OnOffSwitchState(~isempty(obj.undoStack));
            handles.redoButton.Enable = matlab.lang.OnOffSwitchState(~isempty(obj.redoStack));
            obj.redrawTimeline();
            obj.updateInspector();
        end

        %% ------------------------- navigation and playback -------------------------
        function goToFrame(obj, frame)
            % GOTOFRAME - Move the playhead and show that frame of the animation in the viewer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.goToFrame(frame)
            %
            % Stops a running playback. See :meth:`applyPlayheadFrame` for what is applied.
            %
            % Input Arguments:
            %   - **frame** - [numeric] frame, clamped to ``1..noFrames``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.goToFrame: triggered\n');
            end
            obj.playing = false;
            obj.setPlayhead(frame);
            obj.applyPlayheadFrame();
        end

        function stepFrame(obj, direction)
            % STEPFRAME - Move the playhead by one frame; a step past the last frame makes the animation longer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.stepFrame(direction)
            %
            % The extension is not an undo step; shorten the animation with *No. frames*.
            %
            % Input Arguments:
            %   - **direction** - ``-1`` previous frame, ``1`` next frame
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.stepFrame(%d): triggered\n', direction);
            end
            newFrame = obj.playhead + direction;
            if newFrame > obj.timeline.noFrames
                obj.timeline.setNoFrames(newFrame);
                obj.updateWidgets();
            end
            obj.goToFrame(newFrame);
        end

        function goToKey(obj, direction)
            % GOTOKEY - Move the playhead to the previous or next key or block edge.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.goToKey(direction)
            %
            % A camera item starting at that frame is selected.
            %
            % Input Arguments:
            %   - **direction** - ``-1`` previous, ``1`` next
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.goToKey(%d): triggered\n', direction);
            end
            frames = obj.timeline.keyFrames();
            if direction > 0
                targetFrame = frames(find(frames > obj.playhead, 1));
            else
                targetFrame = frames(find(frames < obj.playhead, 1, 'last'));
            end
            if isempty(targetFrame); return; end
            items = obj.timeline.cameraItems;
            if ~isempty(items)
                itemIndex = find([items.frame] == targetFrame, 1);
                if ~isempty(itemIndex)
                    obj.selectCameraItem(itemIndex);
                end
            end
            obj.goToFrame(targetFrame);
            obj.updateWidgets();
        end

        function setPlayhead(obj, frame)
            % SETPLAYHEAD - Move the playhead without applying the frame to the viewer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setPlayhead(frame)
            obj.playhead = min(max(round(frame), 1), obj.timeline.noFrames);
            obj.view.handles.playheadEdit.Value = obj.playhead;
            obj.view.handles.playheadTimeEdit.Value = obj.timeline.frameToTime(obj.playhead);
            if ~isempty(obj.playheadLine) && isvalid(obj.playheadLine)
                obj.playheadLine.Value = obj.playhead;
            end
            if ~isempty(obj.rulerPlayheadLine) && isvalid(obj.rulerPlayheadLine)
                obj.rulerPlayheadLine.Value = obj.playhead;
            end
        end

        function goToLastKey(obj)
            % GOTOLASTKEY - Move the playhead to the last key or block end of the animation.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.goToLastKey()
            %
            % Camera keys, ends of rotation blocks and property keys count; a camera item
            % starting there is selected. Without any key the playhead goes to the last
            % frame.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.goToLastKey: triggered\n');
            end
            frames = obj.timeline.keyFrames();
            if isempty(frames)
                obj.goToFrame(obj.timeline.noFrames);
                return;
            end
            targetFrame = max(frames);
            items = obj.timeline.cameraItems;
            if ~isempty(items)
                itemIndex = find([items.frame] == targetFrame, 1);
                if ~isempty(itemIndex); obj.selectCameraItem(itemIndex); end
            end
            obj.goToFrame(targetFrame);
            obj.updateWidgets();
        end

        function makeMovie(obj)
            % MAKEMOVIE - Record the animation into a movie file (File -> Make movie).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.makeMovie()
            %
            % Stops the playback and opens the MakeMovie dialog in its *Animation* mode
            % (``VolRenApp.makeAnimation('timeline')``), with the first and last frame preset
            % to the range of the animation.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.makeMovie: triggered\n');
            end
            obj.playing = false;
            obj.volRen.makeAnimation('timeline');
        end

        function applyPlayheadFrame(obj, resetCache)
            % APPLYPLAYHEADFRAME - Show the frame at the playhead in the viewer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.applyPlayheadFrame()
            %      obj.applyPlayheadFrame(false)    % while scrubbing
            %
            % By default the values cached by ``animationApplyFrame`` are reset first, so
            % changes made in *3D Controls* since the last frame are overwritten by the
            % tracks. Scrubbing keeps the cache (it was reset when the drag started), so only
            % the values that change between frames are set. The camera is applied only
            % inside the camera path (from the first camera item to the end of the last
            % one): outside it the timeline would hold the first or last key, and the user
            % who clicked there is usually setting up a new view for a key.
            %
            % Input Arguments:
            %   - **resetCache** *(optional)* - [logical] reset the cache of applied values
            %     first (default: ``true``)
            if nargin < 2; resetCache = true; end
            if isempty(obj.volRen.viewer) || ~isvalid(obj.volRen.viewer); return; end
            items = obj.timeline.cameraItems;
            applyCamera = false;
            if ~isempty(items)
                applyCamera = obj.playhead >= items(1).frame && obj.playhead <= max([items.frame] + [items.duration]);
            end
            if resetCache; obj.volRen.animationResetApplyCache(); end
            obj.volRen.animationApplyFrame(obj.playhead, [], applyCamera);
        end

        function rulerButtonDown(obj)
            % RULERBUTTONDOWN - Move the playhead to the time clicked on the ruler and show that frame; dragging scrubs.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.rulerButtonDown: triggered\n');
            end
            obj.goToFrame(obj.rulerAxes.CurrentPoint(1, 1));
            obj.dragState = struct('kind', 'scrub', 'axes', obj.rulerAxes);
        end

        function togglePlay(obj)
            % TOGGLEPLAY - Start the playback, or stop it when it runs.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.togglePlay()
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.togglePlay: triggered\n');
            end
            if obj.playing
                obj.playing = false;
            else
                obj.play();
            end
        end

        function play(obj)
            % PLAY - Play the animation in the viewer from the playhead.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.play()
            %
            % Plays the frames of ``timeline.playRange`` (*Start* .. *End*) at the speed of
            % ``timeline.fps``; a frame that takes longer than ``1/fps`` to render is shown
            % late, no frame is skipped. At the end of the range the playback stops, or
            % starts again from its start with *Loop*. It starts from the start of the range
            % when the playhead is outside the range or at its end. Stops when
            % :attr:`playing` is cleared (*Stop*, any navigation, closing the window).
            % The camera holds the first / last key outside the camera path, as in the
            % movie. *Record* records nothing while playing.
            range = obj.timeline.playRange();
            if range(2) <= range(1) || isempty(obj.volRen.viewer) || ~isvalid(obj.volRen.viewer); return; end
            handles = obj.view.handles;
            obj.playing = true;
            handles.playButton.Icon = fullfile(obj.mibModel.mibPath, 'assets', 'icons', 'stop_16px.png');
            handles.playButton.Tooltip = 'Stop the playback';
            restoreButton = onCleanup(@() obj.afterPlay());

            obj.volRen.animationResetApplyCache();
            frame = obj.playhead;
            if frame < range(1) || frame >= range(2); frame = range(1); end
            while obj.playing && isvalid(obj.view.gui) && isvalid(obj.volRen.viewer)
                frameTimer = tic;
                obj.volRen.animationApplyFrame(frame);
                obj.setPlayhead(frame);
                drawnow;
                remainingTime = 1 / obj.timeline.fps - toc(frameTimer);
                if remainingTime > 0; pause(remainingTime); end
                range = obj.timeline.playRange();   % the range may be edited while playing
                if frame >= range(2)
                    if ~handles.loopCheck.Value; break; end
                    frame = range(1);
                else
                    frame = max(frame + 1, range(1));
                end
            end
        end

        function afterPlay(obj)
            % AFTERPLAY - Restore the Play button after the playback; called by an onCleanup of :meth:`play`.
            if ~isvalid(obj); return; end
            obj.playing = false;
            if isempty(obj.view) || ~isvalid(obj.view.gui); return; end
            obj.view.handles.playButton.Icon = fullfile(obj.mibModel.mibPath, 'assets', 'icons', 'play_16px.png');
            obj.view.handles.playButton.Tooltip = 'Play the animation';
        end

        %% ------------------------- zoom, mouse wheel, keyboard -------------------------
        function zoomFit(obj)
            % ZOOMFIT - Show the frames between *Start* and *End* (``timeline.playRange``).
            %
            % With the whole animation as the range this is the full view
            % (:meth:`updateAxesLimits` stores it as empty).
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.zoomFit: triggered\n');
            end
            range = obj.timeline.playRange();
            obj.visibleFrames = [range(1) - 0.5, range(2) + 0.5];
            obj.updateAxesLimits();
        end

        function zoomTimeline(obj, factor)
            % ZOOMTIMELINE - Zoom the timeline, keeping the playhead in view.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.zoomTimeline(factor)
            %
            % The zoom is anchored at the playhead. A playhead outside the view, or at its
            % very edge, is first brought into the view (``edgeMargin`` of the width from
            % the edge). Zooming in, the playhead drifts towards the middle of the view: its
            % position relative to the view goes linearly from where it is to the centre,
            % which it reaches at the deepest zoom (:attr:`minVisibleFrames`). Zooming out,
            % it keeps its position relative to the view, so it never leaves the view (near
            % the ends of the animation the view is shifted to stay inside it, which only
            % moves the playhead towards the middle).
            %
            % Input Arguments:
            %   - **factor** - [numeric] ``> 1`` shows more frames (zoom out), ``< 1`` fewer (zoom in)
            edgeMargin = 0.05;
            xLimits = obj.timelineAxes.XLim;
            oldSpan = diff(xLimits);
            newSpan = min(max(oldSpan * factor, obj.minVisibleFrames), obj.timeline.noFrames);
            relativePosition = min(max((obj.playhead - xLimits(1)) / oldSpan, edgeMargin), 1 - edgeMargin);
            if newSpan < oldSpan
                if oldSpan > obj.minVisibleFrames
                    relativePosition = 0.5 + (relativePosition - 0.5) * (newSpan - obj.minVisibleFrames) / (oldSpan - obj.minVisibleFrames);
                else
                    relativePosition = 0.5;
                end
            end
            firstFrame = obj.playhead - relativePosition * newSpan;
            obj.visibleFrames = [firstFrame, firstFrame + newSpan];
            obj.updateAxesLimits();
        end

        function scrollWheel(obj, event)
            % SCROLLWHEEL - Zoom (wheel), pan (Shift+wheel) or scroll the rows (Ctrl+wheel) of the timeline.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.scrollWheel(event)
            %
            % Works over the tracks, the ruler and the track names; elsewhere in the window
            % the wheel does nothing. Over the tracks and the ruler, wheel down zooms out,
            % wheel up zooms in, keeping the playhead in view (:meth:`zoomTimeline`);
            % Shift+wheel moves the shown range by a tenth of its width per step;
            % Ctrl+wheel scrolls the rows by one row per step. Over the track names the
            % wheel always scrolls the rows.
            %
            % Input Arguments:
            %   - **event** - ``ScrollWheelData`` with ``.VerticalScrollCount``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.scrollWheel: triggered\n');
            end
            xLimits = obj.timelineAxes.XLim;
            isOver = @(axesHandle) all(axesHandle.CurrentPoint(1, 1:2) >= [axesHandle.XLim(1), axesHandle.YLim(1)]) ...
                && all(axesHandle.CurrentPoint(1, 1:2) <= [axesHandle.XLim(2), axesHandle.YLim(2)]);
            scrollCount = event.VerticalScrollCount;
            modifier = obj.view.gui.CurrentModifier;
            if isOver(obj.headerAxes) || (ismember('control', modifier) && isOver(obj.timelineAxes))
                obj.scrollRows(scrollCount);
            elseif ~isOver(obj.timelineAxes) && ~isOver(obj.rulerAxes)
                return;
            elseif ismember('shift', modifier)
                obj.visibleFrames = xLimits + scrollCount * 0.1 * diff(xLimits);
                obj.updateAxesLimits();
            else
                obj.zoomTimeline(1.25 ^ scrollCount);
            end
        end

        function keyPress(obj, event)
            % KEYPRESS - Keyboard shortcuts of the editor.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.keyPress(event)
            %
            % Ignored while the focus is in an input field, where the keys edit the text.
            % See the class description for the list of keys.
            %
            % Input Arguments:
            %   - **event** - ``KeyData`` with ``.Key`` and ``.Modifier``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.keyPress(%s): triggered\n', event.Key);
            end
            focusedObject = obj.view.gui.CurrentObject;
            if isa(focusedObject, 'matlab.ui.control.NumericEditField') || isa(focusedObject, 'matlab.ui.control.EditField') ...
                    || isa(focusedObject, 'matlab.ui.control.DropDown')
                return;
            end
            isShift = ismember('shift', event.Modifier);
            isControl = ismember('control', event.Modifier);
            switch event.Key
                case 'leftarrow'
                    if isShift; obj.goToKey(-1); else; obj.stepFrame(-1); end
                case 'rightarrow'
                    if isShift; obj.goToKey(1); else; obj.stepFrame(1); end
                case 'home'
                    obj.goToFrame(1);
                case 'end'
                    obj.goToLastKey();
                case 'space'
                    obj.togglePlay();
                case 'delete'
                    obj.deleteSelected();
                case 'a'
                    if ~isControl; obj.addKeyframe(obj.playhead); end
                case 'pageup'
                    obj.scrollRows(-3);
                case 'pagedown'
                    obj.scrollRows(3);
                case 'z'
                    if isControl; obj.undo(); end
                case 'y'
                    if isControl; obj.redo(); end
                case 's'
                    if isControl; obj.saveAnimation(isShift); end
                case {'add', 'equal'}
                    obj.zoomTimeline(1 / 1.5);
                case {'subtract', 'hyphen'}
                    obj.zoomTimeline(1.5);
            end
        end

        %% ------------------------- record -------------------------
        function setRecord(obj, isOn)
            % SETRECORD - Switch the auto-key mode on or off.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setRecord(isOn)
            %
            % Switching on stores the current value of every animatable property
            % (:attr:`recordBaseline`), so that the first recorded change of a property can
            % keep its old value at frame 1. The *Record* button shows ``record_16px.png``
            % while on and ``record_off_16px.png`` while off.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setRecord(%d): triggered\n', isOn);
            end
            iconName = 'record_off_16px.png';
            if isOn; iconName = 'record_16px.png'; end
            obj.view.handles.recordButton.Icon = fullfile(obj.mibModel.mibPath, 'assets', 'icons', iconName);
            obj.recordBaseline = dictionary(string.empty, {});
            if ~isOn; return; end
            obj.propertyList = obj.volRen.animationPropertyList();
            for propertyId = 1:numel(obj.propertyList)
                try
                    obj.recordBaseline(string(obj.propertyList(propertyId).id)) = ...
                        {obj.volRen.animationGetProperty(obj.propertyList(propertyId).id)};
                catch
                    % a property without a widget value yet (e.g. no overlay) has no baseline
                end
            end
        end

        function recordProperty(obj, propertyId)
            % RECORDPROPERTY - Add a key with the current value of a property at the playhead (Record mode).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.recordProperty(propertyId)
            %
            % Called for ``VolRenApp.AnimationPropertyChanged``; does nothing unless *Record*
            % is on, and nothing during playback. A new track that starts after frame 1
            % first gets a key at frame 1 with the value from :attr:`recordBaseline`,
            % when that value is known and differs.
            %
            % Input Arguments:
            %   - **propertyId** - [char] property id, see ``VolRenApp.animationPropertyList``
            if ~obj.view.handles.recordButton.Value || obj.playing; return; end
            propertyInfo = obj.findProperty(propertyId);
            if isempty(propertyInfo)
                obj.propertyList = obj.volRen.animationPropertyList();
                propertyInfo = obj.findProperty(propertyId);
                if isempty(propertyInfo); return; end
            end
            try
                value = obj.volRen.animationGetProperty(propertyId);
            catch err
                obj.showMessage(err.message);
                return;
            end

            baselineKey = string(propertyId);
            previousValue = [];
            if isKey(obj.recordBaseline, baselineKey)
                storedValue = obj.recordBaseline(baselineKey);
                previousValue = storedValue{1};
            end
            obj.recordBaseline(baselineKey) = {value};

            frame = obj.playhead;
            recordKey = sprintf('%s@%d', propertyId, frame);
            label = sprintf('%s: %s', propertyInfo.group, propertyInfo.label);
            if strcmp(recordKey, obj.lastRecordedKey) && ~isempty(obj.timeline.trackIndex(propertyId))
                % the same property at the same frame again (a dragged slider): one undo step
                try
                    obj.timeline.setKey(propertyId, frame, value);
                catch err
                    obj.showMessage(err.message);
                    return;
                end
            else
                isNewTrack = isempty(obj.timeline.trackIndex(propertyId));
                addStartKey = isNewTrack && frame > 1 && ~isempty(previousValue) && ~isequal(previousValue, value);
                isDone = obj.editTimeline(@() recordKeys(obj.timeline, propertyId, frame, value, ...
                    previousValue, addStartKey, propertyInfo.valueType, label));
                if ~isDone; return; end
                obj.lastRecordedKey = recordKey;
            end
            trackIndex = obj.timeline.trackIndex(propertyId);
            keyIndex = find([obj.timeline.tracks(trackIndex).keys.frame] == frame, 1);
            obj.selection = obj.emptySelection();
            obj.selection.kind = 'propertyKey';
            obj.selection.trackId = propertyId;
            obj.selection.keyIndex = keyIndex;
            % scroll the rows so that the recorded track is in view
            rowId = trackIndex + 1;
            fittingRows = floor(obj.timelineAxes.InnerPosition(4) / obj.rowHeight);
            if rowId <= obj.rowOffset
                obj.rowOffset = rowId - 1;
            elseif rowId > obj.rowOffset + fittingRows
                obj.rowOffset = rowId - fittingRows;
            end
            obj.updateWidgets();
        end

        function addKeyframe(obj, frame)
            % ADDKEYFRAME - Add a keyframe to the row of the selection: the camera, or the selected property.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.addKeyframe(frame)
            %
            % *Add keyframe here* of the context menu and the A key (at the playhead). With
            % a property or a property keyframe selected, the property gets a keyframe with
            % its current value in *3D Controls* (:meth:`addPropertyKey`); otherwise the
            % camera gets a keyframe with the current view (:meth:`addCameraKey`).
            %
            % Input Arguments:
            %   - **frame** - [numeric] frame of the keyframe
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.addKeyframe(%s): triggered\n', obj.selection.kind);
            end
            if ismember(obj.selection.kind, {'propertyKey', 'propertySegment', 'track'})
                obj.addPropertyKey(frame);
            else
                obj.addCameraKey(frame);
            end
        end

        function updateSelectedKeyframe(obj)
            % UPDATESELECTEDKEYFRAME - Give the selected keyframe the current view (camera) or the current value (property).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateSelectedKeyframe()
            %
            % *Update from the current view* of the context menu; see
            % :meth:`updateSelectedKey` and :meth:`setSelectedKeyValue`.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.updateSelectedKeyframe(%s): triggered\n', obj.selection.kind);
            end
            switch obj.selection.kind
                case 'cameraKey'
                    obj.updateSelectedKey();
                case 'propertyKey'
                    obj.setSelectedKeyValue([], true);
            end
        end

        function addPropertyKey(obj, frame)
            % ADDPROPERTYKEY - Add a key with the current value in *3D Controls* to the selected property track.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.addPropertyKey(frame)
            %
            % A key already at that frame gets the value. The new key is selected.
            %
            % Input Arguments:
            %   - **frame** - [numeric] frame of the key
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.addPropertyKey: triggered\n');
            end
            if ~ismember(obj.selection.kind, {'propertyKey', 'propertySegment', 'track'}); return; end
            trackId = obj.selection.trackId;
            try
                value = obj.volRen.animationGetProperty(trackId);
            catch err
                obj.showMessage(err.message);
                return;
            end
            [isDone, trackIndex] = obj.editTimeline(@() obj.timeline.setKey(trackId, frame, value));
            if isDone
                obj.selection = obj.emptySelection();
                obj.selection.kind = 'propertyKey';
                obj.selection.trackId = trackId;
                obj.selection.keyIndex = find([obj.timeline.tracks(trackIndex).keys.frame] == frame, 1);
            end
            obj.updateWidgets();
        end

        %% ------------------------- camera editing -------------------------
        function addCameraKey(obj, frame)
            % ADDCAMERAKEY - Add a camera key with the current view of the viewer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.addCameraKey()          % at the playhead
            %      obj.addCameraKey(frame)     % context menu; the playhead moves there, the view stays
            %
            % A key already at that frame is updated. Inside a rotation block the key is
            % refused with a message.
            %
            % Input Arguments:
            %   - **frame** *(optional)* - [numeric] frame of the key (default: the playhead)
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.addCameraKey: triggered\n');
            end
            if nargin < 2; frame = obj.playhead; end
            cameraState = core.AnimationTimeline.cameraStateFromViewer(obj.volRen.viewer);
            [isDone, index] = obj.editTimeline(@() obj.timeline.addCameraKey(frame, cameraState));
            if ~isDone; return; end
            obj.selectCameraItem(index);
            obj.setPlayhead(frame);
            obj.updateWidgets();
        end

        function addRotation(obj, settings)
            % ADDROTATION - Insert a rotation block at the playhead.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.addRotation()             % asks the settings in a dialog
            %      obj.addRotation(settings)     % no dialog
            %
            % The following camera items move right by the duration of the block. The block
            % starts from the camera state of the track at the playhead; on an empty camera
            % track from the current view, which becomes the first key.
            %
            % The direction is the one in which the dataset is seen to turn, looking along
            % the axis from its end towards the target (from above for *Camera up*). The
            % camera orbits the other way, so *clockwise* is a positive angle of the block
            % (right-hand rule about the axis, applied to the camera).
            %
            % Input Arguments:
            %   - **settings** *(optional)* - [struct] as :attr:`rotationSettings`: ``.angle``
            %     (degrees, its sign is ignored), ``.direction`` (``'clockwise'`` |
            %     ``'counterclockwise'``), ``.axis`` (``'cameraUp'``, ``'X'``, ``'Y'``, ``'Z'``),
            %     ``.duration`` (seconds); the dialog starts with the last used settings
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.addRotation: triggered\n');
            end
            if nargin < 2
                settings = obj.rotationSettings;
                directions = {'clockwise', 'counterclockwise'};
                axisNames = {'Camera up', 'X', 'Y', 'Z'};
                prompts = {'Angle, degrees'; 'Direction'; 'Axis'; 'Duration, seconds'};
                defaultAnswers = {abs(settings.angle); ...
                    [directions, {find(strcmp(directions, settings.direction), 1)}]; ...
                    [axisNames, {find(strcmp(core.AnimationTimeline.rotationAxes, settings.axis), 1)}]; ...
                    settings.duration};
                dialogOptions.WindowStyle = 'modal';
                dialogOptions.HeaderLines = 3;
                dialogOptions.Focus = 1;
                answer = utils.dlgs.inputUniversalDlg(obj.view.gui, ...
                    sprintf(['Rotation at %s; the camera items after it move right.\n' ...
                    'Direction: how the dataset turns, looking along the axis from its end (from above for Camera up)'], ...
                    obj.formatTime((obj.playhead - 1) / obj.timeline.fps)), ...
                    prompts, defaultAnswers, 'Add rotation', dialogOptions);
                if isempty(answer); return; end
                if ~isnumeric(answer{1}) || isempty(answer{1}) || answer{1} == 0 ...
                        || ~isnumeric(answer{4}) || isempty(answer{4}) || answer{4} <= 0
                    obj.showMessage('The angle must not be zero and the duration must be above zero.');
                    return;
                end
                settings = struct('angle', abs(answer{1}), 'direction', answer{2}, ...
                    'axis', core.AnimationTimeline.rotationAxes{strcmp(axisNames, answer{3})}, ...
                    'duration', answer{4});
                obj.rotationSettings = settings;
            end
            angle = abs(settings.angle);
            if strcmp(settings.direction, 'counterclockwise'); angle = -angle; end
            duration = max(1, round(settings.duration * obj.timeline.fps));
            cameraState = core.AnimationTimeline.cameraStateFromViewer(obj.volRen.viewer);
            [isDone, index] = obj.editTimeline(@() obj.timeline.addRotation(obj.playhead, duration, ...
                struct('axis', settings.axis, 'angle', angle), cameraState));
            if ~isDone; return; end
            obj.selectCameraItem(index);
            obj.updateWidgets();
        end

        function selectCameraItem(obj, index)
            % SELECTCAMERAITEM - Select a camera key or rotation block.
            obj.selection = obj.emptySelection();
            if strcmp(obj.timeline.cameraItems(index).type, 'key')
                obj.selection.kind = 'cameraKey';
            else
                obj.selection.kind = 'rotation';
            end
            obj.selection.index = index;
        end

        function moveSelected(obj, frame)
            % MOVESELECTED - Move the selected camera item or property key to a frame.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.moveSelected(frame)
            %
            % The item is clamped between its neighbours; the inspector shows the frame it
            % was placed at.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.moveSelected(%s): triggered\n', obj.selection.kind);
            end
            switch obj.selection.kind
                case {'cameraKey', 'rotation'}
                    obj.editTimeline(@() obj.timeline.moveItem(obj.selection.index, frame));
                case 'propertyKey'
                    obj.editTimeline(@() obj.timeline.moveKey(obj.selection.trackId, obj.selection.keyIndex, frame));
                otherwise
                    return;
            end
            obj.updateWidgets();
        end

        function resizeSelected(obj, duration)
            % RESIZESELECTED - Change the duration of the selected rotation block, clamped to the free space after it.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.resizeSelected: triggered\n');
            end
            if ~strcmp(obj.selection.kind, 'rotation'); return; end
            obj.editTimeline(@() obj.timeline.resizeBlock(obj.selection.index, duration));
            obj.updateWidgets();
        end

        function setSelectedParameter(obj, parameterName, value)
            % SETSELECTEDPARAMETER - Change a setting of the selected rotation, or of the segment at the selection.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setSelectedParameter(parameterName, value)
            %
            % The segment is the selected one, or the one after the selected camera item or
            % property keyframe. Camera segments take ``'interpolationOut'`` ``'orbit'`` and any
            % easing; property segments take the interpolations of
            % ``AnimationTimeline.allowedInterpolations`` for their type and any easing. With a
            % property selected the frame at the playhead is shown again.
            %
            % Input Arguments:
            %   - **parameterName** - ``'interpolationOut'``, ``'easingOut'`` (segment) or
            %     ``'axis'``, ``'angle'``, ``'easing'`` (rotation)
            %   - **value** - new value
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setSelectedParameter(%s): triggered\n', parameterName);
            end
            selected = obj.selection;
            switch selected.kind
                case {'cameraKey', 'rotation', 'segment'}
                    obj.editTimeline(@() obj.timeline.setItemParameters(selected.index, struct(parameterName, value)));
                    obj.updateWidgets();
                case {'propertyKey', 'propertySegment'}
                    switch parameterName
                        case 'interpolationOut'
                            obj.editTimeline(@() obj.timeline.setKeyInterpolation(selected.trackId, selected.keyIndex, value));
                        case 'easingOut'
                            obj.editTimeline(@() obj.timeline.setKeyEasing(selected.trackId, selected.keyIndex, value));
                        otherwise
                            return;
                    end
                    obj.updateWidgets();
                    obj.applyPlayheadFrame();
            end
        end

        function jumpToSelected(obj)
            % JUMPTOSELECTED - Move the playhead to the selected camera item or property keyframe and show that frame.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.jumpToSelected: triggered\n');
            end
            switch obj.selection.kind
                case {'cameraKey', 'rotation'}
                    obj.goToFrame(obj.timeline.cameraItems(obj.selection.index).frame);
                case 'propertyKey'
                    obj.goToFrame(obj.selectedKeyFrame());
            end
        end

        function updateSelectedKey(obj)
            % UPDATESELECTEDKEY - Replace the view of the selected camera key with the current view of the viewer.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.updateSelectedKey: triggered\n');
            end
            if ~strcmp(obj.selection.kind, 'cameraKey'); return; end
            cameraState = core.AnimationTimeline.cameraStateFromViewer(obj.volRen.viewer);
            obj.editTimeline(@() obj.timeline.updateCameraKey(obj.selection.index, cameraState));
            obj.updateWidgets();
        end

        %% ------------------------- property track editing -------------------------
        function setSelectedKeyValue(obj, value, fromViewer)
            % SETSELECTEDKEYVALUE - Change the value of the selected property key.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setSelectedKeyValue(value)
            %      obj.setSelectedKeyValue([], true)    % the current value in 3D Controls
            %
            % The frame at the playhead is shown again afterwards, so the viewer reflects
            % the change.
            if nargin < 3; fromViewer = false; end
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setSelectedKeyValue(%s): triggered\n', obj.selection.trackId);
            end
            if ~strcmp(obj.selection.kind, 'propertyKey'); return; end
            if fromViewer
                try
                    value = obj.volRen.animationGetProperty(obj.selection.trackId);
                catch err
                    obj.showMessage(err.message);
                    return;
                end
            end
            [keyFrame, trackId] = obj.selectedKeyFrame();
            obj.editTimeline(@() obj.timeline.setKey(trackId, keyFrame, value));
            obj.updateWidgets();
            obj.applyPlayheadFrame();
        end

        function pickSelectedKeyColor(obj)
            % PICKSELECTEDKEYCOLOR - Choose the color of the selected key of a color track.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.pickSelectedKeyColor: triggered\n');
            end
            if ~strcmp(obj.selection.kind, 'propertyKey'); return; end
            trackIndex = obj.timeline.trackIndex(obj.selection.trackId);
            currentColor = obj.timeline.tracks(trackIndex).keys(obj.selection.keyIndex).value;
            newColor = uisetcolor(currentColor, 'Key color');
            figure(obj.view.gui);
            if numel(newColor) ~= 3; return; end
            obj.setSelectedKeyValue(newColor);
        end

        function showHelp(obj)
            % SHOWHELP - Open the help page of the Animation editor in the system browser.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.showHelp()
            %
            % The local copy of ``home-mib3Dviewer-animation.html`` under ``docs/html`` when it
            % exists, otherwise the page on mib.helsinki.fi (``utils.openHelpPage``).
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.showHelp: triggered\n');
            end
            helpFilePath = fullfile(fileparts(obj.mibModel.mibPath), 'docs', 'html', 'user-interface', ...
                'ribbon', 'home', 'home-mib3Dviewer-animation.html');
            utils.openHelpPage(helpFilePath, ...
                'http://mib.helsinki.fi/help/main3/user-interface/ribbon/home/home-mib3Dviewer-animation.html');
        end

        function askSelectedKeyValue(obj)
            % ASKSELECTEDKEYVALUE - Type a new value for the selected keyframe of a numeric property.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.askSelectedKeyValue()
            %
            % Opened from the value item of the timeline context menu. A dialog shows the
            % current value; *Cancel* or an empty or non-finite answer changes nothing. The
            % value is applied as typed: the property setter of VolRenApp clamps it to the
            % limits of its widget when the frame is shown.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.askSelectedKeyValue: triggered\n');
            end
            if ~strcmp(obj.selection.kind, 'propertyKey'); return; end
            track = obj.timeline.tracks(obj.timeline.trackIndex(obj.selection.trackId));
            key = track.keys(obj.selection.keyIndex);
            dialogOptions.WindowStyle = 'modal';
            dialogOptions.Focus = 1;
            answer = utils.dlgs.inputUniversalDlg(obj.view.gui, ...
                sprintf('%s at %s', track.label, obj.formatTime(obj.timeline.frameToTime(key.frame))), ...
                {'Value'}, {key.value}, 'Keyframe value', dialogOptions);
            if isempty(answer) || ~isnumeric(answer{1}) || ~isscalar(answer{1}) || ~isfinite(answer{1}); return; end
            obj.setSelectedKeyValue(answer{1});
        end

        function setSelectedTrackEnabled(obj, isEnabled)
            % SETSELECTEDTRACKENABLED - Mute or unmute the selected property track.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setSelectedTrackEnabled: triggered\n');
            end
            if ~ismember(obj.selection.kind, {'propertyKey', 'propertySegment', 'track'}); return; end
            obj.editTimeline(@() obj.timeline.setTrackEnabled(obj.selection.trackId, isEnabled));
            obj.updateWidgets();
        end

        function deleteSelectedTrack(obj)
            % DELETESELECTEDTRACK - Remove the selected property track with all its keys.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.deleteSelectedTrack: triggered\n');
            end
            if ~ismember(obj.selection.kind, {'propertyKey', 'propertySegment', 'track'}); return; end
            if obj.editTimeline(@() obj.timeline.removeTrack(obj.selection.trackId))
                obj.selection = obj.emptySelection();
            end
            obj.updateWidgets();
        end

        %% ------------------------- edit -------------------------
        function deleteSelected(obj)
            % DELETESELECTED - Remove the selected camera item, property key or track.
            %
            % The first camera key cannot be removed while a rotation block follows it; a
            % message says so.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.deleteSelected: triggered\n');
            end
            switch obj.selection.kind
                case {'cameraKey', 'rotation'}
                    isDone = obj.editTimeline(@() obj.timeline.removeItem(obj.selection.index));
                case 'propertyKey'
                    isDone = obj.editTimeline(@() obj.timeline.removeKey(obj.selection.trackId, obj.selection.keyIndex));
                case 'track'
                    isDone = obj.editTimeline(@() obj.timeline.removeTrack(obj.selection.trackId));
                otherwise
                    return;
            end
            if isDone; obj.selection = obj.emptySelection(); end
            obj.updateWidgets();
        end

        function clearTimeline(obj, clearCamera, clearTracks)
            % CLEARTIMELINE - Remove the camera track and/or all property tracks.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.clearTimeline(clearCamera, clearTracks)
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.clearTimeline(%d, %d): triggered\n', clearCamera, clearTracks);
            end
            if obj.editTimeline(@() clearTimelineParts(obj.timeline, clearCamera, clearTracks))
                obj.selection = obj.emptySelection();
            end
            obj.updateWidgets();
        end

        function undo(obj)
            % UNDO - Return to the timeline before the last edit.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.undo: triggered\n');
            end
            if isempty(obj.undoStack); return; end
            obj.dragState = [];
            obj.redoStack{end+1} = obj.timeline;
            obj.timeline = obj.undoStack{end};
            obj.undoStack(end) = [];
            obj.lastRecordedKey = '';
            obj.selection = obj.emptySelection();
            obj.updateWidgets();
        end

        function redo(obj)
            % REDO - Repeat the last undone edit.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.redo: triggered\n');
            end
            if isempty(obj.redoStack); return; end
            obj.dragState = [];
            obj.undoStack{end+1} = obj.timeline;
            obj.timeline = obj.redoStack{end};
            obj.redoStack(end) = [];
            obj.lastRecordedKey = '';
            obj.selection = obj.emptySelection();
            obj.updateWidgets();
        end

        %% ------------------------- timeline settings -------------------------
        function setNoFrames(obj, noFrames)
            % SETNOFRAMES - Change the length of the animation (*Duration*).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setNoFrames(noFrames)
            %
            % Shortening below the last key or block asks whether to remove the items after
            % the new end.
            %
            % Input Arguments:
            %   - **noFrames** - [numeric] new number of frames, the *Duration* field times ``fps``
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setNoFrames: triggered\n');
            end
            noFrames = round(noFrames);
            if noFrames == obj.timeline.noFrames
                obj.updateWidgets();    % show the duration snapped to whole frames
                return;
            end
            cutItems = false;
            if obj.timeline.lastUsedFrame() > noFrames
                answer = uiconfirm(obj.view.gui, ...
                    sprintf('Keyframes and rotations after %s will be removed.', obj.formatTime(noFrames / obj.timeline.fps)), ...
                    'Shorten animation', 'Options', {'Remove', 'Cancel'}, ...
                    'DefaultOption', 2, 'CancelOption', 2, 'Icon', 'warning');
                if strcmp(answer, 'Cancel')
                    obj.updateWidgets();
                    return;
                end
                cutItems = true;
            end
            obj.editTimeline(@() obj.timeline.setNoFrames(noFrames, cutItems));
            obj.updateWidgets();
        end

        function setRenderRange(obj)
            % SETRENDERRANGE - Set the part of the animation that is played and recorded from the *Start* and *End* fields.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setRenderRange()
            %
            % *Start* is the time of the first frame of the range, *End* the end of its last
            % frame (``lastFrame / fps``), so the whole animation is ``0`` to *Duration*. Both
            % are snapped to frames; *End* is clamped to *Duration*. An *End* not after
            % *Start* is refused with a message.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setRenderRange: triggered\n');
            end
            handles = obj.view.handles;
            firstFrame = obj.timeline.timeToFrame(handles.startTimeEdit.Value);
            lastFrame = round(handles.endTimeEdit.Value * obj.timeline.fps);
            if lastFrame < firstFrame
                obj.showMessage('The end of the range must be after its start.');
                obj.updateWidgets();
                return;
            end
            obj.editTimeline(@() obj.timeline.setRenderRange(firstFrame, lastFrame));
            obj.updateWidgets();
        end

        function setFps(obj, fps)
            % SETFPS - Change the frames per second; every key keeps its time.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setFps(fps)
            %
            % Keys, blocks, the number of frames and the playhead are converted to the new
            % rate (``core.AnimationTimeline.changeFps``). A rate too low to keep the keys
            % apart is refused with a message.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.setFps: triggered\n');
            end
            oldFps = obj.timeline.fps;
            if fps == oldFps; return; end
            if obj.editTimeline(@() obj.timeline.changeFps(fps))
                obj.playhead = round((obj.playhead - 1) * fps / oldFps) + 1;
                if ~isempty(obj.visibleFrames)
                    obj.visibleFrames = (obj.visibleFrames - 0.5) * fps / oldFps + 0.5;
                end
            end
            obj.updateWidgets();
        end

        %% ------------------------- file -------------------------
        function newAnimation(obj)
            % NEWANIMATION - Start an empty animation; the previous one can be restored with Undo.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.newAnimation: triggered\n');
            end
            newTimeline = core.AnimationTimeline(obj.volRen.Settings.Animation.noFrames, obj.timeline.fps);
            newTimeline.datasetInfo = obj.currentDatasetInfo();
            obj.replaceTimeline(newTimeline);
            obj.filename = '';
        end

        function loadAnimation(obj)
            % LOADANIMATION - Load an animation from a JSON file, or import an old ``.animation`` file.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.loadAnimation()
            %
            % The keys of an old file are spread evenly over the current number of frames.
            % An animation made for another dataset is loaded after a warning. The
            % previous animation can be restored with Undo.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.loadAnimation: triggered\n');
            end
            [startPath, ~] = fileparts(obj.defaultFilename());
            [file, path] = uigetfile({'*.json;*.animation', 'Animations (*.json, *.animation)'; ...
                '*.json', 'Animation (*.json)'; '*.animation', 'Old MIB animation (*.animation)'}, ...
                'Load animation', [startPath filesep]);
            figure(obj.view.gui);
            if isequal(file, 0); return; end
            fullFilename = fullfile(path, file);
            [~, ~, extension] = fileparts(file);
            isLegacy = strcmpi(extension, '.animation');
            try
                if isLegacy
                    newTimeline = core.AnimationTimeline.importLegacyAnimation(fullFilename, obj.timeline.noFrames);
                    newTimeline.datasetInfo = obj.currentDatasetInfo();
                else
                    newTimeline = core.AnimationTimeline.loadJson(fullFilename);
                end
            catch err
                utils.dlgs.showErrorDialog(obj.view.gui, err, 'Load animation');
                return;
            end
            obj.replaceTimeline(newTimeline);
            if isLegacy
                obj.filename = '';
                uialert(obj.view.gui, ...
                    sprintf(['The camera keyframes of the old animation were placed evenly over %d frames.\n' ...
                    'The camera now moves along a different path between the keyframes.'], newTimeline.noFrames), ...
                    'Old animation imported', 'Icon', 'info');
            else
                obj.filename = fullFilename;
                obj.warnOtherDataset(newTimeline.datasetInfo);
            end
        end

        function saveAnimation(obj, askFilename)
            % SAVEANIMATION - Save the animation as a JSON file.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.saveAnimation(askFilename)
            %
            % Input Arguments:
            %   - **askFilename** - [logical] ``true`` for *Save as* (Ctrl+Shift+S); ``false``
            %     for *Save* (the save button, Ctrl+S), which asks only when the animation has
            %     no file yet
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.AnimationEditor.saveAnimation(%d): triggered\n', askFilename);
            end
            if askFilename || isempty(obj.filename)
                startFilename = obj.filename;
                if isempty(startFilename); startFilename = obj.defaultFilename(); end
                [file, path] = uiputfile({'*.json', 'Animation (*.json)'}, 'Save animation', startFilename);
                figure(obj.view.gui);
                if isequal(file, 0); return; end
                obj.filename = fullfile(path, file);
            end
            obj.timeline.datasetInfo = obj.currentDatasetInfo();
            try
                obj.timeline.saveJson(obj.filename);
            catch err
                utils.dlgs.showErrorDialog(obj.view.gui, err, 'Save animation');
                return;
            end
            fprintf('The animation was saved to\n%s\n', obj.filename);
        end

        %% ------------------------- helpers -------------------------
        function [isDone, result] = editTimeline(obj, editFunction)
            % EDITTIMELINE - Run an edit of the timeline as one undo step.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      isDone = obj.editTimeline(@() obj.timeline.removeItem(index))
            %      [isDone, index] = obj.editTimeline(@() obj.timeline.addCameraKey(frame, state))
            %
            % A copy of the timeline is taken first. When the edit fails, the copy is put
            % back, so a partial edit never stays, and the error is shown as a message.
            % When it succeeds, the copy goes onto the undo stack and the redo stack is
            % cleared.
            %
            % Input Arguments:
            %   - **editFunction** - function handle editing ``obj.timeline``; must return a
            %     value when ``result`` is requested
            %
            % Output Arguments:
            %   - **isDone** - [logical] ``true`` when the edit succeeded
            %   - **result** - the output of ``editFunction``
            result = [];
            snapshot = obj.timeline.copy();
            try
                if nargout > 1
                    result = editFunction();
                else
                    editFunction();
                end
            catch err
                obj.timeline = snapshot;
                obj.showMessage(err.message);
                isDone = false;
                return;
            end
            obj.pushUndo(snapshot);
            isDone = true;
        end

        function pushUndo(obj, previousTimeline)
            % PUSHUNDO - Put the timeline as it was before an edit onto the undo stack and clear the redo stack.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.pushUndo(previousTimeline)
            %
            % The oldest step is dropped beyond :attr:`maxUndo` steps. A later recording of
            % the same property at the same frame starts a new step.
            obj.undoStack{end+1} = previousTimeline;
            if numel(obj.undoStack) > obj.maxUndo; obj.undoStack(1) = []; end
            obj.redoStack = {};
            obj.lastRecordedKey = '';
        end

        function replaceTimeline(obj, newTimeline)
            % REPLACETIMELINE - Edit a different timeline (New, Load); the current one goes onto the undo stack.
            obj.playing = false;
            obj.dragState = [];
            obj.pushUndo(obj.timeline);
            obj.timeline = newTimeline;
            obj.rowOffset = 0;
            obj.selection = obj.emptySelection();
            obj.visibleFrames = [];
            obj.updateWidgets();
        end

        function validateSelection(obj)
            % VALIDATESELECTION - Drop a selection that no longer points to an item.
            selected = obj.selection;
            timeline = obj.timeline;
            isValid = true;
            switch selected.kind
                case {'cameraKey', 'rotation', 'segment'}
                    isValid = selected.index <= numel(timeline.cameraItems);
                    if isValid && ~strcmp(selected.kind, 'segment')
                        isValid = strcmp(timeline.cameraItems(selected.index).type, 'key') == strcmp(selected.kind, 'cameraKey');
                    end
                case {'propertyKey', 'propertySegment', 'track'}
                    trackIndex = timeline.trackIndex(selected.trackId);
                    isValid = ~isempty(trackIndex);
                    if isValid && strcmp(selected.kind, 'propertyKey')
                        isValid = selected.keyIndex <= numel(timeline.tracks(trackIndex).keys);
                    elseif isValid && strcmp(selected.kind, 'propertySegment')
                        isValid = selected.keyIndex < numel(timeline.tracks(trackIndex).keys);
                    end
            end
            if ~isValid; obj.selection = obj.emptySelection(); end
        end

        function [keyFrame, trackId] = selectedKeyFrame(obj)
            % SELECTEDKEYFRAME - Frame and track of the selected property key.
            trackId = obj.selection.trackId;
            trackIndex = obj.timeline.trackIndex(trackId);
            keyFrame = obj.timeline.tracks(trackIndex).keys(obj.selection.keyIndex).frame;
        end

        function propertyInfo = findProperty(obj, propertyId)
            % FINDPROPERTY - Entry of :attr:`propertyList` for a property id, ``[]`` when there is none.
            propertyInfo = [];
            if isempty(obj.propertyList); return; end
            propertyIndex = find(strcmp({obj.propertyList.id}, propertyId), 1);
            if ~isempty(propertyIndex); propertyInfo = obj.propertyList(propertyIndex); end
        end

        function datasetInfo = currentDatasetInfo(obj)
            % CURRENTDATASETINFO - Filename and voxel size of the dataset shown in the viewer, for ``timeline.datasetInfo``.
            id = obj.mibModel.getActiveId();
            datasetInfo = struct('filename', obj.mibModel.I{id}.image.filename, ...
                'pixSize', obj.mibModel.I{id}.image.pixSize);
        end

        function filename = defaultFilename(obj)
            % DEFAULTFILENAME - ``<dataset>_animation.json`` next to the dataset.
            [path, name] = fileparts(obj.volRen.animationFilename);
            filename = fullfile(path, [name '_animation.json']);
        end

        function warnOtherDataset(obj, datasetInfo)
            % WARNOTHERDATASET - Warn when a loaded animation was made for another dataset.
            if ~isfield(datasetInfo, 'filename') || isempty(datasetInfo.filename); return; end
            [~, loadedName, loadedExtension] = fileparts(datasetInfo.filename);
            currentInfo = obj.currentDatasetInfo();
            [~, currentName, currentExtension] = fileparts(currentInfo.filename);
            if strcmp([loadedName loadedExtension], [currentName currentExtension]); return; end
            uialert(obj.view.gui, ...
                sprintf(['The animation was made for "%s".\n' ...
                'Camera keyframes and slices may not fit this dataset.'], [loadedName loadedExtension]), ...
                'Another dataset', 'Icon', 'warning');
        end

        function showMessage(obj, message)
            % SHOWMESSAGE - Show why an edit was refused.
            uialert(obj.view.gui, message, 'Animation editor', 'Icon', 'warning');
        end
    end
end

function recordKeys(timeline, propertyId, frame, value, previousValue, addStartKey, valueType, label)
% RECORDKEYS - Keys of one recorded property change; with addStartKey also a frame-1 key with the previous value.
if addStartKey
    timeline.setKey(propertyId, 1, previousValue, valueType, label);
end
timeline.setKey(propertyId, frame, value, valueType, label);
end

function clearTimelineParts(timeline, clearCamera, clearTracks)
% CLEARTIMELINEPARTS - Remove the camera items and/or the property tracks of a timeline.
if clearCamera; timeline.clearCamera(); end
if clearTracks; timeline.clearTracks(); end
end
