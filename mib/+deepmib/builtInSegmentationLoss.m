function loss = builtInSegmentationLoss(Y, T, layerName, dataDimension, alpha, gamma)
% BUILTINSEGMENTATIONLOSS - losses of the MATLAB segmentation layers for trainnet, safe for unlabelled pixels.
%
% Syntax:
%   .. code-block:: matlab
%
%      loss = deepmib.builtInSegmentationLoss(Y, T, layerName, dataDimension)
%      loss = deepmib.builtInSegmentationLoss(Y, T, 'focalLossLayer', dataDimension, alpha, gamma)
%
% Used with ``trainnet`` as a custom loss function:
%
% .. code-block:: matlab
%
%    [net, info] = trainnet(AugTrainDS, net, @(Y,T)deepmib.builtInSegmentationLoss(Y, T, 'pixelClassificationLayer', 2), TrainingOptions);
%
% Input Arguments:
%   - **Y** - predictions of the network, class probabilities (after softmax),
%     ``[height, width, classes, batch]`` or ``[height, width, depth, classes, batch]``
%   - **T** - training targets, one-hot encoded, same size as **Y**; ``NaN`` for unlabelled pixels
%   - **layerName** - [char] name of the output layer of ``trainNetwork`` to reproduce:
%
%     - ``'pixelClassificationLayer'`` - cross-entropy
%     - ``'focalLossLayer'`` - focal loss
%     - ``'dicePixelClassificationLayer'`` - generalized Dice loss, averaged over the images of the batch
%   - **dataDimension** - [numeric] dataset dimensionality: ``2``, ``2.5``, or ``3``; ``2`` means that
%     the classes are in the 3rd dimension, any other value that they are in the 4th
%   - **alpha** - [numeric] balancing parameter of the focal loss
%   - **gamma** - [numeric] focusing parameter of the focal loss
%
% Output Arguments:
%   - **loss** - scalar, the same value as the output layer gives in ``trainNetwork``
%
% .. note::
%    Rotation, scaling and shearing during augmentation leave undefined labels at the borders of the
%    patch. ``trainNetwork`` encodes them as 0 in all classes, ``trainnet`` as ``NaN``. The built-in
%    ``crossentropy`` returns ``NaN`` for them, and ``trainnet`` then ends the training at that
%    iteration with StopReason "Training loss is NaN". Here ``NaN`` is replaced with 0.
%
% The details follow the output layers of ``trainNetwork``:
%   - the cross-entropy is divided by the number of all pixels of the batch, the focal loss by the number
%     of the labelled ones
%   - in the Dice loss the predictions at the unlabelled pixels stay in the denominator
%   - the Dice loss of a patch without one of the classes is 1 whatever the prediction is, because the
%     weight of a class is 1/area^2. For such patches use ``dicePixelCustomClassificationLayer``
%     (:func:`deepmib.customDiceForwardLoss`) or ``crossEntropyDiceCustomClassificationLayer``
%     (:func:`deepmib.customCrossEntropyDiceLoss`)
%

T(isnan(T)) = 0;
if dataDimension == 2; classDim = 3; else; classDim = 4; end

% lower limit for the logarithm; max() is not used, because it replaces NaN with the limit and trainnet
% would not stop when the network has diverged
clippedY = Y + (Y < 1e-7) .* (1e-7 - Y);

switch layerName
    case 'pixelClassificationLayer'
        % the lower limit keeps log finite for zero probabilities
        loss = -sum(T .* log(clippedY), 'all') / (numel(Y) / size(Y, classDim));
    case 'focalLossLayer'
        loss = -alpha * sum(T .* (1 - Y).^gamma .* log(clippedY), 'all') / max(sum(T, 'all'), 1);
    case 'dicePixelClassificationLayer'
        dataFormat = 'SSSCB';
        if classDim == 3; dataFormat = 'SSCB'; end
        loss = 1 - mean(generalizedDice(stripdims(Y), stripdims(T), 'DataFormat', dataFormat), 'all');
    otherwise
        error('deepmib:builtInSegmentationLoss:layerName', 'Unknown segmentation layer: %s', layerName);
end
end
