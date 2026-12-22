function loss = customCrossEntropyDiceLoss(Y, T, dataDimension)
% CUSTOMCROSSENTROPYDICELOSS - cross-entropy plus Dice averaged equally over the classes of the batch.
%
% Syntax:
%   .. code-block:: matlab
%
%      loss = deepmib.customCrossEntropyDiceLoss(Y, T, dataDimension)
%
% Used directly with ``trainnet`` and through :class:`crossEntropyDiceCustomClassificationLayer` with
% ``trainNetwork``:
%
% .. code-block:: matlab
%
%    [net, info] = trainnet(AugTrainDS, net, @(Y,T)deepmib.customCrossEntropyDiceLoss(Y, T, 2), TrainingOptions);
%
% Input Arguments:
%   - **Y** - predictions of the network, class probabilities (after softmax),
%     ``[height, width, classes, batch]`` or ``[height, width, depth, classes, batch]``
%   - **T** - training targets, one-hot encoded, same size as **Y**. Unlabelled pixels (all classes
%     ``NaN``, as made by rotation during augmentation, or all classes 0) are left out of the loss
%   - **dataDimension** - [numeric] dataset dimensionality: ``2``, ``2.5``, or ``3``; ``2`` means that
%     the classes are in the 3rd dimension, any other value that they are in the 4th
%
% Output Arguments:
%   - **loss** - scalar, the sum of the two parts below
%
% The two parts:
%   - **cross-entropy**, averaged over the labelled pixels. Every pixel counts the same, which keeps
%     the large classes right and penalizes a class predicted where it does not occur
%   - **1 - Dice**, calculated per class over the whole batch and averaged over the classes present in
%     the batch. Every present class counts the same, whatever its area, so the rare classes are not
%     lost. Classes missing from the batch are skipped: their Dice is undefined, and their false
%     positives are already penalized by the cross-entropy
%
% .. note::
%    The generalized Dice of :func:`deepmib.customDiceForwardLoss` weights each class of an image by
%    1/area^2. When a patch holds a large and a tiny class (a whole page with a few reference marks),
%    the tiny one decides nearly the whole loss and errors in the large one cost almost nothing.
%

if dataDimension == 2; classDim = 3; else; classDim = 4; end
sumDims = [1:classDim-1, classDim+1];   % the spatial and the batch dimensions

T(isnan(T)) = 0;
labelledPixels = sum(T, classDim);      % 1 for labelled pixels, 0 for unlabelled

% the lower limit keeps log finite for zero probabilities
crossEntropy = -sum(T .* log(max(Y, 1e-7)), 'all') / max(sum(labelledPixels, 'all'), 1);

targetArea = sum(T, sumDims);
predictedArea = sum(Y .* labelledPixels, sumDims);
classPresent = single(targetArea > 0);
dice = 2 * sum(T .* Y, sumDims) ./ (targetArea + predictedArea + 1e-8);
diceLoss = sum((1 - dice) .* classPresent, 'all') / max(sum(classPresent, 'all'), 1);

loss = crossEntropy + diceLoss;
end
