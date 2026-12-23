classdef BuiltInSegmentationLossTest < matlab.unittest.TestCase
    % BUILTINSEGMENTATIONLOSSTEST - losses for trainnet that replace the MATLAB segmentation layers.
    %
    % deepmib.builtInSegmentationLoss is compared with the loss that trainNetwork reports for the layer it
    % replaces, for complete labels and for labels with undefined pixels made by augmentation.

    properties (TestParameter)
        layerName = {'pixelClassificationLayer', 'focalLossLayer', 'dicePixelClassificationLayer'}
        pixelAveragedLayer = {'pixelClassificationLayer', 'focalLossLayer'}
        labelType = {'complete', 'undefinedPixels', 'missingClass'}
    end

    methods (TestClassSetup)
        function addMibToPath(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function sameValueAsLayerOfTrainNetwork(testCase, layerName, labelType)
            [images, labels, classNames] = testCase.trainingData(labelType);
            trainingData = combine(arrayDatastore(images, "IterationDimension", 4), arrayDatastore(labels, "IterationDimension", 4));
            network = testCase.smallNetwork();
            settings = trainingOptions('sgdm', 'InitialLearnRate', 1e-12, 'MaxEpochs', 1, 'MiniBatchSize', 4, ...
                'Shuffle', 'never', 'Verbose', false, 'ExecutionEnvironment', 'cpu');
            switch layerName
                case 'focalLossLayer'
                    outputLayer = focalLossLayer('Alpha', 0.25, 'Gamma', 2, 'Classes', classNames, 'Name', 'output');
                otherwise
                    outputLayer = feval(layerName, 'Classes', classNames, 'Name', 'output');
            end
            layers = addLayers(layerGraph(network), outputLayer);
            layers = connectLayers(layers, 'softmax', 'output');
            [~, expected] = trainNetwork(trainingData, layers, settings);
            [~, actual] = trainnet(trainingData, network, ...
                @(Y, T) deepmib.builtInSegmentationLoss(Y, T, layerName, 2, 0.25, 2), settings);
            testCase.verifyEqual(actual.TrainingHistory.Loss(1), double(expected.TrainingLoss(1)), 'RelTol', 1e-4);
        end

        function volumeGivesSameValueAsItsSlices(testCase, pixelAveragedLayer)
            % not true for the Dice loss, the Dice of a volume is not an average of its slices
            layerName = pixelAveragedLayer;
            targets2D = single(randi(3, 8, 8, 1, 5) == reshape(1:3, 1, 1, 3));
            targets2D(1:2, :, :, 1) = NaN;
            predictions2D = rand(8, 8, 3, 5, 'single');
            predictions2D = predictions2D ./ sum(predictions2D, 3);
            loss2D = deepmib.builtInSegmentationLoss(dlarray(predictions2D), dlarray(targets2D), layerName, 2, 0.25, 2);
            loss3D = deepmib.builtInSegmentationLoss(dlarray(permute(predictions2D, [1 2 4 3])), ...
                dlarray(permute(targets2D, [1 2 4 3])), layerName, 3, 0.25, 2);
            testCase.verifyEqual(extractdata(loss3D), extractdata(loss2D), 'RelTol', single(1e-5));
        end

        function diceOfPerfectVolumeIsZero(testCase)
            targets = single(randi(3, 8, 8, 5) == reshape(1:3, 1, 1, 1, 3));
            loss = deepmib.builtInSegmentationLoss(dlarray(targets), dlarray(targets), 'dicePixelClassificationLayer', 3);
            testCase.verifyEqual(extractdata(loss), single(0), 'AbsTol', single(1e-5));
        end

        function trainingWithUndefinedPixelsRunsToTheEnd(testCase, layerName)
            [images, labels] = testCase.trainingData('undefinedPixels');
            trainingData = combine(arrayDatastore(images, "IterationDimension", 4), arrayDatastore(labels, "IterationDimension", 4));
            settings = trainingOptions('adam', 'InitialLearnRate', 0.01, 'MaxEpochs', 5, 'MiniBatchSize', 2, ...
                'Shuffle', 'never', 'Verbose', false, 'ExecutionEnvironment', 'cpu');
            [~, info] = trainnet(trainingData, testCase.smallNetwork(), ...
                @(Y, T) deepmib.builtInSegmentationLoss(Y, T, layerName, 2, 0.25, 2), settings);
            testCase.verifyEqual(height(info.TrainingHistory), 10);
            testCase.verifyTrue(all(isfinite(info.TrainingHistory.Loss)));
        end

        function divergedNetworkGivesNaN(testCase, layerName)
            % trainnet stops the training only when the loss is NaN
            targets = single(randi(3, 8, 8, 1, 2) == reshape(1:3, 1, 1, 3));
            loss = deepmib.builtInSegmentationLoss(dlarray(NaN(size(targets), 'single')), dlarray(targets), layerName, 2, 0.25, 2);
            testCase.verifyTrue(isnan(extractdata(loss)));
        end

        function certainWrongPredictionGivesFiniteLoss(testCase, layerName)
            targets = single(randi(3, 8, 8, 1, 2) == reshape(1:3, 1, 1, 3));
            loss = deepmib.builtInSegmentationLoss(dlarray(circshift(targets, 1, 3)), dlarray(targets), layerName, 2, 0.25, 2);
            testCase.verifyTrue(isfinite(extractdata(loss)));
        end

        function unknownLayerIsAnError(testCase)
            testCase.verifyError(@() deepmib.builtInSegmentationLoss(dlarray(ones(2, 2, 2)), dlarray(ones(2, 2, 2)), 'otherLayer', 2), ...
                'deepmib:builtInSegmentationLoss:layerName');
        end
    end

    methods (Access = private)
        function network = smallNetwork(~)
            rng(1);
            network = dlnetwork([imageInputLayer([32 32 1], 'Normalization', 'none')
                convolution2dLayer(3, 8, 'Padding', 'same')
                reluLayer
                convolution2dLayer(1, 3)
                softmaxLayer('Name', 'softmax')]);
        end

        function [images, labels, classNames] = trainingData(~, labelType)
            stream = RandStream('mt19937ar', 'Seed', 1);
            classNames = ["Exterior", "a", "b"];
            images = randn(stream, 32, 32, 1, 4, 'single');
            labelIndices = randi(stream, 3, 32, 32, 1, 4);
            if strcmp(labelType, 'missingClass'); labelIndices(labelIndices == 3) = 2; end
            labels = categorical(labelIndices, 1:3, classNames);
            if strcmp(labelType, 'undefinedPixels'); labels(1:10, :, :, 1:3) = missing; end
        end
    end
end
