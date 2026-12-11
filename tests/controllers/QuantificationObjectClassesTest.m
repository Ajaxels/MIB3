classdef QuantificationObjectClassesTest < matlab.unittest.TestCase
% QUANTIFICATIONOBJECTCLASSESTEST - Quantification of the objects of one object class ("Class: <name>" in Material).
%
% An instance model (65535) with objects 10, 20 and 30, classes A = {10, 30}
% and B = {20}, is measured through the batch path of
% ``controllers.Quantification(mibModel, [], BatchOpt)`` with MaterialIndex
% ``'Class: A'``: only the objects of the class are measured, with their model
% index as ObjectId, as a run of the whole model gives.
%
% See also: controllers.Quantification, core.ObjectClasses

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})

        function shape3DMeasuresTheObjectsOfTheClassOnly(testCase)
            mibModel = QuantificationObjectClassesTest.buildModel();
            tool = controllers.Quantification(mibModel, [], ...
                QuantificationObjectClassesTest.batchOpt('Class: A', 'Shape3D', 'Volume'));
            [objectIds, order] = sort(double([tool.STATS.ObjectId]));
            volumes = [tool.STATS.Volume];
            testCase.verifyEqual(objectIds, [10 30]);
            testCase.verifyEqual(volumes(order), [3*3*4, 2*5*4]);
            testCase.verifyEqual(tool.runId, [1 -2], 'a class run is stored as a run of the whole model');
        end

        function shape2DMeasuresTheObjectsOfTheClassOnly(testCase)
            mibModel = QuantificationObjectClassesTest.buildModel();
            tool = controllers.Quantification(mibModel, [], ...
                QuantificationObjectClassesTest.batchOpt('Class: B', 'Shape2D', 'Area'));
            testCase.verifyEqual(unique(double([tool.STATS.ObjectId])), 20);
            testCase.verifyNumElements(tool.STATS, 4, 'one object per slice');
            testCase.verifyEqual(unique([tool.STATS.Area]), 3*3);
        end

        function aNestedObjectOfAnotherClassIsLeftOut(testCase)
            % 30 is taken out of the range of A by a range of its own
            mibModel = QuantificationObjectClassesTest.buildModel();
            labels = mibModel.I{1}.labels;
            labels.objectClasses = core.ObjectClasses().assign(1, 100, 'A').assign(30, 30, 'C');
            tool = controllers.Quantification(mibModel, [], ...
                QuantificationObjectClassesTest.batchOpt('Class: A', 'Shape3D', 'Volume'));
            testCase.verifyEqual(sort(double([tool.STATS.ObjectId])), [10 20]);
        end
    end

    methods (Static)
        function mibModel = buildModel()
            mibModel = mibtest.helpers.buildSyntheticModel('modelType', 'labels65535', 'dims', [16 24 4]);
            volume = zeros(16, 24, 4, 'uint16');
            volume(2:4, 2:4, :) = 10;
            volume(8:10, 2:4, :) = 20;
            volume(12:13, 10:14, :) = 30;
            mibModel.setData3D(volume, 'labels', 1, 3, [], struct('id', 1, 'blockModeSwitch', 0));
            labels = mibModel.I{1}.labels;
            labels.countMaterials();
            labels.objects3D = true;
            labels.objectClasses = core.ObjectClasses().assign(10, 10, 'A').assign(20, 20, 'B').assign(30, 30, 'A');
            mibModel.preferences.System.DeveloperMode = false;
        end

        function BatchOpt = batchOpt(materialIndex, shape, property)
            BatchOpt = struct('MaterialIndex', materialIndex, 'DatasetType', {{'3D, Stack'}}, ...
                'ObjectShape', {{shape}}, 'DetectionType', {{'Object'}}, 'Property', {{property}}, ...
                'Units', {{'pixels'}}, 'ExportResultsTo', {{'Do not export'}}, ...
                'CropObjectsTo', {{'Do not crop'}}, 'showWaitbar', false);
        end
    end
end
