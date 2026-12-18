classdef ResliceTransformTest < matlab.unittest.TestCase
% RESLICETRANSFORMTEST - Unit tests for MibModel.resliceDataset and MibModel.transformDataset.
%
% Verification strategies:
%   resliceDataset   - '1:2:end' of 8 slices yields depth = 4;
%                      '1:end' preserves depth; first surviving slice
%                      content matches original slice 1; RandomStart keeps
%                      the step, starts within the first step and varies;
%                      single indices and the end of a range are respected
%   transformDataset - double Flip horizontally is identity (round-trip);
%                      double Flip Z is identity; returns status = 1 on success

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})

        % =================================================================
        % resliceDataset
        % =================================================================

        function reslice_stride2_depthHalved(testCase)
            % '1:2:end' on 8 slices → keep 1,3,5,7 → depth = 4
            [mibModel, ~] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 8]);

            batchOpt.Dimension    = {'depth'};
            batchOpt.SliceNumbers = '1:2:end';
            batchOpt.showWaitbar  = false;
            batchOpt.id           = 1;
            mibModel.resliceDataset([], [], batchOpt);

            testCase.verifyEqual(mibModel.I{1}.image.depth, 4, ...
                '1:2:end of 8 slices must yield depth = 4');
        end

        function reslice_keepAllSlices_depthUnchanged(testCase)
            [mibModel, ~] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 6]);

            batchOpt.Dimension    = {'depth'};
            batchOpt.SliceNumbers = '1:end';
            batchOpt.showWaitbar  = false;
            batchOpt.id           = 1;
            mibModel.resliceDataset([], [], batchOpt);

            testCase.verifyEqual(mibModel.I{1}.image.depth, 6, ...
                'keeping all slices must not change depth');
        end

        function reslice_stride2_firstSliceContentPreserved(testCase)
            % After stride-2 reslice, position 1 must hold the original slice 1.
            [mibModel, gt] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 8]);
            opt = struct('id', 1, 'blockModeSwitch', 0);
            slice1Before = squeeze(gt.image(:, :, 1));

            batchOpt.Dimension    = {'depth'};
            batchOpt.SliceNumbers = '1:2:end';
            batchOpt.showWaitbar  = false;
            batchOpt.id           = 1;
            mibModel.resliceDataset([], [], batchOpt);

            result = mibModel.getData3D('image', 1, 3, NaN, opt);
            testCase.verifyEqual(squeeze(result{1}(:, :, 1)), slice1Before, ...
                'first kept slice must equal original slice 1');
        end

        function reslice_randomStart_keepsStepAndVaries(testCase)
            % '1:5:end' of 23 slices -> first kept slice in 1..5, step 5 up to the end
            firstSlices = zeros(1, 40);
            for repetition = 1:numel(firstSlices)
                keptSlices = testCase.resliceNumberedStack('1:5:end', 23);
                firstSlices(repetition) = keptSlices(1);
                testCase.verifyEqual(keptSlices, keptSlices(1):5:23);
            end
            testCase.verifyGreaterThanOrEqual(min(firstSlices), 1);
            testCase.verifyLessThanOrEqual(max(firstSlices), 5);
            testCase.verifyGreaterThan(numel(unique(firstSlices)), 1, ...
                'the start must differ between the runs');
        end

        function reslice_randomStart_mixedExpression(testCase)
            % single indices stay, the range stays within its own limits
            for repetition = 1:20
                keptSlices = testCase.resliceNumberedStack('1, 2, 10:4:end-5', 25);
                testCase.verifyEqual(keptSlices(1:2), [1 2]);
                testCase.verifyTrue(ismember(keptSlices(3), 10:13));
                testCase.verifyEqual(keptSlices(3:end), keptSlices(3):4:20);
            end
        end

        function reslice_randomStart_stepLargerThanStack(testCase)
            % at least one slice must always be kept
            for repetition = 1:20
                keptSlices = testCase.resliceNumberedStack('1:100:end', 6);
                testCase.verifyNumElements(keptSlices, 1);
            end
        end

        function reslice_randomStart_reportsStartingSlice(testCase)
            % in the batch mode the picked start goes to the command window
            [report, keptSlices] = evalc('testCase.resliceNumberedStack(''1:5:end'', 23)');
            testCase.verifySubstring(report, sprintf('starting slice: %d\n', keptSlices(1)));
            testCase.verifySubstring(report, sprintf('Kept slices: %d:5:23 (%d in total)', ...
                keptSlices(1), numel(keptSlices)));
        end

        function reslice_actionLogHasStartStepStop(testCase)
            [~, actionLog] = testCase.resliceNumberedStack('10:10:end', 45, false);
            testCase.verifySubstring(actionLog{end}, 'kept slices 10:10:45 (4 in total)');

            [keptSlices, actionLog] = testCase.resliceNumberedStack('10:10:end', 45);
            testCase.verifySubstring(actionLog{end}, sprintf('kept slices %d:10:45', keptSlices(1)));
        end

        function reslice_randomStart_coversAllStarts(testCase)
            % '10:10:end' can start from each of the slices 10 to 19 and from no other
            firstSlices = zeros(1, 200);
            for repetition = 1:numel(firstSlices)
                keptSlices = testCase.resliceNumberedStack('10:10:end', 45);
                firstSlices(repetition) = keptSlices(1);
            end
            testCase.verifyEqual(unique(firstSlices), 10:19);
        end

        function reslice_randomStart_noStepIsUnchanged(testCase)
            testCase.verifyEqual(testCase.resliceNumberedStack('2:5, 8', 10), [2 3 4 5 8]);
        end

        % =================================================================
        % transformDataset - Flip horizontally
        % =================================================================

        function transformFlipH_doubleFlip_isIdentity(testCase)
            [mibModel, gt] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 4]);
            opt = struct('id', 1, 'blockModeSwitch', 0);

            batchOpt.Transform   = {'Flip horizontally'};
            batchOpt.showWaitbar = false;
            batchOpt.id          = 1;
            mibModel.transformDataset(batchOpt);
            mibModel.transformDataset(batchOpt);

            result = mibModel.getData3D('image', 1, 3, NaN, opt);
            testCase.verifyEqual(squeeze(result{1}), squeeze(gt.image), ...
                'two horizontal flips via transformDataset must recover the original');
        end

        function transformFlipZ_doubleFlip_isIdentity(testCase)
            [mibModel, gt] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 4]);
            opt = struct('id', 1, 'blockModeSwitch', 0);

            batchOpt.Transform   = {'Flip Z'};
            batchOpt.showWaitbar = false;
            batchOpt.id          = 1;
            mibModel.transformDataset(batchOpt);
            mibModel.transformDataset(batchOpt);

            result = mibModel.getData3D('image', 1, 3, NaN, opt);
            testCase.verifyEqual(squeeze(result{1}), squeeze(gt.image), ...
                'two Z flips via transformDataset must recover the original');
        end

        function transformFlipH_returnsSuccessStatus(testCase)
            [mibModel, ~] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 4]);

            batchOpt.Transform   = {'Flip horizontally'};
            batchOpt.showWaitbar = false;
            batchOpt.id          = 1;
            status = mibModel.transformDataset(batchOpt);

            testCase.verifyEqual(status, 1, ...
                'transformDataset must return status = 1 on success');
        end

    end

    methods (Access = private)
        function [keptSlices, actionLog] = resliceNumberedStack(~, sliceNumbers, depth, randomStart)
            % reslice a stack where each slice holds its own index, with RandomStart by default
            if nargin < 4; randomStart = true; end
            [mibModel, ~] = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels255', 'dims', [16 16 depth]);
            imageData = mibModel.I{1}.image.data;
            for z = 1:depth
                imageData(:, :, z, :, :) = z;
            end
            mibModel.I{1}.image.data = imageData;

            batchOpt.Dimension    = {'depth'};
            batchOpt.SliceNumbers = sliceNumbers;
            batchOpt.RandomStart  = randomStart;
            batchOpt.showWaitbar  = false;
            batchOpt.id           = 1;
            mibModel.resliceDataset([], [], batchOpt);
            keptSlices = double(reshape(mibModel.I{1}.image.data(1, 1, :, 1, 1), 1, []));
            actionLog = mibModel.I{1}.image.actionLog;
        end
    end
end
