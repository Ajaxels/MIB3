function [outputLabels, scoreImages, cancelled] = processBlocksInBatch(obj, volumes, zValues, net, ...
        inputPatchSize, outputPatchSize, blockSize, padShift, ...
        dataDimension, patchwiseWorkflowSwitch, patchwisePatchesPredictSwitch, ...
        classNames, generateScoreFiles, executionEnvironment, filenames, pwb)
% PROCESSBLOCKSINBATCH - Segment several image volumes, predicting their patches together.
%
% Syntax:
%   .. code-block:: matlab
%
%       [outputLabels, scoreImages, cancelled] = obj.processBlocksInBatch(volumes, zValues, net, inputPatchSize, outputPatchSize, blockSize, padShift, dataDimension, patchwiseWorkflowSwitch, patchwisePatchesPredictSwitch, classNames, generateScoreFiles, executionEnvironment, filenames, pwb)
%
% ``processBlocksBlockedImage`` for a set of images. With one image it is a plain
% call of that method. With more images their patches are collected first, predicted
% with one call of the network and then assembled image by image, see
% ``deepmib.BlockBatch``; the results are the same as for separate calls, apart from
% the rounding of the network computations, which may depend on the batch size.
%
% All patches are given to the network together, so the caller limits the number of
% images with ``getImagesPerBatch``. The images have to be of the same size and class.
%
% Input Arguments:
%   - **volumes** - [cell] image volumes, each as **vol** of ``processBlocksBlockedImage``
%   - **zValues** - [numeric] z-slice index of each volume, NaN for full volumes
%   - **filenames** - [cell] base filename of each volume; or [char], the same for all
%   - the other arguments - see ``processBlocksBlockedImage``
%
% Output Arguments:
%   - **outputLabels** - [cell] predicted labels, one cell per volume
%   - **scoreImages** - [cell] score maps, one cell per volume
%   - **cancelled** - [logical] true when the user pressed Cancel; the results of all
%     volumes are to be discarded

    numVolumes = numel(volumes);
    outputLabels = cell(1, numVolumes);
    scoreImages = cell(1, numVolumes);
    if ischar(filenames); filenames = repmat({filenames}, [1, numVolumes]); end

    blockBatch = [];
    if numVolumes > 1
        blockBatch = deepmib.BlockBatch();
        for index = 1:numVolumes
            [~, ~, cancelled] = processVolume(index);   % collects the patches
            if cancelled; return; end
        end
        % Z2C networks take the slices as colors, as in processBlocksBlockedImage
        networkDimension = dataDimension;
        if strcmp(obj.BatchOpt.Architecture{1}(1:3), 'Z2C'); networkDimension = 2; end
        blockBatch.predict(@(block) deepmib.segmentBlockedImage(block, net, networkDimension, ...
            patchwiseWorkflowSwitch, generateScoreFiles, executionEnvironment, padShift));
    end

    for index = 1:numVolumes
        [outputLabels{index}, scoreImages{index}, cancelled] = processVolume(index);
        if cancelled; return; end
    end

    function [labels, scores, isCancelled] = processVolume(volumeIndex)
        if ~isempty(blockBatch); blockBatch.selectImage(volumeIndex); end
        [labels, scores, isCancelled] = obj.processBlocksBlockedImage(volumes{volumeIndex}, zValues(volumeIndex), net, ...
            inputPatchSize, outputPatchSize, blockSize, padShift, ...
            dataDimension, patchwiseWorkflowSwitch, patchwisePatchesPredictSwitch, ...
            classNames, generateScoreFiles, executionEnvironment, filenames{volumeIndex}, pwb, blockBatch);
    end
end
