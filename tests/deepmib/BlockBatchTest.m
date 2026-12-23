classdef BlockBatchTest < matlab.unittest.TestCase
    % Tests for deepmib.BlockBatch: blocks of several images predicted together give
    % the results of blockedImage/apply called for each image. The network is
    % replaced by a function that returns the outputs in the layout of
    % deepmib.segmentBlockedImage.

    properties (TestParameter)
        images = struct( ...
            'oneBlock2D', {{[32 32], [32 32], [32 32]}}, ...
            'severalBlocks2D', {{[40 70], [32 32], [70 40]}}, ...
            'rgb', {{[32 32 3], [40 40 3]}}, ...
            'volumes', {{[32 32 8], [40 32 12]}}, ...
            'singleImage', {{[32 32]}});
        borderSize = {0, 4};
    end

    methods (TestClassSetup)
        function addMibPath(testCase)
            mibPath = fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))), 'mib');
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(mibPath));
        end
    end

    methods (Test)
        function sameAsSeparatePrediction(testCase, images, borderSize)
            [volumes, blockSize] = BlockBatchTest.createVolumes(images);
            numCalls = 0;
            segment = @(block) BlockBatchTest.segment(block, borderSize);

            blockBatch = deepmib.BlockBatch();
            for index = 1:numel(volumes)
                blockBatch.selectImage(index);
                applyBlocks(volumes{index}, @(block, info) blockBatch.process(block));
            end
            testCase.verifyTrue(blockBatch.collecting);
            blockBatch.predict(@countedSegment);
            testCase.verifyFalse(blockBatch.collecting);
            testCase.verifyEqual(numCalls, 1);

            for index = numel(volumes):-1:1     % the order of images does not matter
                blockBatch.selectImage(index);
                [labels, scores] = applyBlocks(volumes{index}, @(block, info) blockBatch.process(block));
                [expectedLabels, expectedScores] = applyBlocks(volumes{index}, @(block, info) segment(block));
                testCase.verifyEqual(gather(labels), gather(expectedLabels));
                testCase.verifyEqual(gather(scores), gather(expectedScores));
            end

            function [labels, scores] = countedSegment(block)
                numCalls = numCalls + 1;
                [labels, scores] = segment(block);
            end
            function [labels, scores] = applyBlocks(volume, blockFcn)
                [labels, scores] = apply(blockedImage(volume, 'Adapter', images_InMemory()), blockFcn, ...
                    'Adapter', images_InMemory(), 'BlockSize', blockSize, ...
                    'BorderSize', repmat(borderSize, [1, numel(blockSize)]), 'PadPartialBlocks', true, ...
                    'PadMethod', 'symmetric', 'BatchSize', 4, 'DisplayWaitbar', false, 'UseParallel', false);
            end
        end

        function noBlocks(testCase)
            % dynamic masking may exclude all blocks: the network is not called
            blockBatch = deepmib.BlockBatch();
            blockBatch.predict(@(block) error('not expected'));
            testCase.verifyFalse(blockBatch.collecting);
        end

        function unknownBlock(testCase)
            block = struct('Data', zeros(8, 'uint8'), 'BlockSize', [8 8], 'Start', [1 1], 'BatchSize', 1);
            blockBatch = deepmib.BlockBatch();
            blockBatch.process(block);
            blockBatch.predict(@(block) deal(block.Data, block.Data));
            blockBatch.selectImage(2);
            testCase.verifyError(@() blockBatch.process(block), 'MibDeep:BlockBatch:missingBlock');
        end
    end

    methods (Static, Access = private)
        function [volumes, blockSize] = createVolumes(sizes)
            stream = RandStream('mt19937ar', 'Seed', 1);
            volumes = cellfun(@(volumeSize) uint8(randi(stream, 255, volumeSize)), sizes, 'UniformOutput', false);
            blockSize = [32 32];
            if numel(sizes{1}) == 3 && sizes{1}(3) > 3; blockSize = [32 32 8]; end
        end

        function [labels, scores] = segment(block, borderSize)
            % labels [y x 1 n] or [y x z 1 n], scores with 2 classes instead of 1
            numDims = numel(block.BlockSize);
            numBlocks = size(block.Data, numDims + 1);
            isVolume = numDims == 3 && block.BlockSize(3) > 3;
            data = block.Data;
            if numDims == 3 && ~isVolume; data = reshape(max(data, [], 3), size(data, 1), size(data, 2), numBlocks); end
            range = @(dim) borderSize + 1:size(data, dim) - borderSize;
            if isVolume
                labels = reshape(data(range(1), range(2), range(3), :), [block.BlockSize, 1, numBlocks]);
                scores = cat(4, labels, 255 - labels);
            else
                labels = reshape(data(range(1), range(2), :), [block.BlockSize(1:2), 1, numBlocks]);
                scores = cat(3, labels, 255 - labels);
            end
        end
    end
end

function adapter = images_InMemory()
% the test parameter "images" hides the package of the same name
adapter = images.blocked.InMemory;
end
