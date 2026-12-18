function [layout, edges, positions, mapsInfo] = buildLayoutMaps(project, options)
% BUILDLAYOUTMAPS - Build a tile layout (and optionally the stitch) from a Thermo Fisher Maps project.
%
% Syntax:
%   .. code-block:: matlab
%
%      layout = utils.stitch.buildLayoutMaps(project, options)
%      [layout, edges, positions, mapsInfo] = utils.stitch.buildLayoutMaps(project, options)
%
% A Maps project holds many tile sets, so this is the one layout source that has
% to be told WHICH images to stitch (``options.tileSets``). Two arrangements are
% supported:
%
%   **Several single-plane tile sets** - serial sections, one tile set each. They
%   are stacked in the order given: tile set ``s`` becomes ``zLayer`` ``s``.
%   Their grids may differ; the sections are then centred on each other. Every
%   tile carries ``.stageTile``, which makes this a section layout (see
%   :func:`utils.stitch.splitLayoutIntoSections`). Pair it with
%   ``linkSections = false``: the sections of a Maps series are placed by hand
%   and come out rotated by a few degrees, which the section-to-section seams
%   (shifts only) cannot describe. Align the fused stack afterwards instead.
%
%   **One multi-plane tile set** - a block-face volume, every tile imaged at every
%   plane. Each tile becomes a stack tile (``.sliceFiles``), exactly like a folder
%   tile of the other sources, although all tiles share one folder here.
%
% Maps stitches each tile set itself and stores the result in
% ``StitchingData.xml``; either stage of it can be imported:
%
%   ``TileRegistration``     *(options.importEdges)* - the measured seams. Becomes
%                            ``edges``, so MIB can solve without re-registering.
%   ``CalculatedPosition``   *(options.importPositions)* - the solved tile
%                            positions. Becomes ``positions``.
%
% .. important::
%    **The nominal grid comes from row, column and overlap, never from the
%    UnalignedPosition stored in the same file.** When a tile set is extended
%    after it was stitched, Maps keeps the unaligned positions of the OLD grid
%    while renumbering the tiles: in the reference data they are up to 19 354 px
%    off, with ``CalculatedPosition`` beside them correct.
%
% .. note::
%    Maps' offsets are in pixels, x to the right and y DOWN, stated as tile minus
%    reference tile - MIB's own convention, so nothing is flipped. Checked against
%    the pixels of three tile sets.
%
% Input Arguments:
%   - **project** - [char] path to ``MapsProject.xml``, or the struct
%     :func:`utils.stitch.readMapsProject` returned for it (saves re-reading).
%   - **options** *(optional)* - struct with fields:
%
%     - ``.tileSets`` - [cell] ``.path`` of the tile sets to stitch, in stack
%       order. The name of a GROUP stands for every tile set below it, in natural
%       order of their names. May be left out only when the project holds a
%       single tile set.
%     - ``.importEdges`` - [logical] import Maps' seams (default: ``false``)
%     - ``.importPositions`` - [logical] import Maps' solved positions (default:
%       ``false``). Imports the seams as well - they are in the same file, and a
%       placement without seams leaves the seam inspector nothing to show.
%     - ``.sectionThicknessUm`` - [double] distance between stacked tile sets,
%       micrometres. ``[]`` (default) uses the in-plane pixel size. Maps records
%       no section thickness: the depth in the file was 10 nm or 0 for sections
%       cut at 100 nm. Ignored for a multi-plane tile set, whose plane spacing is
%       recorded.
%
% Output Arguments:
%   - **layout** - struct array per the layout contract (see
%     :func:`utils.stitch.buildLayoutGrid`) plus ``.pixSize``, and ``.stageTile``
%     when several tile sets are stacked. Ordered section by section, row by row.
%     Tiles of the grid that were never acquired are left out.
%   - **edges** - struct array of imported seams, empty when not asked for.
%     ``.quality`` is Maps' score and ``.valid`` its own verdict, which is NOT a
%     threshold on the score. A seam Maps did not measure by its algorithm is
%     taken as placed by hand (``.source = 'user'``).
%   - **positions** - [N x 3 double] solved origins ``[y x z]``, or ``[]``. Every
%     section is shifted as a whole so that its tiles sit on their nominal
%     positions on average. Tiles Maps could not place keep the position it gave
%     them; ``mapsInfo`` counts them.
%   - **mapsInfo** - struct with ``.projectName`` and ``.sections``, one entry per
%     stacked tile set: ``.path``, ``.numTiles``, ``.numSeams``,
%     ``.numRejected`` and ``.numUnplaced`` (the last three are ``0`` when nothing
%     was imported).
%
% Errors (identifiers ``utils:stitch:buildLayoutMaps:<id>``):
%   - ``noTileSetChosen`` / ``unknownTileSet`` - which tile sets to use is not
%     clear; the message names the ones available
%   - ``mixedTileSets`` - pixel size, bit depth or number of channels differ, or a
%     multi-plane tile set is combined with another one
%   - ``notSupported`` - several channels or time frames in one tile set
%   - ``tileNotFound`` / ``missingPlanes`` - images the project lists are missing
%   - ``tileSizeMismatch`` - an image is not the size the project states
%   - ``noStitch`` - an import was asked for, but these tile sets were not
%     stitched in Maps. Never downgraded silently: their tiles would stay on the
%     nominal grid inside a stack whose other sections are stitched.
%
% **Example** - stack a whole group of sections with Maps' own seams:
%
%   .. code-block:: matlab
%
%      options = struct('tileSets', {{'094IK-Wa2-100nm\Left-4.5nm'}}, ...
%          'importEdges', true, 'sectionThicknessUm', 0.1);
%      [layout, edges] = utils.stitch.buildLayoutMaps('D:\session\MapsProject.xml', options);
%      positions = utils.stitch.solveGlobalLeastSquares(layout, edges);
%
% See also utils.stitch.readMapsProject, utils.stitch.findMapsProject,
% utils.stitch.buildLayoutAtlas, utils.stitch.findNeighborPairs

