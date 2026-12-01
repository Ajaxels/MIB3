function [labels, labelSeed, cancelled, labelVoxels] = labelsInBlocks(readRegion, volumeSize, blockFunction, blockCounts, options)
% LABELSINBLOCKS - Label a 3D volume in overlapping blocks, on the workers of a parallel pool, and put the blocks together.
%
% Syntax:
%   .. code-block:: matlab
%
%      labels = utils.labelsInBlocks(readRegion, volumeSize, blockFunction, blockCounts)
%      [labels, labelSeed, cancelled, labelVoxels] = utils.labelsInBlocks(readRegion, volumeSize, blockFunction, blockCounts, options)
%
% A watershed of a large volume is a single-threaded call that takes most of the
% time of the tools that use it. Here the volume is cut into blocks
% (``blockCounts``, from :func:`utils.planLabelBlocks`), ``blockFunction`` labels
% every block, on the workers of ``options.pool`` in parallel or one after the
% other on the client, and the blocks are put together. Used by Graphcut (the
% Watershed supervoxels of 3D mode, ``controllers.Graphcut.calcSupervoxels``) and
% by the *Membranes to instances* plugin (``membraneFragments``).
%
% **Blocks.**
%
% - Every block is calculated with ``options.overlap`` voxels of its neighbours
%   around it, and only its core is kept, numbered 1..N without gaps.
% - Blocks are sent to the pool only while fewer than two per worker are running
%   or waiting for an earlier block, so the memory held at a time does not grow
%   with the number of blocks. A block that comes back is placed as soon as all
%   the blocks before it are, with a label offset, so the numbering does not
%   depend on which worker finished first.
% - A label cut by a border between two blocks is put together again: two labels
%   facing each other across the border are joined when each is the largest
%   partner of the other and they share at least half of the smaller of the two
%   cut surfaces. Joining on half of the smaller cut surface alone fused two cells
%   in a test of the plugin at an overlap of 32, hence the mutual rule.
% - Where the two blocks disagree, that is where two labels that were not joined
%   touch across a border (diagonals included), one voxel is set to 0. This keeps
%   the rule of the watershed, that different labels are separated by a line, on
%   which the callers measure their faces or edges. With
%   ``options.separateLabels = false`` no line is drawn: for labels that touch
%   each other directly, as the SLIC supervoxels of Graphcut, whose graph takes
%   the voxels in contact (``imRichRAG(slic, 0, img)``) and needs every voxel
%   labelled.
%
% The labels are not identical to those of a run in one piece: a block sees a
% large label only partly and may cut it differently, and a piece that finds no
% partner stays a label of its own. The overlap protects against the real error,
% a label whose seed lies further from the border than the overlap: a thin part
% of it in the next block can be flooded from a neighbour there.
%
% **Manual seeds** (``options.readSeeds``): every block gets the seeds of its
% region, overlap included, and the number of the seed in every label is returned
% (``labelSeed``). Two halves of a cut label that carry different seed numbers
% are never joined, and a chain of joins that would still put two numbers into
% one label is not joined at all. A seed on a line between two blocks that
% disagree can be lost with that voxel.
%
% **Store route** (``options.store``): the labels are never held as one array,
% so the volume may be larger than the memory. Every core goes to a raw store
% (``uint32``, numbered on from the blocks before, next to the store with
% ``_raw`` added to its name, deleted at the end) with the voxels of each of its
% labels counted. The joins are decided on the two planes of every border read
% from the raw store, and the lines where the blocks disagree on the same planes
% through the joins, in the order of the in-memory route; the voxels they set to
% 0 are kept as a list. One pass, tile by tile in whole chunks, writes the final
% numbers (1..N without gaps, ``uint16`` when N fits) to the store, so the labels
% are those of the in-memory route, voxel for voxel. The stores are Zarr arrays
% with chunks of ``options.storeChunkShape`` and zstd; an existing folder at
% either path is replaced, and a cancelled run deletes both. Every write is on
% the client.
%
% **Cancel**: with ``options.waitbar`` the dialog becomes a determinate bar of the
% finished blocks; on a pool *Cancel* is polled twice a second and stops the
% blocks still running, without a pool it is answered when the running block
% returns. An error in one block cancels the others and is rethrown.
%
% Input Arguments:
%   - **readRegion** - function handle ``@(rows, columns, slices)``, each argument
%     ``[first last]``, returning that part of the volume. Every block is read on
%     the client just before it is calculated or sent, so a volume that is not in
%     memory is never read as a whole
%   - **volumeSize** - [1 x 3] ``[height, width, depth]``
%   - **blockFunction** - function handle ``labels = blockFunction(block, seeds,
%     excluded)``: the labels of one block with its overlap, an integer or double
%     array of the size of ``block``, 0 on the lines. ``seeds`` and ``excluded``
%     are the parts of the manual seeds and of the excluded areas of the block, or
%     ``[]``. It runs on the workers: it must not use the progress dialog, and a
%     handle to a local function of the caller's file works only when that file
%     is on the path of the workers
%   - **blockCounts** - [1 x 3] blocks along rows, columns and slices
%   - **options** *(optional)* - structure:
%
%     - ``.pool`` - ``parallel.Pool`` or ``[]`` (default): one block after the other
%     - ``.overlap`` - voxels of the neighbours around every block; default 16
%     - ``.readSeeds`` - ``[]`` (default) or a reader like ``readRegion`` of the
%       manual seeds (0 = none, any other value the number of the seed)
%     - ``.readExcluded`` - ``[]`` (default) or a reader like ``readRegion`` of the
%       areas that belong to no label (logical); passed to ``blockFunction``, which
%       is the one that leaves them out
%     - ``.store`` - folder of a Zarr store to write the labels to instead of
%       returning them as an array; default ``''``
%     - ``.storeChunkShape`` - [1 x 3] chunks of the stores; default ``[128 128 64]``
%     - ``.waitbar`` - ``uiprogressdlg`` created with ``'Cancelable', 'on'``, or
%       ``[]`` (default)
%     - ``.stepName`` - name of the step in the progress messages; default
%       ``'Watershed'``
%     - ``.separateLabels`` - [logical] draw a line of 0 where two labels that were
%       not joined touch across a border; default ``true``
%
% Output Arguments:
%   - **labels** - in memory, a ``uint16`` (``uint32`` when the numbers run out)
%     array with 0 on the lines; its numbers may have gaps (labels joined to a
%     partner, and the rare one taken whole by a line), which the caller closes up
%     when it needs to. With ``options.store`` a reader of the store instead:
%     ``.size``, ``.className``, ``.path`` and ``.read`` (``@(rows, columns,
%     slices)``, ``[first last]`` ranges), numbered 1..N without gaps. ``[]``
%     when cancelled
%   - **labelSeed** - ``[numLabels x 1]`` number of the manual seed in every label,
%     0 for none
%   - **cancelled** - [logical] ``true`` when *Cancel* was pressed
%   - **labelVoxels** - store route: ``[N x 1]`` voxels of every label; ``[]`` in
%     memory
%
% See also: utils.planLabelBlocks, controllers.Graphcut.calcSupervoxels

