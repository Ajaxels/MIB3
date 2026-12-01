function [Graphcut, cancelled] = calcSupervoxels(Graphcut, img, parLoopOptions, usePrecomputedSlic)
% CALCSUPERVOXELS - Generate 3D supervoxels and build the boundary graph for graph-cut.
%
% Syntax:
%   .. code-block:: matlab
%
%      Graphcut = controllers.Graphcut.calcSupervoxels(Graphcut, img, parLoopOptions)
%      Graphcut = controllers.Graphcut.calcSupervoxels(Graphcut, img, parLoopOptions, usePrecomputedSlic)
%      [Graphcut, cancelled] = controllers.Graphcut.calcSupervoxels(Graphcut, img, parLoopOptions, usePrecomputedSlic)
%
% Input Arguments:
%   - **Graphcut** - struct with graphcut data (fields modified by this function):
%
%     - ``.slic``        - label array (read when ``usePrecomputedSlic=1``, written otherwise)
%     - ``.noPix``       - number of supervoxels (written)
%     - ``.Edges``       - cell of ``[N×2]`` adjacency edge lists (written)
%     - ``.EdgesValues`` - cell of ``[N×1]`` edge values (written): SLIC - the absolute
%       difference of the mean intensities of the two supervoxels; Watershed - the mean
%       intensity of the watershed-line voxels between them
%     - ``.EdgesArea``   - cell of ``[N×1]`` contact sizes per edge (written), the third
%       output of ``imRichRAG``: SLIC - the number of touching voxel faces; Watershed -
%       the number of line positions that link the two supervoxels. Used by
%       ``recalcGraph_Callback`` when *Weight by contact size* is ticked
%     - ``.dilateMode``  - ``'pre'`` or ``'post'``; set by Watershed path
%
%   - **img** - [uint8 | uint16] 3-D image array ``[height × width × depth]``
%   - **parLoopOptions** - struct with processing options:
%
%     - ``.binVal``             - [1×2 numeric] ``[xyBin, zBin]`` binning factors
%     - ``.binHeight``          - [numeric] pre-calculated binned height
%     - ``.binWidth``           - [numeric] pre-calculated binned width
%     - ``.binDepth``           - [numeric] pre-calculated binned depth
%     - ``.waitbar``            - ``uiprogressdlg`` handle or ``[]`` to skip progress updates
%     - ``.cancelProgressBar``  - ``uiprogressdlg`` handle or ``[]``; checked at phase
%       boundaries so the user can cancel without disrupting the progress display
%     - ``.viewPort``           - struct with ``.min``, ``.max``, ``.gamma`` for contrast mapping
%     - ``.onFlyImageStretch``  - [logical] use auto-stretch instead of viewPort limits
%     - ``.superPixType``       - [char] ``'SLIC'`` or ``'Watershed'``
%     - ``.blackOnWhite``       - [logical] invert image before watershed
%     - ``.superpixelSize``     - [numeric] target supervoxel volume (SLIC) or h-minima depth (Watershed)
%     - ``.superpixelCompact``  - [numeric] SLIC compactness parameter
%     - ``.tilesX``             - [numeric] number of SLIC tiles in X
%     - ``.tilesY``             - [numeric] number of SLIC tiles in Y
%     - ``.pool``               - *(optional)* ``parallel.Pool`` or ``[]`` (default); with a
%       pool, the Watershed of a 3D volume runs in overlapping blocks on its workers
%       (:func:`utils.planLabelBlocks`, :func:`utils.labelsInBlocks`, overlap 16; the
%       supervoxels at the borders between blocks can differ from those of one piece,
%       measured Dice of the cut 0.998 or more). SLIC runs in overlapping blocks as
%       well, at least one per worker and at least ``tilesX`` x ``tilesY``, every block
%       with the number of supervoxels of its size; halves of a supervoxel cut by a
%       border are joined by the rule of ``labelsInBlocks``, without lines between the
%       blocks (``separateLabels`` false). The graph that follows (``imRichRAG``, and for
%       SLIC the mean intensities of ``regionprops``) is calculated on the workers as
%       well, in blocks without overlap (``localGraphInBlocks``): the same edges and
%       contacts as on the whole volume, the values up to the order of summation. The
%       removal of isolated supervoxels and the dilation of Watershed stay on the client.
%       Without a pool, SLIC keeps its tiles of ``tilesX`` x ``tilesY`` without
%       overlap, one after the other. Set only in 3D mode: in the grid mode every tile
%       already runs on a worker
%     - ``.blockOverlap``       - *(optional)* voxels of the neighbours around every block
%       with a pool; default 16
%
%   - **usePrecomputedSlic** *(optional)* - [logical] when ``1``, skip supervoxel
%     calculation and use ``Graphcut.slic`` as-is; default: ``0``
%
% Output Arguments:
%   - **Graphcut** - updated struct with ``.slic``, ``.noPix``, ``.Edges``,
%     ``.EdgesValues``, ``.EdgesArea``, and (Watershed only) ``.dilateMode`` populated
%   - **cancelled** *(optional)* - [logical] ``true`` when the user cancelled via
%     ``parLoopOptions.cancelProgressBar``; the caller must detect this and clean up

