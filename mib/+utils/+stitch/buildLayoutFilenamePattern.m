function layout = buildLayoutFilenamePattern(filenames, options)
% BUILDLAYOUTFILENAMEPATTERN - Build a tile layout from the X / Y / Z numbers in tile names.
%
% Syntax:
%   .. code-block:: matlab
%
%      layout = utils.stitch.buildLayoutFilenamePattern(filenames)
%      layout = utils.stitch.buildLayoutFilenamePattern(filenames, options)
%
% Reads the grid position of every tile from the numbers that follow the letters
% ``X`` (column), ``Y`` (row) and, optionally, ``Z`` (layer) in its name, e.g.
% ``myStack_Z01-X02-Y03.tif`` (the MIB chunk export format) or ``A_x02_y03``.
%
% The numbers are located INDEPENDENTLY, so their ORDER and the separators
% between them do not matter - ``_Z01-X02-Y03``, ``_X02-Y03-Z01`` and
% ``Y03X02Z01`` all parse identically. Rules:
%
%   - the letters may be upper or lower case, and a number may have any number of
%     digits (``X1``, ``X01`` and ``X001`` are the same column);
%   - ``X`` and ``Y`` are required. ``Z`` is optional, but for the whole set: when
%     NO name has it all tiles go to layer 1, when only SOME do an error is raised;
%   - indices are 1-based (``X01-Y01`` is the first tile);
%   - when a letter is followed by digits more than once, the LAST one is used.
%
% A name with all three letters in upper case is read by those alone, whatever
% else it contains, so ``_Z01-X02-Y03_x20`` is column 2. Any other name is read
% by the letters (either case) that are not the tail of a word, which is what
% keeps ``fix2`` or ``MAX01`` from being taken for a column; an upper-case letter
% glued to a word (``stackX02Y03``) is accepted only when nothing better is found.
%
% Each entry may name a single image file OR a FOLDER holding the tile's
% Z-stack (auto-detected per entry by :func:`utils.stitch.resolveTileEntry`) -
% for folder tiles the numbers are read from the FOLDER name by the same rules.
%
% Nominal origins are computed from the grid indices and the (uniform) tile size,
% with an optional XY overlap (default 0% = abutting chunks, the MIB2-rechop
% reassembly case). With a non-zero overlap the step shrinks like the Grid
% source, so pattern-named tiles from an overlapping acquisition get honest
% nominal positions that the measurement pass can then refine. Z layers always
% abut (no Z-overlap control). Origins are 1-based pixels.
%
% Input Arguments:
%   - **filenames** - [cell] cell array of full-path character vectors
%   - **options** *(optional)* - struct with fields:
%
%     - ``.overlapX`` - [double] horizontal overlap in percent (default: ``0``)
%     - ``.overlapY`` - [double] vertical overlap in percent (default: ``0``)
%
% Output Arguments:
%   - **layout** - struct array per contract (see ``buildLayoutGrid`` for field list)
%
% **Example** - build the layout of tiles exported in chunks with 12% overlap:
%
%   .. code-block:: matlab
%
%      files = dir('C:\data\chop\*.tif');
%      layout = utils.stitch.buildLayoutFilenamePattern( ...
%          fullfile({files.folder}, {files.name}), struct('overlapX', 12, 'overlapY', 12));
%

arguments
    filenames cell
    options struct = struct()
end
if ~isfield(options, 'overlapX'); options.overlapX = 0; end
if ~isfield(options, 'overlapY'); options.overlapY = 0; end

if isempty(filenames)
    layout = struct('index', {}, 'filename', {}, 'sliceFiles', {}, 'zLayer', {}, ...
        'gridRC', {}, 'nomOrigin', {}, 'tileSize', {}, 'dataClass', {});
    return;
end

numFiles = numel(filenames);

zNumber = zeros(numFiles, 1);
yNumber = zeros(numFiles, 1);
xNumber = zeros(numFiles, 1);

