function [chosenTileSets, sectionThickness, tileChoice] = selectMapsTileSetsDlg(ParentFigure, project, defaults)
% SELECTMAPSTILESETSDLG - Choose the tile sets of a Thermo Fisher Maps project to stitch or to open.
%
% Syntax:
%   .. code-block:: matlab
%
%      [chosenTileSets, sectionThickness] = utils.dlgs.selectMapsTileSetsDlg(ParentFigure, project)
%      [chosenTileSets, sectionThickness, tileChoice] = utils.dlgs.selectMapsTileSetsDlg(ParentFigure, project, defaults)
%
% Modal window with the groups and tile sets of the project as a checkbox tree on
% the left and the chosen ones as an ordered table on the right. The table order is
% the order of the sections in the stack.
%
% Many tile sets are ticked as a range, in the order the tree shows them: tick (or
% untick) the first, then hold Shift and tick the last - every tile set between them
% takes the same state. The right-click menu of the tree does the same from the
% clicked tile set or group (*Tick from <first> to here*, *Untick from ...*), can
% move the start of the range (*Start a range here*), and unticks everything. The
% start of the range is the tile set ticked or unticked last, shown in bold.
%
% The table is kept in natural order of the names while tile sets are ticked one by
% one. Once it has been reordered by hand the order is left alone and further tile
% sets are added at the end, until *Sort by name* is pressed.
%
% Continue is disabled, with the reason below the table, for a choice that
% :func:`utils.stitch.buildLayoutMaps` would refuse: different pixel sizes or pixel
% formats, several channels or time frames, or a multi-plane tile set (a volume
% already) together with another one. Two things are only pointed out:
%
% - missing section numbers, because the stack closes the gap;
% - tile sets without a stitch made in Maps, because the stitch is then used for none
%   of them.
%
% Section numbers are read from the first number in the names that differs between
% the chosen tile sets (``082`` in ``Cr02-s-082``, ``152`` in ``O-s-152-15nm``), and
% only when all of them are in one group. A regular step other than 1 is no gap.
%
% **Opening instead of stitching** (``defaults.purpose = 'open'``, used when a
% ``MapsProject.xml`` is opened from Directory contents): the tiles are loaded as a
% plain stack, one image per slice, so the stitching checks do not apply. The window
% then asks which tiles become slices - every tile of each tile set, or the tile at
% one row and column of each, which follows one place through the sections - and
% the button reads *Open*. Open is disabled only for a choice that cannot form one
% stack: different pixel sizes or pixel formats, several channels or time frames,
% or no tile at the chosen row and column. A multi-plane tile set is allowed here;
% each tile then contributes its planes in order. The Maps stitch is irrelevant, so
% the *Stitched* column and its note are left out; the note counts the slices
% instead.
%
% Input Arguments:
%   - **ParentFigure** - handle of the window to centre on, ``[]`` for none
%   - **project** - [struct] as returned by :func:`utils.stitch.readMapsProject`
%   - **defaults** *(optional)* - [struct] the choice to start from:
%
%     - ``.tileSets`` - [char] as ``chosenTileSets``; names the project does not have
%       are ignored
%     - ``.sectionThickness`` - [double] um (default: ``0``)
%     - ``.purpose`` - [char] ``'stitch'`` (default) or ``'open'``, see above
%     - ``.tileChoice`` - [struct] as the output, the choice to start from in
%       ``'open'`` mode (default: every tile)
%
% Output Arguments:
%   - **chosenTileSets** - [char] one name per line in stack order, the form of
%     ``BatchOpt.MapsTileSets``. A whole group in natural order is returned as the name
%     of the group. ``''`` when cancelled
%   - **sectionThickness** - [double] distance between the sections of a stack, um;
%     ``0`` = same as the pixel size
%   - **tileChoice** - [struct] which tiles become slices in ``'open'`` mode:
%     ``.mode`` ``'all'`` (every tile, row by row) or ``'single'`` (one tile of each
%     tile set), and ``.row`` / ``.col`` (1-based) of that tile. In ``'stitch'`` mode
%     always every tile
%
% **Example**
%
%   .. code-block:: matlab
%
%      project = utils.stitch.readMapsProject('D:\session\MapsProject.xml');
%      [tileSets, thickness] = utils.dlgs.selectMapsTileSetsDlg(obj.view.gui, project);
%      if isempty(tileSets); return; end
%
% See also utils.stitch.matchMapsTileSets, utils.stitch.buildLayoutMaps