if nargin < 4; usePrecomputedSlic = 0; end
cancelled = false;
if ~isfield(parLoopOptions, 'cancelProgressBar'); parLoopOptions.cancelProgressBar = []; end
if ~isfield(parLoopOptions, 'pool'); parLoopOptions.pool = []; end
if ~isfield(parLoopOptions, 'blockOverlap'); parLoopOptions.blockOverlap = 16; end
cancelPB = parLoopOptions.cancelProgressBar;

img = squeeze(img);

% bin dataset
if parLoopOptions.binVal(1) ~= 1 || parLoopOptions.binVal(2) ~= 1
    if ~isempty(parLoopOptions.waitbar)
        parLoopOptions.waitbar.Value = 0.05;
        parLoopOptions.waitbar.Message = 'Binning the dataset...';
    end
    resizeOptions.height = parLoopOptions.binHeight;
    resizeOptions.width  = parLoopOptions.binWidth;
    resizeOptions.depth  = parLoopOptions.binDepth;
    resizeOptions.method = 'bicubic';
    img = utils.resizeImage3d(img, [], resizeOptions);
end

% convert to 8-bit
currViewPort = parLoopOptions.viewPort;
if isa(img, 'uint16')
    if parLoopOptions.onFlyImageStretch
        for sliceId = 1:size(img, 3)
            img(:,:,sliceId) = imadjust(img(:,:,sliceId), stretchlim(img(:,:,sliceId),[0 1]), []);
        end
    else
        for sliceId = 1:size(img, 3)
            img(:,:,sliceId) = imadjust(img(:,:,sliceId), [currViewPort.min/65535 currViewPort.max/65535], [0 1], currViewPort.gamma);
        end
    end
    img = uint8(img/255);
else
    if currViewPort.min > 1 || currViewPort.max < 255
        for sliceId = 1:size(img, 3)
            img(:,:,sliceId) = imadjust(img(:,:,sliceId), [currViewPort.min/255 currViewPort.max/255], [0 1], currViewPort.gamma);
        end
    end
end

dims = size(img);

