classdef ImageConverterNativeZarrTest < matlab.unittest.TestCase
% IMAGECONVERTERNATIVEZARRTEST - ImageConverter native (zarrMex) Zarr v3 conversion.
%
% When io.zarr.Config = native and the output is Zarr v3, ImageConverter routes a
% folder of image files through io.savers.Zarr3Saver.saveStream (shared in-app
% pyramid logic) instead of its legacy Python pipeline, passing the bounding box +
% voxel size in the saver metadata. This verifies the harmonized output: correct
% pixels, dimensions, voxel scale and mibBoundingBox, reopenable by MIB's own zarr
% reader. The Unit block covers ImageConverter.readSourceGeometry, which prefills the
% Zarr voxel size / shift fields from the bounding box MIB stored in the source files.

    properties (Access = private)
        OrigZarrLib
    end

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
            % ImageConverter lives under mib/plugins (not on the default test path)
            here     = fileparts(mfilename('fullpath'));            % tests/io
            repoRoot = fileparts(fileparts(here));
            pluginDir = fullfile(repoRoot, 'mib', 'plugins', 'FileProcessing', 'ImageConverter');
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(pluginDir));
        end
    end

    methods (TestMethodSetup)
        function forceNativeBackend(testCase)
            testCase.OrigZarrLib = io.zarr.Config.library();
            io.zarr.Config.setLibrary('native');
        end
    end

    methods (TestMethodTeardown)
        function restoreBackend(testCase)
            io.zarr.Config.setLibrary(testCase.OrigZarrLib);
        end
    end

    methods (Test, TestTags = {'Integration'})

        function nativeZarr3_pixelsVoxelAndBoundingBox(testCase)
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);

            % synthetic grayscale stack: [H W D] = [16 12 8]
            vol = reshape(uint8(mod(0:16*12*8-1, 251) + 1), [16 12 8]);
            for z = 1:8
                imwrite(vol(:, :, z), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            zarrPath = fullfile(outDir.Folder, 'out.zarr3');
            BatchOpt = struct();
            BatchOpt.OutputDirectory        = zarrPath;
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1, 1';   % x,y,z,c,t
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.01, 0.02, 0.03';   % x,y,z
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '1, 2, 3';            % x,y,z shift
            BatchOpt.ZarrDownsampleLimitXYZ = '8, 8, 4';

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

            testCase.verifyTrue(isfolder(fnOut), 'a zarr3 group must be written');

            % --- pixels + dims round-trip at level 0 (stored [Y X Z]) ---
            grp  = io.zarr.Group(fnOut);
            arr0 = grp.openArray('0');
            data0 = arr0.read();
            testCase.verifyEqual(size(data0, 1:3), [16 12 8], 'level-0 dims must match the stack');
            testCase.verifyEqual(data0, vol, 'level-0 pixels must be exact');

            % --- bounding box [xmin xmax ymin ymax zmin zmax] (shift + (dim-1)*voxel) ---
            attrs = grp.getAttributes();
            testCase.verifyTrue(isfield(attrs, 'mibBoundingBox'), 'mibBoundingBox must be written');
            expectedBB = [1, 1 + 11*0.01, 2, 2 + 15*0.02, 3, 3 + 7*0.03];
            testCase.verifyEqual(double(attrs.mibBoundingBox(:)'), expectedBB, 'AbsTol', 1e-6, ...
                'mibBoundingBox must encode the shift + physical extent');
        end

        function nativeZarr2_writesV2WithIdenticalPixels(testCase)
            % The output folder carries no .zarr2/.zarr3 extension, so the format
            % comes from BatchOpt.ZarrVersion rather than from the path. Assert
            % both that v2 metadata was written AND that the pixels survived: the
            % two formats express MATLAB's column-major layout differently, so a
            % mix-up transposes data while leaving every dimension intact.
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);

            vol = reshape(uint8(mod(0:16*12*8-1, 251) + 1), [16 12 8]);
            for z = 1:8
                imwrite(vol(:, :, z), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            zarrPath = fullfile(outDir.Folder, 'out_v2');
            BatchOpt = struct();
            BatchOpt.OutputDirectory        = zarrPath;
            BatchOpt.ZarrVersion            = {'Zarr v2'};
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1, 1';   % x,y,z,c,t
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.01, 0.02, 0.03';   % x,y,z
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '8, 8, 4';

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

            group = io.zarr.Group(fnOut);
            testCase.verifyEqual(group.zarrFormat(), 2, ...
                'ZarrVersion must select the format when the path has no extension');
            testCase.verifyTrue(isfile(fullfile(fnOut, '.zgroup')));
            testCase.verifyFalse(isfile(fullfile(fnOut, 'zarr.json')));

            testCase.verifyEqual(group.openArray('0').read(), vol, ...
                'level-0 pixels must survive the v2 write unchanged');
        end

        function nativeZarr2_shardingIsRefused(testCase)
            % The dialog clears the sharding checkbox when v2 is picked, so this
            % combination can only arrive through batch mode - where it must fail
            % loudly rather than write a differently chunked store than requested.
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);

            imwrite(uint8(zeros(16, 12)), fullfile(inDir.Folder, 's_01.tif'));
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            BatchOpt = struct();
            BatchOpt.OutputDirectory        = fullfile(outDir.Folder, 'out_shard');
            BatchOpt.ZarrVersion            = {'Zarr v2'};
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1, 1';
            BatchOpt.ZarrUseSharding        = true;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.01, 0.02, 0.03';
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '8, 8, 4';

            testCase.verifyError(@() ImageConverter.convertToZarr3Native(ds, BatchOpt, struct()), ...
                'io:Zarr3Saver:shardingUnsupportedV2');
        end

        function nativeZarr3_oddSliceCount_anisotropicStream_doesNotCrash(testCase)
            % Regression: an odd number of source slices combined with an
            % anisotropic voxel size (forcing a Z-downsampled pyramid level)
            % previously crashed with a zarrMex out-of-bounds write, because
            % computeLevelPlan floor-divided a Z-downsampled level's size while
            % saveStream's flush always writes the trailing partial group
            % (ceil-division worth of output slices). See Zarr3SaverTest for
            % the isolated level-plan math.
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);

            D = 9;   % odd depth
            vol = reshape(uint8(mod(0:16*12*D-1, 251) + 1), [16 12 D]);
            for z = 1:D
                imwrite(vol(:, :, z), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            zarrPath = fullfile(outDir.Folder, 'out.zarr3');
            BatchOpt = struct();
            BatchOpt.OutputDirectory        = zarrPath;
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '4, 4, 2, 1, 1';   % x,y,z,c,t
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.013, 0.013, 0.030';   % x,y,z anisotropic
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '4, 4, 4';   % forces multiple pyramid levels

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

            testCase.verifyTrue(isfolder(fnOut), 'a zarr3 group must be written despite the odd slice count');

            grp  = io.zarr.Group(fnOut);
            arr0 = grp.openArray('0');
            testCase.verifyEqual(size(arr0.read(), 1:3), [16 12 D], 'level-0 dims must match the odd-depth stack');
        end

        function nativeZarr3_downsampleStrategyOptionReachesTheWriter(testCase)
            % ZarrDownsampleStrategy: absent or 'Auto' keeps the old choice
            % (anisotropic voxels -> 'Anisotropy-preserving'); the isotropic
            % strategy adds the level where XY voxel = Z voxel (ratio 6 -> factor 6)
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            vol = uint8(mod(reshape(0:256*256*8-1, [256 256 8]), 251) + 1);
            for z = 1:8
                imwrite(vol(:, :, z), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            BatchOpt = struct();
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '16, 16, 4, 1, 1';
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.005, 0.005, 0.030';
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '32, 32, 4';

            strategies = {'', 'Auto', 'Anisotropy-preserving + isotropic level'};
            xySizes = cell(1, 3);
            for k = 1:3
                BatchOpt.OutputDirectory = fullfile(outDir.Folder, sprintf('out%d.zarr3', k));
                if k > 1; BatchOpt.ZarrDownsampleStrategy = strategies(k); end
                fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());
                group = io.zarr.Group(fnOut);
                level = 0; sizes = [];
                while true
                    try
                        arrayShape = size(group.openArray(num2str(level)).read(), 1:2);
                    catch
                        break
                    end
                    sizes(end+1) = arrayShape(1); %#ok<AGROW>
                    level = level + 1;
                end
                xySizes{k} = sizes;
            end
            testCase.verifyEqual(xySizes{1}, xySizes{2}, 'absent and Auto must agree');
            testCase.verifyFalse(any(xySizes{2} == ceil(256/6)), 'Auto must not add the isotropic level');
            testCase.verifyTrue(any(xySizes{3} == ceil(256/6)), 'the isotropic level (factor 6) must be present');
        end

        function nativeZarr3_labels_materialNamesPopulatedFromData(testCase)
            % Regression: converting a folder of label slices wrote no
            % ``mibMaterials`` attribute at all (ImageConverter has no external
            % material-name source), so MIB's Materials table came up empty on
            % reopen even though the label data had real values. convertToZarr3Native
            % must derive "Material 1".."Material N" from the highest label value
            % actually present and write it via metadata.materialNames.
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);

            D = 5;
            vol = zeros(10, 12, D, 'uint8');
            for z = 1:D
                vol(:, :, z) = uint8(mod(z - 1, 4));   % label values 0..3 -> 3 materials
                imwrite(vol(:, :, z), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            zarrPath = fullfile(outDir.Folder, 'out.zarr3');
            BatchOpt = struct();
            BatchOpt.OutputDirectory        = zarrPath;
            BatchOpt.ZarrImageType          = {'labels'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1';
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.01, 0.01, 0.03';
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '4, 4, 4';

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

            grp   = io.zarr.Group(fnOut);
            attrs = grp.getAttributes();
            testCase.verifyTrue(isfield(attrs, 'mibMaterials'), 'mibMaterials attribute must be written for labels');
            testCase.verifyEqual(attrs.mibMaterials.materialNames, {'Material 1'; 'Material 2'; 'Material 3'});

            % and it must actually round-trip through MIB's own BigData labels loader
            labels = core.MibBigDataLabels([], struct());
            labels.openStore(fnOut);
            testCase.verifyEqual(labels.materialsCount, 3);
            testCase.verifyEqual(labels.materialNames, {'Material 1'; 'Material 2'; 'Material 3'});
        end

        function nativeZarr3_mibModelFile_convertedAsLabelsWithItsMaterials(testCase)
            % a .model file is read by the model loader and converted as labels even
            % when the type says image, with the material names and colours it stores
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            labels = zeros(32, 24, 6, 'uint8');
            labels(5:20, 4:15, 2:5) = 2;
            labels(22:30, 16:22, 1:3) = 1;
            materialNames = {'Mitochondria'; 'ER'};
            materialColors = [1 0 0; 0 0.5 1];
            modelFile = ImageConverterNativeZarrTest.writeModelFile(inDir.Folder, labels, materialNames, materialColors, ...
                [1, 1 + 23*0.01, 2, 2 + 31*0.01, 3, 3 + 5*0.06]);
            ds = ImageConverterNativeZarrTest.modelDatastore(inDir.Folder);

            BatchOpt = struct();
            BatchOpt.OutputDirectory        = fullfile(outDir.Folder, 'out');
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 2, 1, 1';
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.01, 0.01, 0.06';   % Z halved at the coarser levels
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '4, 4, 2';

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

            group = io.zarr.Group(fnOut);
            testCase.verifyEqual(group.openArray('0').read(), labels, 'level 0 must hold the model');
            attrs = group.getAttributes();
            testCase.assertTrue(isfield(attrs, 'mibMaterials'), sprintf('no mibMaterials in %s', modelFile));
            testCase.verifyEqual(attrs.mibMaterials.materialNames, materialNames);
            testCase.verifyEqual(attrs.mibMaterials.materialColors, materialColors, 'AbsTol', 1e-9);
            numberOfLevels = numel(attrs.multiscales.datasets);
            testCase.assertGreaterThan(numberOfLevels, 2, 'the fixture must give a Z-halved level');
            for level = 1:numberOfLevels - 1
                values = unique(group.openArray(num2str(level)).read());
                testCase.verifyTrue(all(ismember(values, uint8([0 1 2]))), ...
                    sprintf('level %d: labels were downsampled as an image', level));
            end
        end

        function nativeZarr2_keepsBoundingBox(testCase)
            % Regression: the bounding box was written with patchMetadata, which read
            % zarr.json and so returned silently on a v2 store - a Zarr v2 conversion
            % reopened at origin 0 whatever ZarrBBShiftsXYZ said.
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            for z = 1:4
                imwrite(uint8(randi(255, 16, 12)), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            BatchOpt = struct();
            BatchOpt.OutputDirectory        = fullfile(outDir.Folder, 'out_v2');
            BatchOpt.ZarrVersion            = {'Zarr v2'};
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1, 1';
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '0.01, 0.02, 0.03';
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '4.5, 6.5, 1.2';
            BatchOpt.ZarrDownsampleLimitXYZ = '8, 8, 4';

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

            attrs = io.zarr.Group(fnOut).getAttributes();
            testCase.verifyEqual(attrs.mibBoundingBox(:)', ...
                [4.5, 4.5 + 11*0.01, 6.5, 6.5 + 15*0.02, 1.2, 1.2 + 3*0.03], 'AbsTol', 1e-9);
        end

        function nativeZarr3_compressionNameAndLevelReachTheStore(testCase)
            % The option was called 'blosc' before 2026.10 although the native
            % backend wrote plain zstd; recorded protocols still say 'blosc'.
            % Level 0 = the codec default (zstd 3), any other level is written as is.
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            for z = 1:4
                imwrite(uint8(randi(255, 16, 12)), fullfile(inDir.Folder, sprintf('s_%02d.tif', z)));
            end
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.tif');

            cases = { ...   % compression, level, expected codec, expected level
                'zstd',  0, 'zstd', 3; ...
                'zstd',  7, 'zstd', 7; ...
                'blosc', 0, 'zstd', 3; ...
                'gzip',  2, 'gzip', 2};
            for caseId = 1:size(cases, 1)
                outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
                BatchOpt = struct();
                BatchOpt.OutputDirectory        = fullfile(outDir.Folder, 'out');
                BatchOpt.ZarrImageType          = {'image'};
                BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1, 1';
                BatchOpt.ZarrUseSharding        = false;
                BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
                BatchOpt.ZarrCompression        = cases(caseId, 1);
                BatchOpt.ZarrCompressionLevel   = cases(caseId, 2);
                BatchOpt.ZarrVoxelSizeXYZ       = '1, 1, 1';
                BatchOpt.ZarrUnits              = {'micrometers'};
                BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
                BatchOpt.ZarrDownsampleLimitXYZ = '8, 8, 4';

                fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, struct());

                arrayMeta = jsondecode(fileread(fullfile(fnOut, '0', 'zarr.json')));
                codecs = arrayMeta.codecs;
                if ~iscell(codecs); codecs = num2cell(codecs); end
                % a codec without configuration is written as a bare name ("bytes")
                isNamedStruct = cellfun(@(codec) isstruct(codec) && isfield(codec, 'name'), codecs);
                codecNames = repmat({''}, size(codecs));
                codecNames(isNamedStruct) = cellfun(@(codec) codec.name, codecs(isNamedStruct), 'UniformOutput', false);
                compressorId = find(strcmp(codecNames, cases{caseId, 3}), 1);
                testCase.verifyNotEmpty(compressorId, sprintf('%s/%d: codec %s missing', ...
                    cases{caseId, 1}, cases{caseId, 2}, cases{caseId, 3}));
                if isempty(compressorId); continue; end
                testCase.verifyEqual(codecs{compressorId}.configuration.level, cases{caseId, 4}, ...
                    sprintf('%s/%d: wrong compression level', cases{caseId, 1}, cases{caseId, 2}));
            end
        end

    end

    methods (Test, TestTags = {'Unit'})

        function readSourceGeometry_tifSequenceRepeatingStackBox(testCase)
            % MIB saving a stack as a 2D TIF sequence writes the whole stack's box into
            % every file: Z voxel = box Z extent / (numberOfFiles - 1)
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            boundingBox = [4.61, 4.61 + 11*0.014, 6.95, 6.95 + 15*0.015, 4.47, 4.47 + 4*0.03];
            description = core.MibImage.buildImageDescription(boundingBox, {});
            files = cell(5, 1);
            for z = 1:5
                files{z} = fullfile(inDir.Folder, sprintf('s_%02d.tif', z));
                imwrite(uint8(randi(255, 16, 12)), files{z}, 'Description', description);
            end

            geometry = ImageConverter.readSourceGeometry(files);

            testCase.verifyEqual(geometry.voxelSizeXYZ, [0.014, 0.015, 0.03], 'AbsTol', 1e-6);
            testCase.verifyEqual(geometry.originXYZ, [4.61, 6.95, 4.47], 'AbsTol', 1e-6);
        end

        function readSourceGeometry_tifSequencePerSliceBox(testCase)
            % one box per slice: Z voxel = (last zmin - first zmin) / (numberOfFiles - 1)
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            files = cell(4, 1);
            for z = 1:4
                zPosition = 2 + (z - 1)*0.05;
                boundingBox = [1, 1 + 11*0.01, 3, 3 + 15*0.01, zPosition, zPosition];
                files{z} = fullfile(inDir.Folder, sprintf('s_%02d.tif', z));
                imwrite(uint8(randi(255, 16, 12)), files{z}, ...
                    'Description', core.MibImage.buildImageDescription(boundingBox, {}));
            end

            geometry = ImageConverter.readSourceGeometry(files);

            testCase.verifyEqual(geometry.voxelSizeXYZ, [0.01, 0.01, 0.05], 'AbsTol', 1e-6);
            testCase.verifyEqual(geometry.originXYZ, [1, 3, 2], 'AbsTol', 1e-6);
        end

        function readSourceGeometry_noMibBoundingBox_returnsEmpty(testCase)
            % a TIF from another program must leave the typed values alone
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            files = {fullfile(inDir.Folder, 's_01.tif'); fullfile(inDir.Folder, 's_02.tif')};
            imwrite(uint8(randi(255, 16, 12)), files{1}, 'Description', 'acquired elsewhere');
            imwrite(uint8(randi(255, 16, 12)), files{2});

            testCase.verifyEmpty(ImageConverter.readSourceGeometry(files));
        end

        function readSourceGeometry_amiraVolume(testCase)
            % a single AmiraMesh volume: every axis from its own box and size
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            pixSize = struct('x', 0.014, 'y', 0.015, 'z', 0.03, 'units', 'um', 't', 1, 'tunits', 's');
            boundingBox = [4.61, 4.61 + 11*0.014, 6.95, 6.95 + 15*0.015, 4.47, 4.47 + 5*0.03];
            meta = struct('pixSize', pixSize, 'boundingBox', boundingBox, ...
                'imageDescription', core.MibImage.buildImageDescription(boundingBox, {}), ...
                'colorType', 'grayscale', 'dataClass', 'uint8', 'maxInt', 255, 'lutColors', [1 1 1]);
            amFile = io.savers.AmiraMeshSaver().save(uint8(randi(255, 16, 12, 6)), meta, ...
                fullfile(inDir.Folder, 'volume.am'), struct('silent', true, 'showWaitbar', false, 'overwrite', true));
            if iscell(amFile); amFile = amFile{1}; end

            geometry = ImageConverter.readSourceGeometry({amFile});

            testCase.verifyEqual(geometry.voxelSizeXYZ, [0.014, 0.015, 0.03], 'AbsTol', 1e-5);
            testCase.verifyEqual(geometry.originXYZ, [4.61, 6.95, 4.47], 'AbsTol', 1e-5);
        end

        function readSourceGeometry_mibModel(testCase)
            % a .model volume: the voxel from its box and label size; it has no units
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            boundingBox = [4.61, 4.61 + 11*0.014, 6.95, 6.95 + 15*0.015, 4.47, 4.47 + 5*0.03];
            modelFile = ImageConverterNativeZarrTest.writeModelFile(inDir.Folder, zeros(16, 12, 6, 'uint8'), ...
                {'Material 1'}, [1 0 0], boundingBox);

            geometry = ImageConverter.readSourceGeometry({modelFile});

            testCase.verifyEqual(geometry.voxelSizeXYZ, [0.014, 0.015, 0.03], 'AbsTol', 1e-9);
            testCase.verifyEqual(geometry.originXYZ, [4.61, 6.95, 4.47], 'AbsTol', 1e-9);
            testCase.verifyEmpty(geometry.units);
        end

        function amiraMeshReadsSlices_uncompressedImageOnly(testCase)
            % a range is read by seeking: only an uncompressed binary image block allows it
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            volume = uint8(randi(255, 16, 12, 6));
            plainFile = ImageConverterNativeZarrTest.writeAmiraVolume(inDir.Folder, 'plain.am', volume, 'binary');
            rleFile = ImageConverterNativeZarrTest.writeAmiraVolume(inDir.Folder, 'rle.am', volume, 'binaryRLE');

            testCase.verifyTrue(ImageConverter.amiraMeshReadsSlices(plainFile));
            testCase.verifyFalse(ImageConverter.amiraMeshReadsSlices(rleFile), 'an HxByteRLE block cannot be seeked');
            testCase.verifyFalse(ImageConverter.amiraMeshReadsSlices(fullfile(inDir.Folder, 'missing.am')));
        end

        function readAmiraMeshSlices_returnsTheRange(testCase)
            inDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            volume = uint16(randi(65535, 16, 12, 7));
            amFile = ImageConverterNativeZarrTest.writeAmiraVolume(inDir.Folder, 'volume.am', volume, 'binary');
            [loader, loaderOptions] = ImageConverterNativeZarrTest.amiraLoader();

            for range = {[1 1], [3 5], [7 7], [1 7]}
                first = range{1}(1); last = range{1}(2);
                block = ImageConverter.readAmiraMeshSlices(loader, amFile, first, last, loaderOptions);
                testCase.verifyEqual(block, permute(volume(:, :, first:last), [1 2 4 3]), ...
                    sprintf('slices %d-%d', first, last));
            end
        end

    end

    methods (Test, TestTags = {'Integration'})

        function nativeZarr3_amiraVolumeReadInParts_equalsSource(testCase)
            % an uncompressed .am volume is read slab by slab, never whole, and the store equals it
            inDir  = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            outDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            volume = uint8(randi(255, 20, 14, 11));   % 11 slices: the last slab is partial
            ImageConverterNativeZarrTest.writeAmiraVolume(inDir.Folder, 'volume.am', volume, 'binary');
            [loader, loaderOptions] = ImageConverterNativeZarrTest.amiraLoader();
            ds = imageDatastore(inDir.Folder, 'FileExtensions', '.am', ...
                'ReadFcn', @(filename) error('test:wholeRead', 'The file was read whole: %s', filename));
            converterOptions = struct( ...
                'fileDepthFcn', @(filename) ImageConverter.readDepthWithLoader(loader, filename, loaderOptions), ...
                'rangeReader', struct('canRead', @ImageConverter.amiraMeshReadsSlices, ...
                    'read', @(filename, first, last) ImageConverter.readAmiraMeshSlices(loader, filename, first, last, loaderOptions)));

            BatchOpt = struct();
            BatchOpt.OutputDirectory        = fullfile(outDir.Folder, 'out.zarr3');
            BatchOpt.ZarrImageType          = {'image'};
            BatchOpt.ZarrChunkSizes         = '8, 8, 4, 1, 1';   % x,y,z,c,t
            BatchOpt.ZarrUseSharding        = false;
            BatchOpt.ZarrShardXFactorsXYZ   = '2, 2, 1, 1, 1';
            BatchOpt.ZarrCompression        = {'zstd'};
            BatchOpt.ZarrVoxelSizeXYZ       = '1, 1, 1';
            BatchOpt.ZarrUnits              = {'micrometers'};
            BatchOpt.ZarrBBShiftsXYZ        = '0, 0, 0';
            BatchOpt.ZarrDownsampleLimitXYZ = '8, 8, 4';

            fnOut = ImageConverter.convertToZarr3Native(ds, BatchOpt, converterOptions);

            testCase.verifyEqual(io.zarr.Group(fnOut).openArray('0').read(), volume, ...
                'level 0 must equal the volume read in slabs');
        end

    end

    methods (Static, Access = private)
        function modelFile = writeModelFile(folder, labels, materialNames, materialColors, boundingBox)
            % a .model file as io.savers.MatlabSaver.saveModel3D writes it
            vars = struct();
            vars.mibModel = labels;
            vars.modelMaterialNames = materialNames;
            vars.modelMaterialColors = materialColors;
            vars.BoundingBox = boundingBox;
            vars.modelVariable = 'mibModel';
            vars.modelType = 255;
            modelFile = fullfile(folder, 'Labels_test.model');
            save(modelFile, '-struct', 'vars', '-mat', '-v7.3');
        end

        function amFile = writeAmiraVolume(folder, name, volume, compression)
            % an AmiraMesh volume [H W D], 'binary' or 'binaryRLE'
            amFile = fullfile(folder, name);
            io.AmiraMesh.bitmap2amiraMesh(amFile, volume, [], ...
                struct('overwrite', 1, 'showWaitbar', false, 'verbose', false, 'compression', compression));
        end

        function [loader, loaderOptions] = amiraLoader()
            % the loader ImageConverter.createImageDatastore resolves for the 'am' extension
            loaderOptions = struct('waitbar', false, 'silentMode', true, 'verbose', false);
            registry = io.ExtensionRegistryLoad();
            loader = io.LoaderFactory.create(registry.resolveLoader('file.am', 'Standard', 'Default'), loaderOptions);
        end

        function ds = modelDatastore(folder)
            % the datastore ImageConverter.createImageDatastore builds for the 'model' extension
            loaderOptions = struct('waitbar', false, 'silentMode', true, 'verbose', false);
            registry = io.ExtensionRegistryLoad();
            loader = io.LoaderFactory.create(registry.resolveLoader('file.model', 'Model', 'Default'), loaderOptions);
            ds = imageDatastore(folder, 'FileExtensions', '.model', ...
                'ReadFcn', @(filename) ImageConverter.readWithLoader(loader, filename, loaderOptions));
        end
    end
end