% Copyright (C) 2026 Ilya Belevich, University of Helsinki (ilya.belevich @ helsinki.fi)
% part of Microscopy Image Browser, http:\\mib.helsinki.fi
% This program is free software; you can redistribute it and/or
% modify it under the terms of the GNU General Public License
% as published by the Free Software Foundation; either version 2
% of the License, or (at your option) any later version.

if nargin < 5; options = struct(); end
if ~isfield(options, 'pool');            options.pool = []; end
if ~isfield(options, 'overlap');         options.overlap = 16; end
if ~isfield(options, 'readSeeds');       options.readSeeds = []; end
if ~isfield(options, 'readExcluded');    options.readExcluded = []; end
if ~isfield(options, 'store');           options.store = ''; end
if ~isfield(options, 'storeChunkShape'); options.storeChunkShape = [128 128 64]; end
if ~isfield(options, 'waitbar');         options.waitbar = []; end
if ~isfield(options, 'stepName');        options.stepName = 'Watershed'; end
if ~isfield(options, 'separateLabels');  options.separateLabels = true; end

labels = [];
labelSeed = zeros(0, 1);
labelVoxels = [];
cancelled = false;
volumeSize = [volumeSize(:)', ones(1, 3 - numel(volumeSize))];
pool = options.pool;
overlap = options.overlap;
wb = options.waitbar;
storePath = char(options.store);
chunkShape = options.storeChunkShape;
isStore = ~isempty(storePath);
numBlocks = prod(blockCounts);
numConcurrent = 1;
if ~isempty(pool); numConcurrent = pool.NumWorkers; end

% borders{d}(k) is the last row, column or slice of block k - 1 along dimension d
borders = cell(1, 3);
for dimension = 1:3
    borders{dimension} = round(linspace(0, volumeSize(dimension), blockCounts(dimension) + 1));
end

% the core of every block, and the core with its overlap, in the volume:
% [row1 row2 column1 column2 slice1 slice2]
coreRanges = zeros(numBlocks, 6);
blockRanges = zeros(numBlocks, 6);
position = zeros(1, 3);
for blockIndex = 1:numBlocks
    [position(1), position(2), position(3)] = ind2sub(blockCounts, blockIndex);
    for dimension = 1:3
        pair = dimension * 2 - [1 0];
        coreRanges(blockIndex, pair) = [borders{dimension}(position(dimension)) + 1, borders{dimension}(position(dimension) + 1)];
        blockRanges(blockIndex, pair) = [max(1, coreRanges(blockIndex, pair(1)) - overlap), ...
            min(volumeSize(dimension), coreRanges(blockIndex, pair(2)) + overlap)];
    end
end
cutBlock = @(blockIndex) readRegion(blockRanges(blockIndex, 1:2), blockRanges(blockIndex, 3:4), blockRanges(blockIndex, 5:6));
if isempty(options.readSeeds)
    cutSeeds = @(blockIndex) [];
else
    cutSeeds = @(blockIndex) options.readSeeds(blockRanges(blockIndex, 1:2), blockRanges(blockIndex, 3:4), blockRanges(blockIndex, 5:6));
end
if isempty(options.readExcluded)
    cutExcluded = @(blockIndex) [];
else
    cutExcluded = @(blockIndex) options.readExcluded(blockRanges(blockIndex, 1:2), blockRanges(blockIndex, 3:4), blockRanges(blockIndex, 5:6));
end
coreInsideBlock = @(blockIndex) coreRanges(blockIndex, :) - blockRanges(blockIndex, [1 1 3 3 5 5]) + 1;

% the progress names the largest block with its overlap, height x width x depth
blockSizeText = sprintf('(%dx%dx%d)', max(blockRanges(:, [2 4 6]) - blockRanges(:, [1 3 5]) + 1, [], 1));
if isempty(pool)
    startMessage = sprintf('%s: %d blocks %s, one after the other...', options.stepName, numBlocks, blockSizeText);
else
    startMessage = sprintf('%s: %d blocks %s on %d workers...', options.stepName, numBlocks, blockSizeText, numConcurrent);
end
if localProgress(wb, startMessage); cancelled = true; return; end

%% calculate the blocks and put them in place in their own order
% The labels start as uint16 and become uint32 when the numbers run out; the raw
% store of the store route is uint32 from the start
hasDialog = ~isempty(wb) && isvalid(wb);
if hasDialog; wb.Indeterminate = 'off'; wb.Value = 0; end
if isStore
    rawPath = localRawStorePath(storePath);
    localRemoveStore(rawPath);
    rawStore = localCreateStore(rawPath, volumeSize, 'uint32', chunkShape);
    removeRaw = onCleanup(@() localRemoveStore(rawPath));    % the raw store never outlives the run
    rawVoxelParts = cell(numBlocks, 1);     % the voxels of every label of a block, in their order
    readRaw = @(rows, columns, slices) rawStore.read([rows(1) rows(2) + 1; columns(1) columns(2) + 1; slices(1) slices(2) + 1]);
else
    labels = zeros(volumeSize, 'uint16');
end
numLabels = 0;
seedParts = cell(numBlocks, 1);    % the seed numbers of the labels of every block, in their order
futures = cell(numBlocks, 1);
results = cell(numBlocks, 1);      % {labels, seedOfLabel} of a block that came back
nextToSend = 1;
nextToPlace = 1;
try
    while nextToPlace <= numBlocks
        if isempty(pool)
            [blockLabels, seedOfLabel] = localBlockLabels(blockFunction, cutBlock(nextToPlace), coreInsideBlock(nextToPlace), ...
                cutSeeds(nextToPlace), cutExcluded(nextToPlace));
            results{nextToPlace} = {blockLabels, seedOfLabel};
        else
            while nextToSend <= numBlocks && nextToSend - nextToPlace < 2 * numConcurrent
                futures{nextToSend} = parfeval(pool, @localBlockLabels, 2, blockFunction, cutBlock(nextToSend), ...
                    coreInsideBlock(nextToSend), cutSeeds(nextToSend), cutExcluded(nextToSend));
                nextToSend = nextToSend + 1;
            end
            wait(futures{nextToPlace}, 'finished', 0.5);
            for blockIndex = nextToPlace:nextToSend - 1
                if ~isempty(futures{blockIndex}) && strcmp(futures{blockIndex}.State, 'finished')
                    [blockLabels, seedOfLabel] = fetchOutputs(futures{blockIndex});   % rethrows an error of the block
                    results{blockIndex} = {blockLabels, seedOfLabel};
                    futures{blockIndex} = [];   % release the copy of the labels held by the future
                end
            end
        end

        while nextToPlace <= numBlocks && ~isempty(results{nextToPlace})
            [blockLabels, seedParts{nextToPlace}] = results{nextToPlace}{:};
            results{nextToPlace} = [];
            maxLabel = double(max(blockLabels, [], 'all'));
            range = coreRanges(nextToPlace, :);
            if isStore
                % the labels of a block are 1..maxLabel without gaps (localBlockLabels)
                if maxLabel > 0
                    rawVoxelParts{nextToPlace} = accumarray(double(blockLabels(blockLabels > 0)), 1, [maxLabel 1]);
                    blockLabels = uint32(blockLabels);
                    isLabelled = blockLabels > 0;
                    blockLabels(isLabelled) = blockLabels(isLabelled) + numLabels;
                    numLabels = numLabels + maxLabel;
                    rawStore.write(blockLabels, [range(1) range(2) + 1; range(3) range(4) + 1; range(5) range(6) + 1]);
                end
            else
                if numLabels + maxLabel > 65535 && isa(labels, 'uint16')
                    labels = uint32(labels);
                end
                if maxLabel > 0
                    blockLabels = cast(blockLabels, class(labels));
                    isLabelled = blockLabels > 0;
                    blockLabels(isLabelled) = blockLabels(isLabelled) + numLabels;
                    numLabels = numLabels + maxLabel;
                end
                labels(range(1):range(2), range(3):range(4), range(5):range(6)) = blockLabels;
            end
            nextToPlace = nextToPlace + 1;
        end
        clear blockLabels isLabelled

        if hasDialog
            numReady = nextToPlace - 1 + nnz(~cellfun(@isempty, results));
            wb.Value = numReady / numBlocks;
            wb.Message = sprintf('%s: %d of %d blocks %s are ready', options.stepName, numReady, numBlocks, blockSizeText);
            drawnow;
            if wb.CancelRequested
                localCancelBlocks(futures);
                cancelled = true;
                labels = [];
                return;
            end
        end
    end
catch blockError
    localCancelBlocks(futures);     % an error in one block: do not leave the others running
    rethrow(blockError);
end
clear results blockLabels seedOfLabel
labelSeed = vertcat(zeros(0, 1), seedParts{:});
clear seedParts
if isStore
    rawVoxels = vertcat(zeros(0, 1), rawVoxelParts{:});
    clear rawVoxelParts
end
if hasDialog; wb.Indeterminate = 'on'; end
if localProgress(wb, 'Joining the blocks...'); cancelled = true; labels = []; return; end
if numLabels == 0
    % nothing was labelled
    if isStore
        localRemoveStore(storePath);
        labels = localStoreReader(localCreateStore(storePath, volumeSize, 'uint16', chunkShape), volumeSize, 'uint16', storePath);
        labelVoxels = zeros(0, 1);
    end
    return;
end

%% join the two halves of a label that a border between two blocks cuts
joinedA = cell(0, 1);
joinedB = cell(0, 1);
for dimension = 1:3
    for border = borders{dimension}(2:end - 1)
        if isStore
            [sideA, sideB] = localPlanes(readRaw, volumeSize, dimension, border);
        else
            index = {':', ':', ':'};
            index{dimension} = border;
            sideA = labels(index{:});
            index{dimension} = border + 1;
            sideB = labels(index{:});
        end
        isTouching = sideA > 0 & sideB > 0;
        if ~any(isTouching, 'all'); continue; end
        [pairs, ~, pairOfVoxel] = unique([sideA(isTouching), sideB(isTouching)], 'rows');
        pairs = double(pairs);
        contact = accumarray(pairOfVoxel, 1);
        cutSurfaceA = accumarray(double(sideA(sideA > 0)), 1, [numLabels, 1]);
        cutSurfaceB = accumarray(double(sideB(sideB > 0)), 1, [numLabels, 1]);
        largestContactOfA = accumarray(pairs(:, 1), contact, [numLabels, 1], @max);
        largestContactOfB = accumarray(pairs(:, 2), contact, [numLabels, 1], @max);
        % each is the main partner of the other, they share at least half of the
        % smaller cut surface, and they do not carry two different manual seeds
        seedA = labelSeed(pairs(:, 1));
        seedB = labelSeed(pairs(:, 2));
        isJoined = contact == largestContactOfA(pairs(:, 1)) & contact == largestContactOfB(pairs(:, 2)) & ...
            contact >= 0.5 * min(cutSurfaceA(pairs(:, 1)), cutSurfaceB(pairs(:, 2))) & ...
            (seedA == 0 | seedB == 0 | seedA == seedB);
        joinedA{end + 1, 1} = pairs(isJoined, 1); %#ok<AGROW>
        joinedB{end + 1, 1} = pairs(isJoined, 2); %#ok<AGROW>
    end
end
joinedA = vertcat(joinedA{:});
joinedB = vertcat(joinedB{:});
groupOfLabel = (1:numLabels)';
if ~isempty(joinedA)
    groupOfLabel = conncomp(graph(joinedA, joinedB, [], numLabels))';
    % a chain of joins can still bring two different seed numbers together
    % through pieces without a seed: the pieces of such a group stay apart
    isSeeded = labelSeed > 0;
    numGroups = max(groupOfLabel);
    highestSeed = accumarray(groupOfLabel(isSeeded), labelSeed(isSeeded), [numGroups 1], @max);
    lowestSeed = accumarray(groupOfLabel(isSeeded), labelSeed(isSeeded), [numGroups 1], @min);
    isInConflict = highestSeed(groupOfLabel) ~= lowestSeed(groupOfLabel);
    groupOfLabel(isInConflict) = numGroups + (1:nnz(isInConflict))';
    labelSeed = accumarray(groupOfLabel, labelSeed, [max(groupOfLabel) 1], @max);
    if ~isStore
        if max(groupOfLabel) > double(intmax(class(labels))); labels = uint32(labels); end
        labels = localRelabel(labels, cast([0; groupOfLabel], class(labels)));
    end
end
if isStore
    [labels, labelSeed, labelVoxels, cancelled] = localStoreFinish(readRaw, volumeSize, borders, groupOfLabel, ...
        labelSeed, rawVoxels, storePath, chunkShape, wb, options.separateLabels);
    return;
end
if ~options.separateLabels; return; end

%% a line where the blocks disagree
% two labels that were not joined but touch across a border, diagonals included,
% get a line of one voxel between them, as everywhere else in the volume
for dimension = 1:3
    for border = borders{dimension}(2:end - 1)
        index = {':', ':', ':'};
        index{dimension} = border;
        sideA = labels(index{:});
        index{dimension} = border + 1;
        sideB = labels(index{:});
        highestNeighbour = imdilate(sideA, ones(3, 3, 3));
        sideA(sideA == 0) = intmax(class(sideA));
        lowestNeighbour = imerode(sideA, ones(3, 3, 3));
        isConflict = sideB > 0 & highestNeighbour > 0 & (highestNeighbour ~= sideB | lowestNeighbour ~= sideB);
        if any(isConflict, 'all')
            sideB(isConflict) = 0;
            labels(index{:}) = sideB;
        end
    end
end
end

function [labels, seedOfLabel] = localBlockLabels(blockFunction, block, coreRange, seeds, excluded)
% Runs on a worker, or on the client without a pool: the labels of one block,
% cut down to its core and numbered 1..N without gaps, so that the blocks use as
% few numbers as possible and the volume can stay uint16, and the manual seed
% number of each of them (0 = none) as far as its core shows it. coreRange is
% [row1 row2 column1 column2 slice1 slice2] of the core inside the block
labels = blockFunction(block, seeds, excluded);
clear block excluded
labels = labels(coreRange(1):coreRange(2), coreRange(3):coreRange(4), coreRange(5):coreRange(6));
if ~isempty(seeds); seeds = seeds(coreRange(1):coreRange(2), coreRange(3):coreRange(4), coreRange(5):coreRange(6)); end
seedOfLabel = zeros(0, 1);
maxLabel = double(max(labels, [], 'all'));
if maxLabel == 0
    labels = zeros(size(labels), 'uint16');
    return;
end
isPresent = false(maxLabel, 1);
isPresent(labels(labels > 0)) = true;
newIndex = cumsum(isPresent);
if newIndex(end) <= 65535
    lookup = uint16([0; newIndex]);
else
    lookup = uint32([0; newIndex]);
end
labels = localRelabel(labels, lookup);
seedOfLabel = localSeedOfLabels(labels, seeds);
end

function seedOfLabel = localSeedOfLabels(labels, seeds)
% [max(labels) x 1] number of the manual seed in every label, 0 for none; a label
% that holds two numbers (two seeds that touched) keeps the larger. Slab by slab,
% so that no logical array of the whole block is made
numLabels = double(max(labels, [], 'all'));
seedOfLabel = zeros(numLabels, 1);
if isempty(seeds) || numLabels == 0; return; end
slabSlices = localSlabSlices(size(labels, 1), size(labels, 2));
numSlices = size(labels, 3);
for firstSlice = 1:slabSlices:numSlices
    slices = firstSlice:min(firstSlice + slabSlices - 1, numSlices);
    labelSlab = labels(:, :, slices);
    seedSlab = seeds(:, :, slices);
    isSeed = seedSlab > 0 & labelSlab > 0;
    if ~any(isSeed, 'all'); continue; end
    seedOfLabel = max(seedOfLabel, accumarray(double(labelSlab(isSeed)), double(seedSlab(isSeed)), [numLabels 1], @max));
end
end

function labels = localRelabel(labels, lookup)
% labels = lookup(labels + 1), slab by slab: the index has to be double, and for
% the whole volume at once it would take 8 bytes per voxel. lookup is a column
% of the class of the result; the result is written in place when the classes agree
slabSlices = localSlabSlices(size(labels, 1), size(labels, 2));
numSlices = size(labels, 3);
if isa(labels, class(lookup))
    for firstSlice = 1:slabSlices:numSlices
        slices = firstSlice:min(firstSlice + slabSlices - 1, numSlices);
        labels(:, :, slices) = lookup(double(labels(:, :, slices)) + 1);
    end
else
    relabelled = zeros(size(labels), class(lookup));
    for firstSlice = 1:slabSlices:numSlices
        slices = firstSlice:min(firstSlice + slabSlices - 1, numSlices);
        relabelled(:, :, slices) = lookup(double(labels(:, :, slices)) + 1);
    end
    labels = relabelled;
end
end

function slabSlices = localSlabSlices(height, width)
% slices in one slab of the slab-wise loops: about 32 million voxels
slabSlices = max(1, floor(2^25 / (height * width)));
end

function [labels, labelSeed, labelVoxels, cancelled] = localStoreFinish(readRaw, volumeSize, borders, groupOfLabel, labelSeed, rawVoxels, storePath, chunkShape, wb, separateLabels)
% The store route after the joins: the lines where the blocks disagree, the
% counts and the final numbers, written once from the raw store to the store at
% storePath. groupOfLabel is the group of every raw label (the joins), labelSeed
% the seed of every group, rawVoxels the voxels of every raw label in the cores.
%
% The lines are those of the in-memory loop of the main function, in the same
% order: that loop sets voxels of the plane after a border to 0 in place, and a
% later plane that crosses them sees the zeros. Here the planes are read from the
% raw store through the groups, every zeroed voxel goes into a list (zeroVoxels,
% [row column slice], and its raw label), and a plane gets the zeros of the list
% before it is tested, so the labels are those of the in-memory route voxel for
% voxel. The list holds a part of the border planes only. A group whose voxels the
% lines took all is dropped, and the groups are numbered 1..N without gaps,
% uint16 when N fits
labels = [];
labelVoxels = [];
cancelled = false;
lookupGroup = uint32([0; groupOfLabel]);
zeroVoxels = zeros(0, 3);
zeroRaw = zeros(0, 1);
if ~separateLabels; borders = {[], [], []}; end   % no lines: no plane to test
for dimension = 1:3
    for border = borders{dimension}(2:end - 1)
        [rawA, rawB] = localPlanes(readRaw, volumeSize, dimension, border);
        sideA = localZeroPlane(reshape(lookupGroup(double(rawA) + 1), size(rawA)), zeroVoxels, dimension, border);
        sideB = localZeroPlane(reshape(lookupGroup(double(rawB) + 1), size(rawB)), zeroVoxels, dimension, border + 1);
        highestNeighbour = imdilate(sideA, ones(3, 3, 3));
        sideA(sideA == 0) = intmax(class(sideA));
        lowestNeighbour = imerode(sideA, ones(3, 3, 3));
        isConflict = sideB > 0 & highestNeighbour > 0 & (highestNeighbour ~= sideB | lowestNeighbour ~= sideB);
        if any(isConflict, 'all')
            [row, column, slice] = ind2sub(size(sideB, 1:3), find(isConflict));
            positions = [row column slice];
            positions(:, dimension) = border + 1;
            zeroVoxels = [zeroVoxels; positions]; %#ok<AGROW>
            zeroRaw = [zeroRaw; double(rawB(isConflict))]; %#ok<AGROW>
        end
    end
end
clear rawA rawB sideA sideB highestNeighbour lowestNeighbour isConflict

numGroups = max(groupOfLabel);
groupVoxels = accumarray(groupOfLabel, rawVoxels, [numGroups 1]);
if ~isempty(zeroRaw); groupVoxels = groupVoxels - accumarray(groupOfLabel(zeroRaw), 1, [numGroups 1]); end
isEmptyGroup = groupVoxels == 0;
newIndex = cumsum(~isEmptyGroup);
newIndex(isEmptyGroup) = 0;
labelVoxels = groupVoxels(~isEmptyGroup);
labelSeed = labelSeed(1:numGroups);
labelSeed = labelSeed(~isEmptyGroup);
className = 'uint16';
if numel(labelVoxels) > 65535; className = 'uint32'; end
finalOfRaw = cast([0; newIndex(groupOfLabel)], className);

% the final numbers, tile by tile in whole chunks of the store
localRemoveStore(storePath);
finalStore = localCreateStore(storePath, volumeSize, className, chunkShape);
tiles = localChunkTiles(volumeSize, 2^25, chunkShape);
numTiles = size(tiles, 1);
for tileIndex = 1:numTiles
    if localProgress(wb, sprintf('Writing the labels (%d of %d)...', tileIndex, numTiles))
        localRemoveStore(storePath);
        cancelled = true;
        return;
    end
    box = tiles(tileIndex, :);
    raw = readRaw(box(1:2), box(3:4), box(5:6));
    final = reshape(finalOfRaw(double(raw) + 1), size(raw));
    inTile = all(zeroVoxels >= box([1 3 5]) & zeroVoxels <= box([2 4 6]), 2);
    if any(inTile)
        positions = zeroVoxels(inTile, :) - box([1 3 5]) + 1;
        final(sub2ind(size(final, 1:3), positions(:, 1), positions(:, 2), positions(:, 3))) = 0;
    end
    finalStore.write(final, [box(1) box(2) + 1; box(3) box(4) + 1; box(5) box(6) + 1]);
end
labels = localStoreReader(finalStore, volumeSize, className, storePath);
end

function tiles = localChunkTiles(volumeSize, maxVoxels, chunkShape)
% boxes [row1 row2 column1 column2 slice1 slice2] of whole chunks that cover the
% volume once, each at most about maxVoxels (at least one chunk): one chunk deep,
% and as many chunk rows and columns as fit
chunkShape = min(chunkShape, volumeSize);
chunksPerTile = max(1, floor(maxVoxels / prod(chunkShape)));
columnChunks = min(ceil(volumeSize(2) / chunkShape(2)), max(1, floor(sqrt(chunksPerTile))));
rowChunks = min(ceil(volumeSize(1) / chunkShape(1)), max(1, floor(chunksPerTile / columnChunks)));
tileShape = [rowChunks columnChunks 1] .* chunkShape;
[sliceStart, rowStart, columnStart] = ndgrid(1:tileShape(3):volumeSize(3), 1:tileShape(1):volumeSize(1), 1:tileShape(2):volumeSize(2));
tiles = [rowStart(:), min(volumeSize(1), rowStart(:) + tileShape(1) - 1), ...
    columnStart(:), min(volumeSize(2), columnStart(:) + tileShape(2) - 1), ...
    sliceStart(:), min(volumeSize(3), sliceStart(:) + tileShape(3) - 1)];
end

function [planeA, planeB] = localPlanes(readBox, volumeSize, dimension, position)
% the planes at position and position + 1 along dimension, read through readBox
% ([first last] ranges) in one read: a store decodes their chunks once
ranges = [1 volumeSize(1); 1 volumeSize(2); 1 volumeSize(3)];
ranges(dimension, :) = [position position + 1];
both = readBox(ranges(1, :), ranges(2, :), ranges(3, :));
index = {':', ':', ':'};
index{dimension} = 1;
planeA = both(index{:});
index{dimension} = 2;
planeB = both(index{:});
end

function plane = localZeroPlane(plane, zeroVoxels, dimension, position)
% the voxels of zeroVoxels ([row column slice]) that lie in the plane at position
% along dimension, set to 0
isInPlane = zeroVoxels(:, dimension) == position;
if ~any(isInPlane); return; end
positions = zeroVoxels(isInPlane, :);
positions(:, dimension) = 1;
plane(sub2ind(size(plane, 1:3), positions(:, 1), positions(:, 2), positions(:, 3))) = 0;
end

function store = localCreateStore(path, volumeSize, className, chunkShape)
% a new label store: Zarr, chunks of chunkShape, zstd
store = io.zarr.Array.create(path, volumeSize, className, 'chunkShape', min(chunkShape, volumeSize), ...
    'compressors', 'zstd', 'filters', 'none');
end

function reader = localStoreReader(store, volumeSize, className, path)
% the labels of a store as the reader this function returns
reader = struct('size', volumeSize, 'className', className, 'path', path, ...
    'read', @(rows, columns, slices) store.read([rows(1) rows(2) + 1; columns(1) columns(2) + 1; slices(1) slices(2) + 1]));
end

function path = localRawStorePath(storePath)
% the raw store of the store route, next to the final one
[folder, name, extension] = fileparts(storePath);
path = fullfile(folder, [name '_raw' extension]);
end

function localRemoveStore(path)
% delete a store folder when it exists
if isfolder(path); rmdir(path, 's'); end
end

function localCancelBlocks(futures)
% stop the blocks that were not collected yet
for blockIndex = 1:numel(futures)
    if ~isempty(futures{blockIndex}); cancel(futures{blockIndex}); end
end
end

function cancelRequested = localProgress(wb, message)
% write the step into the caller's progress dialog and report its Cancel state
cancelRequested = false;
if isempty(wb) || ~isvalid(wb); return; end
wb.Message = message;
drawnow;
cancelRequested = wb.CancelRequested;
end