if strcmp(parLoopOptions.superPixType, 'SLIC')
    Graphcut.noPix = ceil(dims(1)*dims(2)*dims(3) / parLoopOptions.superpixelSize);

    if usePrecomputedSlic == 0
        if ~isempty(parLoopOptions.waitbar)
            parLoopOptions.waitbar.Value = 0.05;
            parLoopOptions.waitbar.Message = sprintf('Calculating %d SLIC supervoxels...', Graphcut.noPix);
        end

        tilesX = parLoopOptions.tilesX;
        tilesY = parLoopOptions.tilesY;
        % 3D mode with the parallel checkbox: SLIC in overlapping blocks on the workers
        % (utils.labelsInBlocks), at least one block per worker and at least as many
        % as the tiles of Chop X/Y. The MEX allocates about 25 bytes per voxel (labels,
        % corrected labels, seed indices: int32; distances: double; intensities:
        % uint8), the +1 makes one more int32 copy: planned at 32 with the input
        blockCounts = [1 1 1];
        if ~isempty(parLoopOptions.pool) && size(img, 3) > 1
            planOptions = struct('pool', parLoopOptions.pool, 'overlap', parLoopOptions.blockOverlap, 'workerBytes', 32, ...
                'sentBytes', 1, 'assembledBytes', 4, 'minBlocks', max(parLoopOptions.pool.NumWorkers, tilesX * tilesY));
            blockCounts = utils.planLabelBlocks(size(img, 1:3), planOptions);
        end
        if prod(blockCounts) > 1
            % every block gets the number of supervoxels of its size, overlap included,
            % so that they keep the size asked for; SLIC labels from 0, the blocks need
            % 0 free for the lines, which are not drawn here (separateLabels false: SLIC
            % supervoxels touch, the graph takes the voxels in contact)
            superpixelSize = parLoopOptions.superpixelSize;
            superpixelCompact = parLoopOptions.superpixelCompact;
            blockFunction = @(block, ~, ~) localSlicOfBlock(block, superpixelSize, superpixelCompact);
            blockOptions = struct('pool', parLoopOptions.pool, 'overlap', parLoopOptions.blockOverlap, ...
                'waitbar', parLoopOptions.waitbar, 'stepName', 'SLIC', 'separateLabels', false);
            if isempty(blockOptions.waitbar); blockOptions.waitbar = cancelPB; end
            readRegion = @(rows, columns, slices) img(rows(1):rows(2), columns(1):columns(2), slices(1):slices(2));
            [Graphcut.slic, ~, cancelled] = utils.labelsInBlocks(readRegion, size(img, 1:3), blockFunction, blockCounts, blockOptions);
            clear readRegion
            if cancelled; return; end
            % the numbers of the labels joined across the borders stay unused
            Graphcut.noPix = double(max(Graphcut.slic, [], 'all'));
        elseif tilesX > 1 || tilesY > 1
            [heightChop, widthChop, depthChop] = size(img);
            Graphcut.slic = zeros([heightChop widthChop depthChop], 'int32');
            noPix  = 0;
            xStep  = ceil(widthChop  / tilesX);
            yStep  = ceil(heightChop / tilesY);
            for x = 1:tilesX
                for y = 1:tilesY
                    yMin = (y-1)*yStep + 1;
                    yMax = min([(y-1)*yStep + yStep, heightChop]);
                    xMin = (x-1)*xStep + 1;
                    xMax = min([(x-1)*xStep + xStep, widthChop]);
                    [slicChop, noPixChop] = slicsupervoxelmex_byte( ...
                        img(yMin:yMax, xMin:xMax, :), ...
                        round(Graphcut.noPix / (tilesX * tilesY)), ...
                        parLoopOptions.superpixelCompact);
                    Graphcut.slic(yMin:yMax, xMin:xMax, :) = slicChop + noPix + 1;
                    noPix = noPixChop + noPix;

                    % check for cancel
                    if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
                end
            end
            Graphcut.noPix = double(noPix);
        else
            [Graphcut.slic, Graphcut.noPix] = slicsupervoxelmex_byte(img, Graphcut.noPix, parLoopOptions.superpixelCompact);
            Graphcut.noPix = double(Graphcut.noPix);
            Graphcut.slic  = Graphcut.slic + 1;
        end
    end

    % check for cancel
    if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end

    if ~isempty(parLoopOptions.pool) && size(img, 3) > 1
        % with a pool: the mean intensities and the graph in blocks on the workers
        [edges, ~, Graphcut.EdgesArea{1}, meanVals, cancelled] = localGraphInBlocks(Graphcut.slic, img, 0, ...
            parLoopOptions.pool, true, parLoopOptions.waitbar, cancelPB);
        if cancelled; return; end
        meanVals = meanVals';
    else
        if ~isempty(parLoopOptions.waitbar)
            parLoopOptions.waitbar.Value = 0.25;
            parLoopOptions.waitbar.Message = 'Calculating MeanIntensity for labels...';
        end
        STATS = regionprops(Graphcut.slic, img, 'MeanIntensity');

        if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end

        if ~isempty(parLoopOptions.waitbar)
            parLoopOptions.waitbar.Value = 0.3;
            parLoopOptions.waitbar.Message = 'Calculating adjacent matrix for labels...';
        end
        % regions in direct contact (gap 0): the same edges as imRAG(slic, 0), with the contact size
        [edges, ~, Graphcut.EdgesArea{1}] = imRichRAG(Graphcut.slic, 0, img);
        meanVals = [STATS.MeanIntensity];
    end
    Graphcut.Edges{1} = double(edges);
    Graphcut.EdgesValues{1} = abs(meanVals(Graphcut.Edges{1}(:,1)) - meanVals(Graphcut.Edges{1}(:,2)))';