arguments
    project
    options struct = struct()
end

if ~isfield(options, 'tileSets');           options.tileSets = {}; end
if ~isfield(options, 'importEdges');        options.importEdges = false; end
if ~isfield(options, 'importPositions');    options.importPositions = false; end
if ~isfield(options, 'sectionThicknessUm'); options.sectionThicknessUm = []; end
importStitch = options.importEdges || options.importPositions;

if ~isstruct(project); project = utils.stitch.readMapsProject(char(project)); end

tileSets = selectTileSets(project, options.tileSets);
checkSupported(tileSets);
[tileSize, dataClass] = checkImages(tileSets);

numSections = numel(tileSets);
isStack = numSections > 1;

% ---- Nominal grids, centred on each other ----
nominalStep  = zeros(numSections, 2);      % [row column] step, px
mosaicExtent = zeros(numSections, 2);
for sectionIdx = 1:numSections
    tileSet = tileSets(sectionIdx);
    nominalStep(sectionIdx, :) = tileSize(sectionIdx, 1:2) .* ...
        (1 - [tileSet.overlapY, tileSet.overlapX] / 100);
    mosaicExtent(sectionIdx, :) = ([tileSet.rows, tileSet.cols] - 1) .* ...
        nominalStep(sectionIdx, :) + tileSize(sectionIdx, 1:2);
end
% Whole pixels, so that centring does not resample a section.
sectionOffset = round((max(mosaicExtent, [], 1) - mosaicExtent) / 2);

pixSize = struct('x', tileSets(1).pixelSizeUm, 'y', tileSets(1).pixelSizeUm, ...
    'z', tileSets(1).pixelSizeUm, 'units', 'um');
if numel(tileSets(1).planes) > 1
    if tileSets(1).planeSpacingUm > 0; pixSize.z = tileSets(1).planeSpacingUm; end
elseif ~isempty(options.sectionThicknessUm)
    pixSize.z = options.sectionThicknessUm;
end

