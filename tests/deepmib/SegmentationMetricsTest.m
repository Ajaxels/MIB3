classdef SegmentationMetricsTest < matlab.unittest.TestCase
    % SEGMENTATIONMETRICSTEST - accuracy of trainnet that leaves out unlabelled pixels.

    properties (TestParameter)
        patchSize = struct('patch2D', [16 16], 'patch3D', [8 8 4])
        unlabelledValue = {NaN, 0}
    end

    methods (TestClassSetup)
        function addMibToPath(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function sameAsBuiltInForCompleteLabels(testCase, patchSize)
            history = testCase.train(patchSize, false);
            builtIn = testCase.train(patchSize, false, 'accuracy');
            testCase.verifyEqual(history.TrainingHistory.Accuracy, builtIn.TrainingHistory.Accuracy, 'AbsTol', 1e-3);
            testCase.verifyEqual(history.ValidationHistory.Accuracy, builtIn.ValidationHistory.Accuracy, 'AbsTol', 1e-3);
        end

        function finiteWithUnlabelledPixels(testCase, patchSize)
            history = testCase.train(patchSize, true);
            testCase.verifyTrue(all(isfinite(history.TrainingHistory.Accuracy)));
            builtIn = testCase.train(patchSize, true, 'accuracy');
            testCase.verifyTrue(any(isnan(builtIn.TrainingHistory.Accuracy)), 'the built-in metric does not need the replacement anymore');
        end

        function unlabelledPixelsAreLeftOut(testCase, unlabelledValue)
            % 4 pixels in 2 classes: correct, wrong, correct, unlabelled
            scores = cat(3, [0.9 0.8 0.3 0.9], [0.1 0.2 0.7 0.1]);
            labels = cat(3, [1 0 0 unlabelledValue], [0 1 1 unlabelledValue]);
            metrics = deepmib.segmentationMetrics();
            testCase.verifyEqual(metrics{1}(dlarray(scores, 'SSC'), dlarray(labels, 'SSC')), 200/3, 'AbsTol', 1e-10);
        end

        function nothingLabelled(testCase)
            metrics = deepmib.segmentationMetrics();
            testCase.verifyEqual(metrics{1}(dlarray(rand(4, 4, 2), 'SSC'), dlarray(nan(4, 4, 2), 'SSC')), NaN);
        end
    end

    methods (Static)
        function info = train(patchSize, withUnlabelled, metrics)
            if nargin < 3; metrics = deepmib.segmentationMetrics(); end
            rng(1);
            obsDim = numel(patchSize) + 2;
            images = rand([patchSize 1 8], 'single');
            labels = categorical(randi(3, [patchSize 1 8]), 1:3);
            if withUnlabelled
                if numel(patchSize) == 2; labels(1:5, :, 1, 1:5) = missing; else; labels(1:3, :, :, 1, 1:5) = missing; end
            end
            data = combine(arrayDatastore(images, "IterationDimension", obsDim), arrayDatastore(labels, "IterationDimension", obsDim));
            if numel(patchSize) == 2
                layers = [imageInputLayer([patchSize 1], 'Normalization', 'none'); convolution2dLayer(3, 8, 'Padding', 'same'); ...
                    reluLayer; convolution2dLayer(1, 3); softmaxLayer];
            else
                layers = [image3dInputLayer([patchSize 1], 'Normalization', 'none'); convolution3dLayer(3, 8, 'Padding', 'same'); ...
                    reluLayer; convolution3dLayer(1, 3); softmaxLayer];
            end
            settings = trainingOptions('adam', 'MaxEpochs', 2, 'MiniBatchSize', 4, 'Shuffle', 'never', 'Verbose', false, ...
                'ValidationData', data, 'Metrics', metrics, 'ExecutionEnvironment', 'cpu');
            [~, info] = trainnet(data, dlnetwork(layers), ...
                @(Y, T) deepmib.builtInSegmentationLoss(Y, T, 'pixelClassificationLayer', numel(patchSize)), settings);
        end
    end
end
