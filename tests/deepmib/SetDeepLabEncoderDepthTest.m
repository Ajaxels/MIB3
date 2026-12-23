classdef SetDeepLabEncoderDepthTest < matlab.unittest.TestCase
    % SETDEEPLABENCODERDEPTHTEST - DeepLab v3+ with a custom number of downsampling levels.
    %
    % The MIB templates are downloaded files, so the tests use small networks with the same layer names and
    % the same places of strides and dilations.

    properties (TestParameter)
        encoderDepth = {3, 4, 5, 6, 7}
        encoderName = {'Resnet18', 'Resnet50'}
    end

    methods (TestClassSetup)
        function addMibToPath(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function mapAndOutputHaveRightSize(testCase, encoderDepth, encoderName)
            template = testCase.templateNetwork(encoderName);
            network = dlnetwork(deepmib.setDeepLabEncoderDepth(template, encoderDepth));
            [scores, encoderMap] = predict(network, dlarray(rand(256, 256, 1, 'single'), 'SSCB'), ...
                'Outputs', {'softmax-out', 'catAspp'});
            testCase.verifyEqual(size(encoderMap, 1:2), [256 256]/2^encoderDepth);
            testCase.verifyEqual(size(scores, 1:3), [256 256 3]);
        end

        function patchSizeDoesNotHaveToBeMultipleOfStride(testCase, encoderDepth)
            template = testCase.templateNetwork('Resnet18');
            template = replaceLayer(template, 'ImageInputLayer', imageInputLayer([300 260 1], 'Name', 'ImageInputLayer', 'Normalization', 'none'));
            network = dlnetwork(deepmib.setDeepLabEncoderDepth(template, encoderDepth));
            scores = predict(network, dlarray(rand(300, 260, 1, 'single'), 'SSCB'));
            testCase.verifyEqual(size(scores, 1:2), [300 260]);
        end

        function pretrainedWeightsAreKept(testCase, encoderDepth, encoderName)
            template = testCase.templateNetwork(encoderName);
            changed = deepmib.setDeepLabEncoderDepth(template, encoderDepth);
            changedNames = {changed.Layers.Name};
            for layer = template.Layers'
                if ~isa(layer, 'nnet.cnn.layer.Convolution2DLayer'); continue; end
                newLayer = changed.Layers(strcmp(changedNames, layer.Name));
                testCase.verifyEqual(newLayer.Weights, layer.Weights, layer.Name);
                testCase.verifyEqual(newLayer.WeightLearnRateFactor, layer.WeightLearnRateFactor, layer.Name);
            end
        end

        function depthFourIsTheTemplate(testCase)
            template = testCase.templateNetwork('Resnet18');
            testCase.verifyEqual(deepmib.setDeepLabEncoderDepth(template, 4), template);
        end

        function wrongInputIsAnError(testCase)
            template = testCase.templateNetwork('Resnet18');
            testCase.verifyError(@() deepmib.setDeepLabEncoderDepth(template, 8), 'deepmib:setDeepLabEncoderDepth:encoderDepth');
            testCase.verifyError(@() deepmib.setDeepLabEncoderDepth(removeLayers(template, 'aspp_Conv_4'), 5), ...
                'deepmib:setDeepLabEncoderDepth:network');
        end
    end

    methods (Access = private)
        function lgraph = templateNetwork(testCase, encoderName)
            % depth 4: stem 1/4, stage 3 1/8, stage 4 1/16, stage 5 dilated, ASPP, decoder
            rng(1);
            isBottleneck = strcmp(encoderName, 'Resnet50');
            encoderChannels = 32;
            if isBottleneck; encoderChannels = 1024; end    % above 512 the new blocks are bottlenecks
            lgraph = layerGraph([imageInputLayer([256 256 1], 'Name', 'ImageInputLayer', 'Normalization', 'none')
                testCase.convolution(7, 1, 8, 4, 1, 'conv1')
                reluLayer('Name', 'lowLevel')
                testCase.convolution(3, 8, 16, 2, 1, 'res3a_branch2a')
                reluLayer('Name', 'stage3')]);
            lgraph = testCase.addBlock(lgraph, 'stage3', 'res4a', isBottleneck, 16, 32, 2, [1 1]);
            lgraph = testCase.addBlock(lgraph, 'res4a_relu', 'res5a', isBottleneck, 32, encoderChannels, 1, [1 2]);
            lgraph = addLayers(lgraph, [depthConcatenationLayer(4, 'Name', 'catAspp')
                testCase.convolution(1, 32, 256, 1, 1, 'dec_c1')
                reluLayer('Name', 'dec_relu1')
                transposedConv2dLayer(8, 256, 'NumChannels', 256, 'Stride', 4, 'Cropping', 2, 'Name', 'dec_upsample1')
                crop2dLayer('centercrop', 'Name', 'dec_crop1')
                depthConcatenationLayer(2, 'Name', 'dec_cat1')
                testCase.convolution(1, 264, 3, 1, 1, 'scorer')
                transposedConv2dLayer(8, 3, 'NumChannels', 3, 'Stride', 4, 'Cropping', 2, 'Name', 'dec_upsample2')
                crop2dLayer('centercrop', 'Name', 'dec_crop2')
                softmaxLayer('Name', 'softmax-out')]);
            dilationRates = [1 6 12 18];
            for branchId = 1:4
                name = sprintf('aspp_Conv_%d', branchId);
                lgraph = addLayers(lgraph, testCase.convolution(1 + 2*(branchId > 1), encoderChannels, 8, 1, dilationRates(branchId), name));
                lgraph = connectLayers(lgraph, 'res5a_relu', name);
                lgraph = connectLayers(lgraph, name, sprintf('catAspp/in%d', branchId));
            end
            lgraph = connectLayers(lgraph, 'lowLevel', 'dec_crop1/ref');
            lgraph = connectLayers(lgraph, 'lowLevel', 'dec_cat1/in2');
            lgraph = connectLayers(lgraph, 'ImageInputLayer', 'dec_crop2/ref');
        end

        function lgraph = addBlock(testCase, lgraph, source, name, isBottleneck, numInputs, numOutputs, stride, dilations)
            % Resnet18 has the stride in the first 3x3 convolution, Resnet50 in the first 1x1 one
            if isBottleneck
                mainBranch = [testCase.convolution(1, numInputs, 8, stride, 1, [name '_branch2a'])
                    testCase.convolution(3, 8, 8, 1, dilations(2), [name '_branch2b'])
                    testCase.convolution(1, 8, numOutputs, 1, 1, [name '_branch2c'])];
            else
                mainBranch = [testCase.convolution(3, numInputs, numOutputs, stride, dilations(1), [name '_branch2a'])
                    testCase.convolution(3, numOutputs, numOutputs, 1, dilations(2), [name '_branch2b'])];
            end
            lgraph = addLayers(lgraph, [mainBranch
                additionLayer(2, 'Name', name)
                reluLayer('Name', [name '_relu'])]);
            lgraph = addLayers(lgraph, testCase.convolution(1, numInputs, numOutputs, stride, 1, [name '_branch1']));
            lgraph = connectLayers(lgraph, source, [name '_branch2a']);
            lgraph = connectLayers(lgraph, source, [name '_branch1']);
            lgraph = connectLayers(lgraph, [name '_branch1'], [name '/in2']);
        end

        function layer = convolution(~, filterSize, numInputs, numFilters, stride, dilation, name)
            layer = convolution2dLayer(filterSize, numFilters, 'Name', name, 'NumChannels', numInputs, ...
                'Stride', stride, 'DilationFactor', dilation, 'Padding', 'same', ...
                'Weights', randn(filterSize, filterSize, numInputs, numFilters, 'single')/10, 'Bias', zeros(1, 1, numFilters, 'single'));
        end
    end
end
