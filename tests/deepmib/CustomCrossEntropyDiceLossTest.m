classdef CustomCrossEntropyDiceLossTest < matlab.unittest.TestCase
    % CUSTOMCROSSENTROPYDICELOSSTEST - the loss for patches that mix large and small classes.
    %
    % Checks deepmib.customCrossEntropyDiceLoss against values worked out by hand, and trains tiny networks
    % through both engines of DeepMIB: trainNetwork (crossEntropyDiceCustomClassificationLayer) and trainnet.

    methods (TestClassSetup)
        function addMibToPath(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
            % the output layers of trainNetwork are in mib/legacy
            legacyFolder = fullfile(fileparts(which("mib3")), "legacy");
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(legacyFolder));
        end
    end

    methods (Test, TestTags = {'Unit'})
        function perfectPredictionGivesZero(testCase)
            targets = testCase.pageTargets();
            testCase.verifyEqual(testCase.lossOf(targets, targets, 2), 0, 'AbsTol', 1e-5);
        end

        function valueMatchesHandCalculation(testCase)
            % two pixels, two classes, both predicted with 0.75 for the right class:
            % cross-entropy = -log(0.75); Dice of each class = 2*0.75/(1 + 1) = 0.75
            targets = zeros(1, 2, 2, 'single'); targets(1,1,1) = 1; targets(1,2,2) = 1;
            predictions = 0.25 + 0.5*targets;
            testCase.verifyEqual(testCase.lossOf(predictions, targets, 2), -log(0.75) + 0.25, 'AbsTol', 1e-5);
        end

        function errorsInLargeAndSmallClassesBothCount(testCase)
            targets = testCase.pageTargets();
            goodLoss = testCase.lossOf(testCase.predictionsOf(targets), targets, 2);

            halfPageLost = targets;     % half of the large class predicted as class 1
            halfPageLost(1:32, :, 1) = 1; halfPageLost(1:32, :, 2) = 0;
            smallClassLost = targets;   % the small class predicted as the large one
            smallClassLost(:, :, 2) = targets(:, :, 2) + targets(:, :, 3); smallClassLost(:, :, 3) = 0;

            testCase.verifyGreaterThan(testCase.lossOf(testCase.predictionsOf(halfPageLost), targets, 2), goodLoss + 0.2, ...
                'losing half of the large class must be noticed');
            testCase.verifyGreaterThan(testCase.lossOf(testCase.predictionsOf(smallClassLost), targets, 2), goodLoss + 0.2, ...
                'losing the small class must be noticed');
        end

        function missingClassIsSkippedButItsFalsePositivesCount(testCase)
            targets = testCase.pageTargets();
            targets(:, :, 4) = 0;       % the 4th class is not in the batch
            testCase.verifyEqual(testCase.lossOf(targets, targets, 2), 0, 'AbsTol', 1e-5, ...
                'a class missing from the batch must not add to the loss');
            falsePositives = targets;
            falsePositives(40:50, :, :) = 0; falsePositives(40:50, :, 4) = 1;
            testCase.verifyGreaterThan(testCase.lossOf(testCase.predictionsOf(falsePositives), targets, 2), ...
                testCase.lossOf(testCase.predictionsOf(targets), targets, 2) + 0.2);
        end

        function unlabelledPixelsAreIgnored(testCase)
            targets = testCase.pageTargets();
            predictions = testCase.predictionsOf(targets);
            unlabelled = targets; unlabelled(1:10, :, :) = NaN;
            otherPredictions = predictions; otherPredictions(1:10, :, :) = 1/3;
            testCase.verifyEqual(testCase.lossOf(otherPredictions, unlabelled, 2), ...
                testCase.lossOf(predictions, unlabelled, 2), 'AbsTol', 1e-5);
            testCase.verifyEqual(testCase.lossOf(predictions, NaN(size(targets), 'single'), 2), 0, ...
                'a batch without labels must give a finite zero loss');
        end

        function volumeGivesSameValueAsItsSlices(testCase)
            targets2D = cat(4, testCase.pageTargets(), flip(testCase.pageTargets(), 1));
            predictions2D = testCase.predictionsOf(targets2D);
            predictions2D(5:20, :, :, 1) = 1/size(targets2D, 3);
            targets3D = permute(targets2D, [1 2 4 3]);
            predictions3D = permute(predictions2D, [1 2 4 3]);
            testCase.verifyEqual(testCase.lossOf(predictions3D, targets3D, 3), ...
                testCase.lossOf(predictions2D, targets2D, 2), 'AbsTol', 1e-5);
        end

        function trainsWithTrainNetwork(testCase)
            [images, targets] = testCase.trainingImages();
            [~, labelIndices] = max(targets, [], 3);
            classNames = ["Exterior", "large", "small"];
            labels = categorical(labelIndices, 1:3, classNames);
            trainingData = combine(arrayDatastore(images, "IterationDimension", 4), arrayDatastore(labels, "IterationDimension", 4));
            outputLayer = crossEntropyDiceCustomClassificationLayer('Segmentation-Layer', 2);
            outputLayer.Classes = classNames;
            layers = [imageInputLayer([32 32 1], 'Normalization', 'none')
                convolution2dLayer(3, 8, 'Padding', 'same')
                reluLayer
                convolution2dLayer(1, 3)
                softmaxLayer
                outputLayer];
            [~, info] = trainNetwork(trainingData, layers, testCase.trainingSettings());
            testCase.verifyLossFalls(info.TrainingLoss);
        end

        function trainsWithTrainnet(testCase)
            [images, targets] = testCase.trainingImages();
            network = dlnetwork([imageInputLayer([32 32 1], 'Normalization', 'none')
                convolution2dLayer(3, 8, 'Padding', 'same')
                reluLayer
                convolution2dLayer(1, 3)
                softmaxLayer]);
            [~, info] = trainnet(images, targets, network, ...
                @(Y, T) deepmib.customCrossEntropyDiceLoss(Y, T, 2), testCase.trainingSettings());
            testCase.verifyLossFalls(info.TrainingHistory.Loss);
        end
    end

    methods (Access = private)
        function lossValue = lossOf(~, predictions, targets, dataDimension)
            lossValue = double(extractdata(deepmib.customCrossEntropyDiceLoss(dlarray(predictions), dlarray(targets), dataDimension)));
        end

        function targets = pageTargets(~)
            % 64 x 64 pixels, 4 classes: exterior, a large class, an 8 x 8 mark and a 4 x 16 bar
            labelIndices = ones(64);
            labelIndices(:, 11:64) = 2;
            labelIndices(10:17, 20:27) = 3;
            labelIndices(30:33, 30:45) = 4;
            targets = single(labelIndices == reshape(1:4, 1, 1, 4));
        end

        function predictions = predictionsOf(~, targets)
            % confident but not perfect probabilities of the classes in targets
            predictions = 0.001 + (1 - 0.001*size(targets, 3))*targets;
        end

        function [images, targets] = trainingImages(~)
            % 8 images where the grey value tells the class
            stream = RandStream('mt19937ar', 'Seed', 1);
            labelIndices = ones(32, 32, 1, 8);
            labelIndices(:, 9:32, :, :) = 2;
            labelIndices(5:8, 15:18, :, 1:2:8) = 3;     % the small class is missing from every second image
            images = single(labelIndices - 2 + 0.1*randn(stream, size(labelIndices)));
            targets = single(labelIndices == reshape(1:3, 1, 1, 3));
        end

        function settings = trainingSettings(~)
            settings = trainingOptions('adam', 'MaxEpochs', 60, 'MiniBatchSize', 4, 'InitialLearnRate', 0.02, ...
                'Shuffle', 'never', 'Verbose', false, 'Plots', 'none', 'ExecutionEnvironment', 'cpu');
        end

        function verifyLossFalls(testCase, trainingLoss)
            testCase.verifyTrue(all(isfinite(trainingLoss)), 'the loss must stay finite');
            testCase.verifyLessThan(trainingLoss(end), 0.5*trainingLoss(1));
        end
    end
end