for fileIdx = 1:numFiles
    [~, baseName, extension] = fileparts(filenames{fileIdx});
    % A folder has no extension: what follows its last dot belongs to the name.
    if isfolder(filenames{fileIdx}); baseName = [baseName, extension]; end %#ok<AGROW>

    tileIndices = readTileIndices(baseName);
    zNumber(fileIdx) = tileIndices(1);
    yNumber(fileIdx) = tileIndices(2);
    xNumber(fileIdx) = tileIndices(3);

    if isnan(xNumber(fileIdx)) || isnan(yNumber(fileIdx))
        missingLetters = {'X', 'Y'};
        missingLetters = missingLetters(isnan([xNumber(fileIdx), yNumber(fileIdx)]));
        error('utils:stitch:buildLayoutFilenamePattern:missingToken', ...
            ['No %s number found in the name "%s".\n' ...
             'Every tile name needs an X (column) and a Y (row) number, for example ' ...
             '"tile_X01-Y02"; add a Z number, "tile_Z01-X01-Y02", when there are several layers.'], ...
            strjoin(missingLetters, ' and '), baseName);
    end
end

% Z is optional, but all or none: guessing the layer of the odd ones out would
% stack them on top of real tiles without a word.
missingZ = isnan(zNumber);
if all(missingZ)
    zNumber(:) = 1;
elseif any(missingZ)
    [~, firstName, firstExtension] = fileparts(filenames{find(missingZ, 1)});
    error('utils:stitch:buildLayoutFilenamePattern:mixedZ', ...
        ['%d of %d tile names have no Z number, the first is "%s".\n' ...
         'Add a Z number to every name, or remove it from all of them.'], ...
        nnz(missingZ), numFiles, [firstName, firstExtension]);
end

numTilesZ = max(zNumber);
numTilesY = max(yNumber);
numTilesX = max(xNumber);

% Resolve every entry (single image file or folder Z-stack) and use the first
% tile's size for the abutting-grid step. Each entry may be a folder tile.
[firstSliceFiles, firstSize, ~] = utils.stitch.resolveTileEntry(filenames{1});  %#ok<ASGLU>
% XY step shrinks by the overlap (like buildLayoutGrid); Z always abuts.
stepX = firstSize(2) * (1 - options.overlapX / 100);
stepY = firstSize(1) * (1 - options.overlapY / 100);
stepZ = firstSize(3);

layout = repmat(emptyLayout(), 1, numFiles);
for fileIdx = 1:numFiles
    zIdx = zNumber(fileIdx);
    yIdx = yNumber(fileIdx);
    xIdx = xNumber(fileIdx);

    originY = (yIdx - 1) * stepY + 1;
    originX = (xIdx - 1) * stepX + 1;
    originZ = (zIdx - 1) * stepZ + 1;

    [sliceFiles, tileSize, tileClass] = utils.stitch.resolveTileEntry(filenames{fileIdx});

    layout(fileIdx).index      = fileIdx;
    layout(fileIdx).filename   = filenames{fileIdx};
    layout(fileIdx).sliceFiles = sliceFiles;
    layout(fileIdx).zLayer     = zIdx;
    layout(fileIdx).gridRC     = [yIdx, xIdx];
    layout(fileIdx).nomOrigin  = [originY, originX, originZ];
    layout(fileIdx).tileSize   = tileSize;
    layout(fileIdx).dataClass  = tileClass;
end

% Suppress unused variable warnings
numTilesZ; %#ok<VUNUS>
numTilesY; %#ok<VUNUS>
numTilesX; %#ok<VUNUS>

end

% =========================================================================
function tileIndices = readTileIndices(tileName)
% READTILEINDICES - [Z Y X] numbers stated in one tile name, NaN where absent.
axisLetters = 'ZYX';

% The chunk export format: three upper-case letters, wherever they stand.
tileIndices = arrayfun(@(letter) lastNumber(tileName, [letter, '(\d+)']), axisLetters);
if ~any(isnan(tileIndices)); return; end

% Otherwise prefer a letter of either case that does not end a word.
upperCaseIndices = tileIndices;
tileIndices = arrayfun(@(letter) lastNumber(tileName, ...
    ['(?<![A-Za-z])[', letter, lower(letter), '](\d+)']), axisLetters);
notFound = isnan(tileIndices);
tileIndices(notFound) = upperCaseIndices(notFound);
end

% =========================================================================
function number = lastNumber(tileName, expression)
% LASTNUMBER - Number captured by the last match of the expression, NaN if none.
matches = regexp(tileName, expression, 'tokens');
if isempty(matches)
    number = NaN;
else
    number = str2double(matches{end}{1});
end
end

% =========================================================================
function singleLayout = emptyLayout()
singleLayout = struct('index', {}, 'filename', {}, 'sliceFiles', {}, 'zLayer', {}, ...
    'gridRC', {}, 'nomOrigin', {}, 'tileSize', {}, 'dataClass', {});
end
