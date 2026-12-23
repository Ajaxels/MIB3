function numImages = getImagesPerBatch(obj, imageSize, blockSize, inputPatchSize, patchwiseWorkflowSwitch)
% GETIMAGESPERBATCH - Number of images or slices to predict together in the Blocked-image mode.
%
% Syntax:
%   .. code-block:: matlab
%
%       numImages = obj.getImagesPerBatch(imageSize, blockSize, inputPatchSize, patchwiseWorkflowSwitch)
%
% As many images as fit into "Batch size for prediction" (``BatchOpt.P_MiniBatchSize``)
% with all their patches, so that the network never gets more patches at once than
% the user has allowed. It is 1 for images with more than a half of the batch.
%
% Input Arguments:
%   - **imageSize** - [numeric] ``[height, width]`` or ``[height, width, depth]`` of one
%     image, after ``BatchOpt.P_ImageDownsamplingFactor``; the elements beyond those of
%     **blockSize** are ignored
%   - **blockSize** - [numeric] tile size without the overlap, as for ``processBlocksBlockedImage``
%   - **inputPatchSize** - [numeric] patch size of the network
%   - **patchwiseWorkflowSwitch** - [logical] true for the 2D Patch-wise workflow, where
%     the extra padding is not used
%
% Output Arguments:
%   - **numImages** - [numeric] number of images, 1 or more

    numDims = numel(blockSize);
    imageSize = imageSize(1:numDims);
    if ~patchwiseWorkflowSwitch     % the same extra padding as in processBlocksBlockedImage
        extraPaddingPixels = ceil(max(inputPatchSize(1:2))*obj.view.handles.P_ExtraPaddingPercentage.Value/100);
        imageSize(1:2) = imageSize(1:2) + 2*extraPaddingPixels;
    end
    blocksPerImage = prod(ceil(imageSize ./ blockSize(1:numDims)));
    numImages = max(1, floor(obj.BatchOpt.P_MiniBatchSize{1} / blocksPerImage));
end
