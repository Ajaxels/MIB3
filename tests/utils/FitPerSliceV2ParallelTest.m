classdef FitPerSliceV2ParallelTest < matlab.unittest.TestCase
% FITPERSLICEV2PARALLELTEST - Feature detection of the automatic feature-based v2 alignment on workers.
%
% ``utils.align.fitPerSliceV2`` with ``parameters.parforArg`` gives the
% transforms of the run on the client, for the whole slice and for a mask with
% empty slices.
%
% Starts a pool of 2 process workers (or uses the open one); run it in a
% separate MATLAB (``matlab -batch``), not in a session with a MIB window.
% Tagged Integration.
%
% See also: utils.align.fitPerSliceV2

    properties
        Pool
        CreatedPool = false
    end

    methods (TestClassSetup)
        function addPathsAndPool(testCase)
            testsFolder = fileparts(fileparts(mfilename('fullpath')));
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(testsFolder));
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
            testCase.Pool = gcp('nocreate');
            if isempty(testCase.Pool)
                testCase.Pool = parpool('Processes', 2);
                testCase.CreatedPool = true;
            end
        end
    end

    methods (TestClassTeardown)
        function deletePool(testCase)
            if testCase.CreatedPool; delete(testCase.Pool); end
        end
    end

    methods (Test, TestTags = {'Integration'})

        function wholeSliceMatchesTheClient(testCase)
            % 11 slices: the last batch of 2 workers is not full
            [stack, shifts] = testCase.shiftedStack(11);
            subarea = struct('type', 'Full image');
            [clientTforms, clientTranslations, clientOk] = testCase.fit(stack, subarea, 0);
            [workerTforms, workerTranslations, workerOk] = testCase.fit(stack, subarea, 2);
            testCase.verifyTrue(clientOk && workerOk);
            testCase.verifyEqual(workerTranslations, clientTranslations);
            testCase.verifyEqual(testCase.matrices(workerTforms), testCase.matrices(clientTforms));
            testCase.verifyEqual(workerTranslations(2:end, :), -diff(shifts), 'AbsTol', 0.2, ...
                'the known shifts are found');
        end

        function maskWithEmptySlicesMatchesTheClient(testCase)
            % slices 1 and 5-7 have no mask: identity, and slice 8 is matched to slice 4 of an earlier batch
            stack = testCase.shiftedStack(10);
            mask = false(size(stack));
            mask(60:340, 60:340, [2:4, 8:10]) = true;
            subarea = struct('type', 'Mask', 'readMaskFcn', @(sliceIndex) mask(:, :, sliceIndex));
            [clientTforms, clientTranslations] = testCase.fit(stack, subarea, 0);
            [workerTforms, workerTranslations, workerOk] = testCase.fit(stack, subarea, 2);
            testCase.verifyTrue(workerOk);
            testCase.verifyEqual(workerTranslations, clientTranslations);
            testCase.verifyEqual(testCase.matrices(workerTforms), testCase.matrices(clientTforms));
            testCase.verifyEqual(workerTforms{6}.A, eye(3), 'a slice without mask is not moved');
        end
    end

    methods (Static, Access = private)
        function [stack, shifts] = shiftedStack(depth)
            % a textured uint8 image moved by a known number of pixels [x y] in each slice
            stream = RandStream('twister', 'Seed', 1);
            texture = uint8(255 * rescale(imgaussfilt(rand(stream, 500), 3)));
            shifts = [mod((1:depth)' * 3, 11), mod((1:depth)' * 5, 13)];
            stack = zeros(400, 400, depth, 'uint8');
            for layer = 1:depth
                stack(:, :, layer) = texture((1:400) + 30 - shifts(layer, 2), (1:400) + 30 - shifts(layer, 1));
            end
        end

        function [pairwiseTforms, translations, ok] = fit(stack, subarea, parforArg)
            % the detector settings of controllers.Alignment, SURF
            depth = size(stack, 3);
            options.detectSURFFeatures = struct('MetricThreshold', 500, 'NumOctaves', 3, 'NumScaleLevels', 4);
            options.rotationInvariance = true;
            options.estGeomTransform = struct('MaxNumTrials', 1000, 'Confidence', 99, 'MaxDistance', 1.5);
            parameters = struct('detectPointsType', 'Blobs: Speeded-Up Robust Features (SURF) algorithm', ...
                'TransformationType', 'translation', 'parforArg', parforArg);
            rng(1);     % RANSAC of estgeotform2d
            [pairwiseTforms, translations, ~, ~, ~, ok] = utils.align.fitPerSliceV2( ...
                struct('automaticOptions', options), depth, parameters, 1, @(n) stack(:, :, n), ...
                cell(depth, 1), zeros(depth, 2), zeros(depth, 1), ones(depth, 1), zeros(depth, 4), [], [], subarea);
        end

        function values = matrices(tforms)
            values = cellfun(@(tform) tform.A, tforms, 'UniformOutput', false);
        end
    end
end
