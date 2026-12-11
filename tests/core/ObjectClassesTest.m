classdef ObjectClassesTest < matlab.unittest.TestCase
% OBJECTCLASSESTEST - Tests for core.ObjectClasses, the object classes of an instance model.
%
% The class table names objects of a 65535+ model by index ranges: a single
% object is a range of one, ranges nest but never cross, the narrowest range
% decides, and class id 0 takes an index out of an enclosing named range.
% The integration tests check that the table travels with the model: .model
% file, type conversion, and a reset on a new model.
%
% See also: core.ObjectClasses, core.MibLabels, core.MibDataset.loadModel

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Static, Access = private)
        function objectClasses = rangeWithOverride()
            objectClasses = core.ObjectClasses();
            objectClasses = objectClasses.assign(1000, 2000, 'Cell type A');
            objectClasses = objectClasses.assign(1235, 1235, 'Cell type B');
        end

        function mibModel = buildInstanceModel()
            mibModel = mibtest.helpers.buildSyntheticModel( ...
                'modelType', 'labels65535', 'dims', [16 24 4]);
            volume = zeros(16, 24, 4, 'uint16');
            volume(2:4, 2:4, :) = 1000;
            volume(8:10, 2:4, :) = 1235;
            mibModel.setData3D(volume, 'labels', 1, 3, [], struct('id', 1, 'blockModeSwitch', 0));
            mibModel.I{1}.labels.countMaterials();
            mibModel.I{1}.labels.objects3D = true;
            mibModel.I{1}.labels.objectClasses = ObjectClassesTest.rangeWithOverride();
        end
    end

    methods (Test, TestTags = {'Unit'})

        function anEmptyTableNamesNothing(testCase)
            objectClasses = core.ObjectClasses();
            testCase.verifyFalse(objectClasses.hasClasses());
            testCase.verifyEqual(objectClasses.classNameOf([1 5]), {'', ''});
            testCase.verifyEqual(objectClasses.displayName(5), '5');
            testCase.verifyEqual(objectClasses.displayName('5'), '5');
        end

        function theNarrowestRangeDecides(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            testCase.verifyEqual(objectClasses.classNameOf([999 1000 1235 2000 2001]), ...
                {'', 'Cell type A', 'Cell type B', 'Cell type A', ''});
            testCase.verifyEqual(objectClasses.displayName('1235'), '1235 (Cell type B)');
            testCase.verifyEqual(objectClasses.displayName(1500), '1500 (Cell type A)');
        end

        function renamingTheRangeKeepsTheOverrideInside(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.assign(1000, 2000, 'Cell type C');
            testCase.verifyEqual(objectClasses.classNameOf([1000 1235]), {'Cell type C', 'Cell type B'});
            testCase.verifyEqual(objectClasses.names, {'Cell type B'; 'Cell type C'}, ...
                'the unused name A is dropped');
        end

        function anEmptyClassTakesAnIndexOutOfARange(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.assign(1500, 1500, '');
            testCase.verifyEqual(objectClasses.classNameOf([1499 1500 1501]), {'Cell type A', '', 'Cell type A'});
            testCase.verifyTrue(ismember([1500 1500 0], objectClasses.ranges, 'rows'));
        end

        function anEmptyClassRemovesAnOuterRange(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.assign(1000, 2000, '');
            testCase.verifyEqual(objectClasses.ranges, [1235 1235 1], 'the override inside stays');
            testCase.verifyEqual(objectClasses.names, {'Cell type B'});
        end

        function anOverrideEqualToItsRangeIsDropped(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.assign(1235, 1235, 'Cell type A');
            testCase.verifyEqual(objectClasses.ranges, [1000 2000 1]);
        end

        function crossingRangesAreRefused(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            testCase.verifyError(@() objectClasses.assign(1500, 2500, 'X'), 'core:ObjectClasses:crossingRange');
            testCase.verifyError(@() objectClasses.assign(5, 3, 'X'), 'core:ObjectClasses:wrongRange');
            testCase.verifyError(@() objectClasses.assign(0, 3, 'X'), 'core:ObjectClasses:wrongRange');
            testCase.verifyError(@() objectClasses.assign(1.5, 3, 'X'), 'core:ObjectClasses:wrongRange');
            outer = objectClasses.assign(1, 5000, 'Tissue');
            testCase.verifyEqual(outer.classNameOf([1 1000 1235]), {'Tissue', 'Cell type A', 'Cell type B'}, ...
                'a range around existing ones nests');
        end

        function renameClassRenamesMergesAndRemoves(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.assign(3000, 3100, 'Cell type A');

            renamed = objectClasses.renameClass('Cell type A', 'Neuron');
            testCase.verifyEqual(renamed.classNameOf([1000 3000 1235]), {'Neuron', 'Neuron', 'Cell type B'});

            merged = objectClasses.renameClass('Cell type B', 'Cell type A');
            testCase.verifyEqual(merged.ranges, [1000 2000 1; 3000 3100 1], 'the override became redundant');

            removed = objectClasses.renameClass('Cell type A', '');
            testCase.verifyEqual(removed.ranges, [1235 1235 1]);
            testCase.verifyEqual(removed.names, {'Cell type B'});
        end

        function enclosingRangesAreNarrowestFirst(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.assign(1, 5000, 'Tissue');
            rows = objectClasses.enclosingRanges(1235);
            testCase.verifyEqual(rows(:, 1:2), [1235 1235; 1000 2000; 1 5000]);
        end

        function removeRangeGivesTheIndicesBackToTheEnclosingRange(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            objectClasses = objectClasses.removeRange(1235, 1235);
            testCase.verifyEqual(objectClasses.classNameOf(1235), {'Cell type A'});
            testCase.verifyEqual(objectClasses.removeRange(7, 9).ranges, objectClasses.ranges, ...
                'a range without a row changes nothing');

            objectClasses = ObjectClassesTest.rangeWithOverride().removeRange(1000, 2000);
            testCase.verifyEqual(objectClasses.ranges, [1235 1235 1], 'the nested row stays');
        end

        function replaceRangeKeepsTheExclusionsInside(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride().assign(1500, 1500, '');
            objectClasses = objectClasses.replaceRange(1000, 2000, 1000, 2500, 'Cell type A');
            testCase.verifyEqual(objectClasses.classNameOf([1500 2400]), {'', 'Cell type A'});
            testCase.verifyError(@() objectClasses.replaceRange(1235, 1235, 900, 1100, 'X'), ...
                'core:ObjectClasses:crossingRange');
        end

        function remapFollowsASqueeze(testCase)
            % objects 5, 1000, 1235, 1500 and 30000 become 1..5
            objectClasses = ObjectClassesTest.rangeWithOverride();
            remapped = objectClasses.remap([5 1000 1235 1500 30000]);
            testCase.verifyEqual(remapped.classNameOf(1:5), ...
                {'', 'Cell type A', 'Cell type B', 'Cell type A', ''});
            testCase.verifyEqual(remapped.classNameOf(1500), {'Cell type A'}, ...
                'the range holds no object now and stays as a plan');
            testCase.verifyEqual(remapped.classNameOf(1235), {'Cell type A'}, ...
                'the class of the single object moved with it');
        end

        function remapDropsRangesThatNowHoldOtherObjects(testCase)
            objectClasses = core.ObjectClasses().assign(2, 3, 'Small');
            objectClasses = objectClasses.assign(40, 40, 'Big');
            remapped = objectClasses.remap([10 40]);   % 10 -> 1, 40 -> 2
            testCase.verifyEqual(remapped.classNameOf(1:3), {'', 'Big', ''}, ...
                'object 2 is the former 40; range 2-3 no longer describes it');
        end

        function remapAfterAPartialRenumbering(testCase)
            % a cancelled compact: 3 -> 1 and 7 -> 2 moved, 9 stayed
            objectClasses = core.ObjectClasses().assign(3, 3, 'A');
            objectClasses = objectClasses.assign(7, 7, 'B');
            objectClasses = objectClasses.assign(9, 9, 'A');
            remapped = objectClasses.remap([3 7 9], [1 2 9]);
            testCase.verifyEqual(remapped.classNameOf([1 2 3 7 9]), {'A', 'B', '', '', 'A'});
        end

        function squeezeCarriesTheClasses(testCase)
            labels = core.MibLabels(zeros(4, 4, 1, 1, 1, 'uint16'));
            labels.maxMaterials = 65535;
            labels.data(1, 1) = 1000;  labels.data(2, 2) = 1235;  labels.data(3, 3) = 30000;
            labels.objectClasses = ObjectClassesTest.rangeWithOverride();
            labels.squeezeMaterialLabels();
            testCase.verifyEqual(double(labels.data([1 6 11])), [1 2 3]);
            testCase.verifyEqual(labels.objectClasses.classNameOf(1:3), {'Cell type A', 'Cell type B', ''});
        end

        function squeezeOfSeveralTimePointsRemovesTheClasses(testCase)
            labels = core.MibLabels(zeros(4, 4, 1, 1, 2, 'uint16'));
            labels.maxMaterials = 65535;
            labels.data(1, 1, 1, 1, 1) = 1000;  labels.data(2, 2, 1, 1, 2) = 1235;
            labels.objectClasses = ObjectClassesTest.rangeWithOverride();
            testCase.verifyWarning(@() labels.squeezeMaterialLabels(), ...
                'MibLabels:squeezeMaterialLabels:objectClassesRemoved');
            testCase.verifyFalse(labels.objectClasses.hasClasses());
        end

        function theStructSurvivesAJsonRoundTrip(testCase)
            % one range and one name: the shapes jsondecode flattens
            single = core.ObjectClasses().assign(7, 7, 'Nucleus');
            decoded = jsondecode(jsonencode(single.toStruct()));
            restored = core.ObjectClasses(decoded);
            testCase.verifyEqual(restored.ranges, single.ranges);
            testCase.verifyEqual(restored.names, single.names);

            several = ObjectClassesTest.rangeWithOverride();
            restored = core.ObjectClasses(jsondecode(jsonencode(several.toStruct())));
            testCase.verifyEqual(restored.ranges, several.ranges);
            testCase.verifyEqual(restored.names, several.names);

            empty = core.ObjectClasses(jsondecode(jsonencode(core.ObjectClasses().toStruct())));
            testCase.verifyFalse(empty.hasClasses());
        end

        function eachClassHasItsOwnColor(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride();
            testCase.verifySize(objectClasses.colors, [2 3]);
            testCase.verifyNotEqual(objectClasses.colors(1, :), objectClasses.colors(2, :));

            recolored = objectClasses.setColor('Cell type B', [1 0 0]);
            testCase.verifyEqual(recolored.colors(2, :), [1 0 0]);
            restored = core.ObjectClasses(jsondecode(jsonencode(recolored.toStruct())));
            testCase.verifyEqual(restored.colors, recolored.colors, 'AbsTol', 1e-12);

            % a merged class takes the colour of the class it joins
            merged = recolored.renameClass('Cell type B', 'Cell type A');
            testCase.verifyEqual(merged.colors, recolored.colors(1, :));
        end

        function aTableSavedWithoutColorsGetsDefaults(testCase)
            stored = rmfield(ObjectClassesTest.rangeWithOverride().toStruct(), 'colors');
            objectClasses = core.ObjectClasses(stored);
            testCase.verifySize(objectClasses.colors, [2 3]);
            testCase.verifyEqual(objectClasses.colors(1, :), core.ObjectClasses.defaultColor(1), 'AbsTol', 1e-12);
        end

        function assignIndicesWritesRunsAndOverridesWhatLiesInside(testCase)
            objectClasses = core.ObjectClasses().assign(10, 10, 'Old');
            objectClasses = objectClasses.assignIndices([12 9 10 11 40 0 12], 'Neuron');
            testCase.verifyEqual(objectClasses.ranges, [9 12 1; 40 40 1]);
            testCase.verifyEqual(objectClasses.classNameOf([9 10 11 12 13 40]), ...
                {'Neuron', 'Neuron', 'Neuron', 'Neuron', '', 'Neuron'});
        end

        function assignIndicesSplitsARunThatWouldCrossARange(testCase)
            objectClasses = core.ObjectClasses().assign(100, 200, 'Glia');
            objectClasses = objectClasses.assignIndices(98:101, 'Neuron');
            testCase.verifyEqual(objectClasses.classNameOf(97:102), {'', 'Neuron', 'Neuron', 'Neuron', 'Neuron', 'Glia'});
        end

        function paintColorTableColorsOnlyClassifiedIndices(testCase)
            objectClasses = ObjectClassesTest.rangeWithOverride().assign(1500, 1500, '');
            colorTable = zeros(65535, 3);
            painted = objectClasses.paintColorTable(colorTable, 3000);
            testCase.verifyEqual(painted(1000, :), objectClasses.colors(1, :));
            testCase.verifyEqual(painted(1235, :), objectClasses.colors(2, :));
            testCase.verifyEqual(painted([999 1500 2001], :), zeros(3, 3));

            % a uint32 index shares the colour row mod 65535
            wide = core.ObjectClasses().assign(65535 + 7, 65535 + 7, 'Far');
            painted = wide.paintColorTable(zeros(100, 3), 70000);
            testCase.verifySize(painted, [65535 3]);
            testCase.verifyEqual(painted(7, :), wide.colors(1, :));
        end

        function paintColorTableCanVaryTheShadePerObject(testCase)
            objectClasses = core.ObjectClasses().assign(10, 12, 'Neuron');
            painted = objectClasses.paintColorTable(zeros(65535, 3), 100, true);
            testCase.verifyEqual(painted(10:12, :), ...
                utils.varyObjectColors(repmat(objectClasses.colors(1, :), 3, 1), (10:12)'), 'AbsTol', 1e-12);
            testCase.verifyNotEqual(painted(10, :), painted(11, :));
            testCase.verifyEqual(painted(13, :), [0 0 0], 'an index without a class keeps its colour');
        end

        function thePaintStyleIsRememberedAndSaved(testCase)
            objectClasses = core.ObjectClasses().assign(10, 12, 'A');
            objectClasses.varyColors = true;
            restored = core.ObjectClasses(jsondecode(jsonencode(objectClasses.toStruct())));
            testCase.verifyTrue(restored.varyColors);
            % [] = the stored style
            painted = restored.paintColorTable(zeros(65535, 3), 100, []);
            testCase.verifyNotEqual(painted(10, :), painted(11, :));
            testCase.verifyFalse(core.ObjectClasses(rmfield(objectClasses.toStruct(), 'varyColors')).varyColors, ...
                'a table saved before the style existed paints with the class colour');
        end

        function repaintChangesFollowsAWiderRange(testCase)
            before = core.ObjectClasses().assign(1, 100, 'A').assign(500, 500, 'B');
            colorTable = zeros(65535, 3);
            colorTable(1:100, :) = repmat(before.colors(1, :), 100, 1);
            after = before.replaceRange(1, 100, 1, 813, 'A');   % Last 100 -> 813, as the editor does
            classColor = after.colors(strcmp(after.names, 'A'), :);
            testCase.verifyEqual(classColor, before.colors(1, :), 'the class keeps its colour');
            repainted = after.repaintChanges(colorTable, before, 1000);
            addedIndices = setdiff(101:813, 500);    % 500 is object B inside the range
            testCase.verifyEqual(repainted(addedIndices, :), repmat(classColor, numel(addedIndices), 1), ...
                'the added indices get the class colour');
            testCase.verifyEqual(repainted(500, :), [0 0 0], 'the override of B keeps its colour');
            testCase.verifyEqual(repainted(814, :), [0 0 0], 'indices outside the range are untouched');
        end

        function repaintChangesGivesALostClassANewColor(testCase)
            before = core.ObjectClasses().assign(1, 10, 'A');
            colorTable = repmat(before.colors(1, :), 65535, 1);
            after = before.replaceRange(1, 10, 1, 5, 'A');   % Last 10 -> 5: 6-10 lose the class
            repainted = after.repaintChanges(colorTable, before, 100);
            testCase.verifyEqual(repainted(1:5, :), colorTable(1:5, :), 'unchanged indices keep their colours');
            testCase.verifyFalse(any(all(abs(repainted(6:10, :) - before.colors(1, :)) < 1e-12, 2)), ...
                'an index that lost its class does not keep the class colour');
        end

        function repaintChangesFollowsTheStyleSwitch(testCase)
            % the "Vary colors per object" checkbox of the editor: same classes,
            % only varyColors differs - every classified object is recoloured
            before = core.ObjectClasses().assign(10, 12, 'A').assign(11, 11, '');
            colorTable = zeros(65535, 3);
            colorTable(13, :) = [0.1 0.2 0.3];
            colorTable = before.paintColorTable(colorTable, 100);
            after = before;
            after.varyColors = true;
            varied = after.repaintChanges(colorTable, before, 100);
            testCase.verifyEqual(varied([10 12], :), ...
                utils.varyObjectColors(repmat(before.colors(1, :), 2, 1), [10; 12]), 'AbsTol', 1e-12);
            testCase.verifyNotEqual(varied(10, :), varied(12, :));
            testCase.verifyEqual(varied(11, :), colorTable(11, :), 'the excluded index keeps its colour');
            testCase.verifyEqual(varied(13, :), [0.1 0.2 0.3], 'an index without a class keeps its colour');

            % and back: all objects of the class take the class colour again
            back = before.repaintChanges(varied, after, 100);
            testCase.verifyEqual(back([10 12], :), repmat(before.colors(1, :), 2, 1));
        end

        function aColorSchemeColorsTheClasses(testCase)
            % a palette from the colour-wheel menu goes to the classes (class k
            % = colour k), not cycled over the object indices; one undo step
            mibModel = ObjectClassesTest.buildInstanceModel();
            labels = mibModel.I{1}.labels;
            labels.materialColors(2500, :) = [0.1 0.2 0.3];    % an object without a class
            colorsBefore = labels.materialColors;
            classesBefore = labels.objectClasses;

            mibModel.setDefaultColorPalette('Default, 6 colors');
            palette = utils.defaults.generateDefaultPalette('Default, 6 colors', 6);
            classIds = [find(strcmp(labels.objectClasses.names, 'Cell type A')), ...
                find(strcmp(labels.objectClasses.names, 'Cell type B'))];
            testCase.verifyEqual(labels.objectClasses.colors(classIds, :), palette(classIds, :), 'AbsTol', 1e-12);
            testCase.verifyEqual(labels.materialColors(1000, :), palette(classIds(1), :), 'AbsTol', 1e-12);
            testCase.verifyEqual(labels.materialColors(1235, :), palette(classIds(2), :), 'AbsTol', 1e-12);
            testCase.verifyEqual(labels.materialColors(2500, :), [0.1 0.2 0.3], 'an object without a class keeps its colour');

            mibModel.undo();
            testCase.verifyEqual(labels.objectClasses.toStruct(), classesBefore.toStruct());
            testCase.verifyEqual(labels.materialColors, colorsBefore);
        end

        function aColorSchemeColorsTheIndicesWithoutClasses(testCase)
            mibModel = ObjectClassesTest.buildInstanceModel();
            mibModel.I{1}.labels.objectClasses = core.ObjectClasses();
            mibModel.setDefaultColorPalette('Default, 6 colors');
            palette = utils.defaults.generateDefaultPalette('Default, 6 colors', 6);
            testCase.verifyEqual(mibModel.I{1}.labels.materialColors(1:6, :), palette, 'AbsTol', 1e-12);
        end

        function subsetKeepsOnlyTheChosenClasses(testCase)
            % To materials of the selected classes: kept classes renumbered in
            % table order, a dropped class nested in a kept range stays out of it
            objectClasses = core.ObjectClasses().assign(1, 100, 'A').assign(50, 50, 'B').assign(200, 210, 'C');
            kept = objectClasses.subset({'C', 'A', 'Unknown'});
            testCase.verifyEqual(kept.names, {'A'; 'C'});
            testCase.verifyEqual(kept.classIdOf([10 50 205 300]), [1 0 2 0]);
            testCase.verifyEqual(kept.colors, objectClasses.colors([1 3], :));

            onlyNested = objectClasses.subset({'B'});
            testCase.verifyEqual(onlyNested.classIdOf([10 50 205]), [0 1 0]);
            testCase.verifySize(onlyNested.ranges, [1 3], 'the rows of the dropped classes are gone');
        end

        function aDamagedStructGivesAnEmptyTable(testCase)
            damaged = struct('names', {{'A'}}, 'ranges', [10 5 1]);
            objectClasses = testCase.verifyWarning(@() core.ObjectClasses(damaged), 'core:ObjectClasses:invalid');
            testCase.verifyFalse(objectClasses.hasClasses());
        end
    end

    methods (Test, TestTags = {'Integration'})

        function theTableTravelsWithTheModelFile(testCase)
            tmpDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outFile = fullfile(tmpDir.Folder, 'Labels_classes.model');

            mibModel = ObjectClassesTest.buildInstanceModel();
            mibModel.saveImage('labels', outFile, struct('showWaitbar', false));
            stored = load(outFile, '-mat', 'modelObjectClasses');
            testCase.verifyEqual(stored.modelObjectClasses.ranges, [1000 2000 1; 1235 1235 2]);

            freshModel = mibtest.helpers.buildSyntheticModel('modelType', 'labels65535', 'dims', [16 24 4]);
            freshModel.loadModel([], struct('Filenames', {{outFile}}, 'showWaitbar', false, 'id', 1));
            testCase.verifyEqual(freshModel.I{1}.labels.objectClasses.classNameOf([1000 1235]), ...
                {'Cell type A', 'Cell type B'});
        end

        function aTypeChangeKeepsTheTableBetweenInstanceTypes(testCase)
            mibModel = ObjectClassesTest.buildInstanceModel();
            mibModel.I{1}.convertModel(4294967295, []);
            testCase.verifyEqual(mibModel.I{1}.labels.objectClasses.classNameOf(1235), {'Cell type B'});

            mibModel.I{1}.convertModel(255, []);
            testCase.verifyFalse(mibModel.I{1}.labels.objectClasses.hasClasses(), ...
                'a 255 model has named materials, not object classes');
        end

        function aNewModelStartsWithoutClasses(testCase)
            mibModel = ObjectClassesTest.buildInstanceModel();
            mibModel.I{1}.createModel(65535);
            testCase.verifyFalse(mibModel.I{1}.labels.objectClasses.hasClasses());
        end
    end
end
