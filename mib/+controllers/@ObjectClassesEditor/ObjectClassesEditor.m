classdef ObjectClassesEditor < handle
    % OBJECTCLASSESEDITOR - Editor of the object classes of an instance model.
    %
    % Shows and edits ``labels.objectClasses`` (``core.ObjectClasses``) of the
    % active dataset: the index ranges with their class, and the list of
    % classes. Every edit is applied to the model at once - there is no OK
    % button - and is refused with a message when it would break the rules of
    % ``core.ObjectClasses`` (crossing ranges, a range outside the model
    % capacity). The materials table, which shows the class after the index,
    % is refreshed through the ``UpdateGuiWidgets`` event.
    %
    % Object classes exist only for instance models (more than 255 materials)
    % numbered through the volume (``labels.objects3D``); for any other model
    % the editor shows why and disables its widgets. The editor follows the
    % active dataset.
    %
    % There is no BatchOpt: object classes are edited interactively only
    % (development/plans/plan_material65535_names.md, D4). Locked labels refuse
    % every edit, as models.MibModel.renameMaterial does.
    %
    % Opened from Model ribbon -> Materials -> Object classes, from the
    % materials table context menu -> Materials... -> Object classes..., and by
    % the "Classes..." button of the Rename material dialog of an instance
    % model (models.MibModel.renameMaterial).
    %
    % Every edit is an undo step (``MibModel.backup('objectClasses')``).
    %
    % **Tables**
    %
    %   - ranges table: one row per range, ``First``, ``Last``, ``Object
    %     class``; all three cells are editable. An edited row is replaced
    %     (``replaceRange``, which keeps nested exclusions). An empty class means
    %     "no class": inside a named range it takes the indices out of it, a
    %     range not inside any other one disappears.
    %   - classes table: class name, colour and the number of ranges using it;
    %     the name is editable (``renameClass``: an existing name merges the
    %     two classes, an empty one removes the class), a click on the colour
    %     opens ``uisetcolor`` (``setColor``). Selection is by cell, so Delete
    %     class takes the rows of all selected cells. Context menu: Change
    %     color..., Swap colors, Random colors (``classesMenuOpening``).
    %
    % Ctrl+Z / Ctrl+Shift+Z (the "Undo/Redo last action" shortcut) work while
    % this window has the focus (``utils.childWindowKeyPressFcn``); Escape
    % closes it.
    %
    %   - "Vary colors per object" checkbox: shows and sets
    %     ``objectClasses.varyColors``; a change recolours every classified
    %     object (``varyColorsCheckBox_ValueChanged``).
    %
    % **Other actions** (separate files): ``classesFromLayer`` (class for the
    % objects under the Selection or the Mask, button ``fromMaskButton``),
    % ``convertToMaterials`` (255-material model with
    % one material per class, in a new buffer or in place),
    % ``importClasses`` / ``exportClasses`` (CSV, buttons Load / Save).
    %
    % See also: core.ObjectClasses, models.MibModel.renameMaterial

    properties
        mibModel
        % handle to the model
        view
        % handle to the view, core.ChildView
        listener
        % listeners of the model events
        shownRanges = zeros(0, 3)
        % [M x 3] ranges as shown in the ranges table, to map an edited row back
        shownClasses = cell(0, 1)
        % class names as shown in the classes table
        menuRows = []
        % rows of the classes table the context menu acts on, set when it opens
        lastLayer = 'Selection'
        % layer chosen last in classesFromLayer ('Selection' or 'Mask'), offered first next time
    end

    events
        CloseEvent
        % closing the window
    end

    methods (Static)
        function ViewListner_Callback2(obj, ~, evnt)
            % VIEWLISTNER_CALLBACK2 - Refresh on model events; drop stale listeners.
            if ~isvalid(obj) || isempty(obj.view) || ~isvalid(obj.view.gui)
                for i = 1:numel(obj.listener); delete(obj.listener{i}); end
                return;
            end
            switch evnt.EventName
                case {'UpdateGuiWidgets', 'NewDataset'}
                    obj.updateWidgets();
            end
        end
    end

    methods
        function obj = ObjectClassesEditor(mibModel, varargin)
            % OBJECTCLASSESEDITOR - Constructor.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = controllers.ObjectClassesEditor(mibModel)
            %
            % Input Arguments:
            %   - **mibModel** - handle to models.MibModel
            obj.mibModel = mibModel;

            obj.view = core.ChildView(obj, 'views.ObjectClassesEditorGUI');
            utils.applyThemeColors(obj.view.gui);
            obj.view.gui = utils.moveWindowOutside(obj.view.gui, obj.mibModel.mibGUI, 'left');
            utils.fontSizeUpdate(obj.view.gui, obj.mibModel.preferences.System.Font);

            obj.addCallbacks();
            obj.updateWidgets();
            obj.view.gui.Visible = 'on';

            obj.listener{1} = addlistener(obj.mibModel, 'UpdateGuiWidgets', @(src,evnt) obj.ViewListner_Callback2(obj, src, evnt));
            obj.listener{2} = addlistener(obj.mibModel, 'NewDataset',       @(src,evnt) obj.ViewListner_Callback2(obj, src, evnt));
        end

        function addCallbacks(obj)
            % ADDCALLBACKS - Wire the widget callbacks and tooltips.
            handles = obj.view.handles;
            obj.view.gui.CloseRequestFcn = @(~,~) obj.closeWindow();
            % the key presses of this window never reach MibController: Ctrl+Z here
            obj.view.gui.WindowKeyPressFcn = @(hWidget, keyData) utils.childWindowKeyPressFcn(obj, hWidget, keyData);
            handles.rangesTable.SelectionType = 'row';
            handles.classesTable.SelectionType = 'cell';     % a click on the Color cell picks the colour
            handles.rangesTable.CellEditCallback = @(~, event) obj.rangesTable_CellEdit(event);
            handles.classesTable.CellEditCallback = @(~, event) obj.classesTable_CellEdit(event);
            handles.classesTable.CellSelectionCallback = @(~, event) obj.classesTable_CellSelection(event);
            handles.addRangeButton.ButtonPushedFcn = @(~,~) obj.addRange();
            handles.deleteRangeButton.ButtonPushedFcn = @(~,~) obj.deleteRanges();
            handles.deleteClassButton.ButtonPushedFcn = @(~,~) obj.deleteClasses();
            handles.fromMaskButton.ButtonPushedFcn = @(~,~) obj.classesFromLayer();
            handles.toMaterialsButton.ButtonPushedFcn = @(~,~) obj.convertToMaterials();
            handles.varyColorsCheckBox.ValueChangedFcn = @(~,~) obj.varyColorsCheckBox_ValueChanged();
            handles.importButton.ButtonPushedFcn = @(~,~) obj.importClasses();
            handles.exportButton.ButtonPushedFcn = @(~,~) obj.exportClasses();
            handles.helpButton.ButtonPushedFcn = @(~,~) obj.helpButton_Callback();
            handles.closeButton.ButtonPushedFcn = @(~,~) obj.closeWindow();

            % the button tooltips are in the .mlapp; the tables have none there
            handles.rangesTable.Tooltip = sprintf(['Indices and their object class; a narrower range overrides the range around it.\n' ...
                'Edit a cell to change the range; an empty class takes the indices out of the range around it']);
            handles.classesTable.Tooltip = sprintf(['Edit a name to rename the class; typing the name of another class merges the two.\n' ...
                'Click a color to change it and to repaint the objects of the class; right-click for more color options']);

            classesMenu = uicontextmenu(obj.view.gui);
            uimenu(classesMenu, 'Text', 'Change color...', 'Tag', 'classesMenuChangeColor', ...
                'MenuSelectedFcn', @(~,~) obj.pickClassColor(obj.menuRows(1)));
            uimenu(classesMenu, 'Text', 'Swap colors', 'Tag', 'classesMenuSwapColors', ...
                'MenuSelectedFcn', @(~,~) obj.swapClassColors());
            uimenu(classesMenu, 'Text', 'Random colors', 'Tag', 'classesMenuRandomColors', ...
                'MenuSelectedFcn', @(~,~) obj.randomClassColors());
            classesMenu.ContextMenuOpeningFcn = @(~, event) obj.classesMenuOpening(event);
            handles.classesTable.ContextMenu = classesMenu;
        end

        function classesMenuOpening(obj, event)
            % CLASSESMENUOPENING - Choose the classes the context menu acts on and enable its items.
            %
            % A right-click on a row outside the selected cells makes that row
            % the target; inside them, all rows of the selected cells are the
            % target. Change color... takes the first target row; Swap colors
            % needs one target (the other class is asked) or two, and at least
            % two classes in the table; Random colors takes all targets.
            selectedCells = obj.view.handles.classesTable.Selection;
            selectedRows = [];
            if ~isempty(selectedCells); selectedRows = unique(selectedCells(:, 1))'; end
            clickedRow = [];
            if isprop(event, 'InteractionInformation') && isprop(event.InteractionInformation, 'Row')
                clickedRow = event.InteractionInformation.Row;
            end
            if ~isempty(clickedRow) && ~ismember(clickedRow, selectedRows)
                selectedRows = clickedRow;
            end
            obj.menuRows = selectedRows(selectedRows >= 1 & selectedRows <= numel(obj.shownClasses));
            enable = ~isempty(obj.menuRows) && logical(matlab.lang.OnOffSwitchState(obj.view.handles.classesTable.Enable));
            menuItems = event.ContextObject.ContextMenu.Children;
            set(menuItems, 'Enable', enable);
            swapItem = findobj(menuItems, 'Tag', 'classesMenuSwapColors');
            swapItem.Enable = enable && numel(obj.menuRows) <= 2 && numel(obj.shownClasses) >= 2;
        end

        function closeWindow(obj)
            % CLOSEWINDOW - Destroy the view and fire CloseEvent.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.closeWindow: triggered\n');
            end
            if isvalid(obj.view.gui); delete(obj.view.gui); end
            for i = 1:numel(obj.listener); delete(obj.listener{i}); end
            notify(obj, 'CloseEvent');
        end

        function [dataset, problem] = activeDataset(obj)
            % ACTIVEDATASET - The active dataset, and why it cannot have object classes.
            %
            % Output Arguments:
            %   - **dataset** - core.MibDataset of ``mibModel.getActiveId()``
            %   - **problem** - char, ``''`` when the model can have object
            %     classes, otherwise the sentence shown to the user
            dataset = obj.mibModel.I{obj.mibModel.getActiveId()};
            problem = '';
            if ~dataset.modelExist
                problem = 'There is no model. Object classes need a model with more than 255 materials.';
            elseif dataset.labels.maxMaterials < 256
                problem = 'Object classes need a model with more than 255 materials; materials of this model have names instead.';
            elseif ~dataset.labels.objects3D
                problem = sprintf(['The objects of this model are numbered on every slice anew, so an index does not name one object.\n' ...
                    'Tick 3D in the Segmentation panel when each index is one object through the volume.']);
            end
        end

        function updateWidgets(obj)
            % UPDATEWIDGETS - Fill both tables from the active dataset.
            [dataset, problem] = obj.activeDataset();
            handles = obj.view.handles;
            widgets = {'rangesTable', 'classesTable', 'addRangeButton', 'deleteRangeButton', ...
                'deleteClassButton', 'fromMaskButton', 'toMaterialsButton', 'importButton', 'exportButton', ...
                'varyColorsCheckBox'};
            enable = isempty(problem);
            for widgetId = 1:numel(widgets)
                handles.(widgets{widgetId}).Enable = char(matlab.lang.OnOffSwitchState(enable));   % a uitable takes 'on'/'off' only
            end
            if ~enable
                handles.infoLabel.Text = problem;
                handles.rangesTable.Data = cell(0, 3);
                handles.classesTable.Data = cell(0, 3);
                removeStyle(handles.classesTable);
                obj.shownRanges = zeros(0, 3);
                obj.shownClasses = cell(0, 1);
                return;
            end

            objectClasses = dataset.labels.objectClasses;
            handles.varyColorsCheckBox.Value = objectClasses.varyColors;
            handles.infoLabel.Text = sprintf(['Dataset %d: model with up to %d objects, the highest index used is %d.\n' ...
                'The class of an index comes from the narrowest range that contains it.'], ...
                obj.mibModel.getActiveId(), dataset.labels.maxMaterials, dataset.labels.materialsCount);

            obj.shownRanges = objectClasses.ranges;
            rangeData = cell(size(obj.shownRanges, 1), 3);
            for rowId = 1:size(obj.shownRanges, 1)
                rangeData{rowId, 1} = obj.shownRanges(rowId, 1);
                rangeData{rowId, 2} = obj.shownRanges(rowId, 2);
                rangeData{rowId, 3} = '';
                if obj.shownRanges(rowId, 3) > 0
                    rangeData{rowId, 3} = objectClasses.names{obj.shownRanges(rowId, 3)};
                end
            end
            handles.rangesTable.Data = rangeData;

            obj.shownClasses = objectClasses.names;
            classColors = objectClasses.toStruct().colors;
            classData = cell(numel(obj.shownClasses), 3);
            for classId = 1:numel(obj.shownClasses)
                classData{classId, 1} = obj.shownClasses{classId};
                classData{classId, 2} = '';
                classData{classId, 3} = nnz(obj.shownRanges(:, 3) == classId);
            end
            handles.classesTable.Data = classData;
            removeStyle(handles.classesTable);
            for classId = 1:numel(obj.shownClasses)
                addStyle(handles.classesTable, uistyle('BackgroundColor', classColors(classId, :)), ...
                    'cell', [classId, 2]);
            end
        end

        function applied = applyClasses(obj, newClasses)
            % APPLYCLASSES - Write a new class table to the active dataset.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      applied = obj.applyClasses(newClasses)
            %
            % Refused (``applied`` false, notice shown) when the labels are
            % locked or the model cannot have object classes. The objects whose
            % class or class colour changed are recoloured
            % (``core.ObjectClasses.repaintChanges``), so the colours follow
            % the classes after every edit. Each edit is one undo step
            % (``MibModel.backup('objectClasses')``: the class table and the
            % colour table, no voxels), so Ctrl+Z in the main window brings
            % back the classes and colours before it. A BigData model writes
            % the table and colours to its store at once. Fires
            % ``UpdateGuiWidgets`` (materials table, this editor) and
            % ``ShowImage``.
            applied = false;
            [dataset, problem] = obj.activeDataset();
            if ~isempty(problem)
                uialert(obj.view.gui, problem, 'Object classes');
                return;
            end
            id = obj.mibModel.getActiveId();
            if strcmp(dataset.getLockedState('labels'), 'locked')
                obj.mibModel.showLockedNotice(id, 'labels', false);
                obj.updateWidgets();
                return;
            end
            obj.mibModel.backup('objectClasses', 0, struct('id', id));
            labels = dataset.labels;
            previousClasses = labels.objectClasses;
            labels.objectClasses = newClasses;
            labels.materialColors = newClasses.repaintChanges(labels.materialColors, previousClasses, labels.materialsCount);
            if isa(labels, 'core.MibBigDataLabels')
                labels.writeMaterialMetadata();
            end
            applied = true;
            notify(obj.mibModel, 'UpdateGuiWidgets');
            notify(obj.mibModel, 'ShowImage');
        end

        function rangesTable_CellEdit(obj, event)
            % RANGESTABLE_CELLEDIT - Write an edited row of the ranges table again.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.rangesTable_CellEdit: triggered\n');
            end
            rowId = event.Indices(1);
            if rowId > size(obj.shownRanges, 1); obj.updateWidgets(); return; end
            rowData = obj.view.handles.rangesTable.Data(rowId, :);
            dataset = obj.activeDataset();
            first = obj.toIndex(rowData{1});
            last = obj.toIndex(rowData{2});
            capacity = dataset.labels.maxMaterials;
            if isnan(first) || isnan(last) || last > capacity
                uialert(obj.view.gui, sprintf('First and Last are whole numbers from 1 to %d, the First not above the Last', capacity), ...
                    'Wrong range');
                obj.updateWidgets();
                return;
            end
            oldRow = obj.shownRanges(rowId, :);
            try
                newClasses = dataset.labels.objectClasses.replaceRange(oldRow(1), oldRow(2), ...
                    first, last, char(rowData{3}));
            catch err
                uialert(obj.view.gui, err.message, 'Wrong range');
                obj.updateWidgets();
                return;
            end
            if ~obj.applyClasses(newClasses); obj.updateWidgets(); end
        end

        function classesTable_CellEdit(obj, event)
            % CLASSESTABLE_CELLEDIT - Rename, merge or remove the edited class.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.classesTable_CellEdit: triggered\n');
            end
            rowId = event.Indices(1);
            if rowId > numel(obj.shownClasses); obj.updateWidgets(); return; end
            dataset = obj.activeDataset();
            newName = strtrim(char(event.NewData));
            if isempty(newName)
                answer = uiconfirm(obj.view.gui, sprintf('Delete class "%s" and all its ranges?', obj.shownClasses{rowId}), ...
                    'Delete class', 'Options', {'Delete', 'Cancel'}, 'DefaultOption', 2, 'CancelOption', 2);
                if ~strcmp(answer, 'Delete'); obj.updateWidgets(); return; end
            end
            newClasses = dataset.labels.objectClasses.renameClass(obj.shownClasses{rowId}, newName);
            if ~obj.applyClasses(newClasses); obj.updateWidgets(); end
        end

        function classesTable_CellSelection(obj, event)
            % CLASSESTABLE_CELLSELECTION - A click on a Color cell picks a new class colour.
            %
            % After the colour dialog the selection moves to the name cell of
            % the row, so the same Color cell can be clicked again. The new
            % colour is stored with the classes and ``applyClasses`` recolours
            % the objects of the class at once, in the stored style
            % ``objectClasses.varyColors`` (the class colour, or a shade per
            % object when "Vary colors per object" is ticked). Objects of other
            % classes keep their colours.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.classesTable_CellSelection: triggered\n');
            end
            if isempty(event.Indices) || event.Indices(end, 2) ~= 2; return; end
            obj.pickClassColor(event.Indices(end, 1));
        end

        function pickClassColor(obj, rowId)
            % PICKCLASSCOLOR - Ask for a new colour of the class in a row of the classes table.
            %
            % Used by a click on the Color cell and by the context menu entry
            % Change color.... After the colour dialog the selection moves to
            % the name cell of the row, so the same Color cell can be clicked
            % again. Cancel changes nothing.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.pickClassColor: triggered\n');
            end
            if isempty(rowId) || rowId > numel(obj.shownClasses); return; end
            className = obj.shownClasses{rowId};
            dataset = obj.activeDataset();
            classColors = dataset.labels.objectClasses.toStruct().colors;
            newColor = uisetcolor(classColors(rowId, :), sprintf('Color of "%s"', className));
            figure(obj.view.gui);
            obj.view.handles.classesTable.Selection = [rowId, 1];
            if isscalar(newColor); return; end    % cancelled
            obj.applyClasses(dataset.labels.objectClasses.setColor(className, newColor));
        end

        function swapClassColors(obj)
            % SWAPCLASSCOLORS - Swap the colours of two classes (context menu of the classes table).
            %
            % Two target rows (``menuRows``) swap with each other; with one,
            % the other class is chosen in a dialog. The objects of both
            % classes are repainted (``applyClasses``), one undo step.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.swapClassColors: triggered\n');
            end
            if isempty(obj.menuRows) || numel(obj.shownClasses) < 2; return; end
            dataset = obj.activeDataset();
            firstName = obj.shownClasses{obj.menuRows(1)};
            if numel(obj.menuRows) >= 2
                secondName = obj.shownClasses{obj.menuRows(2)};
            else
                otherNames = obj.shownClasses(~strcmp(obj.shownClasses, firstName));
                answer = utils.dlgs.inputUniversalDlg(obj.view.gui, '', ...
                    {sprintf('Swap the color of "%s" with:', firstName)}, {[reshape(otherNames, 1, []), {1}]}, ...
                    'Swap colors', struct('WindowWidth', 360));
                if isempty(answer); return; end
                secondName = answer{1};
            end
            objectClasses = dataset.labels.objectClasses;
            classColors = objectClasses.toStruct().colors;
            firstColor = classColors(strcmp(objectClasses.names, firstName), :);
            secondColor = classColors(strcmp(objectClasses.names, secondName), :);
            objectClasses = objectClasses.setColor(firstName, secondColor);
            objectClasses = objectClasses.setColor(secondName, firstColor);
            obj.applyClasses(objectClasses);
        end

        function randomClassColors(obj)
            % RANDOMCLASSCOLORS - Give each target class a random colour (context menu of the classes table).
            %
            % Every row in ``menuRows`` gets its own ``rand(1, 3)`` colour; the
            % objects of those classes are repainted, one undo step.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.randomClassColors: triggered\n');
            end
            if isempty(obj.menuRows); return; end
            dataset = obj.activeDataset();
            objectClasses = dataset.labels.objectClasses;
            for rowId = reshape(obj.menuRows, 1, [])
                objectClasses = objectClasses.setColor(obj.shownClasses{rowId}, rand(1, 3));
            end
            obj.applyClasses(objectClasses);
        end

        function varyColorsCheckBox_ValueChanged(obj)
            % VARYCOLORSCHECKBOX_VALUECHANGED - Recolor the classified objects in the new style.
            %
            % Sets ``objectClasses.varyColors`` from the checkbox and applies
            % the table through ``applyClasses``: ``repaintChanges`` sees the
            % style differ and recolours every object that has a class - with
            % the class colour when unticked, with its own shade of it
            % (``utils.varyObjectColors``) when ticked. Objects without a
            % class keep their colours. One undo step, like every other edit
            % here. The same setting is changed by the colour-wheel context
            % menu of the Segmentation panel (*Object class colors*); the
            % checkbox follows it through ``UpdateGuiWidgets``.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.varyColorsCheckBox_ValueChanged: triggered\n');
            end
            [dataset, problem] = obj.activeDataset();
            if ~isempty(problem); obj.updateWidgets(); return; end
            newClasses = dataset.labels.objectClasses;
            newClasses.varyColors = logical(obj.view.handles.varyColorsCheckBox.Value);
            if ~obj.applyClasses(newClasses); obj.updateWidgets(); end
        end

        function addRange(obj)
            % ADDRANGE - Ask for a range and its class and add it.
            %
            % The default First and Last are the index after the highest one
            % already in a range, so ranges are added one after another
            % (1000-1999, then 2000-...); without ranges, the index of the
            % selected material slot, or the next unused index when Mask or
            % Exterior is selected. The default class is the one selected in
            % the classes table.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.addRange: triggered\n');
            end
            [dataset, problem] = obj.activeDataset();
            if ~isempty(problem); return; end
            existingRanges = dataset.labels.objectClasses.ranges;
            if ~isempty(existingRanges)
                defaultIndex = min(max(existingRanges(:, 2)) + 1, dataset.labels.maxMaterials);
            else
                defaultIndex = dataset.labels.materialsCount + 1;
                if dataset.selectedMaterial > 2
                    slotIndex = str2double(dataset.labels.materialNames{dataset.selectedMaterial - 2});
                    if ~isnan(slotIndex); defaultIndex = slotIndex; end
                end
            end
            defaultClass = '';
            selectedCell = obj.view.handles.classesTable.Selection;
            if ~isempty(selectedCell) && selectedCell(1, 1) <= numel(obj.shownClasses)
                defaultClass = obj.shownClasses{selectedCell(1, 1)};
            end

            prompts = {'First index:'; 'Last index:'; 'Object class:'};
            defAns = {num2str(defaultIndex); num2str(defaultIndex); defaultClass};
            dlgOpt = struct('WindowWidth', 360, 'Focus', 1, 'HeaderLines', 2);
            answer = utils.dlgs.inputUniversalDlg(obj.view.gui, ...
                sprintf('Indices from 1 to %d;\nWhen First = Last names one object', dataset.labels.maxMaterials), ...
                prompts, defAns, 'Add range', dlgOpt);
            if isempty(answer); return; end
            first = obj.toIndex(answer{1});
            last = obj.toIndex(answer{2});
            className = strtrim(answer{3});
            if isnan(first) || isnan(last) || last > dataset.labels.maxMaterials || isempty(className)
                uialert(obj.view.gui, sprintf(['First and Last are whole numbers from 1 to %d, the First not above the Last.\n' ...
                    'The class needs a name'], dataset.labels.maxMaterials), 'Add range');
                return;
            end
            try
                newClasses = dataset.labels.objectClasses.assign(first, last, className);
            catch err
                uialert(obj.view.gui, err.message, 'Add range');
                return;
            end
            obj.applyClasses(newClasses);
        end

        function deleteRanges(obj)
            % DELETERANGES - Remove the selected rows of the ranges table, after a confirmation.
            %
            % The question names the range when one is selected, otherwise
            % gives the number. The indices of a deleted range go back to the
            % range around it, or lose their class (``removeRange``).
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.deleteRanges: triggered\n');
            end
            rows = obj.view.handles.rangesTable.Selection;
            rows = rows(rows <= size(obj.shownRanges, 1));
            if isempty(rows)
                uialert(obj.view.gui, 'Select the ranges to delete in the table first', 'Delete range', 'Icon', 'info');
                return;
            end
            if isscalar(rows)
                rangeRow = obj.shownRanges(rows, :);
                className = 'no class';
                if rangeRow(3) > 0; className = sprintf('"%s"', obj.shownClasses{rangeRow(3)}); end
                question = sprintf('Delete the range %d-%d (%s)?', rangeRow(1), rangeRow(2), className);
            else
                question = sprintf('Delete the %d selected ranges?', numel(rows));
            end
            answer = uiconfirm(obj.view.gui, ...
                sprintf('%s\nThe indices go back to the range around them, or lose their class.', question), ...
                'Delete range', 'Options', {'Delete', 'Cancel'}, 'DefaultOption', 2, 'CancelOption', 2);
            if ~strcmp(answer, 'Delete'); return; end
            dataset = obj.activeDataset();
            newClasses = dataset.labels.objectClasses;
            for rowId = reshape(rows, 1, [])
                newClasses = newClasses.removeRange(obj.shownRanges(rowId, 1), obj.shownRanges(rowId, 2));
            end
            obj.applyClasses(newClasses);
        end

        function deleteClasses(obj)
            % DELETECLASSES - Remove the selected classes with all their ranges.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.deleteClasses: triggered\n');
            end
            selectedCells = obj.view.handles.classesTable.Selection;     % [row column] per selected cell
            rows = [];
            if ~isempty(selectedCells); rows = unique(selectedCells(:, 1)); end
            rows = rows(rows <= numel(obj.shownClasses));
            if isempty(rows)
                uialert(obj.view.gui, 'Select the classes to delete in the table first', 'Delete class', 'Icon', 'info');
                return;
            end
            classNames = obj.shownClasses(rows);
            answer = uiconfirm(obj.view.gui, sprintf('Delete %s with all their ranges?', ...
                strjoin(strcat('"', classNames, '"'), ', ')), ...
                'Delete class', 'Options', {'Delete', 'Cancel'}, 'DefaultOption', 2, 'CancelOption', 2);
            if ~strcmp(answer, 'Delete'); return; end
            dataset = obj.activeDataset();
            newClasses = dataset.labels.objectClasses;
            for classId = 1:numel(classNames)
                newClasses = newClasses.renameClass(classNames{classId}, '');
            end
            obj.applyClasses(newClasses);
        end

        function helpButton_Callback(obj)
            % HELPBUTTON_CALLBACK - Open the documentation of object classes.
            if obj.mibModel.preferences.System.DeveloperMode
                fprintf('controllers.ObjectClassesEditor.helpButton_Callback: triggered\n');
            end
            helpFilePath = fullfile(fileparts(obj.mibModel.mibPath), 'docs', 'html', 'user-interface', ...
                'ribbon', 'model', 'object-classes.html');
            utils.openHelpPage(helpFilePath, ...
                'http://mib.helsinki.fi/help/main3/user-interface/ribbon/model/object-classes.html');
        end

        % signatures of the methods in separate files
        importClasses(obj)
        exportClasses(obj)
        classesFromLayer(obj)
        convertToMaterials(obj)
    end

    methods (Static)
        function index = toIndex(value)
            % TOINDEX - A table cell or text as a positive whole number, NaN otherwise.
            if ischar(value) || isstring(value); value = str2double(value); end
            if ~isnumeric(value) || ~isscalar(value) || value < 1 || value ~= round(value)
                index = NaN;
            else
                index = double(value);
            end
        end
    end
end
