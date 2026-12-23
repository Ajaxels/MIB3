function [net, completed] = recalculateBatchNormStatistics(net, trainingDatastore, miniBatchSize, options)
% RECALCULATEBATCHNORMSTATISTICS - calculate statistics of batch normalization layers over the training data.
%
% Syntax:
%   .. code-block:: matlab
%
%      net = deepmib.recalculateBatchNormStatistics(net, trainingDatastore, miniBatchSize)
%      [net, completed] = deepmib.recalculateBatchNormStatistics(___, Name=Value)
%
% During prediction a batch normalization layer uses the mean and the variance stored in the network.
% ``trainNetwork`` calculates them over the training data after the training ("population").
% ``trainnet`` keeps the moving average of the last iterations, which is noisy for small mini-batches:
% the training loss looks normal, but the predictions of the trained network may be damaged. This
% function does the missing step for a ``dlnetwork`` returned by ``trainnet``.
%
% Input Arguments:
%   - **net** - [dlnetwork] trained network with a 2D or 3D image input layer
%   - **trainingDatastore** - datastore used for the training; each read returns a table or a cell array
%     with the images in the first column. It is shuffled when it supports that, otherwise reset
%   - **miniBatchSize** - [numeric] number of images in a batch, the same as during the training
%
% Name-Value Arguments:
%   - **MaxBatches** - [numeric] largest number of batches to use, default ``100``
%   - **ExecutionEnvironment** - [char] ``'cpu'`` to calculate on CPU; with any other value GPU is used
%     when it is available, default ``'auto'``
%   - **ProgressFcn** - function handle called before each batch with the finished fraction (0-1);
%     the calculation is cancelled when it returns true. Default ``[]``
%
% Output Arguments:
%   - **net** - network with the new statistics; learnable parameters are not changed
%   - **completed** - [logical] false when the calculation was cancelled, no complete batch could be
%     read, or the result was not finite; **net** is then returned unchanged. True also for networks
%     without batch normalization, where nothing has to be done
%
% The mean of a channel is the average of its batch means. The variance is the average of the batch
% variances plus the variance of the batch means, i.e. the variance over all used pixels.
%
% .. note::
%    An incomplete last batch is skipped, unless it is the only one: its statistics would get the same
%    weight as those of complete batches.
%

arguments
    net dlnetwork
    trainingDatastore
    miniBatchSize (1,1) double {mustBePositive, mustBeInteger}
    options.MaxBatches (1,1) double {mustBePositive, mustBeInteger} = 100
    options.ExecutionEnvironment {mustBeTextScalar} = 'auto'
    options.ProgressFcn = []
end

completed = true;
meanRows = find(net.State.Parameter == "TrainedMean");
if isempty(meanRows); return; end
varianceRows = zeros(size(meanRows));
meanDecay = zeros(size(meanRows));
varianceDecay = zeros(size(meanRows));
layerNames = string({net.Layers.Name});
for id = 1:numel(meanRows)
    layerName = net.State.Layer(meanRows(id));
    varianceRows(id) = find(net.State.Layer == layerName & net.State.Parameter == "TrainedVariance");
    batchNormLayer = net.Layers(layerNames == layerName);
    meanDecay(id) = batchNormLayer.MeanDecay;
    varianceDecay(id) = batchNormLayer.VarianceDecay;
end
completed = false;
if any([meanDecay; varianceDecay] == 0); return; end    % the layer does not report statistics of a batch

inputSize = net.Layers(1).InputSize;
if numel(inputSize) == 4; dataFormat = 'SSSCB'; else; dataFormat = 'SSCB'; end
useGpu = ~strcmp(options.ExecutionEnvironment, 'cpu') && canUseGPU();

% with the stored statistics set to 0, forward returns decay * (statistics of the batch);
% the variance has to be positive, so it gets the smallest number instead
workState = net.State;
for id = 1:numel(meanRows)
    workState.Value{meanRows(id)}(:) = 0;
    workState.Value{varianceRows(id)}(:) = realmin('single');
end
workNet = net;
workNet.State = workState;
if useGpu; workNet = dlupdate(@gpuArray, workNet); end

sumOfMeans = cell(size(meanRows)); sumOfMeans(:) = {0};
sumOfSquaredMeans = sumOfMeans;
sumOfVariances = sumOfMeans;
numberOfBatches = 0;

if isShuffleable(trainingDatastore)
    trainingDatastore = shuffle(trainingDatastore);
else
    reset(trainingDatastore);
end
images = {};
while numberOfBatches < options.MaxBatches
    if ~isempty(options.ProgressFcn) && options.ProgressFcn(numberOfBatches / options.MaxBatches); return; end

    while numel(images) < miniBatchSize && hasdata(trainingDatastore)
        observations = read(trainingDatastore);
        if istable(observations); observations = table2cell(observations); end
        images = [images; observations(:, 1)]; %#ok<AGROW>
    end
    if isempty(images) || (numel(images) < miniBatchSize && numberOfBatches > 0); break; end

    batchIds = 1:min(miniBatchSize, numel(images));
    batch = cellfun(@(image) reshape(single(image), inputSize), images(batchIds), 'UniformOutput', false);
    batch = dlarray(cat(numel(inputSize) + 1, batch{:}), dataFormat);
    images(batchIds) = [];
    if useGpu; batch = gpuArray(batch); end

    [~, state] = forward(workNet, batch);
    for id = 1:numel(meanRows)
        batchMean = state.Value{meanRows(id)} / meanDecay(id);
        sumOfMeans{id} = sumOfMeans{id} + batchMean;
        sumOfSquaredMeans{id} = sumOfSquaredMeans{id} + batchMean.^2;
        sumOfVariances{id} = sumOfVariances{id} + state.Value{varianceRows(id)} / varianceDecay(id);
    end
    numberOfBatches = numberOfBatches + 1;
end
if numberOfBatches == 0; return; end

newState = net.State;
for id = 1:numel(meanRows)
    newMean = sumOfMeans{id} / numberOfBatches;
    newVariance = sumOfVariances{id} / numberOfBatches + max(sumOfSquaredMeans{id} / numberOfBatches - newMean.^2, 0);
    if ~all(isfinite(extractdata(newMean)), 'all') || ~all(isfinite(extractdata(newVariance)), 'all'); return; end
    newState.Value{meanRows(id)} = gather(newMean);
    newState.Value{varianceRows(id)} = gather(max(newVariance, realmin('single')));
end
net.State = newState;
completed = true;
end