arguments
    ParentFigure
    project struct
    defaults struct = struct()
end

if ~isfield(defaults, 'tileSets');         defaults.tileSets = ''; end
if ~isfield(defaults, 'sectionThickness'); defaults.sectionThickness = 0; end
if ~isfield(defaults, 'purpose');          defaults.purpose = 'stitch'; end
if ~isfield(defaults, 'tileChoice');       defaults.tileChoice = struct(); end
if ~isfield(defaults.tileChoice, 'mode');  defaults.tileChoice.mode = 'all'; end
if ~isfield(defaults.tileChoice, 'row');   defaults.tileChoice.row = 1; end
if ~isfield(defaults.tileChoice, 'col');   defaults.tileChoice.col = 1; end
isOpening = strcmp(defaults.purpose, 'open');

chosenTileSets   = '';
sectionThickness = defaults.sectionThickness;
tileChoice       = struct('mode', 'all', 'row', 1, 'col', 1);
tileSets  = project.tileSets;
allPaths  = {tileSets.path};
chosenIdx = utils.stitch.matchMapsTileSets(project, defaults.tileSets);   % into tileSets, stack order
isOrderedByHand = ~isequal(chosenIdx, sortByName(chosenIdx));

%% Window
windowSize = [1060, 620];
fig = uifigure('Name', sprintf('Maps project: %s', project.name), 'Tag', 'selectMapsTileSetsDlg');
position = fig.Position;
topLeft = dlgCenterOnParent(dlgResolveParent(ParentFigure, []), windowSize(1), windowSize(2));
if ~isempty(topLeft); position(1:2) = topLeft; end
fig.Position = [position(1:2), windowSize];
iconFile = fullfile(dlgResolveMibDir(''), 'assets', 'icons', 'mib_icon_16px.png');
if isfile(iconFile); fig.Icon = iconFile; end
palette = utils.themeColors(fig);
rowHeight = dlgRowHeight(fig);

% Row 4 holds the choice of tiles, which only opening has.
tileRowHeight = 0;
if isOpening; tileRowHeight = rowHeight + 4; end
mainGrid = uigridlayout(fig, [6 2], ...
    'RowHeight', {rowHeight, '1x', rowHeight + 4, tileRowHeight, 3 * rowHeight, rowHeight + 4}, ...
    'ColumnWidth', {'2x', '3x'}, 'Padding', [12 10 12 10], 'RowSpacing', 8, 'ColumnSpacing', 12);
actionText = 'stitch';
if isOpening; actionText = 'open as a stack'; end
uilabel(mainGrid, 'Text', sprintf('Tick the tile sets or groups to %s', actionText), 'FontWeight', 'bold');
uilabel(mainGrid, 'Text', 'Chosen tile sets, in the order of the stack', 'FontWeight', 'bold');

tileSetTree = uitree(mainGrid, 'checkbox', 'Tag', 'tileSetTree', ...
    'Tooltip', 'Shift + tick: tick or untick all tile sets from the last one ticked; right-click for more', ...
    'CheckedNodesChangedFcn', @(~, event) treeChecked(event));
tileSetTree.Layout.Row = [2 5];
tileSetTree.Layout.Column = 1;
leafNodes = fillTree();
treeOrder = leavesUnder(tileSetTree);   % tile set indices in the order the tree shows them
rangeStart = [];                        % tile set a range starts from: the last one (un)ticked
rangeStartStyle = uistyle('FontWeight', 'bold');
clickedNode = [];                       % node under the right-click

treeMenu = uicontextmenu(fig, 'ContextMenuOpeningFcn', @(~, event) treeMenuOpening(event));
rangeStartMenu = uimenu(treeMenu, 'Text', 'Start a range here', 'Tag', 'rangeStartMenu', ...
    'MenuSelectedFcn', @(~, ~) startRangeAtClicked());
tickRangeMenu = uimenu(treeMenu, 'Text', 'Tick from the range start to here', 'Tag', 'tickRangeMenu', ...
    'Separator', 'on', 'MenuSelectedFcn', @(~, ~) tickRange(true));