% ---- Layout ----
tilesPerSection = arrayfun(@(tileSet) numel(tileSet.tiles), tileSets);
numTiles = sum(tilesPerSection);
layout(numTiles) = struct('index', 0, 'filename', '', 'sliceFiles', {{}}, 'zLayer', 1, ...
    'gridRC', [0 0], 'nomOrigin', [0 0 0], 'tileSize', [0 0 0 0], 'dataClass', '', ...
    'pixSize', []);
maxCols = max([tileSets.cols]);
stageTiles = zeros(1, numTiles);

layoutIdx = 0;
for sectionIdx = 1:numSections
    tileSet = tileSets(sectionIdx);
    for tileIdx = 1:numel(tileSet.tiles)
        tile = tileSet.tiles(tileIdx);
        layoutIdx = layoutIdx + 1;
        layout(layoutIdx).index = layoutIdx;
        if isscalar(tile.files)
            layout(layoutIdx).filename   = fullfile(tileSet.folder, tile.files{1});
            layout(layoutIdx).sliceFiles = {};
        else
            layout(layoutIdx).filename   = tileSet.folder;
            layout(layoutIdx).sliceFiles = fullfile(tileSet.folder, tile.files);
        end
        layout(layoutIdx).zLayer    = sectionIdx;
        layout(layoutIdx).gridRC    = [tile.row, tile.col];
        layout(layoutIdx).nomOrigin = [([tile.row, tile.col] - 1) .* nominalStep(sectionIdx, :) + ...
            sectionOffset(sectionIdx, :) + 1, sectionIdx];
        layout(layoutIdx).tileSize  = [tileSize(sectionIdx, 1:2), numel(tile.files), tileSize(sectionIdx, 4)];
        layout(layoutIdx).dataClass = dataClass;
        layout(layoutIdx).pixSize   = pixSize;
        stageTiles(layoutIdx) = (tile.row - 1) * maxCols + tile.col;
    end
end
if isStack
    stageTiles = num2cell(stageTiles);
    [layout.stageTile] = stageTiles{:};
end

% ---- Maps' own stitch ----
edges = emptyEdges();
positions = [];
mapsInfo = struct('projectName', project.name, 'sections', ...
    struct('path', {tileSets.path}, 'numTiles', num2cell(tilesPerSection), ...
    'numSeams', 0, 'numRejected', 0, 'numUnplaced', 0));
if ~importStitch; return; end

if options.importPositions; positions = reshape([layout.nomOrigin], 3, [])'; end
sectionEdges = cell(1, numSections);
wasNotStitched = false(1, numSections);
lastTile = cumsum(tilesPerSection);
for sectionIdx = 1:numSections
    tileSet = tileSets(sectionIdx);
    sectionTiles = lastTile(sectionIdx) - tilesPerSection(sectionIdx) + 1:lastTile(sectionIdx);
    if isscalar(sectionTiles); continue; end          % one tile: nothing to stitch
    % No example of the file Maps writes for a multi-plane tile set was available,
    % so its seams are not guessed at.
    if isempty(tileSet.stitchingPath) || numel(tileSet.planes) > 1
        wasNotStitched(sectionIdx) = true;
        continue;
    end

    stitch = readStitchingData(tileSet.stitchingPath);
    layoutIndexAt = zeros(tileSet.rows, tileSet.cols);
    layoutIndexAt(sub2ind(size(layoutIndexAt), [tileSet.tiles.row], [tileSet.tiles.col])) = sectionTiles;
    sectionEdges{sectionIdx} = seamsToEdges(stitch.seams, layoutIndexAt, layout);
    if ~any([sectionEdges{sectionIdx}.valid])
        wasNotStitched(sectionIdx) = true;
        continue;
    end
    mapsInfo.sections(sectionIdx).numSeams    = numel(sectionEdges{sectionIdx});
    mapsInfo.sections(sectionIdx).numRejected = nnz(~[sectionEdges{sectionIdx}.valid]);

    [solvedOrigins, isPlaced] = solvedPositions(stitch.tiles, layoutIndexAt, sectionTiles, positions);
    mapsInfo.sections(sectionIdx).numUnplaced = nnz(~isPlaced);
    if options.importPositions; positions(sectionTiles, 1:2) = solvedOrigins; end   %#ok<AGROW> preallocated above when importPositions
