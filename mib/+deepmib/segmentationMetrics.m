function metrics = segmentationMetrics()
% SEGMENTATIONMETRICS - Metrics reported by trainnet while a segmentation network trains.
%
% Syntax:
%   .. code-block:: matlab
%
%      metrics = deepmib.segmentationMetrics()
%      options = trainingOptions('adam', 'Metrics', deepmib.segmentationMetrics())
%
% Returns ``{@Accuracy}``: the percentage of **labelled** pixels with the correct class, pooled over the
% mini-batch. For fully labelled patches it is the same value as the built-in ``'accuracy'``.
%
% The built-in metric is ``NaN`` for a mini-batch with a single unlabelled pixel. Rotation, scaling and
% shear during augmentation leave such pixels at the borders of the patches, so most of the mini-batches
% had no accuracy. The loss functions of DeepMIB leave these pixels out as well.
%
% ``trainnet`` names a metric after its function, so the function is called ``Accuracy`` to get the same names as
% with the built-in one: ``TrainingAccuracy``, ``ValidationAccuracy`` and the column ``Accuracy`` of the training
% history. It is a local function, because the handle of a package function is rejected, see
% ``deepmib.stardist.trainingMetrics``.
%
% Output Arguments:
%   - **metrics** - [cell] function handles for the ``'Metrics'`` training option

metrics = {@Accuracy};
end

function value = Accuracy(Y, T)
% percentage of labelled pixels with the correct class; NaN when nothing is labelled
%   Y - scores of the network, formatted dlarray with a channel dimension of classes
%   T - one-hot encoded labels of the same size, NaN or 0 in all classes for unlabelled pixels
classDim = finddim(Y, 'C');
Y = extractdata(Y);
if isa(T, 'dlarray'); T = extractdata(T); end

[labelValue, labelClass] = max(T, [], classDim);    % NaN only when all classes are NaN
[~, predictedClass] = max(Y, [], classDim);
labelled = labelValue > 0;      % false for NaN
value = 100 * double(gather(nnz(labelled & predictedClass == labelClass))) / double(gather(nnz(labelled)));
end