else    % Watershed supervoxels

    if usePrecomputedSlic == 0
        if parLoopOptions.blackOnWhite == 1
            if ~isempty(parLoopOptions.waitbar)
                parLoopOptions.waitbar.Value = 0.05;
                parLoopOptions.waitbar.Message = 'Complementing the image...';
            end
            img = imcomplement(img);
            % cancel check
            if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
        end

        if ~isempty(parLoopOptions.waitbar)
            parLoopOptions.waitbar.Value = 0.1;
            parLoopOptions.waitbar.Message = 'Extended-minima transform...';
        end

        % 3D mode with the parallel checkbox: the same watershed in overlapping blocks
        % on the workers of the pool, at least one block per worker. Peak of
        % imextendedmin + imimposemin + watershed measured at 20 bytes per voxel on top
        % of the uint8 input (development/graphcut/benchWatershedBlocks.m), planned at
        % 22 plus the input; the client keeps the assembled labels (uint32, 4 bytes)
        blockCounts = [1 1 1];
        if ~isempty(parLoopOptions.pool) && size(img, 3) > 1
            planOptions = struct('pool', parLoopOptions.pool, 'overlap', parLoopOptions.blockOverlap, 'workerBytes', 23, 'sentBytes', 1, ...
                'assembledBytes', 4);
            blockCounts = utils.planLabelBlocks(size(img, 1:3), planOptions);
        end
        if prod(blockCounts) > 1
            minimaDepth = parLoopOptions.superpixelSize;
            if minimaDepth > 0
                blockFunction = @(block, ~, ~) watershed(imimposemin(block, imextendedmin(block, minimaDepth)));
            else
                blockFunction = @(block, ~, ~) watershed(block);
            end
            blockOptions.pool = parLoopOptions.pool;
            blockOptions.overlap = parLoopOptions.blockOverlap;
            blockOptions.waitbar = parLoopOptions.waitbar;
            if isempty(blockOptions.waitbar); blockOptions.waitbar = cancelPB; end
            readRegion = @(rows, columns, slices) img(rows(1):rows(2), columns(1):columns(2), slices(1):slices(2));
            [Graphcut.slic, ~, cancelled] = utils.labelsInBlocks(readRegion, size(img, 1:3), blockFunction, blockCounts, blockOptions);
            clear readRegion
            if cancelled; return; end
        elseif parLoopOptions.superpixelSize > 0
            mask = imextendedmin(img, parLoopOptions.superpixelSize);
            % cancel check
            if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
            if ~isempty(parLoopOptions.waitbar)
                parLoopOptions.waitbar.Value = 0.15;
                parLoopOptions.waitbar.Message = 'Impose minima...';
            end
            mask = imimposemin(img, mask);
            % cancel check
            if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
            if ~isempty(parLoopOptions.waitbar)
                parLoopOptions.waitbar.Value = 0.2;
                parLoopOptions.waitbar.Message = 'Calculating watershed...';
            end
            Graphcut.slic = watershed(mask);
            % cancel check
            if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
        else
            if ~isempty(parLoopOptions.waitbar)
                parLoopOptions.waitbar.Value = 0.2;
                parLoopOptions.waitbar.Message = 'Calculating watershed...';
            end
            Graphcut.slic = watershed(img);
            % cancel check
            if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
        end
    else
        if parLoopOptions.blackOnWhite == 1
            if ~isempty(parLoopOptions.waitbar)
                parLoopOptions.waitbar.Value = 0.05;
                parLoopOptions.waitbar.Message = 'Complementing the image...';
            end
            img = imcomplement(img);
            % cancel check
            if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end
        end
    end

    if ~isempty(parLoopOptions.waitbar)
        parLoopOptions.waitbar.Value = 0.7;
        parLoopOptions.waitbar.Message = 'Calculating adjacency graph...';
    end
    if ~isempty(parLoopOptions.pool) && size(img, 3) > 1
        % with a pool: the graph in blocks on the workers
        [Graphcut.Edges{1}, Graphcut.EdgesValues{1}, Graphcut.EdgesArea{1}, ~, cancelled] = localGraphInBlocks(Graphcut.slic, ...
            img, 1, parLoopOptions.pool, false, parLoopOptions.waitbar, cancelPB);
        if cancelled; return; end
    else
        [Graphcut.Edges{1}, Graphcut.EdgesValues{1}, Graphcut.EdgesArea{1}] = imRichRAG(Graphcut.slic, 1, img);
    end
    Graphcut.noPix = double(max(max(max(Graphcut.slic))));

    % cancel check
    if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end

    % remove isolated supervoxels: every label that no edge reaches, also below the
    % smallest and above the largest label of the edge list and in runs of missing labels
    isolatedSupervoxels = setdiff(1:double(Graphcut.noPix), double(Graphcut.Edges{1}(:)));
    if ~isempty(isolatedSupervoxels)
        Graphcut.slic(ismember(Graphcut.slic, isolatedSupervoxels)) = 0;
    end

    if ~isempty(parLoopOptions.waitbar)
        parLoopOptions.waitbar.Value = 0.9;
        parLoopOptions.waitbar.Message = 'Generating the final graph...';
    end

    Graphcut.dilateMode = 'pre';
    if strcmp(Graphcut.dilateMode, 'pre')
        Graphcut.slic = imdilate(Graphcut.slic, ones([3 3 3]));
    end
    % cancel check
    if ~isempty(cancelPB) && isvalid(cancelPB) && cancelPB.CancelRequested; cancelled = true; return; end

    % fix zero-index pixels left after exclusion / dilation
    excludeIndices = find(Graphcut.slic == 0);
    [height1, width1, depth1] = size(Graphcut.slic);
    for exIndex = 1:numel(excludeIndices)
        [~, ~, Z1] = ind2sub([height1, width1, depth1], excludeIndices(exIndex));
        if excludeIndices(exIndex) > 1
            [~, ~, Z2] = ind2sub([height1, width1, depth1], excludeIndices(exIndex)-1);
            if Z2 == Z1
                Graphcut.slic(excludeIndices(exIndex)) = Graphcut.slic(excludeIndices(exIndex)-1);
            else
                Graphcut.slic(excludeIndices(exIndex)) = Graphcut.slic(excludeIndices(exIndex)+1);
            end
        else
            Graphcut.slic(excludeIndices(exIndex)) = Graphcut.slic(excludeIndices(exIndex)+1);
        end
    end