end

if any(wasNotStitched)
    error('utils:stitch:buildLayoutMaps:noStitch', ...
        ['These tile sets have no stitch that can be imported from Maps:\n%s\n' ...
         'Use the nominal grid for them and let MIB measure the overlaps.'], ...
        listOf({tileSets(wasNotStitched).path}));
end
edges = [edges, sectionEdges{:}];

end

% =========================================================================
function tileSets = selectTileSets(project, requested)
% SELECTTILESETS - The chosen tile sets in stack order, groups expanded.
requested = cellstr(requested);
requested = requested(~cellfun(@isempty, requested));
allPaths = {project.tileSets.path};

if isempty(requested)
    if isscalar(project.tileSets)
        tileSets = project.tileSets;
        return;
    end
    error('utils:stitch:buildLayoutMaps:noTileSetChosen', ...
        'Choose which of the %d tile sets of the Maps project to stitch:\n%s', ...
        numel(allPaths), listOf(allPaths));
end

[chosenIdx, unknownEntries] = utils.stitch.matchMapsTileSets(project, requested);
if ~isempty(unknownEntries)
    error('utils:stitch:buildLayoutMaps:unknownTileSet', ...
        'The Maps project has no tile set or group "%s". It holds:\n%s', ...
        unknownEntries{1}, listOf(allPaths));
end
tileSets = project.tileSets(chosenIdx);
end

% =========================================================================
function checkSupported(tileSets)
% CHECKSUPPORTED - Refuse tile sets that cannot form one mosaic or one stack.
isMultiFrame = [tileSets.numChannels] > 1 | [tileSets.numTimeFrames] > 1;
if any(isMultiFrame)
    error('utils:stitch:buildLayoutMaps:notSupported', ...
        'Tile sets with several channels or time frames cannot be stitched:\n%s', ...
        listOf({tileSets(isMultiFrame).path}));
end

numPlanes = arrayfun(@(tileSet) numel(tileSet.planes), tileSets);
if numel(tileSets) > 1 && any(numPlanes > 1)
    error('utils:stitch:buildLayoutMaps:mixedTileSets', ...
        'A tile set with several planes is a stack already and has to be stitched alone:\n%s', ...
        listOf({tileSets(numPlanes > 1).path}));
end