untickRangeMenu = uimenu(treeMenu, 'Text', 'Untick from the range start to here', 'Tag', 'untickRangeMenu', ...
    'MenuSelectedFcn', @(~, ~) tickRange(false));
untickAllMenu = uimenu(treeMenu, 'Text', 'Untick all', 'Tag', 'untickAllMenu', 'Separator', 'on', ...
    'MenuSelectedFcn', @(~, ~) applyTicks([]));
tileSetTree.ContextMenu = treeMenu;

sectionTable = uitable(mainGrid, 'Tag', 'sectionTable', ...
    'ColumnName', {'Tile set', 'Grid', 'Planes', 'Pixel, um', 'Stitched'}, ...
    'ColumnWidth', {'auto', 55, 55, 70, 65}, 'SelectionType', 'row', 'Multiselect', 'on', ...
    'Tooltip', 'Stitched: whether the tile set was stitched in Maps', ...
    'SelectionChangedFcn', @(~, ~) updateButtons());
if isOpening
    sectionTable.ColumnName = {'Tile set', 'Grid', 'Planes', 'Pixel, um'};
    sectionTable.ColumnWidth = {'auto', 55, 55, 70};
    sectionTable.Tooltip = '';
end
sectionTable.Layout.Row = 2;
sectionTable.Layout.Column = 2;

orderGrid = uigridlayout(mainGrid, [1 6], 'Padding', [0 0 0 0], 'ColumnSpacing', 6, ...
    'ColumnWidth', {80, 85, 75, 95, '1x', 80});
orderGrid.Layout.Row = 3;
orderGrid.Layout.Column = 2;
moveUpButton = uibutton(orderGrid, 'Text', 'Move up', 'Tag', 'moveUpButton', ...
    'Tooltip', 'Move the selected rows towards the start of the stack', 'ButtonPushedFcn', @(~, ~) moveRows(-1));
moveDownButton = uibutton(orderGrid, 'Text', 'Move down', 'Tag', 'moveDownButton', ...
    'Tooltip', 'Move the selected rows towards the end of the stack', 'ButtonPushedFcn', @(~, ~) moveRows(1));
removeButton = uibutton(orderGrid, 'Text', 'Remove', 'Tag', 'removeButton', ...
    'Tooltip', 'Take the selected rows out of the stack', 'ButtonPushedFcn', @(~, ~) removeRows());
sortButton = uibutton(orderGrid, 'Text', 'Sort by name', 'Tag', 'sortButton', ...
    'Tooltip', 'Order the stack by the numbers in the names', 'ButtonPushedFcn', @(~, ~) sortRows());
thicknessLabel = uilabel(orderGrid, 'Text', 'Section thickness, um:', 'HorizontalAlignment', 'right');
thicknessField = uieditfield(orderGrid, 'numeric', 'Tag', 'thicknessField', 'Limits', [0 Inf], ...
    'Value', max(0, defaults.sectionThickness), ...
    'Tooltip', 'Distance between the sections of the stack; 0 = same as the pixel size');

tileModeDropdown = [];
rowSpinner = [];
colSpinner = [];
if isOpening
    tileGrid = uigridlayout(mainGrid, [1 6], 'Padding', [0 0 0 0], 'ColumnSpacing', 6, ...
        'ColumnWidth', {45, 190, 35, 60, 55, 60});
    tileGrid.Layout.Row = 4;
    tileGrid.Layout.Column = 2;
    uilabel(tileGrid, 'Text', 'Slices:', 'HorizontalAlignment', 'right');
    tileModeDropdown = uidropdown(tileGrid, 'Tag', 'tileModeDropdown', ...
        'Items', {'Every tile of each tile set', 'One tile of each tile set'}, ...
        'ItemsData', {'all', 'single'}, 'Value', defaults.tileChoice.mode, ...
        'Tooltip', 'Every tile: all tiles, row by row; one tile: the same place through the sections', ...
        'ValueChangedFcn', @(~, ~) showChoice(sectionTable.Selection));
    uilabel(tileGrid, 'Text', 'Row:', 'HorizontalAlignment', 'right');
    rowSpinner = uispinner(tileGrid, 'Tag', 'rowSpinner', 'Limits', [1 Inf], 'RoundFractionalValues', 'on', ...
        'Value', max(1, defaults.tileChoice.row), 'Tooltip', 'Row of the tile in the grid, from the top', ...
        'ValueChangedFcn', @(~, ~) showChoice(sectionTable.Selection));
    uilabel(tileGrid, 'Text', 'Column:', 'HorizontalAlignment', 'right');
    colSpinner = uispinner(tileGrid, 'Tag', 'colSpinner', 'Limits', [1 Inf], 'RoundFractionalValues', 'on', ...
        'Value', max(1, defaults.tileChoice.col), 'Tooltip', 'Column of the tile in the grid, from the left', ...
        'ValueChangedFcn', @(~, ~) showChoice(sectionTable.Selection));
