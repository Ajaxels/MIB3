classdef ImodModelExportTest < matlab.unittest.TestCase
% IMODMODELEXPORTTEST - io.IMOD.mibExportModelToImodModel and io.savers.ImodContourSaver.
%
% The .mod files are parsed back by ``readMod`` below (a minimal reader of
% the IMOD binary chunks MIB writes), so the tests need neither IMOD nor
% MatTomo (removed from MIB in 2026.12). Byte parity with the former MatTomo
% writer was checked once when the native writer replaced it.

    properties (Access = private)
        TempDir
    end

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (TestMethodSetup)
        function makeTempDir(testCase)
            testCase.TempDir = tempname;
            mkdir(testCase.TempDir);
            testCase.addTeardown(@() rmdir(testCase.TempDir, 's'));
        end
    end

    methods (Test, TestTags = {'Unit'})

        function fileHoldsWhatTheModelStructDescribes(testCase)
            labels = zeros(30, 40, 3, 'uint8');
            labels(5:14, 6:20, 1:2) = 1;
            labels(20:27, 25:36, 2:3) = 2;
            filename = fullfile(testCase.TempDir, 'model.mod');
            model = io.IMOD.mibExportModelToImodModel(labels, ...
                ImodModelExportTest.options(filename, xyScaleFactor=2));

            parsed = ImodModelExportTest.readMod(filename);
            testCase.verifyEqual(parsed.tag, 'IMODV1.2');
            testCase.verifyEqual(parsed.max, [40 30 3]);
            testCase.verifyEqual(parsed.scale, single([1 1 3]));
            testCase.verifyEqual(parsed.pixelSize, single(2));
            testCase.verifyEqual({parsed.objects.name}, {'alpha', 'beta'});
            testCase.verifyEqual(vertcat(parsed.objects.color), single([1 0 0; 0 1 0]));
            for objectIndex = 1:2
                testCase.verifyEqual(parsed.objects(objectIndex).contours, ...
                    cellfun(@single, model.objects(objectIndex).contours, 'UniformOutput', false));
            end
            % material 1 spans sections 1-2 (z = 0, 1), material 2 sections 2-3 (z = 1, 2)
            zOfContours = @(object) unique(cellfun(@(points) points(3, 1), object.contours));
            testCase.verifyEqual(zOfContours(parsed.objects(1)), single([0 1]));
            testCase.verifyEqual(zOfContours(parsed.objects(2)), single([1 2]));
        end

        function contourPointsLieOnTheRegionBoundary(testCase)
            % pixel centres in IMOD coordinates: x = column - 0.5, y = height - row + 0.5
            labels = zeros(20, 30, 1, 'uint8');
            labels(4:9, 11:18) = 1;
            filename = fullfile(testCase.TempDir, 'square.mod');
            io.IMOD.mibExportModelToImodModel(labels, ImodModelExportTest.options(filename, xyScaleFactor=1));
            points = ImodModelExportTest.readMod(filename).objects.contours{1};
            onBoundary = (points(1, :) == 10.5 | points(1, :) == 17.5 | points(2, :) == 11.5 | points(2, :) == 16.5) & ...
                points(1, :) >= 10.5 & points(1, :) <= 17.5 & points(2, :) >= 11.5 & points(2, :) <= 16.5;
            testCase.verifyTrue(all(onBoundary));
            testCase.verifyEqual(numel(unique(points(1:2, :)', 'rows')), 2 * 2 * (6 + 8 - 2));
        end

        function colourAndNameFollowTheMaterialNumber(testCase)
            % regression: with material 2 empty, material 3 got the colour and name of material 2
            labels = zeros(20, 20, 1, 'uint8');
            labels(3:8, 3:8) = 1;
            labels(12:18, 12:18) = 3;
            filename = fullfile(testCase.TempDir, 'gap.mod');
            io.IMOD.mibExportModelToImodModel(labels, ImodModelExportTest.options(filename));
            parsed = ImodModelExportTest.readMod(filename);
            testCase.verifyEqual({parsed.objects.name}, {'alpha', 'gamma'});
            testCase.verifyEqual(vertcat(parsed.objects.color), single([1 0 0; 0 0 1]));
        end

        function componentsBecomeSurfaces(testCase)
            labels = zeros(20, 30, 1, 'uint8');
            labels(3:8, 3:8) = 1;
            labels(12:18, 20:27) = 1;
            filename = fullfile(testCase.TempDir, 'surfaces.mod');
            io.IMOD.mibExportModelToImodModel(labels, ImodModelExportTest.options(filename));
            testCase.verifyEqual(ImodModelExportTest.readMod(filename).objects.surfaces, int32([1 2]));
        end

        function existingLargerFileIsReplaced(testCase)
            % regression: MatTomo opened an existing file with 'r+' and left its tail
            filename = fullfile(testCase.TempDir, 'replaced.mod');
            fileId = fopen(filename, 'w');
            fwrite(fileId, zeros(1, 1e5, 'uint8'));
            fclose(fileId);
            labels = zeros(10, 10, 1, 'uint8');
            labels(3:7, 3:7) = 1;
            io.IMOD.mibExportModelToImodModel(labels, ImodModelExportTest.options(filename));
            fileInfo = dir(filename);
            testCase.verifyLessThan(fileInfo.bytes, 1000);
            testCase.verifyEqual(ImodModelExportTest.readMod(filename).endTag, 'IEOF');
        end

        function saverWritesTheModFile(testCase)
            labels = zeros(16, 16, 2, 'uint8');
            labels(4:12, 4:12, :) = 1;
            saver = io.savers.ImodContourSaver();
            metadata = struct('pixSize', struct('x', 1, 'y', 1, 'z', 1, 'units', 'um'), ...
                'materialNames', {{'cell'}}, 'materialColors', [0.5 0.5 1]);
            fnOut = saver.save(labels, metadata, fullfile(testCase.TempDir, 'saved.mod'), ...
                struct('silent', true, 'showWaitbar', false));
            testCase.verifyEqual(fnOut, fullfile(testCase.TempDir, 'saved.mod'));
            testCase.verifyEqual({ImodModelExportTest.readMod(fnOut).objects.name}, {'cell'});
        end
    end

    methods (Static, Access = private)
        function options = options(filename, overrides)
            % OPTIONS - Export options with three named, coloured materials.
            arguments
                filename
                overrides.xyScaleFactor = 1
            end
            options = struct('modelFilename', filename, 'showWaitbar', false, ...
                'pixSize', struct('x', 2, 'y', 2, 'z', 6), 'zScaleFactor', 1, ...
                'xyScaleFactor', overrides.xyScaleFactor, ...
                'colorList', [1 0 0; 0 1 0; 0 0 1], 'ModelMaterialNames', {{'alpha', 'beta', 'gamma'}});
        end

        function parsed = readMod(filename)
            % READMOD - Minimal reader of the IMOD chunks MIB writes (big endian).
            fileId = fopen(filename, 'r', 'ieee-be');
            cleanup = onCleanup(@() fclose(fileId));
            parsed.tag = char(fread(fileId, [1 8], 'uchar'));
            fread(fileId, 128, 'uchar');                            % model name
            header = fread(fileId, 4, 'int32')';
            parsed.max = header(1:3);
            numObjects = header(4);
            fread(fileId, 1, 'uint32');                             % flags
            fread(fileId, 4, 'int32');                              % draw/mouse mode, black/white level
            floats = fread(fileId, 6, 'float32=>single')';
            parsed.scale = floats(4:6);
            fread(fileId, 5, 'int32');
            parsed.pixelSize = fread(fileId, 1, 'float32=>single');
            fread(fileId, 5, 'int32');
            parsed.objects = struct('name', {}, 'color', {}, 'contours', {}, 'surfaces', {});
            for objectIndex = 1:numObjects
                assert(strcmp(char(fread(fileId, [1 4], 'uchar')), 'OBJT'));
                name = char(fread(fileId, [1 128], 'uchar'));
                objectHeader = fread(fileId, 4, 'int32')';
                color = fread(fileId, [1 3], 'float32=>single');
                fread(fileId, 1, 'int32');
                fread(fileId, 8, 'uchar');
                fread(fileId, 2, 'int32');
                contours = cell(1, objectHeader(1));
                surfaces = zeros(1, objectHeader(1), 'int32');
                for contourIndex = 1:objectHeader(1)
                    assert(strcmp(char(fread(fileId, [1 4], 'uchar')), 'CONT'));
                    contourHeader = fread(fileId, 4, 'int32=>int32')';
                    surfaces(contourIndex) = contourHeader(4);
                    contours{contourIndex} = fread(fileId, [3 double(contourHeader(1))], 'float32=>single');
                end
                assert(strcmp(char(fread(fileId, [1 4], 'uchar')), 'IMAT'));
                fread(fileId, 1, 'int32');
                fread(fileId, 16, 'uchar');
                parsed.objects(objectIndex) = struct('name', deblank(strtok(name, char(0))), ...
                    'color', color, 'contours', {contours}, 'surfaces', surfaces);
            end
            parsed.endTag = char(fread(fileId, [1 4], 'uchar'));
            assert(isempty(fread(fileId, 1, 'uchar')), 'bytes after IEOF');
        end
    end
end
