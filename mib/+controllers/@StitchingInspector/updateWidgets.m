function updateWidgets(obj)
% UPDATEWIDGETS - Refresh the seam table, mini-map and status from the edges.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.updateWidgets()
%
% Table rows follow ``obj.visibleRanking`` (worst first, filtered to the
% current fix mode: in-plane x/y seams in Fix XY, cross-layer z seams in Fix
% Z). Row background colour encodes the seam score (red → green), the seam on
% screen is white bold on blue (:meth:`markCurrentSeamRow`); the mini-map
% is redrawn to match. In Fix Z without any cross-layer seam the table lists
% the mosaic slice boundaries instead (:meth:`syncSliceBoundaryTable`).
%

if ~obj.dataValid()
    % A layout rebuild or edge reset in the Stitching window invalidated this
    % review session - nothing sensible left to show.
    if obj.hasWidget('statusLabel')
        obj.view.handles.statusLabel.Text = 'Edges were reset in the Stitching window - close and reopen the inspector.';
    end
    return;
end

edges = obj.stitching.edges;
positions = obj.stitching.positions;

% ---- seam table -----------------------------------------------------------
if obj.listsSliceBoundaries()
    obj.syncSliceBoundaryTable();
elseif obj.hasWidget('seamTable') && obj.isSectionLayout()
    fillSectionTable(obj, edges, positions);
elseif obj.hasWidget('seamTable')
    seamTable = obj.view.handles.seamTable;
    visibleRanking = obj.visibleRanking();
    numEdges = numel(visibleRanking);
    tableData = cell(numEdges, 6);
    for rankPos = 1:numEdges
        k = visibleRanking(rankPos);
        e = edges(k);
        residual = (positions(e.j, 1:2) - positions(e.i, 1:2)) - e.measured(1:2);
        % One combined identifier per seam: the axis plus the two tiles it
        % joins - 'X (2-3)' / 'Y (3-6)' for in-plane seams, 'Z (8-9)' for
        % cross-layer ones. Folding the tile pair in here keeps a long ranked
        % list scannable and drops the need for a separate Tiles column.
        tableData{rankPos, 1} = sprintf('%s (%d-%d)', upper(e.direction), e.i, e.j);
        if isempty(e.seamScore) || isnan(e.seamScore)
            tableData{rankPos, 2} = NaN;
        else
            tableData{rankPos, 2} = round(e.seamScore, 3);
        end
        tableData{rankPos, 3} = round(norm(residual), 2);
        tableData{rankPos, 4} = round(e.quality, 2);
        tableData{rankPos, 5} = char(e.source);
        if e.valid
            tableData{rankPos, 6} = 'yes';
        else
            tableData{rankPos, 6} = 'EXCLUDED';
        end
    end
    seamTable.Data = tableData;
    seamTable.ColumnName = {'Seam', 'Seam score', 'Residual px', 'Quality', 'Source', 'Used'};
    % Give the merged Seam column room for 'X (2-3)'; the rest size to content.
    seamTable.ColumnWidth = {80, 'auto', 'auto', 'auto', 'auto', 'auto'};

    % Score-coloured row backgrounds (best-effort; harmless if unsupported).
    % The pale colours are kept in both themes, because they match the mini-map tiles;
    % the font is pinned to black, as the dark theme's auto font is near-white
    colorRowsByScore(seamTable, edges(visibleRanking));
end
obj.markCurrentSeamRow();   % the score colours hide the selection highlight

% ---- status line ----------------------------------------------------------
if obj.hasWidget('statusLabel')
    numReviewed = nnz(ismember({edges.source}, {'confirmed', 'user'}));
    numExcluded = nnz(~[edges.valid]);
    scores = [edges(logical([edges.valid])).seamScore];
    scores = scores(~isnan(scores));
    % No scores at all means the scoring pass never ran or was cancelled (which
    % clears the partial result) - say so rather than print "worst score NaN".
    if isempty(scores)
        worstScoreText = 'not checked';
    else
        worstScoreText = sprintf('%.2f', min(scores));
    end
    obj.view.handles.statusLabel.Text = sprintf( ...
        '%d seams | %d reviewed | %d excluded | worst score %s', ...
        numel(edges), numReviewed, numExcluded, worstScoreText);
end

% ---- exclude button state -------------------------------------------------
% The table says EXCLUDED in the Used column, but the button itself must show
% it too - otherwise its toggle behaviour is invisible until you press it.
obj.refreshExcludeButton();

obj.renderMiniMap();

end

