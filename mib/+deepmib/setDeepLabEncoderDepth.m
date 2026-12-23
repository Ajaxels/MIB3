function lgraph = setDeepLabEncoderDepth(lgraph, encoderDepth)
% SETDEEPLABENCODERDEPTH - change number of downsampling levels of the DeepLab v3+ template network.
%
% Syntax:
%   .. code-block:: matlab
%
%      lgraph = deepmib.setDeepLabEncoderDepth(lgraph, encoderDepth)
%
% The DeepLab v3+ templates of MIB (Resnet18, Resnet50) downsample the image 4 times, i.e. the smallest
% feature map is 1/16 of the patch. This function rebuilds such a network for another number of levels
% and keeps the pretrained weights of all existing layers.
%
% Input Arguments:
%   - **lgraph** - [layerGraph] network of :func:`controllers.MibDeep.generateDeepLabV3Network` made from a
%     Resnet18 or Resnet50 template. The layers are found by the names used in these templates:
%     ``res4*``, ``res5*``, ``aspp_Conv_1`` to ``aspp_Conv_4``, ``dec_relu1``, ``dec_upsample1``
%   - **encoderDepth** - [numeric] number of downsampling levels, 3 to 7; the smallest feature map is
%     ``1/2^encoderDepth`` of the patch. With 4 the network is returned unchanged
%
% Output Arguments:
%   - **lgraph** - [layerGraph] network with the requested depth. New layers are at the end of
%     ``lgraph.Layers``, so the output layer has to be found via ``lgraph.OutputNames``
%
% What is changed:
%   - **stages 4 and 5 of the encoder** - a stage within the depth downsamples with stride 2. A deeper one
%     keeps the size and its 3x3 convolutions are dilated instead, so that each pixel sees the same area of
%     the image. The shapes of the weights are the same in both cases
%   - **stages 6 and 7** (depth 6 and 7) - new residual blocks: two 3x3 convolutions for Resnet18, a
%     1x1-3x3-1x1 bottleneck for Resnet50. The number of channels stays as after stage 5, so the pretrained
%     weights of the ASPP convolutions still fit
%   - **ASPP** - dilation rates ``[6 12 18] * 2^(4-encoderDepth)``, rounded; they cover the same distance in
%     the image for each depth. When two rates become equal, the spare branch gets rate 1
%   - **decoder** - depth 3: the first upsampling is 2x instead of 4x. Depth 5-7: the ASPP output is first
%     upsampled to 1/16 and joined with the features of stage 4, then the template decoder follows
%
% .. note::
%    Depth 3 and 5 have the same receptive field as depth 4, only depth 6 and 7 extend it, by the new
%    blocks. The new layers start from random (He) weights with learning rate factor 10, the same factor as
%    in the decoder of the template.
%

if encoderDepth == 4; return; end
if ~ismember(encoderDepth, 3:7)
    error('deepmib:setDeepLabEncoderDepth:encoderDepth', 'Encoder depth of DeepLab v3+ should be from 3 to 7');
end

layerNames = string({lgraph.Layers.Name});
if ~all(ismember(["res4a_branch1", "res5a_branch1", "aspp_Conv_4", "dec_relu1", "dec_upsample1"], layerNames))
    error('deepmib:setDeepLabEncoderDepth:network', 'Encoder depth can only be changed for DeepLab v3+ with Resnet18 or Resnet50');
end
stage4Output = localSourceOf(lgraph, 'res5a_branch1');
encoderOutput = localSourceOf(lgraph, 'aspp_Conv_1');

%% stages 4 and 5: stride or dilation
for stageId = 4:5
    stageStride = 1 + (stageId <= encoderDepth);
    stageDilation = 2^max(stageId - encoderDepth, 0);
    for layerId = find(startsWith(layerNames, sprintf('res%d', stageId)))
        layer = lgraph.Layers(layerId);
        if ~isa(layer, 'nnet.cnn.layer.Convolution2DLayer'); continue; end
        % the stride is in the first layer of both branches of the first block
        isDownsampling = endsWith(layer.Name, ["a_branch2a", "a_branch1"]);
        layerStride = 1; layerDilation = 1;
        if isDownsampling; layerStride = stageStride; end
        if layer.FilterSize(1) > 1
            layerDilation = stageDilation;
            % this layer still sees the grid of the previous stage
            if isDownsampling; layerDilation = max(stageDilation/2, 1); end
        end
        lgraph = replaceLayer(lgraph, layer.Name, localConvolution(layer, layerStride, layerDilation));
    end
end

%% new stages 6 and 7
asppLayers = compose("aspp_Conv_%d", 1:4);
asppInputChannels = lgraph.Layers(layerNames == "aspp_Conv_1").NumChannels;
if ~isnumeric(asppInputChannels)    % 'auto'
    asppInputChannels = size(lgraph.Layers(layerNames == "aspp_Conv_1").Weights, 3);