end

% downcast slic labels to the smallest integer type that fits
if max(Graphcut.noPix) < 256
    Graphcut.slic = uint8(Graphcut.slic);
elseif max(Graphcut.noPix) < 65536
    Graphcut.slic = uint16(Graphcut.slic);
elseif max(Graphcut.noPix) < 4294967295
    Graphcut.slic = uint32(Graphcut.slic);
end

end

function labels = localSlicOfBlock(block, superpixelSize, superpixelCompact)
% SLIC of one block for utils.labelsInBlocks, on a worker: the number of
% supervoxels of the size of the block, labels from 1 (the MEX labels from 0 and
% insists on both of its outputs)
[labels, ~] = slicsupervoxelmex_byte(block, max(1, round(numel(block) / superpixelSize)), superpixelCompact);
labels = labels + 1;
end

function [edges, edgeValues, contacts, labelMeans, cancelled] = localGraphInBlocks(slic, img, gap, pool, wantLabelMeans, wb, cancelPB)
% The output of imRichRAG(slic, gap, img), calculated in blocks on the workers of
% pool, and with wantLabelMeans the mean intensity of every label (regionprops
% MeanIntensity, NaN for a number without voxels).
%
% imRichRAG takes every pair of voxels p and p + gap + 1 along each axis with two
% different labels, neither 0; the edge is the pair of labels, its value the mean
% of img at p + 1 over its pairs, its contact the number of pairs. Here every pair
% belongs to the block of its first voxel p: a block is sent with gap + 1 voxels of
% its neighbours on its far sides (none beyond the volume), and returns its edges
% with the sum of img and the number of pairs of each. The client adds them up per
% edge, so the edges and contacts are those of imRichRAG on the whole volume and the
% values the same means, summed in another order. The label means are added up the
% same way from the sums and voxel counts of every core.
%
% The blocks are planned by utils.planLabelBlocks without overlap, two per worker for
% the balance; at most two per worker are in flight. Cancel (wb, or cancelPB when wb
% is []) is polled twice a second; cancelled returns empty outputs
edges = [];
edgeValues = [];
contacts = [];
labelMeans = [];
cancelled = false;
if isempty(wb); wb = cancelPB; end
volumeSize = size(slic, 1:3);
shift = gap + 1;
numLabels = double(max(slic, [], 'all'));
% a block holds its labels (4 bytes, uint32 at most) and the image (1 byte); on the
% worker three copies of a core along one axis and their comparison at a time
planOptions = struct('pool', pool, 'overlap', 0, 'minBlocks', 2 * pool.NumWorkers, 'workerBytes', 24, ...
    'sentBytes', 5, 'assembledBytes', 0);
