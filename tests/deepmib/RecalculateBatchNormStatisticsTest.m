classdef RecalculateBatchNormStatisticsTest < matlab.unittest.TestCase
    % RECALCULATEBATCHNORMSTATISTICSTEST - statistics of batch normalization layers over the training data.

    properties (TestParameter)
        miniBatchSize = {2, 8}      % 8 is all images in one batch
    end

    methods (TestClassSetup)
        function addMibToPath(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function sameStatisticsAsTrainNetwork(testCase, miniBatchSize)
            % the images are shuffled, so with several batches the second layer, which gets values normalized
            % by batch, is not comparable
            [images, labels] = testCase.trainingData();
            trainingData = combine(arrayDatastore(images, "IterationDimension", 4), arrayDatastore(labels, "IterationDimension", 4));
            network = testCase.smallNetwork();
            layers = addLayers(layerGraph(network), pixelClassificationLayer('Name', 'output'));
            layers = connectLayers(layers, 'softmax', 'output');
            settings = trainingOptions('sgdm', 'InitialLearnRate', 1e-12, 'MaxEpochs', 1, 'MiniBatchSize', miniBatchSize, ...
                'Shuffle', 'never', 'Verbose', false, 'ExecutionEnvironment', 'cpu');
            expected = trainNetwork(trainingData, layers, settings);
            [actual, completed] = deepmib.recalculateBatchNormStatistics(network, trainingData, miniBatchSize, 'ExecutionEnvironment', 'cpu');
            testCase.verifyTrue(completed);
            comparedLayers = 3;
            if miniBatchSize == 8; comparedLayers = [3 6]; end
            for layerId = comparedLayers
                testCase.verifyEqual(actual.Layers(layerId).TrainedMean, expected.Layers(layerId).TrainedMean, 'AbsTol', single(1e-3));
                testCase.verifyEqual(actual.Layers(layerId).TrainedVariance, expected.Layers(layerId).TrainedVariance, 'RelTol', single(1e-3));
            end
            testCase.verifyEqual(actual.Learnables, network.Learnables, 'the learnable parameters must not change');
        end

        function readsTablesOfImages(testCase)
            % the augmentation functions of DeepMIB return a table with several patches per read
            [images, labels] = testCase.trainingData();
            patches = table(squeeze(num2cell(images, [1 2 3])), squeeze(num2cell(labels, [1 2 3])), ...
                'VariableNames', {'inpVol', 'inpResponse'});
            tableStore = transform(arrayDatastore((1:8)', 'ReadSize', 3, 'OutputType', 'same'), @(ids) patches(ids, :));
            pairStore = combine(arrayDatastore(images, "IterationDimension", 4), arrayDatastore(labels, "IterationDimension", 4));
            network = testCase.smallNetwork();
            fromTable = deepmib.recalculateBatchNormStatistics(network, tableStore, 8, 'ExecutionEnvironment', 'cpu');
            fromPairs = deepmib.recalculateBatchNormStatistics(network, pairStore, 8, 'ExecutionEnvironment', 'cpu');
            testCase.verifyEqual(fromTable.Layers(3).TrainedMean, fromPairs.Layers(3).TrainedMean, 'AbsTol', single(1e-4));
        end

        function worksForVolumes(testCase)
            network = dlnetwork([image3dInputLayer([8 8 4 1], 'Normalization', 'none')
                convolution3dLayer(3, 2, 'Padding', 'same')
                batchNormalizationLayer('Name', 'bn')]);
            volumes = 5 + randn(8, 8, 4, 1, 4, 'single');
            [updated, completed] = deepmib.recalculateBatchNormStatistics(network, ...
                arrayDatastore(volumes, 'IterationDimension', 5), 2, 'ExecutionEnvironment', 'cpu');
            testCase.verifyTrue(completed);
            testCase.verifyNotEqual(updated.Layers(3).TrainedMean, network.Layers(3).TrainedMean);
        end

        function cancelReturnsUnchangedNetwork(testCase)
            network = testCase.smallNetwork();
            images = testCase.trainingData();
            [updated, completed] = deepmib.recalculateBatchNormStatistics(network, arrayDatastore(images, "IterationDimension", 4), 2, ...
                'ExecutionEnvironment', 'cpu', 'ProgressFcn', @(fraction) fraction > 0);
            testCase.verifyFalse(completed);
            testCase.verifyEqual(updated.State, network.State);
        end

        function networkWithoutBatchNormalizationIsUnchanged(testCase)
            network = dlnetwork([imageInputLayer([32 32 1], 'Normalization', 'none'); convolution2dLayer(1, 2)]);
            [updated, completed] = deepmib.recalculateBatchNormStatistics(network, arrayDatastore(1), 2);
            testCase.verifyTrue(completed);
            testCase.verifyEqual(updated.Learnables, network.Learnables);
        end
    end

    methods (Access = private)
        function network = smallNetwork(~)
            rng(1);
            network = dlnetwork([imageInputLayer([32 32 1], 'Normalization', 'none')
                convolution2dLayer(3, 4, 'Padding', 'same')
                batchNormalizationLayer
                reluLayer
                convolution2dLayer(1, 3)
                batchNormalizationLayer
                softmaxLayer('Name', 'softmax')]);
        end

        function [images, labels] = trainingData(~)
            % the brightness differs between the images, so the batches have different statistics
            stream = RandStream('mt19937ar', 'Seed', 1);
            images = randn(stream, 32, 32, 1, 8, 'single') + reshape(single(1:8), 1, 1, 1, 8);
            labels = categorical(randi(stream, 3, 32, 32, 1, 8), 1:3, ["Exterior", "a", "b"]);
        end
    end
end
