classdef LoadModelMemoryTest < matlab.unittest.TestCase
% LOADMODELMEMORYTEST - Loading a .model file without extra copies of the layers.
%
% Covers core.MibDataset.loadModel and createModel: packed models are written into
% the existing layer and keep its mask and selection, a 255-material model opens as
% a 63-material one when the memory is short, a file whose indices exceed its type
% opens as a larger type, and a failed createModel leaves the dataset as it was.
%
% See also: core.MibDataset.loadModel, io.loaders.MatModelLoader

    properties (Access = private)
        Folder
    end

    properties (TestParameter)
        modelType = struct('packed63', 63, 'separate255', 255, 'packed16383', 16383, 'separate65535', 65535)
    end

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (TestMethodSetup)
        function makeFolder(testCase)
            folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.Folder = folder.Folder;
            rng(1);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function maskAndSelectionAreKept(testCase, modelType)
            dataset = testCase.datasetWithMaskAndSelection(1);
            model = testCase.randomModel([20 30 8], 40, modelType);

            testCase.load(dataset, model, modelType);

            testCase.verifyEqual(dataset.labels.maxMaterials, modelType);
            testCase.verifyEqual(testCase.layer(dataset, 'labels'), model);
            testCase.verifyTrue(all(testCase.layer(dataset, 'mask') == 1, 'all'));
            testCase.verifyTrue(all(testCase.layer(dataset, 'selection') == 1, 'all'));
        end

        function thinnerModelGoesToShownSlice(testCase, modelType)
            dataset = testCase.datasetWithMaskAndSelection(1);
            dataset.slices{3} = [3 3];
            model = testCase.randomModel([20 30 4], 40, modelType);

            testCase.load(dataset, model, modelType);

            expected = zeros([20 30 8], 'like', model);
            expected(:, :, 3:6) = model;
            testCase.verifyEqual(testCase.layer(dataset, 'labels'), expected);
        end

        function thinnerModelKeepsOtherSlicesOfSameType(testCase, modelType)
            dataset = testCase.datasetWithMaskAndSelection(1);
            whole = testCase.randomModel([20 30 8], 40, modelType);
            testCase.load(dataset, whole, modelType);
            dataset.slices{3} = [3 3];
            part = testCase.randomModel([20 30 4], 40, modelType);

            testCase.load(dataset, part, modelType);

            whole(:, :, 3:6) = part;
            testCase.verifyEqual(testCase.layer(dataset, 'labels'), whole);
        end

        function timeSeries(testCase, modelType)
            dataset = testCase.datasetWithMaskAndSelection(2);
            model = testCase.randomModel([20 30 8 2], 40, modelType);

            testCase.load(dataset, model, modelType);

            testCase.verifyEqual(testCase.layer(dataset, 'labels', 1), model(:, :, :, 1));
            testCase.verifyEqual(testCase.layer(dataset, 'labels', 2), model(:, :, :, 2));
        end

        function shortMemory_opens255As63(testCase)
            dataset = testCase.datasetWithMaskAndSelection(1);
            model = testCase.randomModel([20 30 8], 40, 255);

            testCase.verifyWarning(@() testCase.load(dataset, model, 255, struct('freeMemory', [1 1])), ...
                'MibDataset:loadModel:openedAs63');

            testCase.verifyClass(dataset.labels, 'core.MibLabels63');
            testCase.verifyFalse(dataset.selection.exists, 'no separate selection layer is made');
            testCase.verifyEqual(testCase.layer(dataset, 'labels'), model);
            testCase.verifyTrue(all(testCase.layer(dataset, 'mask') == 1, 'all'));
        end

        function shortMemory_indexAbove63StaysA255Model(testCase)
            % 40 names, but an index that the packed layer cannot hold
            dataset = testCase.datasetWithMaskAndSelection(1);
            model = testCase.randomModel([20 30 8], 40, 255);
            model(end) = 200;

            testCase.verifyWarning(@() testCase.load(dataset, model, 255, struct('freeMemory', [1 Inf])), ...
                'MibDataset:loadModel:openedAs63');

            testCase.verifyEqual(dataset.labels.maxMaterials, 255);
            testCase.verifyEqual(testCase.layer(dataset, 'labels'), model);
            testCase.verifyTrue(all(testCase.layer(dataset, 'selection') == 1, 'all'));
        end

        function indexAboveModelType_opensAsLargerType(testCase)
            dataset = testCase.datasetWithMaskAndSelection(1);
            model = testCase.randomModel([20 30 8], 40, 16383);
            model(5) = 20000;

            testCase.load(dataset, model, 16383);

            testCase.verifyEqual(dataset.labels.maxMaterials, 65535);
            testCase.verifyEqual(testCase.layer(dataset, 'labels'), model);
        end

        function createModelOfSameType_clearsOnlyTheModel(testCase)
            for packedType = [63 16383]
                dataset = testCase.datasetWithMaskAndSelection(2);
                testCase.load(dataset, testCase.randomModel([20 30 8 2], 40, packedType), packedType);

                dataset.createModel(packedType);

                for timePoint = 1:2
                    testCase.verifyFalse(any(testCase.layer(dataset, 'labels', timePoint), 'all'));
                    testCase.verifyTrue(all(testCase.layer(dataset, 'mask', timePoint) == 1, 'all'));
                    testCase.verifyTrue(all(testCase.layer(dataset, 'selection', timePoint) == 1, 'all'));
                end
            end
        end

        function newDataset_hasLayerOfItsModelType(testCase)
            image = zeros([20 30 8 1 2], 'uint8');
            types = {'imageOnly', 'uint8'; 'labels', 'uint8'; 'labels63', 'uint8'; 'labels16383', 'uint16'};
            for typeIndex = 1:size(types, 1)
                dataset = core.MibDataset(image, [], 'Standard', types{typeIndex, 1});
                testCase.verifyClass(dataset.labels.data, types{typeIndex, 2});
                testCase.verifySize(dataset.labels.data, size(image));
            end
        end

        function failedCreateModel_leavesDatasetAsItWas(testCase)
            dataset = testCase.datasetWithMaskAndSelection(1);
            labelsBefore = dataset.labels.data;

            failed = false;
            try
                dataset.createModel(255, [], {'not an array'});
            catch
                failed = true;
            end

            testCase.assertTrue(failed);
            testCase.verifyClass(dataset.labels, 'core.MibLabels63');
            testCase.verifyEqual(dataset.labels.data, labelsBefore);
            testCase.verifyFalse(dataset.selection.exists, 'the selection must not be moved before the model exists');
            testCase.verifyFalse(dataset.modelExist);
        end
    end

    methods (Access = private)
        function dataset = datasetWithMaskAndSelection(~, numTimePoints)
            dataset = core.MibDataset(zeros([20 30 8 1 numTimePoints], 'uint8'));
            for timePoint = 1:numTimePoints
                dataset.setData3D({ones([20 30 8], 'uint8')}, 'mask', timePoint, 3);
                dataset.setData3D({ones([20 30 8], 'uint8')}, 'selection', timePoint, 3);
            end
        end

        function model = randomModel(~, modelSize, maxIndex, modelType)
            className = 'uint8';
            if modelType > 255; className = 'uint16'; end
            model = randi(maxIndex, modelSize, className);
        end

        function load(testCase, dataset, model, modelType, extraOptions)
            filename = [tempname(testCase.Folder) '.model'];
            variables = struct('mibModel', model, 'modelVariable', 'mibModel', 'modelType', modelType, ...
                'BoundingBox', [0 29 0 19 0 7], 'modelMaterialColors', rand(40, 3), ...
                'modelMaterialNames', {compose('mat%d', (1:40)')});
            save(filename, '-struct', 'variables', '-v7.3');

            registry = io.ExtensionRegistryLoad();
            options = struct('batchModeSwitch', true, 'showWaitbar', false, ...
                'loaderInfo', registry.resolveLoader(filename, 'Model', 'Default'));
            if nargin > 4; options.freeMemory = extraOptions.freeMemory; end
            result = dataset.loadModel({filename}, options);
            testCase.assertNotEmpty(result);
        end

        function data = layer(~, dataset, type, timePoint)
            if nargin < 4; timePoint = 1; end
            data = cell2mat(dataset.getData3D(type, timePoint, 3));
        end
    end
end