pixelSizes = [tileSets.pixelSizeUm];
if any(abs(pixelSizes - pixelSizes(1)) > 1e-3 * pixelSizes(1))
    [uniqueSizes, firstIdx] = uniquetol(pixelSizes, 1e-3);
    error('utils:stitch:buildLayoutMaps:mixedTileSets', ...
        'Tile sets with different pixel sizes cannot be stacked:\n%s', ...
        listOf(compose('%s: %g um', string({tileSets(firstIdx).path})', uniqueSizes(:))));
end
end

% =========================================================================
function [tileSize, dataClass] = checkImages(tileSets)
% CHECKIMAGES - Verify the images on disk; [H W D C] per tile set and the class.
% The folder listing finds missing files without touching each one, and only the
% first image of a tile set is opened.
tileSize = zeros(numel(tileSets), 4);
dataClasses = cell(1, numel(tileSets));
for sectionIdx = 1:numel(tileSets)
    tileSet = tileSets(sectionIdx);
    tileFiles = vertcat(tileSet.tiles.files);            % tiles x planes
    if any(cellfun(@isempty, tileFiles(:)))
        error('utils:stitch:buildLayoutMaps:missingPlanes', ...
            'Not every tile of "%s" was imaged at every plane.', tileSet.path);
    end
    folderContents = dir(tileSet.folder);
    isMissing = ~ismember(tileFiles(:), {folderContents.name});
    if any(isMissing)
        error('utils:stitch:buildLayoutMaps:tileNotFound', ...
            ['%d of the %d images of "%s" are missing, for example:\n  %s\n' ...
             'They are looked up relative to the folder holding the project file.'], ...
            nnz(isMissing), numel(isMissing), tileSet.path, ...
            fullfile(tileSet.folder, tileFiles{find(isMissing, 1)}));
    end
    [~, tileSize(sectionIdx, :), dataClasses{sectionIdx}] = ...
        utils.stitch.resolveTileEntry(fullfile(tileSet.folder, tileFiles{1}));

    recordedSize = [tileSet.tileHeight, tileSet.tileWidth];
    if all(isfinite(recordedSize)) && any(recordedSize ~= tileSize(sectionIdx, 1:2))
        error('utils:stitch:buildLayoutMaps:tileSizeMismatch', ...
            ['The images of "%s" are %d x %d px, but the project states %d x %d px, ' ...
             'so its pixel size and overlap do not apply to them.'], tileSet.path, ...
            tileSize(sectionIdx, 2), tileSize(sectionIdx, 1), tileSet.tileWidth, tileSet.tileHeight);
    end
end
dataClass = dataClasses{1};
if any(~strcmp(dataClasses, dataClass)) || any(tileSize(:, 4) ~= tileSize(1, 4))
    error('utils:stitch:buildLayoutMaps:mixedTileSets', ...
        'Tile sets with different bit depths or numbers of colors cannot be stacked:\n%s', ...
        listOf(strcat({tileSets.path}, {': '}, dataClasses)));
end
end

% =========================================================================
function stitch = readStitchingData(stitchingPath)
% READSTITCHINGDATA - Seams and solved positions from Maps' StitchingData.xml.
% The records hold plain values only (no z:Ref), so they are read by pattern.
stitchText = regexprep(fileread(stitchingPath), '<(/?)\w+:', '<$1');     % drop prefixes

seamTexts = regexp(stitchText, '<TileRegistration .*?</TileRegistration>', 'match');
stitch.seams = struct('from', {}, 'to', {}, 'offset', {}, 'score', {}, 'valid', {}, 'method', {});
for seamIdx = 1:numel(seamTexts)
    seamText = seamTexts{seamIdx};
    stitch.seams(seamIdx).from   = readCell(textOf(seamText, 'ReferenceTile'));
    stitch.seams(seamIdx).to     = readCell(textOf(seamText, 'Tile'));
    stitch.seams(seamIdx).offset = readPoint(textOf(seamText, 'RelativePosition'));
    stitch.seams(seamIdx).score  = str2double(textOf(seamText, 'Score'));
    stitch.seams(seamIdx).valid  = strcmp(textOf(seamText, 'IsValid'), 'true');
    stitch.seams(seamIdx).method = textOf(seamText, 'RegistrationMethod');
end

tileTexts = regexp(stitchText, '<Key><Column>.*?</PositioningDetails>', 'match');
stitch.tiles = struct('cell', {}, 'origin', {}, 'valid', {});
for tileIdx = 1:numel(tileTexts)
    tileText = tileTexts{tileIdx};
    positionName = 'CalculatedPosition';
    if ~strcmp(textOf(tileText, 'PositioningMethod'), 'Calculated'); positionName = 'ManualPosition'; end
    stitch.tiles(tileIdx).cell   = readCell(textOf(tileText, 'Key'));
    stitch.tiles(tileIdx).origin = readPoint(textOf(tileText, positionName));
    stitch.tiles(tileIdx).valid  = strcmp(textOf(tileText, 'IsValidPosition'), 'true');
end
end

% =========================================================================
function text = textOf(parentText, elementName)
% TEXTOF - Content of the first element of this name, '' when absent.
found = regexp(parentText, ['<', elementName, '(?: [^>]*)?>(.*?)</', elementName, '>'], 'tokens', 'once');
if isempty(found); text = ''; else; text = found{1}; end
end

% =========================================================================
function rowCol = readCell(text)
% READCELL - 1-based [row column] of a grid reference (0-based in the file).
rowCol = [str2double(textOf(text, 'Row')), str2double(textOf(text, 'Column'))] + 1;
end

% =========================================================================
function yx = readPoint(text)
% READPOINT - [y x] of a point element.
yx = [str2double(textOf(text, 'y')), str2double(textOf(text, 'x'))];
end

% =========================================================================
function edges = seamsToEdges(seams, layoutIndexAt, layout)
% SEAMSTOEDGES - Maps' seams of one tile set as entries of the edge contract.
edges = emptyEdges();
for seamIdx = 1:numel(seams)
    seam = seams(seamIdx);
    tileI = indexAt(layoutIndexAt, seam.from);
    tileJ = indexAt(layoutIndexAt, seam.to);
    if tileI == 0 || tileJ == 0 || any(~isfinite(seam.offset)); continue; end
    measured = [seam.offset, 0];
    if tileI > tileJ                        % every edge producer emits i < j
        [tileI, tileJ] = deal(tileJ, tileI);
        measured = -measured;
    end
    nominal = layout(tileJ).nomOrigin - layout(tileI).nomOrigin;

    edgeIdx = numel(edges) + 1;
    edges(edgeIdx).i = tileI;
    edges(edgeIdx).j = tileJ;
    edges(edgeIdx).direction = 'y';
    if abs(nominal(2)) >= abs(nominal(1)); edges(edgeIdx).direction = 'x'; end
    edges(edgeIdx).nominal   = nominal;
    edges(edgeIdx).measured  = measured;
    edges(edgeIdx).quality   = min(1, max(0, seam.score));      % NaN score -> 0
    edges(edgeIdx).valid     = seam.valid;
    edges(edgeIdx).tform     = [];
    edges(edgeIdx).source    = 'auto';
    if ~strcmp(seam.method, 'Algorithm'); edges(edgeIdx).source = 'user'; end
    edges(edgeIdx).seamScore = [];
    edges(edgeIdx).dzHint    = 0;
end
end

% =========================================================================
function [origins, isPlaced] = solvedPositions(tiles, layoutIndexAt, sectionTiles, positions)
% SOLVEDPOSITIONS - [y x] of one section's tiles in MIB's frame.
% A tile missing from the file keeps its nominal position. positions may be []
% when only the count of unplaced tiles is wanted.
origins = nan(numel(sectionTiles), 2);
isPlaced = false(numel(sectionTiles), 1);
for tileIdx = 1:numel(tiles)
    slot = indexAt(layoutIndexAt, tiles(tileIdx).cell) - sectionTiles(1) + 1;
    if slot < 1; continue; end
    origins(slot, :) = tiles(tileIdx).origin;
    isPlaced(slot)   = tiles(tileIdx).valid;
end
if isempty(positions); return; end

% Maps counts from its first tile; move the section as a whole onto its nominal
% place, judged by the tiles it did place.
nominal = positions(sectionTiles, 1:2);
isReference = isPlaced & all(isfinite(origins), 2);
if ~any(isReference); isReference = all(isfinite(origins), 2); end
origins = origins + round(mean(nominal(isReference, :) - origins(isReference, :), 1));
isUnknown = any(~isfinite(origins), 2);
origins(isUnknown, :) = nominal(isUnknown, :);
end

% =========================================================================
function layoutIdx = indexAt(layoutIndexAt, rowCol)
% INDEXAT - Layout index of a grid cell, 0 when the cell holds no tile.
layoutIdx = 0;
if all(rowCol >= 1) && all(rowCol <= size(layoutIndexAt))
    layoutIdx = layoutIndexAt(rowCol(1), rowCol(2));
end
end

% =========================================================================
function edges = emptyEdges()
% EMPTYEDGES - 1x0 struct array carrying every field the pipeline expects.
edges = struct('i', {}, 'j', {}, 'direction', {}, 'nominal', {}, 'measured', {}, ...
    'quality', {}, 'valid', {}, 'tform', {}, 'source', {}, 'seamScore', {}, 'dzHint', {});
edges = reshape(edges, 1, 0);
end

% =========================================================================
function text = listOf(names)
% LISTOF - Names for an error message, cut to what a dialog can show.
names = cellstr(names);
maxShown = 15;
shown = names(1:min(end, maxShown));
text = strjoin(strcat({'  '}, shown(:)'), newline);
if numel(names) > maxShown
    text = sprintf('%s\n  ... and %d more', text, numel(names) - maxShown);
end
end