blockCounts = utils.planLabelBlocks(volumeSize, planOptions);
borders = cell(1, 3);
for dimension = 1:3
    borders{dimension} = round(linspace(0, volumeSize(dimension), blockCounts(dimension) + 1));
end
numBlocks = prod(blockCounts);
coreRanges = zeros(numBlocks, 6);
position = zeros(1, 3);
for blockIndex = 1:numBlocks
    [position(1), position(2), position(3)] = ind2sub(blockCounts, blockIndex);
    for dimension = 1:3
        coreRanges(blockIndex, dimension * 2 - [1 0]) = [borders{dimension}(position(dimension)) + 1, ...
            borders{dimension}(position(dimension) + 1)];
    end
end
% the core with gap + 1 voxels of the neighbours on its far sides
blockEnd = min(coreRanges(:, [2 4 6]) + shift, volumeSize);
cutBlock = @(source, blockIndex) source(coreRanges(blockIndex, 1):blockEnd(blockIndex, 1), ...
    coreRanges(blockIndex, 3):blockEnd(blockIndex, 2), coreRanges(blockIndex, 5):blockEnd(blockIndex, 3));
coreSize = @(blockIndex) coreRanges(blockIndex, [2 4 6]) - coreRanges(blockIndex, [1 3 5]) + 1;

hasDialog = ~isempty(wb) && isvalid(wb);
if hasDialog
    wb.Indeterminate = 'off';
    wb.Value = 0;
    wb.Message = sprintf('Calculating the graph: %d blocks on %d workers...', numBlocks, pool.NumWorkers);
    drawnow;
