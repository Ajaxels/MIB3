classdef ImodContourLoaderTest < matlab.unittest.TestCase
% IMODCONTOURLOADERTEST - io.loaders.ImodContourLoader: reading and drawing IMOD models.
%
% The .mod files are written by ``writeMod`` below from the published format,
% independently of the exporter of MIB (io.IMOD.mibExportModelToImodModel).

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
            testCase.TempDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
        end
    end

    methods (Test, TestTags = {'Unit'})

        function sameSizeImageIsPlacedByPixelsWithYFromTheBottom(testCase)
            % x 2..6, y 1..4 on section 1 of a 20 x 10 x 3 volume
            filename = testCase.writeMod([20 10 3], testCase.object('cell', {testCase.box(2, 6, 1, 4, 1)}));
            labels = testCase.load(filename, testCase.image([20 10 3], [1 1 1], [0 0 0]));
            expected = zeros(10, 20, 3, 'uint8');
            expected(7:9, 3:6, 2) = 1;      % rows 10-4+1 .. 10-1
            testCase.verifyEqual(labels, expected);
        end

        function metadataFollowsTheObjects(testCase)
            objects = [testCase.object('alpha', {testCase.box(2, 6, 1, 4, 0)}), testCase.object('', {}), ...
                testCase.object('gamma', {testCase.box(8, 12, 1, 4, 0)})];
            objects(3).color = [0 0.5 1];
            objects(2).meshVertices = 6;
            filename = testCase.writeMod([20 10 3], objects);
            loader = io.loaders.ImodContourLoader(struct('targetDataset', struct('image', testCase.image([20 10 3], [1 1 1], [0 0 0]))));
            [imginfo, files] = testCase.verifyWarning(@() loader.loadMetadata({filename}), 'io:ImodContourLoader:onlyMesh');
            testCase.verifyEqual(imginfo{"modelMaterialNames"}, {'alpha'; 'object2'; 'gamma'});
            testCase.verifyEqual(imginfo{"modelMaterialColors"}(3, :), [0 0.5 1]);
            testCase.verifyEqual(imginfo{"modelType"}, 63);
            testCase.verifyEqual(unique(loader.loadImages(files, imginfo)), uint8([0; 1; 3]));
        end

        function nestedContoursAreHolesAndOverlapsAreMerged(testCase)
            contours = {testCase.box(1, 11, 1, 11, 0), testCase.box(3, 9, 3, 9, 0), testCase.box(5, 7, 5, 7, 0), ...
                testCase.box(13, 17, 1, 5, 0), testCase.box(15, 19, 1, 5, 0), ...
                testCase.box(13, 17, 8, 12, 1), testCase.box(13, 17, 8, 12, 1)};    % the last one is drawn twice
            labels = testCase.load(testCase.writeMod([20 14 2], testCase.object('a', contours)), ...
                testCase.image([20 14 2], [1 1 1], [0 0 0]));
            testCase.verifyEqual(nnz(labels(:, :, 1)), (100 - 36 + 4) + 6 * 4);
            testCase.verifyEqual(nnz(labels(:, :, 2)), 16);
        end

        function smallObjectStaysVisibleInsideALargeOne(testCase)
            objects = [testCase.object('nucleus', {testCase.box(5, 8, 5, 8, 0)}), ...
                testCase.object('cell', {testCase.box(1, 15, 1, 12, 0)})];
            labels = testCase.load(testCase.writeMod([20 14 1], objects), testCase.image([20 14 1], [1 1 1], [0 0 0]));
            testCase.verifyEqual(nnz(labels == 1), 9);
            testCase.verifyEqual(nnz(labels == 2), 14 * 11 - 9);
        end

        function openContoursAreLinesUnlessTheirEndsMeet(testCase)
            almostClosed = [2 2 0; 12 2 0; 12 12 0; 2 12 0; 2 3 0];
            path = [2 14.5 0; 12 14.5 0];
            asClosed = testCase.object('closed', {almostClosed, path});
            asClosed.contourFlags = [8 8];
            labels = testCase.load(testCase.writeMod([20 20 1], asClosed), testCase.image([20 20 1], [1 1 1], [0 0 0]));
            testCase.verifyEqual(nnz(labels(1:7, :)), 11);                  % the path, 1 pixel wide
            testCase.verifyEqual(labels(20 - 7, 8), uint8(1));              % middle of the outline is filled

            asOpen = asClosed;
            asOpen.flags = 8;
            labels = testCase.load(testCase.writeMod([20 20 1], asOpen), testCase.image([20 20 1], [1 1 1], [0 0 0]));
            testCase.verifyEqual(labels(20 - 7, 8), uint8(0));
        end

        function scatteredPointsBecomeAnnotationsAndSpheres(testCase)
            points = testCase.object('vesicle', {[10.5 10.5 10; 4.5 3.5 2]});
            points.flags = 512;
            points.sizes = {[4 0]};
            filename = testCase.writeMod([21 21 21], points, 'MinxScale', [10 10 20]);
            loader = io.loaders.ImodContourLoader(struct('targetDataset', struct('image', testCase.image([21 21 21], [1 1 2], [0 0 0]))));
            [imginfo, files] = loader.loadMetadata({filename});
            testCase.verifyEqual(imginfo{"labelText"}, {'vesicle'; 'vesicle'});
            testCase.verifyEqual(imginfo{"labelPosition"}, [11 11 11 1; 3 5 18 1], 'AbsTol', 1e-6);
            labels = loader.loadImages(files, imginfo);
            % radius 4 in x and y, 2 slices of double thickness in z
            testCase.verifyEqual(find(labels(11, :, 11)), 7:15);
            testCase.verifyEqual(find(squeeze(labels(11, 11, :)))', 9:13);
            testCase.verifyEqual(labels(18, 5, 3), uint8(0));
        end

        function cropOfAnMrcIsPlacedByItsOrigin(testCase)
            % crop x 5.., y 3.. (from the bottom), z 1.. of a 40 x 30 x 5 volume, as IMOD writes it
            filename = testCase.writeMod([40 30 5], testCase.object('a', {testCase.box(8, 12, 5, 9, 2)}), ...
                'MinxScale', [99 99 200]);
            mrcFilename = fullfile(testCase.TempDir, 'crop.mrc');
            io.MrcFile.write(mrcFilename, zeros(10, 20, 3, 'uint8'), PixelSizeA=[99 99 200], OriginA=[5*99 3*99 200]);
            testCase.eraseMibLabel(mrcFilename);
            target = testCase.image([20 10 3], [9.9 9.9 20], [5*9.9 3*9.9 20], mrcFilename);
            expected = zeros(10, 20, 3, 'uint8');
            expected(5:8, 4:7, 2) = 1;      % y 2..6 of the crop: rows 10-6+1 .. 10-2
            testCase.verifyEqual(testCase.load(filename, target), expected);

            % two rows removed from the top in MIB: the Y start moves by two rows
            croppedInMib = testCase.image([20 8 3], [9.9 9.9 20], [5*9.9 5*9.9 20], mrcFilename);
            testCase.verifyEqual(testCase.load(filename, croppedInMib), expected(3:end, :, :));
        end

        function binnedAndFinerImagesAreFilled(testCase)
            contours = arrayfun(@(z) testCase.box(8, 16, 4, 12, z), 2:5, 'UniformOutput', false);
            filename = testCase.writeMod([40 20 8], testCase.object('a', contours), 'MinxScale', [100 100 100]);
            binned = testCase.load(filename, testCase.image([20 10 4], [20 20 20], [0 0 0]));
            expected = zeros(10, 20, 4, 'uint8');
            expected(5:8, 5:8, 2:3) = 1;
            testCase.verifyEqual(binned, expected);

            finer = testCase.load(filename, testCase.image([40 20 16], [10 10 5], [0 0 0]));
            testCase.verifyEqual(find(squeeze(any(finer, [1 2])))', 5:12);
        end

        function gapsAreInterpolatedPerStructure(testCase)
            % a: traced on z 0 and 4, moving and growing; b: a neighbour on every section;
            % c: a single later contour far from a; d: hole of a
            a = {testCase.box(2, 10, 2, 10, 0), flipud(circshift(testCase.box(4, 16, 2, 14, 4), 1))};
            d = {testCase.box(4, 8, 4, 6, 0), testCase.box(6, 10, 4, 6, 4)};
            b = arrayfun(@(z) testCase.box(22, 26, 2, 6, z), 0:4, 'UniformOutput', false);
            c = {testCase.box(30, 34, 12, 16, 4)};
            filename = testCase.writeMod([40 20 5], testCase.object('a', [a, b, c, d]));
            target = testCase.image([40 20 5], [1 1 1], [0 0 0]);

            labels = testCase.load(filename, target);
            testCase.verifyEqual(squeeze(sum(labels(:, 1:20, :), [1 2]))', [56 0 0 0 136]);    % default: gaps stay

            labels = testCase.load(filename, target, 'maxGap', 2);      % 3 sections are missing
            testCase.verifyEqual(squeeze(sum(labels(:, 1:20, :), [1 2]))', [56 0 0 0 136]);

            labels = testCase.load(filename, target, 'maxGap', 3);
            expected = false(20, 20);
            expected(20 - 12 + 1:20 - 2, 4:13) = true;      % halfway: x 3..13, y 2..12
            expected(20 - 6 + 1:20 - 4, 6:9) = false;       % hole x 5..9, y 4..6
            testCase.verifyEqual(labels(:, 1:20, 3) == 1, expected);
            testCase.verifyEqual(squeeze(sum(labels(:, 21:28, :), [1 2]))', repmat(16, [1 5]));
            testCase.verifyEqual(squeeze(sum(labels(:, 29:40, :), [1 2]))', [0 0 0 0 16]);

            % an image that holds only the missing sections
            cropped = testCase.load(testCase.writeMod([40 20 5], testCase.object('a', [a, b, c, d]), 'MinxScale', [10 10 10]), ...
                testCase.image([40 20 3], [1 1 1], [0 0 1]), 'maxGap', 3);
            testCase.verifyEqual(cropped, labels(:, :, 2:4));
        end

        function flippedModelIsDrawnInXz(testCase)
            % 3dmod showed a 20 x 10 x 8 volume with Y and Z swapped: x, z, y
            points = testCase.box(2, 6, 1, 4, 3);       % x 2..6, volume z 1..4, volume y pixel 3
            filename = testCase.writeMod([20 8 10], testCase.object('a', {points}), 'ModelFlags', 2^16);
            labels = testCase.load(filename, testCase.image([20 10 8], [1 1 1], [0 0 0]));
            expected = zeros(10, 20, 8, 'uint8');
            expected(10 - 3, 3:6, 2:4) = 1;
            testCase.verifyEqual(labels, expected);
        end

        function imageWithoutVoxelSizeIsPlacedPixelOnPixel(testCase)
            filename = testCase.writeMod([40 20 5], testCase.object('a', {testCase.box(2, 6, 12, 15, 1)}), 'MinxScale', [99 99 200]);
            target = testCase.image([20 20 5], [1000 1000 1000], [0 0 0]);
            labels = testCase.load(filename, target);
            expected = zeros(20, 20, 5, 'uint8');
            expected(6:8, 3:6, 2) = 1;
            testCase.verifyEqual(labels, expected);
        end

        function exportedModelComesBackInPlace(testCase)
            % regression: until 2026.12.17 the exporter counted y from the top
            labels = zeros(60, 80, 4, 'uint8');
            labels(5:24, 10:39, 2:3) = 1;
            labels(40:54, 50:74, 1:4) = 2;
            filename = fullfile(testCase.TempDir, 'exported.mod');
            io.IMOD.mibExportModelToImodModel(labels, struct('modelFilename', filename, 'showWaitbar', false, ...
                'pixSize', struct('x', 1, 'y', 1, 'z', 1), 'zScaleFactor', 1, 'xyScaleFactor', 1, ...
                'colorList', [1 0 0; 0 1 0], 'ModelMaterialNames', {{'a', 'b'}}));
            loaded = testCase.load(filename, testCase.image([80 60 4], [1 1 1], [0 0 0]));
            % contours run through the centres of the border pixels: the border itself may differ
            for material = 1:2
                for slice = 1:4
                    original = labels(:, :, slice) == material;
                    restored = loaded(:, :, slice) == material;
                    testCase.verifyTrue(all(restored(imerode(original, ones(3)))));
                    testCase.verifyFalse(any(restored(~original)));
                end
            end
        end

        function manyObjectsGiveAnInstanceModelWithClasses(testCase)
            objects = repmat(testCase.object('cell', {testCase.box(2, 6, 1, 4, 0)}), [1 300]);
            objects(300) = testCase.object('last', {testCase.box(8, 12, 1, 4, 0)});
            loader = io.loaders.ImodContourLoader(struct('targetDataset', struct('image', testCase.image([20 10 1], [1 1 1], [0 0 0]))));
            [imginfo, files] = loader.loadMetadata({testCase.writeMod([20 10 1], objects)});
            testCase.verifyEqual(imginfo{"modelType"}, 65535);
            classes = core.ObjectClasses(imginfo{"modelObjectClasses"});
            testCase.verifyEqual(classes.classNameOf([1 299 300]), {'cell', 'cell', 'last'});
            testCase.verifyEqual(max(loader.loadImages(files, imginfo), [], 'all'), uint16(300));
        end

        function damagedFilesAreRefused(testCase)
            filename = testCase.writeMod([20 10 3], testCase.object('a', {testCase.box(2, 6, 1, 4, 1)}));
            fileId = fopen(filename); bytes = fread(fileId, inf, '*uint8'); fclose(fileId);
            fileId = fopen(filename, 'w'); fwrite(fileId, bytes(1:end - 30)); fclose(fileId);
            testCase.verifyError(@() io.loaders.ImodContourLoader.readModel(filename), 'io:ImodContourLoader:truncated');
            fileId = fopen(filename, 'w'); fwrite(fileId, 'something else'); fclose(fileId);
            testCase.verifyError(@() io.loaders.ImodContourLoader.readModel(filename), 'io:ImodContourLoader:notImodModel');
        end

        function modelLoadsThroughMibModel(testCase)
            [mibModel, ~] = mibtest.helpers.buildSyntheticModel('modelType', 'labels255', 'dims', [16 24 4]);
            filename = testCase.writeMod([24 16 4], [testCase.object('mito', {testCase.box(2, 6, 1, 4, 1)}), ...
                testCase.object('nucleus', {testCase.box(8, 12, 1, 4, 2)})]);
            mibModel.loadModel([], struct('Filenames', {{filename}}, 'showWaitbar', false, 'id', 1));
            testCase.verifyEqual(mibModel.I{1}.labels.materialNames(:), {'mito'; 'nucleus'});
            labels = squeeze(mibModel.I{1}.getData3D('labels', [], 3, NaN));
            if iscell(labels); labels = labels{1}; end
            testCase.verifyEqual(nnz(labels(13:15, 3:6, 2) == 1), 12);
            testCase.verifyEqual(nnz(labels == 2), 12);
        end
    end

    methods (Access = private)
        function labels = load(~, filename, target, varargin)
            loader = io.loaders.ImodContourLoader(struct('targetDataset', struct('image', target), varargin{:}));
            [imginfo, files] = loader.loadMetadata({filename});
            labels = loader.loadImages(files, imginfo);
        end

        function filename = writeMod(testCase, volumeSize, objects, options)
            % volumeSize = [width height depth]; MINX is written only with MinxScale
            arguments
                testCase
                volumeSize
                objects
                options.MinxScale = []
                options.ModelFlags = 0
            end
            filename = fullfile(testCase.TempDir, 'model.mod');
            fileId = fopen(filename, 'w', 'ieee-be');
            fwrite(fileId, 'IMODV1.2');
            fwrite(fileId, zeros(1, 128));
            fwrite(fileId, [volumeSize numel(objects)], 'int32');
            fwrite(fileId, options.ModelFlags, 'uint32');
            fwrite(fileId, [1 0 0 255], 'int32');
            fwrite(fileId, [0 0 0 1 1 1], 'float32');
            fwrite(fileId, [0 0 0 3 0], 'int32');
            fwrite(fileId, 1, 'float32');
            fwrite(fileId, [0 0 0 0 0], 'int32');
            for object = objects
                fwrite(fileId, 'OBJT');
                fwrite(fileId, [object.name zeros(1, 128 - numel(object.name))]);
                fwrite(fileId, numel(object.contours), 'int32');
                fwrite(fileId, object.flags, 'uint32');
                fwrite(fileId, [0 1], 'int32');
                fwrite(fileId, object.color, 'float32');
                fwrite(fileId, 0, 'int32');
                fwrite(fileId, [1 3 1 1 0 0 0 0]);
                fwrite(fileId, [object.meshVertices > 0, 0], 'int32');
                for contourIndex = 1:numel(object.contours)
                    points = object.contours{contourIndex};
                    contourFlag = 0;
                    if ~isempty(object.contourFlags); contourFlag = object.contourFlags(contourIndex); end
                    fwrite(fileId, 'CONT');
                    fwrite(fileId, [size(points, 1) contourFlag 0 0], 'int32');
                    fwrite(fileId, points', 'float32');
                    if ~isempty(object.sizes)
                        fwrite(fileId, 'SIZE');
                        fwrite(fileId, 4 * size(points, 1), 'int32');
                        fwrite(fileId, object.sizes{contourIndex}, 'float32');
                    end
                end
                if object.meshVertices > 0
                    fwrite(fileId, 'MESH');
                    fwrite(fileId, [object.meshVertices 2 0 0], 'int32');
                    fwrite(fileId, zeros(1, 3 * object.meshVertices), 'float32');
                    fwrite(fileId, [-25 -1], 'int32');
                end
                fwrite(fileId, 'IMAT');
                fwrite(fileId, 16, 'int32');
                fwrite(fileId, zeros(1, 16));
            end
            if ~isempty(options.MinxScale)
                fwrite(fileId, 'MINX');
                fwrite(fileId, 72, 'int32');
                fwrite(fileId, [zeros(1, 9) options.MinxScale zeros(1, 6)], 'float32');
            end
            fwrite(fileId, 'IEOF');
            fclose(fileId);
        end
    end

    methods (Static, Access = private)
        function object = object(name, contours)
            object = struct('name', name, 'color', [1 0 0], 'flags', 0, 'contours', {contours}, ...
                'contourFlags', [], 'sizes', {{}}, 'meshVertices', 0);
        end

        function points = box(x1, x2, y1, y2, z)
            points = [x1 y1 z; x2 y1 z; x2 y2 z; x1 y2 z];
        end

        function target = image(dimensions, voxelSizeNm, originNm, filename)
            % dimensions = [width height depth]; a plain struct stands in for core.MibImage
            if nargin < 4; filename = 'none.tif'; end
            extent = (dimensions - 1) .* voxelSizeNm;
            target = struct('width', dimensions(1), 'height', dimensions(2), 'depth', dimensions(3), ...
                'pixSize', struct('x', voxelSizeNm(1) / 1000, 'y', voxelSizeNm(2) / 1000, 'z', voxelSizeNm(3) / 1000, 'units', 'um'), ...
                'boundingBox', reshape([originNm; originNm + extent], 1, 6) / 1000, 'filename', filename);
        end

        function eraseMibLabel(filename)
            % make the file look written by another program than MIB
            fileId = fopen(filename, 'r+');
            fseek(fileId, 224, 'bof');
            fwrite(fileId, repmat(' ', 1, 80));
            fclose(fileId);
        end
    end
end
