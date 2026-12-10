classdef ContrastNormalizationTest < matlab.unittest.TestCase
% CONTRASTNORMALIZATIONTEST - Manual mode of controllers.ContrastNormalization with common and per-channel target values.
%
% The per-channel helpers are checked on a controller built view-less (the
% NaN constructor path); the normalization runs through the batch path,
% ``controllers.ContrastNormalization(mibModel, [], BatchOpt)``, on a synthetic
% three-channel stack, and is compared with the arithmetic of
% ``normalizeZStack`` on raw arrays. The result is written back to uint8, so a
% value may round the other way: up to 1 grey level is accepted.
%
% See also: controllers.ContrastNormalization, controllers.ContrastNormalizationBigDataTest

    methods (TestClassSetup)
        function addPaths(testCase)
            testsFolder = fileparts(fileparts(mfilename('fullpath')));
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(testsFolder));
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})

        function channelValuesParseAndFormat(testCase)
            mibModel = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [8 8 2]);
            controller = testCase.viewlessController(mibModel);

            controller.BatchOpt.ChannelMean = ' 128, 110;95  7 ';
            testCase.verifyEqual(controller.channelValues('ChannelMean'), [128 110 95 7]);
            controller.BatchOpt.ChannelMean = '';
            testCase.verifyEmpty(controller.channelValues('ChannelMean'));
            controller.BatchOpt.ChannelMean = '12, abc';
            testCase.verifyEqual(controller.channelValues('ChannelMean'), [12 NaN]);
            controller.BatchOpt.ChannelMean = [3 4];     % numeric vector from a script
            testCase.verifyEqual(controller.channelValues('ChannelMean'), [3 4]);

            controller.setChannelValues('ChannelStd', [21.5 18 16.25]);
            testCase.verifyEqual(controller.BatchOpt.ChannelStd, '21.5, 18, 16.25');
        end

        function padKeepsEntriesAndFillsCommonValues(testCase)
            mibModel = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [8 8 2]);
            controller = testCase.viewlessController(mibModel);
            controller.BatchOpt.Mean{1} = 50;
            controller.BatchOpt.Std{1} = 5;
            controller.BatchOpt.ChannelMean = '128';
            controller.BatchOpt.ChannelStd = '';

            controller.padChannelValues(3);
            testCase.verifyEqual(controller.channelValues('ChannelMean'), [128 50 50]);
            testCase.verifyEqual(controller.channelValues('ChannelStd'), [5 5 5]);
        end

        function manualTargetFollowsTheCheckbox(testCase)
            mibModel = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [8 8 2]);
            controller = testCase.viewlessController(mibModel);
            controller.BatchOpt.Mean{1} = 50;
            controller.BatchOpt.Std{1} = 5;
            controller.BatchOpt.ChannelMean = '100, 120';
            controller.BatchOpt.ChannelStd = '10, 12';

            controller.BatchOpt.PerChannelValues = false;
            [targetMean, targetStd] = controller.manualTarget(2);
            testCase.verifyEqual([targetMean targetStd], [50 5]);

            controller.BatchOpt.PerChannelValues = true;
            [targetMean, targetStd] = controller.manualTarget(2);
            testCase.verifyEqual([targetMean targetStd], [120 12]);
            [targetMean, targetStd] = controller.manualTarget(3);    % beyond the lists
            testCase.verifyEqual([targetMean targetStd], [NaN NaN]);
        end

        function perChannelValuesNormalizeEachChannel(testCase)
            [mibModel, groundTruth] = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [32 32 4]);
            BatchOpt = testCase.manualBatchOpt();
            BatchOpt.PerChannelValues = true;
            BatchOpt.ChannelMean = '100, 120, 140';
            BatchOpt.ChannelStd = '10, 12, 14';
            controllers.ContrastNormalization(mibModel, [], BatchOpt);

            expected = groundTruth.image;
            targets = [100 10; 120 12; 140 14];
            for channel = 1:3
                expected = testCase.normalizeChannel(expected, channel, targets(channel, :));
            end
            testCase.verifyNormalized(testCase.readImage(mibModel), expected);
        end

        function mappingAppliesTheLinePerChannel(testCase)
            % output = Gain x input + Offset on every slice, rounded and saturated to uint8
            [mibModel, groundTruth] = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [32 32 4]);
            BatchOpt = testCase.mappingBatchOpt();
            BatchOpt.PerChannelValues = true;
            BatchOpt.ChannelGain = '0.5, 1, 1.5';
            BatchOpt.ChannelOffset = '10, -20, 0';
            controllers.ContrastNormalization(mibModel, [], BatchOpt);

            expected = groundTruth.image;
            gains = [0.5 1 1.5];
            offsets = [10 -20 0];
            for channel = 1:3
                expected(:, :, :, channel) = uint8(double(groundTruth.image(:, :, :, channel)) * gains(channel) + offsets(channel));
            end
            testCase.verifyEqual(testCase.readImage(mibModel), expected);
        end

        function mappingWithCommonValuesIgnoresTheTarget(testCase)
            % Target and MaskLayer play no part: no selection is needed
            [mibModel, groundTruth] = mibtest.helpers.buildSyntheticModel(numColors = 2, dims = [16 16 3]);
            BatchOpt = testCase.mappingBatchOpt();
            BatchOpt.Target = {'Masked area'};
            BatchOpt.PerChannelValues = false;
            BatchOpt.Gain = {0.8};
            BatchOpt.Offset = {5};
            controllers.ContrastNormalization(mibModel, [], BatchOpt);

            testCase.verifyEqual(testCase.readImage(mibModel), uint8(double(groundTruth.image) * 0.8 + 5));
        end

        function channelSettingCoversGainAndOffset(testCase)
            mibModel = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [8 8 2]);
            controller = testCase.viewlessController(mibModel);
            controller.BatchOpt.Gain{1} = 1;
            controller.BatchOpt.Offset{1} = 0;
            controller.BatchOpt.ChannelGain = '0.9';
            controller.BatchOpt.ChannelOffset = '';
            controller.BatchOpt.PerChannelValues = true;
            controller.padChannelValues(3);

            testCase.verifyEqual(controller.channelValues('ChannelGain'), [0.9 1 1]);
            testCase.verifyEqual(controller.channelValues('ChannelOffset'), [0 0 0]);
            testCase.verifyEqual(controller.channelSetting('Gain', 1), 0.9);
        end

        function commonValuesNormalizeEveryChannelAlike(testCase)
            [mibModel, groundTruth] = mibtest.helpers.buildSyntheticModel(numColors = 3, dims = [32 32 4]);
            BatchOpt = testCase.manualBatchOpt();
            BatchOpt.PerChannelValues = false;
            BatchOpt.ChannelMean = '100, 120, 140';     % ignored with the checkbox off
            BatchOpt.ChannelStd = '10, 12, 14';
            controllers.ContrastNormalization(mibModel, [], BatchOpt);

            expected = groundTruth.image;
            for channel = 1:3
                expected = testCase.normalizeChannel(expected, channel, [110 11]);
            end
            testCase.verifyNormalized(testCase.readImage(mibModel), expected);
        end
    end

    methods
        function controller = viewlessController(testCase, mibModel)
            controller = controllers.ContrastNormalization(mibModel, [], NaN);
            testCase.assertEmpty(controller.view);
        end

        function verifyNormalized(testCase, actual, expected)
            difference = abs(double(actual) - double(expected));
            testCase.verifyLessThanOrEqual(max(difference(:)), 1);
        end
    end

    methods (Static)
        function BatchOpt = manualBatchOpt()
            BatchOpt = struct('Target', {{'Z stack'}}, 'Mode', {{'Manual'}}, 'ColChannel', {{'All channels'}}, ...
                'Exculude', {{'Whole range'}}, 'Mean', {{110}}, 'Std', {{11}}, 'showWaitbar', false);
        end

        function BatchOpt = mappingBatchOpt()
            BatchOpt = struct('Target', {{'Z stack'}}, 'Mode', {{'Mapping'}}, 'ColChannel', {{'All channels'}}, ...
                'showWaitbar', false);
        end

        function volume = normalizeChannel(volume, channel, target)
            % The arithmetic of normalizeZStack on [H W Z C] for one channel, without exclusion.
            for z = 1:size(volume, 3)
                slice = double(volume(:, :, z, channel));
                shifted = (slice - mean(slice(:))) * (target(2) / std(slice(:))) + target(1);
                volume(:, :, z, channel) = cast(shifted, class(volume));
            end
        end

        function data = readImage(mibModel)
            % The whole image as [H W Z C].
            data = cell2mat(mibModel.getData3D('image', 1, 3, NaN, struct('id', 1, 'blockModeSwitch', 0)));
        end
    end
end