end
futures = cell(numBlocks, 1);
results = cell(numBlocks, 1);
nextToSend = 1;
numCollected = 0;
try
    while numCollected < numBlocks
        while nextToSend <= numBlocks && nextToSend - numCollected <= 2 * pool.NumWorkers
            futures{nextToSend} = parfeval(pool, @localGraphOfBlock, 5, cutBlock(slic, nextToSend), ...
                cutBlock(img, nextToSend), coreSize(nextToSend), gap, wantLabelMeans, numLabels);
            nextToSend = nextToSend + 1;
        end
        running = find(~cellfun(@isempty, futures));
        if ~isempty(running); wait(futures{running(1)}, 'finished', 0.5); end   % the oldest block
        for blockIndex = running'
            if strcmp(futures{blockIndex}.State, 'finished')
                results{blockIndex} = cell(1, 5);
                [results{blockIndex}{:}] = fetchOutputs(futures{blockIndex});   % rethrows an error of the block
                futures{blockIndex} = [];
                numCollected = numCollected + 1;
            end
        end
        if hasDialog
            wb.Value = numCollected / numBlocks;
            drawnow;
            if wb.CancelRequested
                cellfun(@(blockFuture) cancel(blockFuture), futures(~cellfun(@isempty, futures)));
                cancelled = true;
                return;
            end
        end
    end
catch blockError
    cellfun(@(blockFuture) cancel(blockFuture), futures(~cellfun(@isempty, futures)));
    rethrow(blockError);
end
if hasDialog; wb.Indeterminate = 'on'; wb.Message = 'Joining the graphs of the blocks...'; drawnow; end

% the edges of all blocks, in the order of the blocks, added up per edge
results = vertcat(results{:});
[edges, ~, edgeOfPart] = unique(vertcat(results{:, 1}), 'rows');
numEdges = size(edges, 1);
contacts = accumarray(edgeOfPart, vertcat(results{:, 3}), [numEdges 1]);
edgeValues = accumarray(edgeOfPart, vertcat(results{:, 2}), [numEdges 1]) ./ max(contacts, 1);
if wantLabelMeans
    labelSums = sum([zeros(numLabels, 1), results{:, 4}], 2);
    labelVoxels = sum([zeros(numLabels, 1), results{:, 5}], 2);
    labelMeans = labelSums ./ labelVoxels;     % NaN for a number without voxels, as regionprops
end
end

function [edges, valueSums, contacts, labelSums, labelVoxels] = localGraphOfBlock(labels, intensity, coreSize, gap, wantLabelMeans, numLabels)
% Runs on a worker: the edges of the pairs whose first voxel lies in the core of
% the block (the first coreSize voxels along each axis; labels and intensity hold
% up to gap + 1 more on the far sides), with the sum of intensity at the voxel after
% the first one and the number of pairs of every edge; with wantLabelMeans the sum
% of intensity and the number of voxels of every label in the core ([numLabels x 1])
shift = gap + 1;
blockSize = size(labels, 1:3);
pairs = cell(3, 1);
values = cell(3, 1);
for axis = 1:3
    first = {1:coreSize(1), 1:coreSize(2), 1:coreSize(3)};
    first{axis} = 1:min(coreSize(axis), blockSize(axis) - shift);   % the partner must exist
    second = first;
    second{axis} = first{axis} + shift;
    after = first;
    after{axis} = first{axis} + 1;
    labelA = labels(first{:});
    labelB = labels(second{:});
    isEdge = labelA ~= labelB & labelA ~= 0 & labelB ~= 0;
    labelA = labelA(isEdge);
    labelB = labelB(isEdge);
    pairs{axis} = [min(labelA, labelB), max(labelA, labelB)];
    valueAfter = intensity(after{:});
    values{axis} = double(valueAfter(isEdge));
end
[edges, ~, edgeOfPair] = unique(vertcat(pairs{:}), 'rows');
numEdges = size(edges, 1);
valueSums = accumarray(edgeOfPair, vertcat(values{:}), [numEdges 1]);
contacts = accumarray(edgeOfPair, 1, [numEdges 1]);
labelSums = [];
labelVoxels = [];
if wantLabelMeans
    coreLabels = labels(1:coreSize(1), 1:coreSize(2), 1:coreSize(3));
    coreIntensity = intensity(1:coreSize(1), 1:coreSize(2), 1:coreSize(3));
    isLabelled = coreLabels > 0;
    labelSums = accumarray(double(coreLabels(isLabelled)), double(coreIntensity(isLabelled)), [numLabels 1]);
    labelVoxels = accumarray(double(coreLabels(isLabelled)), 1, [numLabels 1]);
end
end