% =====================================================================
function fillSectionTable(obj, edges, positions)
% FILLSECTIONTABLE - Seam table of a serial-section layout. Tiles are named by
% their FOLDER (stageTile), not by piece index, and every row says which
% section it is in:
%   Fix XY - one row per in-plane seam, plus a Section column;
%   Fix Z  - one row per SECTION BOUNDARY (visibleRanking keeps its worst tile
%            link): worst score (scored where the mosaic puts the tiles, Fix Z
%            corrections included), the Fix Z correction stored at the boundary,
%            lowest quality, and how many of its links are used.
layout = obj.stitching.layout;
seamTable = obj.view.handles.seamTable;
visibleRanking = obj.visibleRanking();
numRows = numel(visibleRanking);
isFixZ = strcmp(obj.fixMode(), 'z');
if isFixZ
    tableData = cell(numRows, 6);
    allSections = arrayfun(@(edge) layout(edge.i).zLayer, edges);
    isZEdge = strcmp({edges.direction}, 'z');
    viewCanvas = obj.zViewCanvas();
    for rankPos = 1:numRows
        e = edges(visibleRanking(rankPos));
        section = layout(e.i).zLayer;
        group = edges(isZEdge & allSections == section);
        tableData{rankPos, 1} = sprintf('Z %d-%d', section, section + 1);
        tableData{rankPos, 2} = displayScore(e.seamScore);
        % The Fix Z correction stored at this boundary - what was done to it by
        % hand. (The links' measured offsets are stage jitter, not an error, and
        % read as one when shown here.)
        correction = obj.boundaryDelta(obj.zBoundaryOfEdge(visibleRanking(rankPos), viewCanvas));
        if any(correction ~= 0)
            tableData{rankPos, 3} = sprintf('%.1f %.1f', correction(1), correction(2));
        else
            tableData{rankPos, 3} = '';
        end
        tableData{rankPos, 4} = round(min([group.quality]), 2);
        tableData{rankPos, 5} = numel(group);
        numExcluded = nnz(~[group.valid]);
        if numExcluded == 0
            tableData{rankPos, 6} = 'yes';
        else
            tableData{rankPos, 6} = sprintf('%d EXCLUDED', numExcluded);
        end
    end
    seamTable.Data = tableData;
    seamTable.ColumnName = {'Sections', 'Worst score', 'Correction [dy dx]', 'Min quality', 'Tiles', 'Used'};
    seamTable.ColumnWidth = {70, 'auto', 'auto', 'auto', 'auto', 'auto'};
else
    tableData = cell(numRows, 7);
    for rankPos = 1:numRows
        e = edges(visibleRanking(rankPos));
        residual = (positions(e.j, 1:2) - positions(e.i, 1:2)) - e.measured(1:2);
        tableData{rankPos, 1} = sprintf('%s (%d-%d)', upper(e.direction), ...
            layout(e.i).stageTile, layout(e.j).stageTile);
        tableData{rankPos, 2} = layout(e.i).zLayer;
        tableData{rankPos, 3} = displayScore(e.seamScore);
        tableData{rankPos, 4} = round(norm(residual), 2);
        tableData{rankPos, 5} = round(e.quality, 2);
        tableData{rankPos, 6} = char(e.source);
        if e.valid
            tableData{rankPos, 7} = 'yes';
        else
            tableData{rankPos, 7} = 'EXCLUDED';
        end
    end
    seamTable.Data = tableData;
    seamTable.ColumnName = {'Seam', 'Section', 'Seam score', 'Residual px', 'Quality', 'Source', 'Used'};
    seamTable.ColumnWidth = {80, 'auto', 'auto', 'auto', 'auto', 'auto', 'auto'};
end
colorRowsByScore(seamTable, edges(visibleRanking));
end

% =====================================================================
function colorRowsByScore(seamTable, rowEdges)
% COLORROWSBYSCORE - Background of every table row from the score of its seam.
% One style per COLOUR, not per row: each addStyle is a round trip to the window,
% and 520 of them took 2.7 s after every fix, against 0.03 s for the few colours.
try
    removeStyle(seamTable);
    if isempty(rowEdges); return; end
    rowColors = cell2mat(arrayfun(@(edge) scoreColor(edge.seamScore, edge.valid), rowEdges(:), 'UniformOutput', false));
    [colors, ~, colorOfRow] = unique(rowColors, 'rows');
    for colorIdx = 1:size(colors, 1)
        addStyle(seamTable, uistyle('BackgroundColor', colors(colorIdx, :), 'FontColor', [0 0 0]), ...
            'row', find(colorOfRow == colorIdx)');
    end
catch
    % row styling is cosmetic only
end
end

% =====================================================================
function value = displayScore(seamScore)
% DISPLAYSCORE - Seam score for a table cell: rounded, NaN when unscored.
if isempty(seamScore) || isnan(seamScore)
    value = NaN;
else
    value = round(seamScore, 3);
end
end

% =====================================================================
function color = scoreColor(seamScore, valid)
% SCORECOLOR - Seam score / validity to a pale table background colour.
if ~valid
    color = [0.85 0.85 0.85];   % excluded: grey
elseif isempty(seamScore) || isnan(seamScore)
    color = [1.0 0.65 0.65];    % unscored/no overlap: red
elseif seamScore >= 0.7
    color = [0.78 0.93 0.78];   % good: green
elseif seamScore >= 0.4
    color = [1.0 0.92 0.70];    % suspicious: amber
else
    color = [1.0 0.72 0.72];    % bad: red
end
end
