classdef ProcessImageToStoreTest < matlab.unittest.TestCase
% PROCESSIMAGETOSTORETEST - Tests for utils.bigdata.processImageToStore and io.savers.FilteredSliceProvider.
%
% A synthetic OME-Zarr v3 pyramid is opened as a BigData dataset, processed into
% a new store, and the store is read back and compared with the same function
% applied to the whole array in memory. The bands are forced small (BandBytes),
% so the comparisons test the halo: a band without enough halo rows differs from
% the whole-slice result near its edges.
%
% Write to disk and drive the zarr savers/loaders, so tagged Integration.
%
% See also: utils.bigdata.processImageToStore, io.savers.FilteredSliceProvider

    methods (TestClassSetup)
        function addPaths(testCase)
            testsFolder = fileparts(fileparts(mfilename('fullpath')));
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(testsFolder));
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Integration'})

        function gaussianInBandsEqualsWholeSlice(testCase)
            % Level 1 in bands of 64 rows with a 3-sigma halo equals imgaussfilt of the whole slice.
            [image, volume, scratch] = testCase.buildBigData();
            sigma = 2;
            gaussian = @(block) imgaussfilt(block, sigma);
            outputPath = utils.bigdata.processImageToStore(image, gaussian, ...
                fullfile(scratch, 'gaussian.zarr3'), HaloYX = ceil(3*sigma), ...
                BandBytes = testCase.bandBytesForRows(image, 40));
            testCase.verifyNotEmpty(outputPath);

            result = testCase.readLevel(outputPath, 1);
            expected = zeros(size(volume), 'uint8');
            for z = 1:size(volume, 3); expected(:,:,z) = imgaussfilt(volume(:,:,z), sigma); end
            testCase.verifyEqual(result, expected, ...
                'a banded Gaussian must equal the Gaussian of the whole slice');
        end

        function bandsWithoutHaloDiffer(testCase)
            % Control for the test above: without the halo the band edges differ,
            % so the equality there is evidence that the halo works.
            [image, volume, scratch] = testCase.buildBigData();
            gaussian = @(block) imgaussfilt(block, 2);
            outputPath = utils.bigdata.processImageToStore(image, gaussian, ...
                fullfile(scratch, 'nohalo.zarr3'), HaloYX = 0, ...
                BandBytes = testCase.bandBytesForRows(image, 40));
            result = testCase.readLevel(outputPath, 1);
            testCase.verifyNotEqual(result(:,:,1), imgaussfilt(volume(:,:,1), 2));
        end

        function coarseLevelGeometryAndPixelSize(testCase)
            % Level 2 gives a store of the level-2 size, twice the voxel size in XY,
            % the source bounding-box origin, and the filter of the level-2 data.
            [image, ~, scratch] = testCase.buildBigData();
            levelSize = image.pyramid.levelImageSizes(2, :);
            outputPath = utils.bigdata.processImageToStore(image, @(block) imgaussfilt(block, 1), ...
                fullfile(scratch, 'level2.zarr3'), Level = 2, HaloYX = 3);

            [result, outputImage] = testCase.readLevel(outputPath, 1);
            testCase.verifyEqual(size(result, [1 2 3]), levelSize);
            testCase.verifyEqual(outputImage.pixSize.x, 2 * image.pixSize.x, 'AbsTol', 1e-12);
            testCase.verifyEqual(outputImage.pixSize.y, 2 * image.pixSize.y, 'AbsTol', 1e-12);
            testCase.verifyEqual(outputImage.pixSize.z, image.pixSize.z, 'AbsTol', 1e-12);
            testCase.verifyEqual(outputImage.boundingBox([1 3 5]), image.boundingBox([1 3 5]), 'AbsTol', 1e-9);

            sourceLevel = image.getData('image', 3, [], struct('pyramidLevel', 2));
            expected = zeros(levelSize, 'uint8');
            for z = 1:levelSize(3); expected(:,:,z) = imgaussfilt(sourceLevel(:,:,z), 1); end
            testCase.verifyEqual(result, expected);
        end

        function threeDimensionalHalo(testCase)
            % A 3D function with a Z halo equals imgaussfilt3 of the whole volume.
            [image, volume, scratch] = testCase.buildBigData();
            gaussian3 = @(block) imgaussfilt3(block, 1);   % filter size 5: half-size 2
            outputPath = utils.bigdata.processImageToStore(image, gaussian3, ...
                fullfile(scratch, 'gaussian3.zarr3'), HaloYX = 3, HaloZ = 2, ...
                BandBytes = testCase.bandBytesForRows(image, 40));
            result = testCase.readLevel(outputPath, 1);
            testCase.verifyEqual(result, imgaussfilt3(volume, 1));
        end

        function sliceRangeReadsTheZHaloBeyondTheRange(testCase)
            % Slices 2-3 of a 3D function equal those slices of the whole-volume result,
            % and the bounding box starts at slice 2.
            [image, volume, scratch] = testCase.buildBigData();
            gaussian3 = @(block) imgaussfilt3(block, 1);
            outputPath = utils.bigdata.processImageToStore(image, gaussian3, ...
                fullfile(scratch, 'range.zarr3'), HaloYX = 3, HaloZ = 2, SliceRange = [2 3]);
            [result, outputImage] = testCase.readLevel(outputPath, 1);
            whole = imgaussfilt3(volume, 1);
            testCase.verifyEqual(result, whole(:, :, 2:3));
            testCase.verifyEqual(outputImage.boundingBox(5), image.boundingBox(5) + image.pixSize.z, 'AbsTol', 1e-9);
        end

        function regionAndSliceRangeCropTheVolume(testCase)
            % The identity function over a box and a slice range is the crop of the array.
            [image, volume, scratch] = testCase.buildBigData();
            outputPath = utils.bigdata.processImageToStore(image, @(block) block, ...
                fullfile(scratch, 'crop.zarr3'), Region = [31 250 17 200], SliceRange = [2 2], ...
                BandBytes = testCase.bandBytesForRows(image, 40));
            result = testCase.readLevel(outputPath, 1);
            testCase.verifyEqual(result, volume(31:250, 17:200, 2));
        end

        function readAheadGivesTheSlicesReadOneByOne(testCase)
            % readAhead serves the slices of a slab from one source read; the result
            % must be what slice-by-slice reading gives, with the Y, X and Z halo of
            % a 3D function inside a box, and a request outside the block must
            % still be read from the store.
            [image, ~, ~] = testCase.buildBigData();
            gaussian3 = @(block) imgaussfilt3(block, 1);
            options = {'HaloYX', 3, 'HaloZ', 1, 'Region', [31 250 17 200]};
            bySlice = io.savers.FilteredSliceProvider(image, 1, [], gaussian3, options{:});
            withReadAhead = io.savers.FilteredSliceProvider(image, 1, [], gaussian3, options{:});

            withReadAhead.readAhead(1, 3, 41, 120);
            for z = 1:3
                testCase.verifyEqual(withReadAhead.getSliceRows(z, 41, 120), bySlice.getSliceRows(z, 41, 120), ...
                    sprintf('slice %d differs when served from the read-ahead block', z));
            end
            testCase.verifyEqual(withReadAhead.getSliceRows(2, 1, 40), bySlice.getSliceRows(2, 1, 40), ...
                'rows outside the block must be read from the store');
            withReadAhead.readAhead();
            testCase.verifyEqual(withReadAhead.getSliceRows(3, 41, 120), bySlice.getSliceRows(3, 41, 120));
        end

        function stagedCopyIsReadOnlyOnceStaged(testCase)
            % The local copy of a remote source, driven by hand over a local store
            % (stagingPlan itself plans only for a remote one): a read before a
            % layer is copied is refused, as a missing chunk would read as zeros;
            % the copy gives the source values with the halo; deleting a layer
            % removes its chunk folders and refuses its reads again.
            [image, ~, scratch] = testCase.buildBigData();
            gaussian = @(block) imgaussfilt(block, 1);
            options = {'HaloYX', 3, 'Region', [31 250 17 200]};
            direct = io.savers.FilteredSliceProvider(image, 1, [], gaussian, options{:});
            staged = io.savers.FilteredSliceProvider(image, 1, [], gaussian, options{:});
            % the fixture is chunked one slice deep: three layers of one slice
            plan = struct('layers', [1 1; 2 2; 3 3], 'rowBlocks', [1 128; 129 256; 257 300], 'columns', [1 260]);
            stagingPath = fullfile(scratch, 'staging');
            staged.enableStaging(stagingPath, plan, 16);

            testCase.verifyError(@() staged.getSliceRows(2, 1, 64), 'io:FilteredSliceProvider:notStaged');
            for layerIndex = 1:3
                for blockIndex = 1:size(plan.rowBlocks, 1)
                    staged.stageBlock(layerIndex, plan.rowBlocks(blockIndex, 1), plan.rowBlocks(blockIndex, 2));
                end
                staged.markLayerStaged(layerIndex);
            end
            for z = 1:3
                testCase.verifyEqual(staged.getSliceRows(z, 1, 220), direct.getSliceRows(z, 1, 220), ...
                    sprintf('slice %d read from the copy differs from the source', z));
            end

            staged.unstageLayer(1);
            testCase.verifyFalse(isfolder(fullfile(stagingPath, 'c', '0')), 'the chunk folder of layer 1 is left');
            testCase.verifyTrue(isfolder(fullfile(stagingPath, 'c', '1')), 'layer 2 must stay');
            testCase.verifyError(@() staged.getSliceRows(1, 1, 64), 'io:FilteredSliceProvider:notStaged');
            staged.disableStaging();
            testCase.verifyEqual(staged.getSliceRows(1, 1, 64), direct.getSliceRows(1, 1, 64));
        end

        function wrongSliceRangeIsRefused(testCase)
            [image, ~, scratch] = testCase.buildBigData();
            testCase.verifyError(@() utils.bigdata.processImageToStore(image, @(block) block, ...
                fullfile(scratch, 'bad.zarr3'), SliceRange = [2 4]), 'io:FilteredSliceProvider:wrongSliceRange');
        end

        function classChangeIsWritten(testCase)
            % A function returning uint16 from uint8 writes a uint16 store.
            [image, volume, scratch] = testCase.buildBigData();
            outputPath = utils.bigdata.processImageToStore(image, @(block) uint16(block) * 256, ...
                fullfile(scratch, 'uint16.zarr3'));
            result = testCase.readLevel(outputPath, 1);
            testCase.verifyClass(result, 'uint16');
            testCase.verifyEqual(result, uint16(volume) * 256);
        end

        function floatOutputIsRefused(testCase)
            % MIB images are integer: a float result is refused before anything is written.
            [image, ~, scratch] = testCase.buildBigData();
            outputPath = fullfile(scratch, 'single.zarr3');
            testCase.verifyError(@() utils.bigdata.processImageToStore(image, @(block) single(block), ...
                outputPath), 'utils:bigdata:outputClass');
            testCase.verifyFalse(isfolder(outputPath));
        end

        function sourceStoreIsRefused(testCase)
            % Writing over the source would delete the data being read.
            [image, ~, ~] = testCase.buildBigData();
            testCase.verifyError(@() utils.bigdata.processImageToStore(image, @(block) block, ...
                image.filename), 'utils:bigdata:outputIsSource');
        end
    end

    methods (Test, TestTags = {'Integration', 'RequiresNetwork'})

        function remoteCropIsCopiedLayerByLayer(testCase)
            % A box of the OpenOrganelle jrc_mus-liver-7 EM (zarr v2 over S3, chunks
            % 128 deep) cropped through the engine: slices 1500-1560 straddle two
            % chunk layers, so both are copied and the slab across the boundary
            % reads from both. The store must equal a direct read of the source and
            % the copy must be gone afterwards.
            host = 'janelia-cosem-datasets.s3.amazonaws.com';
            testCase.assumeTrue(mibtest.helpers.hasNetwork(host), 'no network access to the OpenOrganelle bucket');
            url = ['https://' host '/jrc_mus-liver-7/jrc_mus-liver-7.zarr/recon-1/em/fibsem-uint8'];
            image = testCase.openBigData(url);
            region = [2001 2512 3001 3512];
            sliceRange = [1500 1560];

            probe = io.savers.FilteredSliceProvider(image, 1, [], @(block) block, Region = region, SliceRange = sliceRange);
            plan = probe.stagingPlan(16);
            testCase.verifyEqual(plan.layers, [1500 1536; 1537 1560], 'the slices split at the 128-slice chunk boundary');
            testCase.verifyEqual(plan.columns, [2945 3584], 'the box widened to whole 128-column chunks');

            % slabs as deep as the chunks: a plan only when they are off the chunk
            % grid (layers start at 1409, 1537, ...), so each layer feeds two slabs
            planFor = @(slices) io.savers.FilteredSliceProvider(image, 1, [], @(block) block, ...
                Region = region, SliceRange = slices).stagingPlan(128);
            offGrid = planFor([1416 1700]);
            testCase.verifyEqual(offGrid.layers, [1416 1536; 1537 1664; 1665 1700], ...
                '128-deep slabs from 1416 straddle the layers: copy them');
            testCase.verifyEmpty(planFor([1409 1664]), '128-deep slabs on the grid read each layer once');
            testCase.verifyEmpty(planFor([1500 1560]), 'a single slab reads each layer once');

            tf = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            % 16-deep output chunks: four slabs over two layers, so the copy of the
            % second layer runs alongside the writing of the first
            outputPath = utils.bigdata.processImageToStore(image, @(block) block, fullfile(tf.Folder, 'crop.zarr3'), ...
                Region = region, SliceRange = sliceRange, SaverOptions = struct('ChunkSize', [128 128 16]));
            testCase.verifyFalse(isfolder(fullfile(outputPath, '.mib_staging')), 'the local copy is left behind');
            expected = image.getData('image', 3, [], struct('pyramidLevel', 1, ...
                'y', region(1:2), 'x', region(3:4), 'z', sliceRange, 't', [1 1]));
            expected = reshape(expected, region(2) - region(1) + 1, region(4) - region(3) + 1, []);
            testCase.verifyEqual(testCase.readLevel(outputPath, 1), expected);
        end
    end

    methods
        function [image, volume, scratch] = buildBigData(testCase)
            % A 300 x 260 x 3 uint8 BigData image with 3 levels and 64 x 64 chunks.
            tf = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            scratch = tf.Folder;
            rng(4);
            height = 300; width = 260; depth = 3;
            volume = uint8(255 * mat2gray(convn(randn(height, width, depth), ones(5, 5, 1), 'same')));
            sourcePath = fullfile(scratch, 'source.zarr3');
            metadata = struct('pixSize', struct('x', 0.02, 'y', 0.03, 'z', 0.05, 'units', 'um'), ...
                'boundingBox', [10, 10 + (width-1)*0.02, 20, 20 + (height-1)*0.03, 5, 5 + (depth-1)*0.05]);
            io.savers.Zarr3Saver(struct()).save(reshape(volume, height, width, depth, 1, 1), metadata, sourcePath, ...
                struct('silent', true, 'showWaitbar', false, 'ChunkSize', [64 64 1], 'Levels', 3, ...
                'DownsampleStrategy', 'XY only'));
            image = testCase.openBigData(sourcePath);
        end

        function image = openBigData(~, storePath)
            % Open a store (local, or a URL of a zarr v2 or v3 image) as the BigData dataset of a fresh headless MibModel.
            mibFolder = fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))), 'mib');
            mibModel = models.MibModel(1, mibFolder, Verbose = false, Preferences = 'defaults');
            loaderOptions = struct('datasetMode', 'BigData');
            if strcmp(io.ExtensionRegistryLoad.detectZarrFormatExtension(storePath), 'zarr2')
                loader = io.loaders.Zarr2VirtualSetupLoader(loaderOptions);
            else
                loader = io.loaders.Zarr3VirtualSetupLoader(loaderOptions);
            end
            [imageInfo, files] = loader.loadMetadata({storePath}, loaderOptions);
            [imageRaw, imageInfo] = loader.loadImages(files, imageInfo, loaderOptions);
            mibModel.I{1}.initialize(imageRaw, imageInfo, 'BigData');
            image = mibModel.I{1}.image;
        end

        function [data, image] = readLevel(testCase, storePath, level)
            % Read a whole level of a store as [y x z] (single channel).
            image = testCase.openBigData(storePath);
            data = image.getData('image', 3, [], struct('pyramidLevel', level));
            data = reshape(data, size(data, 1), size(data, 2), size(data, 3));
        end
    end

    methods (Static)
        function bandBytes = bandBytesForRows(image, rows)
            % The BandBytes giving bands of about ``rows`` rows (the saver rounds to chunk rows).
            bandBytes = 8 * image.width * image.colors * rows;
        end
    end
end