end
newOutput = encoderOutput;
for stageId = 6:encoderDepth
    prefix = sprintf('res%da', stageId);
    if asppInputChannels <= 512     % Resnet18
        filterSizes = [3 3];
        filterNumbers = [asppInputChannels asppInputChannels];
        strides = [2 1];
    else                            % Resnet50
        filterSizes = [1 3 1];
        filterNumbers = [asppInputChannels/4 asppInputChannels/4 asppInputChannels];
        strides = [1 2 1];
    end
    mainBranch = [];
    for convId = 1:numel(filterSizes)
        suffix = sprintf('_branch2%c', 'a' + convId - 1);
        mainBranch = [mainBranch; localNewConvolution(filterSizes(convId), filterNumbers(convId), strides(convId), [prefix suffix]); ...
            batchNormalizationLayer('Name', ['bn' prefix(4:end) suffix])]; %#ok<AGROW>
        if convId < numel(filterSizes); mainBranch = [mainBranch; reluLayer('Name', [prefix suffix '_relu'])]; end %#ok<AGROW>
    end
    mainBranch = [mainBranch; additionLayer(2, 'Name', prefix); reluLayer('Name', [prefix '_relu'])]; %#ok<AGROW>
    shortcut = [localNewConvolution(1, asppInputChannels, 2, [prefix '_branch1']); ...
        batchNormalizationLayer('Name', ['bn' prefix(4:end) '_branch1'])];
    lgraph = addLayers(lgraph, mainBranch);
    lgraph = addLayers(lgraph, shortcut);
    lgraph = connectLayers(lgraph, newOutput, [prefix '_branch2a']);
    lgraph = connectLayers(lgraph, newOutput, [prefix '_branch1']);
    lgraph = connectLayers(lgraph, ['bn' prefix(4:end) '_branch1'], [prefix '/in2']);
    newOutput = [prefix '_relu'];
end

%% ASPP
dilationRates = unique(max(round([6 12 18] * 2^(4 - encoderDepth)), 1));
dilationRates(end+1:3) = 1;
for branchId = 1:4
    layer = lgraph.Layers(string({lgraph.Layers.Name}) == asppLayers(branchId));
    if branchId > 1
        lgraph = replaceLayer(lgraph, layer.Name, localConvolution(layer, 1, dilationRates(branchId-1)));
    end
    if encoderDepth > 5
        lgraph = disconnectLayers(lgraph, encoderOutput, layer.Name);
        lgraph = connectLayers(lgraph, newOutput, layer.Name);
    end
end

%% decoder
if encoderDepth == 3
    lgraph = replaceLayer(lgraph, 'dec_upsample1', localUpsampling(2, 'dec_upsample1'));
elseif encoderDepth > 4
    lgraph = disconnectLayers(lgraph, 'dec_relu1', 'dec_upsample1');
    lgraph = addLayers(lgraph, [localUpsampling(2^(encoderDepth - 4), 'dec_upsample0'); ...
        crop2dLayer('centercrop', 'Name', 'dec_crop0')]);
    lgraph = addLayers(lgraph, [localNewConvolution(1, 48, 1, 'dec_c0'); ...
        batchNormalizationLayer('Name', 'dec_bn0'); ...
        reluLayer('Name', 'dec_relu0')]);
    lgraph = addLayers(lgraph, [depthConcatenationLayer(2, 'Name', 'dec_cat0'); ...
        localNewConvolution(3, 256, 1, 'dec_c0b'); ...
        batchNormalizationLayer('Name', 'dec_bn0b'); ...
        reluLayer('Name', 'dec_relu0b')]);
    lgraph = connectLayers(lgraph, 'dec_relu1', 'dec_upsample0');
    lgraph = connectLayers(lgraph, stage4Output, 'dec_c0');
    lgraph = connectLayers(lgraph, 'dec_relu0', 'dec_crop0/ref');
    lgraph = connectLayers(lgraph, 'dec_relu0', 'dec_cat0/in1');
    lgraph = connectLayers(lgraph, 'dec_crop0', 'dec_cat0/in2');
    lgraph = connectLayers(lgraph, 'dec_relu0b', 'dec_upsample1');
end
end

% -------------------------------------------------------------------------------------
function sourceName = localSourceOf(lgraph, layerName)
% name of the layer connected to the input of layerName
sourceName = lgraph.Connections.Source{strcmp(lgraph.Connections.Destination, layerName)};
end

% -------------------------------------------------------------------------------------
function newLayer = localConvolution(layer, stride, dilationFactor)
% copy of a convolutional layer with another stride and dilation, both are read-only in the layer
newLayer = convolution2dLayer(layer.FilterSize, layer.NumFilters, 'Name', layer.Name, ...
    'NumChannels', layer.NumChannels, 'Stride', stride, 'DilationFactor', dilationFactor, 'Padding', 'same', ...
    'Weights', layer.Weights, 'Bias', layer.Bias, ...
    'WeightsInitializer', layer.WeightsInitializer, 'BiasInitializer', layer.BiasInitializer, ...
    'WeightLearnRateFactor', layer.WeightLearnRateFactor, 'BiasLearnRateFactor', layer.BiasLearnRateFactor, ...
    'WeightL2Factor', layer.WeightL2Factor, 'BiasL2Factor', layer.BiasL2Factor);
end

% -------------------------------------------------------------------------------------
function newLayer = localNewConvolution(filterSize, numFilters, stride, layerName)
% untrained convolution; no trained bias, as it is followed by batch normalization
newLayer = convolution2dLayer(filterSize, numFilters, 'Name', layerName, 'Stride', stride, 'Padding', 'same', ...
    'WeightsInitializer', 'he', 'BiasInitializer', 'zeros', 'WeightLearnRateFactor', 10, 'BiasLearnRateFactor', 0);
end

% -------------------------------------------------------------------------------------
function newLayer = localUpsampling(scaleFactor, layerName)
% bilinear upsampling without weights
newLayer = resize2dLayer('Scale', scaleFactor, 'Method', 'bilinear', ...
    'GeometricTransformMode', 'half-pixel', 'Name', layerName);
end