end

messageLabel = uilabel(mainGrid, 'Text', '', 'Tag', 'messageLabel', 'WordWrap', 'on', 'VerticalAlignment', 'top');
messageLabel.Layout.Row = 5;
messageLabel.Layout.Column = 2;

buttonGrid = uigridlayout(mainGrid, [1 3], 'ColumnWidth', {'1x', 100, 100}, 'Padding', [0 0 0 0]);
buttonGrid.Layout.Row = 6;
buttonGrid.Layout.Column = [1 2];
acceptText = 'Continue';
if isOpening; acceptText = 'Open'; end
continueButton = uibutton(buttonGrid, 'Text', acceptText, 'Tag', 'continueButton', ...
    'BackgroundColor', palette.dialogAction, 'ButtonPushedFcn', @(~, ~) accept());
continueButton.Layout.Column = 2;
cancelButton = uibutton(buttonGrid, 'Text', 'Cancel', 'Tag', 'cancelButton', ...
    'BackgroundColor', palette.dialogClose, 'ButtonPushedFcn', @(~, ~) delete(fig));
cancelButton.Layout.Column = 3;

fig.WindowKeyPressFcn = @(~, event) keyPressed(event);
showChoice([]);
fig.WindowStyle = 'modal';
focus(tileSetTree);
waitfor(fig);

    % =====================================================================
    function leaves = fillTree()
        % FILLTREE - One node per group and tile set; leaves(k) shows tileSets(k).
        leaves = gobjects(1, numel(tileSets));
        groupNodes = dictionary(string.empty, matlab.ui.container.TreeNode.empty);
        [~, order] = ismember(utils.stitch.naturalSortFiles(allPaths), allPaths);
        for setIdx = order(:)'
            tileSet = tileSets(setIdx);
            parentNode = tileSetTree;
            for level = 1:numel(tileSet.groups)
                groupPath = strjoin(tileSet.groups(1:level), '\');
                if ~isKey(groupNodes, groupPath)
                    numInside = nnz(startsWith(allPaths, [groupPath, '\']));
                    groupNodes(groupPath) = uitreenode(parentNode, 'NodeData', [], ...
                        'Text', sprintf('%s  (%d)', tileSet.groups{level}, numInside));
                end
                parentNode = groupNodes(groupPath);
            end
            leaves(setIdx) = uitreenode(parentNode, 'Text', tileSet.name, 'NodeData', setIdx);
        end
        % Open the levels that offer no choice, down to the first list of groups.
        node = tileSetTree;
        while isscalar(node.Children) && ~isempty(node.Children.Children)
            node = node.Children;
            expand(node);
        end
    end

    % =====================================================================
    function order = leavesUnder(node)
        % LEAVESUNDER - Tile set indices below a node (itself for a tile set), top to bottom.
        if ~isa(node, 'matlab.ui.container.CheckBoxTree') && ~isempty(node.NodeData)
            order = node.NodeData;
            return;
        end
        order = [];
        for child = reshape(node.Children, 1, [])
            order = [order, leavesUnder(child)]; %#ok<AGROW> a few hundred tile sets at most
        end
    end

    % =====================================================================
    function treeChecked(event)
        % TREECHECKED - Take over what is ticked; with Shift, tick the whole range.
        checkedIdx = [];
        if ~isempty(tileSetTree.CheckedNodes); checkedIdx = [tileSetTree.CheckedNodes.NodeData]; end
        changedIdx = [];
        if ~isempty(event)
            changedIdx = setxor(nodeIndices(event.LeafCheckedNodes), nodeIndices(event.PreviousLeafCheckedNodes));
        end
        if isscalar(changedIdx)
            % fig.CurrentModifier: a dialog of its own, MibController does not see its keys
            if ~isempty(rangeStart) && any(strcmp(fig.CurrentModifier, 'shift'))
                range = rangeTo(changedIdx);
                if ismember(changedIdx, checkedIdx)
                    checkedIdx = union(checkedIdx, range);
                else
                    checkedIdx = setdiff(checkedIdx, range);
                end
            end
            setRangeStart(changedIdx);
        end
        applyTicks(checkedIdx);
    end

    % =====================================================================
    function indices = nodeIndices(nodes)
        indices = [];
        if ~isempty(nodes); indices = [nodes.NodeData]; end   % groups carry no index
    end

    % =====================================================================
    function applyTicks(checkedIdx)
        % APPLYTICKS - Take over what is ticked, keeping the order of the rest.
        chosenIdx = [chosenIdx(ismember(chosenIdx, checkedIdx)), sortByName(setdiff(checkedIdx, chosenIdx))];
        if ~isOrderedByHand; chosenIdx = sortByName(chosenIdx); end
        showChoice([]);
    end

    % =====================================================================
    function range = rangeTo(setIdx)
        % RANGETO - Tile sets shown from the range start to setIdx (one or several), both included.
        positions = find(ismember(treeOrder, [rangeStart, reshape(setIdx, 1, [])]));
        range = treeOrder(min(positions):max(positions));
    end

    % =====================================================================
    function setRangeStart(setIdx)
        % SETRANGESTART - Remember where a range starts and show it in bold.
        if ~isempty(rangeStart); removeStyle(tileSetTree); end
        rangeStart = setIdx;
        addStyle(tileSetTree, rangeStartStyle, 'node', leafNodes(setIdx));
    end

    % =====================================================================
    function treeMenuOpening(event)
        % TREEMENUOPENING - Fit the menu to the node under the mouse.
        clickedNode = [];
        try
            clickedNode = event.InteractionInformation.Node;
        catch
        end
        onNode = ~isempty(clickedNode);
        rangeStartMenu.Enable = onNode && ~isempty(clickedNode.NodeData);
        tickRangeMenu.Enable = onNode && ~isempty(rangeStart);
        untickRangeMenu.Enable = tickRangeMenu.Enable;
        startName = 'the range start';
        if ~isempty(rangeStart); startName = tileSets(rangeStart).name; end
        tickRangeMenu.Text = sprintf('Tick from %s to here', startName);
        untickRangeMenu.Text = sprintf('Untick from %s to here', startName);
        untickAllMenu.Enable = ~isempty(chosenIdx);
    end

    % =====================================================================
    function startRangeAtClicked()
        % STARTRANGEATCLICKED - Nested, not an anonymous function: that would keep
        % clickedNode as it was when the menu was built.
        setRangeStart(clickedNode.NodeData);
    end

    % =====================================================================
    function tickRange(state)
        % TICKRANGE - Tick or untick from the range start to the right-clicked node.
        range = rangeTo(leavesUnder(clickedNode));
        if state
            applyTicks(union(chosenIdx, range));
        else
            applyTicks(setdiff(chosenIdx, range));
        end
    end

    % =====================================================================
    function moveRows(direction)
        % MOVEROWS - Shift the selected rows by one, as a block at the ends.
        rows = reshape(sort(sectionTable.Selection(:)), 1, []);
        if direction > 0; rows = flip(rows); end
        limit = 1;
        if direction > 0; limit = numel(chosenIdx); end
        newRows = rows;
        for n = 1:numel(rows)
            if rows(n) == limit
                limit = limit - direction;      % this row stays, the next stops behind it
                continue;
            end
            newRows(n) = rows(n) + direction;
            chosenIdx([rows(n), newRows(n)]) = chosenIdx([newRows(n), rows(n)]);
        end
        isOrderedByHand = true;
        showChoice(sort(newRows));
    end

    % =====================================================================
    function removeRows()
        chosenIdx(sectionTable.Selection) = [];
        showChoice([]);
    end

    % =====================================================================
    function sortRows()
        chosenIdx = sortByName(chosenIdx);
        isOrderedByHand = false;
        showChoice([]);
    end

    % =====================================================================
    function sorted = sortByName(setIdx)
        % SORTBYNAME - Natural order of the paths, as a group is expanded.
        sorted = reshape(setIdx, 1, []);
        if numel(sorted) < 2; return; end
        [~, sorted] = ismember(utils.stitch.naturalSortFiles(allPaths(sorted)), allPaths);
        sorted = sorted(:)';
    end

    % =====================================================================
    function showChoice(selectedRows)
        % SHOWCHOICE - Bring every widget in line with chosenIdx.
        checkedNodes = [];                      % the tree refuses an empty leafNodes(...)
        if ~isempty(chosenIdx); checkedNodes = leafNodes(chosenIdx); end
        tileSetTree.CheckedNodes = checkedNodes;
        chosen = tileSets(chosenIdx);
        tableData = cell(numel(chosen), 5);
        for row = 1:numel(chosen)
            % A single tile has no seams, so there is nothing to be stitched.
            stitchedText = 'no';
            if ~isempty(chosen(row).stitchingPath); stitchedText = 'yes'; end
            if isscalar(chosen(row).tiles); stitchedText = '-'; end
            tableData(row, :) = {chosen(row).path, sprintf('%d x %d', chosen(row).rows, chosen(row).cols), ...
                numel(chosen(row).planes), sprintf('%g', chosen(row).pixelSizeUm), stitchedText};
        end
        if isOpening; tableData = tableData(:, 1:4); end
        sectionTable.Data = tableData;
        sectionTable.Selection = selectedRows;

        if isOpening
            isSingle = strcmp(tileModeDropdown.Value, 'single');
            rowSpinner.Enable = isSingle;
            colSpinner.Enable = isSingle;
            if ~isempty(chosen)
                % The largest grid bounds the spinners; a smaller one may lack the tile.
                rowSpinner.Limits = [1, max(1, max([chosen.rows]))];
                colSpinner.Limits = [1, max(1, max([chosen.cols]))];
            end
            [problem, note] = reviewOpening(chosen, currentTileChoice());
        else
            [problem, note] = reviewChoice(chosen);
        end
        messageLabel.Text = [problem, note];
        continueButton.Enable = isempty(problem);
        thicknessField.Enable = numel(chosen) > 1;
        thicknessLabel.Enable = numel(chosen) > 1;
        updateButtons();
    end

    % =====================================================================
    function updateButtons()
        hasSelection = ~isempty(sectionTable.Selection);
        moveUpButton.Enable   = hasSelection;
        moveDownButton.Enable = hasSelection;
        removeButton.Enable   = hasSelection;
        sortButton.Enable     = numel(chosenIdx) > 1;
    end

    % =====================================================================
    function keyPressed(event)
        if strcmp(event.Key, 'escape')
            delete(fig);
        elseif strcmp(event.Key, 'return') && continueButton.Enable
            focus(continueButton);              % commits a thickness still being typed
            pause(0.1);
            if isvalid(fig); accept(); end
        end
    end

    % =====================================================================
    function choice = currentTileChoice()
        choice = struct('mode', 'all', 'row', 1, 'col', 1);
        if ~isOpening; return; end
        choice.mode = tileModeDropdown.Value;
        choice.row  = rowSpinner.Value;
        choice.col  = colSpinner.Value;
    end

    % =====================================================================
    function accept()
        sectionThickness = thicknessField.Value;
        tileChoice = currentTileChoice();
        chosenTileSets = strjoin(allPaths(chosenIdx), newline);
        groups = tileSets(chosenIdx(1)).groups;
        for level = numel(groups):-1:1
            groupPath = strjoin(groups(1:level), '\');
            if numel(chosenIdx) > 1 && isequal(utils.stitch.matchMapsTileSets(project, groupPath), chosenIdx)
                chosenTileSets = groupPath;
                break;
            end
        end
        delete(fig);
    end

end

% =========================================================================
function [problem, note] = reviewChoice(chosen)
% REVIEWCHOICE - Why the choice cannot be stitched ('' when it can), and what to
% know about it otherwise.
problem = '';
note = '';
if isempty(chosen)
    problem = 'Nothing is chosen yet.';
    return;
end

numPlanes  = arrayfun(@(tileSet) numel(tileSet.planes), chosen);
pixelSizes = [chosen.pixelSizeUm];
if any([chosen.numChannels] > 1 | [chosen.numTimeFrames] > 1)
    problem = 'Tile sets with several channels or time frames cannot be stitched.';
elseif numel(chosen) > 1 && any(numPlanes > 1)
    problem = 'A tile set with several planes is a volume already and has to be stitched alone.';
elseif any(abs(pixelSizes - pixelSizes(1)) > 1e-3 * pixelSizes(1))
    problem = 'The chosen tile sets have different pixel sizes and cannot form one stack.';
elseif ~isscalar(unique({chosen.pixelFormat}))
    problem = 'The chosen tile sets have different pixel formats and cannot form one stack.';
end
if ~isempty(problem); return; end

if numel(chosen) > 1; note = sprintf('%d sections. ', numel(chosen)); end
note = [note, describeGaps(chosen)];
isUnstitched = cellfun(@isempty, {chosen.stitchingPath}) & arrayfun(@(tileSet) numel(tileSet.tiles) > 1, chosen);
if any(isUnstitched)
    note = sprintf(['%s%d of %d tile sets were not stitched in Maps, so MIB will measure ' ...
        'the overlaps of all of them.'], note, nnz(isUnstitched), numel(chosen));
end
end

% =========================================================================
function [problem, note] = reviewOpening(chosen, tileChoice)
% REVIEWOPENING - As reviewChoice, for tiles opened as a plain stack: only what
% cannot form one stack is a problem, and the note counts the slices.
problem = '';
note = '';
if isempty(chosen)
    problem = 'Nothing is chosen yet.';
    return;
end

pixelSizes = [chosen.pixelSizeUm];
if any([chosen.numChannels] > 1 | [chosen.numTimeFrames] > 1)
    problem = 'Tile sets with several channels or time frames cannot be opened as a stack.';
elseif any(abs(pixelSizes - pixelSizes(1)) > 1e-3 * pixelSizes(1))
    problem = 'The chosen tile sets have different pixel sizes and cannot form one stack.';
elseif ~isscalar(unique({chosen.pixelFormat}))
    problem = 'The chosen tile sets have different pixel formats and cannot form one stack.';
end
if ~isempty(problem); return; end

numPlanes = arrayfun(@(tileSet) numel(tileSet.planes), chosen);
if strcmp(tileChoice.mode, 'single')
    hasTile = arrayfun(@(tileSet) any([tileSet.tiles.row] == tileChoice.row & ...
        [tileSet.tiles.col] == tileChoice.col), chosen);
    if ~any(hasTile)
        problem = sprintf('None of the chosen tile sets has a tile at row %d, column %d.', ...
            tileChoice.row, tileChoice.col);
        return;
    end
    numSlices = sum(numPlanes(hasTile));
    if ~all(hasTile)
        note = sprintf('%d of %d tile sets have no tile at row %d, column %d and are left out. ', ...
            nnz(~hasTile), numel(chosen), tileChoice.row, tileChoice.col);
    end
else
    numSlices = sum(arrayfun(@(tileSet) numel(tileSet.tiles), chosen) .* numPlanes);
end
note = sprintf('%d slices. %s%s', numSlices, note, describeGaps(chosen));
end

% =========================================================================
function text = describeGaps(chosen)
% DESCRIBEGAPS - The section numbers missing between the chosen ones, '' if none.
text = '';
groupNames = arrayfun(@(tileSet) strjoin(tileSet.groups, '\'), chosen, 'UniformOutput', false);
if numel(chosen) < 3 || ~isscalar(unique(groupNames)); return; end

numberTexts = regexp({chosen.name}, '\d+', 'match');
for position = 1:min(cellfun(@numel, numberTexts))
    numbers = unique(cellfun(@(texts) str2double(texts{position}), numberTexts));
    if ~isscalar(numbers); break; end           % the first number that differs
end
if min(cellfun(@numel, numberTexts)) == 0 || isscalar(numbers); return; end

step = mode(diff(numbers));
missing = setdiff(numbers(1):step:numbers(end), numbers);
if isempty(missing) || any(mod(diff(numbers), step)); return; end
if numel(missing) > 10
    text = 'The section numbers are not consecutive; the gaps are closed in the stack. ';
else
    text = sprintf('Missing in the series: %s; the gap is closed in the stack. ', ...
        strjoin(compose('%d', missing), ', '));
end
end
