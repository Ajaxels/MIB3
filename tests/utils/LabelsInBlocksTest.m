classdef LabelsInBlocksTest < matlab.unittest.TestCase
% LABELSINBLOCKSTEST - Tests for utils.planLabelBlocks and utils.labelsInBlocks.
%
% A watershed of a small synthetic volume (bright walls of random cells, as an
% EM image after the complement) calculated in overlapping blocks, as the
% Watershed supervoxels of Graphcut 3D mode do. What is tested:
%
%   - the plan: one piece for a small volume, at least minBlocks otherwise,
%     cores never shorter than twice the overlap, more blocks when the memory
%     is short, and the client term with a pool;
%   - the rule of the watershed: every voxel is labelled or on a line, and two
%     different labels never touch (26-connectivity), also across the borders
%     of the blocks;
%   - the result is close to the volume in one piece; the manual seeds are
%     reported per label;
%   - the store route gives the labels of the in-memory route (numbered without
%     gaps), and deletes its raw store;
%   - with a pool of 2 workers the labels are the same as without (the numbering
%     does not depend on the order in which the workers finish), and
%     controllers.Graphcut.calcSupervoxels uses the blocks with a pool.
%
% The pool tests are Integration (they start a pool of 2 when none runs). The
% Membranes to instances plugin tests the same functions through
% membraneFragments (MembraneFragmentsTest).
%
% See also: utils.planLabelBlocks, utils.labelsInBlocks, controllers.Graphcut.calcSupervoxels

    properties
        Pool
        CreatedPool = false
        Image
    end

    methods (TestClassSetup)
        function addPaths(testCase)
            testsFolder = fileparts(fileparts(mfilename('fullpath')));
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(testsFolder));
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
            % imRichRAG of calcSupervoxels is in mib/external
            externalFolder = fullfile(fileparts(testsFolder), 'mib', 'external');
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(externalFolder));
            % slicsupervoxelmex_byte of the SLIC tiles
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(externalFolder, 'Supervoxels')));
            % the store route needs zarr-matlab, which MibPathFixture does not add
            zarrFolder = fullfile(externalFolder, 'zarr-matlab');
            if isfolder(zarrFolder); testCase.applyFixture(matlab.unittest.fixtures.PathFixture(zarrFolder)); end
            testCase.Image = LabelsInBlocksTest.cellsImage([96 100 90]);
        end
    end

    methods (TestClassTeardown)
        function deletePool(testCase)
            if testCase.CreatedPool; delete(testCase.Pool); end
        end
    end

    methods (Access = private)
        function pool = startPool(testCase)
            % the pool of the session, or a pool of 2 started for this class
            pool = gcp('nocreate');
            if isempty(pool)
                pool = parpool('Processes', 2);
                testCase.Pool = pool;
                testCase.CreatedPool = true;
            end
        end
    end

    methods (Static, Access = private)
        function img = cellsImage(volumeSize)
            % bright walls between random cells of about 12 voxels across, plus noise
            rng(3);
            numCells = round(prod(volumeSize) / 12^3);
            centres = zeros(volumeSize);
            centres(randperm(prod(volumeSize), numCells)) = 1:numCells;
            [~, nearest] = bwdist(centres > 0);
            cellId = centres(nearest);
            isWall = imdilate(cellId, ones(3, 3, 3)) ~= imerode(cellId, ones(3, 3, 3));
            img = 200 * double(isWall) + 30 + 8 * randn(volumeSize);
            img = uint8(imgaussfilt3(img, 0.7));
        end

        function labels = watershedOf(img)
            % the watershed of Graphcut 3D mode, h = 10
            labels = watershed(imimposemin(img, imextendedmin(img, 10)));
        end

        function [labels, labelSeed, cancelled, labelVoxels] = runBlocks(img, blockCounts, options)
            % utils.labelsInBlocks with the watershed of Graphcut on an array
            readRegion = @(rows, columns, slices) img(rows(1):rows(2), columns(1):columns(2), slices(1):slices(2));
            blockFunction = @(block, ~, ~) watershed(imimposemin(block, imextendedmin(block, 10)));
            [labels, labelSeed, cancelled, labelVoxels] = utils.labelsInBlocks(readRegion, size(img, 1:3), ...
                blockFunction, blockCounts, options);
        end

        function labels = slicOf(block)
            % SLIC of a block, supervoxels of about 500 voxels, labels from 1
            [labels, ~] = slicsupervoxelmex_byte(block, round(numel(block) / 500), 10);
            labels = labels + 1;
        end

        function isSeparated = linesSeparate(labels)
            % true when no two different labels touch in the 26-neighbourhood
            highestNeighbour = imdilate(labels, ones(3, 3, 3));
            filled = labels;
            filled(filled == 0) = intmax(class(filled));
            lowestNeighbour = imerode(filled, ones(3, 3, 3));
            isLabelled = labels > 0;
            isSeparated = all(highestNeighbour(isLabelled) == labels(isLabelled)) && ...
                all(lowestNeighbour(isLabelled) == labels(isLabelled));
        end

        function share = sharedShare(labelsA, labelsB)
            % share of the voxels labelled in both whose labels are each other's
            % main partner (the smaller of the two directions)
            isBoth = labelsA > 0 & labelsB > 0;
            pairs = double([labelsA(isBoth), labelsB(isBoth)]);
            [uniquePairs, ~, pairIndex] = unique(pairs, 'rows');
            counts = accumarray(pairIndex, 1);
            mainOfA = accumarray(uniquePairs(:, 1), counts, [], @max);
            mainOfB = accumarray(uniquePairs(:, 2), counts, [], @max);
            share = min(sum(counts(counts == mainOfA(uniquePairs(:, 1)))), ...
                sum(counts(counts == mainOfB(uniquePairs(:, 2))))) / nnz(isBoth);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function planKeepsASmallVolumeInOnePiece(testCase)
            blockCounts = utils.planLabelBlocks([40 40 40], struct('minBlocks', 8, 'overlap', 16, 'workerBytes', 23));
            testCase.verifyEqual(blockCounts, [1 1 1]);
        end

        function planCutsForWorkersAndForMemory(testCase)
            volumeSize = [400 300 200];
            options = struct('pool', struct('NumWorkers', 4), 'overlap', 16, 'workerBytes', 23, 'memoryLimit', 1e12);
            blockCounts = utils.planLabelBlocks(volumeSize, options);
            testCase.verifyEqual(prod(blockCounts), 4, 'one block per worker when the memory is plenty');
            testCase.verifyTrue(all(volumeSize ./ blockCounts >= 32));
            % without a pool, more blocks only when the memory asks for them
            options = struct('overlap', 16, 'workerBytes', 23, 'memoryLimit', 1e12);
            testCase.verifyEqual(utils.planLabelBlocks(volumeSize, options), [1 1 1]);
            options.memoryLimit = prod(volumeSize) * 23 / 4 / 0.8;     % a quarter of the volume per block
            blockCounts = utils.planLabelBlocks(volumeSize, options);
            largestBlock = prod(min(volumeSize, ceil(volumeSize ./ blockCounts) + 32 * (blockCounts > 1)));
            testCase.verifyGreaterThan(prod(blockCounts), 1);
            testCase.verifyLessThanOrEqual(largestBlock * 23, 0.8 * options.memoryLimit);
            % a pool counts two blocks per worker on the client: 2 x (1 + 4) bytes more per voxel
            withClient = utils.planLabelBlocks(volumeSize, struct('pool', struct('NumWorkers', 1), 'overlap', 16, ...
                'workerBytes', 23, 'memoryLimit', options.memoryLimit));
            sameBlocks = utils.planLabelBlocks(volumeSize, struct('overlap', 16, 'workerBytes', 23, ...
                'memoryLimit', options.memoryLimit * 23 / 33));
            testCase.verifyEqual(withClient, sameBlocks);
        end

        function blocksWithoutPoolFollowTheWatershed(testCase)
            img = testCase.Image;
            blockCounts = utils.planLabelBlocks(size(img), struct('minBlocks', 4, 'overlap', 12, 'workerBytes', 23));
            testCase.verifyGreaterThanOrEqual(prod(blockCounts), 4);
            [labels, labelSeed, cancelled, labelVoxels] = LabelsInBlocksTest.runBlocks(img, blockCounts, struct('overlap', 12));
            testCase.verifyFalse(cancelled);
            testCase.verifyEmpty(labelVoxels);
            testCase.verifyTrue(all(labelSeed == 0));
            testCase.verifyTrue(LabelsInBlocksTest.linesSeparate(labels), 'two labels touch without a line');
            reference = LabelsInBlocksTest.watershedOf(img);
            share = LabelsInBlocksTest.sharedShare(reference, labels);
            testCase.verifyGreaterThan(share, 0.95, sprintf('only %.3f of the voxels agree with one piece', share));
            numLabels = numel(unique(labels(labels > 0)));
            numReference = double(max(reference, [], 'all'));
            testCase.verifyLessThan(abs(numLabels - numReference) / numReference, 0.1);
        end

        function labelsThatTouchGetNoLines(testCase)
            % separateLabels false: SLIC supervoxels touch, every voxel stays labelled
            img = testCase.Image;
            readRegion = @(rows, columns, slices) img(rows(1):rows(2), columns(1):columns(2), slices(1):slices(2));
            blockFunction = @(block, ~, ~) LabelsInBlocksTest.slicOf(block);
            labels = utils.labelsInBlocks(readRegion, size(img, 1:3), blockFunction, [1 2 1], ...
                struct('overlap', 12, 'separateLabels', false));
            testCase.verifyEqual(nnz(labels == 0), 0, 'a line was drawn');
            withLines = utils.labelsInBlocks(readRegion, size(img, 1:3), blockFunction, [1 2 1], struct('overlap', 12));
            testCase.verifyGreaterThan(nnz(withLines == 0), 0, 'the default draws lines where the blocks disagree');
            testCase.verifyEqual(withLines(withLines > 0), labels(withLines > 0));
        end

        function seedNumbersAreReportedPerLabel(testCase)
            img = testCase.Image;
            seeds = zeros(size(img), 'uint8');
            seeds(20, 20, 20) = 3;
            seeds(70, 80, 60) = 5;
            readSeeds = @(rows, columns, slices) seeds(rows(1):rows(2), columns(1):columns(2), slices(1):slices(2));
            [labels, labelSeed] = LabelsInBlocksTest.runBlocks(img, [2 2 1], struct('overlap', 12, 'readSeeds', readSeeds));
            for seedNumber = [3 5]
                seedLabel = labels(seeds == seedNumber);
                if seedLabel > 0
                    testCase.verifyEqual(labelSeed(seedLabel), double(seedNumber));
                end
            end
            testCase.verifyEqual(nnz(labelSeed), nnz(labels(seeds > 0)));
        end

        function storeRouteGivesTheLabelsOfTheArray(testCase)
            img = testCase.Image;
            scratch = tempname;
            mkdir(scratch);
            testCase.addTeardown(@() rmdir(scratch, 's'));
            inMemory = LabelsInBlocksTest.runBlocks(img, [2 2 1], struct('overlap', 12));
            storePath = fullfile(scratch, 'labels.zarr3');
            [reader, ~, cancelled, labelVoxels] = LabelsInBlocksTest.runBlocks(img, [2 2 1], ...
                struct('overlap', 12, 'store', storePath, 'storeChunkShape', [32 32 16]));
            testCase.verifyFalse(cancelled);
            stored = reader.read([1 size(img, 1)], [1 size(img, 2)], [1 size(img, 3)]);
            % the same labels, numbered without gaps in the store
            [~, ~, inMemoryIds] = unique(double(inMemory(:)));
            [~, ~, storedIds] = unique(double(stored(:)));
            testCase.verifyEqual(storedIds, inMemoryIds);
            testCase.verifyEqual(double(max(stored, [], 'all')), numel(labelVoxels));
            testCase.verifyEqual(labelVoxels, accumarray(double(stored(stored > 0)), 1));
            testCase.verifyFalse(isfolder(fullfile(scratch, 'labels_raw.zarr3')), 'the raw store is deleted');
        end
    end

    methods (Test, TestTags = {'Integration'})
        function poolGivesTheSameLabels(testCase)
            img = testCase.Image;
            withoutPool = LabelsInBlocksTest.runBlocks(img, [2 2 1], struct('overlap', 12));
            [withPool, ~, cancelled] = LabelsInBlocksTest.runBlocks(img, [2 2 1], struct('overlap', 12, 'pool', testCase.startPool()));
            testCase.verifyFalse(cancelled);
            testCase.verifyEqual(withPool, withoutPool);
        end

        function calcSupervoxelsUsesThePool(testCase)
            img = testCase.Image;
            volumeSize = size(img, 1:3);
            parLoopOptions = struct('viewPort', struct('min', 0, 'max', 255, 'gamma', 1), 'onFlyImageStretch', false, ...
                'binVal', [1 1], 'binHeight', volumeSize(1), 'binWidth', volumeSize(2), 'binDepth', volumeSize(3), ...
                'superPixType', 'Watershed', 'blackOnWhite', 0, 'superpixelSize', 10, 'superpixelCompact', 0, ...
                'waitbar', [], 'tilesX', 1, 'tilesY', 1, 'pool', testCase.startPool());
            G = struct('slic', 0, 'noPix', 0, 'Edges', {cell(1)}, 'EdgesValues', {cell(1)}, 'EdgesArea', {cell(1)});
            [G, cancelled] = controllers.Graphcut.calcSupervoxels(G, img, parLoopOptions);
            testCase.verifyFalse(cancelled);
            testCase.verifyEqual(nnz(G.slic == 0), 0, 'voxels without a supervoxel');
            testCase.verifyGreaterThan(size(G.Edges{1}, 1), G.noPix);
            testCase.verifyLessThanOrEqual(max(G.Edges{1}, [], 'all'), G.noPix);
        end

        function graphInBlocksIsTheGraphOfTheWholeVolume(testCase)
            % with a pool calcSupervoxels calculates the graph (imRichRAG, and for SLIC
            % the mean intensities of regionprops) in blocks: the same edges and
            % contacts, the same values up to the order of summation
            img = testCase.Image;
            volumeSize = size(img, 1:3);
            for superPixType = {'SLIC', 'Watershed'}
                parLoopOptions = struct('viewPort', struct('min', 0, 'max', 255, 'gamma', 1), 'onFlyImageStretch', false, ...
                    'binVal', [1 1], 'binHeight', volumeSize(1), 'binWidth', volumeSize(2), 'binDepth', volumeSize(3), ...
                    'superPixType', superPixType{1}, 'blackOnWhite', 0, 'superpixelSize', 500, 'superpixelCompact', 10, ...
                    'waitbar', [], 'tilesX', 1, 'tilesY', 1, 'pool', []);
                if strcmp(superPixType{1}, 'Watershed'); parLoopOptions.superpixelSize = 10; end
                G = struct('slic', 0, 'noPix', 0, 'Edges', {cell(1)}, 'EdgesValues', {cell(1)}, 'EdgesArea', {cell(1)});
                % the supervoxels before the graph, then the graph without and with a pool
                if strcmp(superPixType{1}, 'SLIC')
                    [G.slic, ~] = slicsupervoxelmex_byte(img, ceil(numel(img) / 500), 10);
                    G.slic = G.slic + 1;
                else
                    G.slic = watershed(imimposemin(img, imextendedmin(img, 10)));
                end
                whole = controllers.Graphcut.calcSupervoxels(G, img, parLoopOptions, 1);
                parLoopOptions.pool = testCase.startPool();
                [blocks, cancelled] = controllers.Graphcut.calcSupervoxels(G, img, parLoopOptions, 1);
                testCase.verifyFalse(cancelled);
                testCase.verifyEqual(blocks.Edges{1}, whole.Edges{1}, [superPixType{1} ': edges']);
                testCase.verifyEqual(blocks.EdgesArea{1}, whole.EdgesArea{1}, [superPixType{1} ': contacts']);
                testCase.verifyEqual(blocks.EdgesValues{1}, whole.EdgesValues{1}, 'AbsTol', 1e-9, [superPixType{1} ': values']);
                testCase.verifyEqual(blocks.slic, whole.slic, [superPixType{1} ': supervoxels']);
            end
        end

        function calcSupervoxelsRunsSlicInBlocksOnThePool(testCase)
            % SLIC of Graphcut 3D mode with a pool: overlapping blocks, joined without lines
            img = testCase.Image;
            volumeSize = size(img, 1:3);
            parLoopOptions = struct('viewPort', struct('min', 0, 'max', 255, 'gamma', 1), 'onFlyImageStretch', false, ...
                'binVal', [1 1], 'binHeight', volumeSize(1), 'binWidth', volumeSize(2), 'binDepth', volumeSize(3), ...
                'superPixType', 'SLIC', 'blackOnWhite', 0, 'superpixelSize', 500, 'superpixelCompact', 10, ...
                'waitbar', [], 'tilesX', 1, 'tilesY', 1, 'pool', []);
            G = struct('slic', 0, 'noPix', 0, 'Edges', {cell(1)}, 'EdgesValues', {cell(1)}, 'EdgesArea', {cell(1)});
            onePiece = controllers.Graphcut.calcSupervoxels(G, img, parLoopOptions);
            parLoopOptions.pool = testCase.startPool();
            [blocks, cancelled] = controllers.Graphcut.calcSupervoxels(G, img, parLoopOptions);
            testCase.verifyFalse(cancelled);
            testCase.verifyEqual(nnz(blocks.slic == 0), 0, 'voxels without a supervoxel');
            numSupervoxels = numel(unique(blocks.slic));
            numOnePiece = numel(unique(onePiece.slic));
            testCase.verifyLessThan(abs(numSupervoxels - numOnePiece) / numOnePiece, 0.15);
            % 2 workers, 96 x 100 x 90: the width is cut once, after column 50; supervoxels
            % cut by that border are joined again
            testCase.verifyNotEmpty(intersect(blocks.slic(:, 50, :), blocks.slic(:, 51, :)), ...
                'no supervoxel was joined across the border');
            testCase.verifyLessThanOrEqual(max(blocks.Edges{1}, [], 'all'), blocks.noPix);
        end
    end
end
