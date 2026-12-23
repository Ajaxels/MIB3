classdef BlockBatch < handle
    % BLOCKBATCH - Patches of several images, predicted together in one call of the network.
    %
    % ``blockedImage/apply`` never mixes blocks of different images, so an image that
    % fits into one patch costs one call of ``semanticseg``, whatever the batch size is.
    % For a ``dlnetwork`` each call also repeats the checks of the network (about 0.2 s),
    % which dominates the prediction of many small images or slices.
    %
    % ``controllers.MibDeep.processBlocksInBatch`` passes one object through
    % ``processBlocksBlockedImage`` twice for each image, calling ``selectImage`` before:
    %
    % 1. ``collecting = true``: ``process`` keeps the blocks and returns placeholders;
    % 2. ``predict`` segments all collected blocks with one call of
    %    ``deepmib.segmentBlockedImage`` and sets ``collecting = false``;
    % 3. ``process`` returns the results of the blocks. A block is recognized by its image
    %    and position: ``apply`` may split the blocks into calls differently each time.
    %
    % In this way the padding, overlap, dynamic masking and cropping of
    % ``processBlocksBlockedImage`` are the same as for a single image.
    %
    % Usage:
    %   .. code-block:: matlab
    %
    %      blockBatch = deepmib.BlockBatch();
    %      % for each image:
    %      blockBatch.selectImage(index);
    %      % ... apply(vol, @(block, blockInfo) blockBatch.process(block), ...)
    %      blockBatch.predict(@(block) deepmib.segmentBlockedImage(block, net, 2, false, 0, 'gpu', [0 0]));
    %      % ... selectImage and the same apply calls again, they return the predictions
    %

    properties (SetAccess = private)
        collecting = true   % [logical] true until ``predict`` is called
    end

    properties (Access = private)
        imageIndex = 1      % index of the image that is being processed
        template = []       % [struct] the first block structure, for the fields other than Data
        blockData = {}      % pixels of the collected blocks, one cell per call of process
        blockKeys = []      % [image index, start of the block], one row per block
        labels = []         % predictions of all blocks, the batch is the last dimension
        scores = []
    end

    methods
        function selectImage(obj, imageIndex)
            % SELECTIMAGE - Set the image that the following ``process`` calls belong to.
            %
            % Input Arguments:
            %   - **imageIndex** - [numeric] index of the image in the batch

            obj.imageIndex = imageIndex;
        end

        function [labels, scores] = process(obj, block)
            % PROCESS - Keep the blocks, or return their predictions after ``predict``.
            %
            % Input Arguments:
            %   - **block** - [struct] provided by ``blockedImage/apply``, one or more blocks
            %
            % Output Arguments:
            %   - **labels**, **scores** - as for ``deepmib.segmentBlockedImage``; one zero
            %     per block while collecting

            numBlocks = size(block.Data, numel(block.BlockSize) + 1);   % the batch follows the dimensions of the block
            keys = [repmat(obj.imageIndex, [numBlocks, 1]), reshape(block.Start, numBlocks, [])];

            if obj.collecting
                if isempty(obj.template); obj.template = rmfield(block, 'Data'); end
                obj.blockData{end+1} = block.Data;
                obj.blockKeys = [obj.blockKeys; keys];
                labels = zeros([ones(1, max(3, numel(block.BlockSize))), numBlocks], 'uint8');
                scores = labels;
                return;
            end

            [isCollected, blockIndices] = ismember(keys, obj.blockKeys, 'rows');
            if ~all(isCollected)
                error('MibDeep:BlockBatch:missingBlock', 'A block was not collected before the prediction');
            end
            labels = obj.takeBlocks(obj.labels, blockIndices);
            scores = obj.takeBlocks(obj.scores, blockIndices);
        end

        function predict(obj, segmentFcn)
            % PREDICT - Segment all collected blocks with one call.
            %
            % Input Arguments:
            %   - **segmentFcn** - [function_handle] ``[labels, scores] = segmentFcn(block)``,
            %     a call of ``deepmib.segmentBlockedImage``; the batch is the last dimension
            %     of its outputs

            obj.collecting = false;
            if isempty(obj.blockData); return; end     % dynamic masking has excluded all blocks

            block = obj.template;
            block.Data = cat(numel(block.BlockSize) + 1, obj.blockData{:});
            block.BatchSize = size(obj.blockKeys, 1);
            obj.blockData = {};
            [obj.labels, obj.scores] = segmentFcn(block);
        end
    end

    methods (Access = private)
        function part = takeBlocks(obj, output, blockIndices)
            % part of the batch, the last dimension; MATLAB drops it when there is one block
            if size(obj.blockKeys, 1) == 1; part = output; return; end
            subscripts = repmat({':'}, [1, ndims(output)]);
            subscripts{end} = blockIndices;
            part = output(subscripts{:});
        end
    end
end
