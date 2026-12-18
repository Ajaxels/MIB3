classdef LoaderSliceRangeTest < matlab.unittest.TestCase
% LOADERSLICERANGETEST - Reading a volume a few slices at a time gives the pixels of a whole read.
%
% Covers io.loaders.BaseImageLoader.openSliceRange / readSliceRange of every loader
% whose format allows it, and the files that have to be refused: those whose
% intensities are scaled by the range of the whole volume, and compressed ones.

    properties (Access = private)
        Folder
        LoaderOptions = struct('waitbar', false, 'silentMode', true, 'verbose', false, 'mibPath', '')
    end

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
            externalFolder = fullfile(utils.getInstallationPath('mib3'), 'external');
            for folder = {externalFolder, fullfile(externalFolder, 'nrrd'), fullfile(externalFolder, 'bioformats')}
                testCase.applyFixture(matlab.unittest.fixtures.PathFixture(folder{1}));
            end
        end
    end

    methods (TestMethodSetup)
        function makeFolder(testCase)
            folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.Folder = folder.Folder;
            rng(1);
        end
    end

    methods (Test)
        function mrc(testCase)
            volumes = {uint8(randi(255, 20, 14, 9)), uint16(randi(65535, 20, 14, 9)), ...
                int16(randi([-3000 3000], 20, 14, 9)), single(randn(20, 14, 9)), single(randi(5000, 20, 14, 9))};
            for index = 1:numel(volumes)
                filename = fullfile(testCase.Folder, sprintf('volume%d.mrc', index));
                io.MrcFile.write(filename, volumes{index});
                testCase.verifyPartsEqualWhole(filename);
            end
        end

        function mrcFloatWithoutRangeInHeader_refused(testCase)
            % the voxels have to be scanned for the range: parts would be scaled differently
            filename = fullfile(testCase.Folder, 'noRange.mrc');
            io.MrcFile.write(filename, single(randn(20, 14, 9)));
            fileId = fopen(filename, 'r+', 'ieee-le');
            fseek(fileId, 76, 'bof');           % DMIN, DMAX, DMEAN
            fwrite(fileId, [0 0 0], 'single');
            fclose(fileId);
            testCase.verifyRefused(filename);
        end

        function tiffPages(testCase)
            for colors = [1 3]
                filename = fullfile(testCase.Folder, sprintf('pages%d.tif', colors));
                for page = 1:9
                    imwrite(uint8(randi(255, 20, 14, colors)), filename, 'WriteMode', 'append');
                end
                testCase.verifyPartsEqualWhole(filename);
            end
        end

        function tiffSinglePage_refused(testCase)
            filename = fullfile(testCase.Folder, 'single.tif');
            imwrite(uint8(randi(255, 20, 14)), filename);
            testCase.verifyRefused(filename);
        end

        function nrrd(testCase)
            gray = uint16(randi(65535, 20, 14, 9));
            color = uint8(randi(255, 20, 14, 3, 9));
            volumes = {gray, color};
            for index = 1:2
                filename = fullfile(testCase.Folder, sprintf('volume%d.nrrd', index));
                evalc("io.NRRD.bitmap2nrrd(filename, volumes{index}, [0 13 0 19 0 8], struct('overwrite', 1, 'showWaitbar', 0));");
                testCase.verifyPartsEqualWhole(filename);
            end
        end

        function amiraMesh(testCase)
            filename = fullfile(testCase.Folder, 'volume.am');
            amiraOptions = struct('overwrite', 1, 'showWaitbar', false, 'verbose', false, 'compression', 'binary');
            io.AmiraMesh.bitmap2amiraMesh(filename, uint16(randi(65535, 20, 14, 9)), [], amiraOptions);
            testCase.verifyPartsEqualWhole(filename);

            % an HxByteRLE block cannot be seeked
            amiraOptions.compression = 'binaryRLE';
            io.AmiraMesh.bitmap2amiraMesh(filename, uint8(randi(255, 20, 14, 9)), [], amiraOptions);
            testCase.verifyRefused(filename);
        end

        function mibImg(testCase)
            orders = {'yxzct', 'yxczt'};
            volumes = {uint8(randi(255, 20, 14, 9, 2)), uint16(randi(65535, 20, 14, 2, 9))};
            for index = 1:2
                filename = fullfile(testCase.Folder, sprintf('volume%d.mibImg', index));
                deepmib.saveImageParFor(filename, volumes{index}, true, struct('dimOrder', orders{index}));
                testCase.verifyPartsEqualWhole(filename);
            end
        end

        function mibModel(testCase)
            contents = struct('mibModel', uint32(randi(1e6, 20, 14, 9)), 'modelVariable', 'mibModel', 'modelType', 4294967295, ...
                'modelMaterialNames', {{'one'}}, 'modelMaterialColors', [1 0 0], 'BoundingBox', [0 13 0 19 0 8]);
            filename = fullfile(testCase.Folder, 'Labels.model');
            save(filename, '-struct', 'contents', '-mat', '-v7.3');
            testCase.verifyPartsEqualWhole(filename, 'Model');

            save(filename, '-struct', 'contents', '-mat', '-v7');   % cannot be read in parts
            testCase.verifyRefused(filename, 'Model');
        end

        function hdf5WithHeader(testCase)
            % both axis orders, also with as many slices in a part as there are colors
            for order = {'yxzct', 'yxczt'}
                filename = fullfile(testCase.Folder, [order{1} '.h5']);
                volume = uint8(randi(255, 20, 14, 9, 3));
                if strcmp(order{1}, 'yxczt'); volume = permute(volume, [1 2 4 3]); end
                hdfOptions = struct('overwrite', 1, 'showWaitbar', 0, 'order', order{1}, ...
                    'height', 20, 'width', 14, 'colors', 3, 'depth', 9, 'time', 1, ...
                    'x', 1, 'y', 1, 'z', 1, 't', 1, 'DatasetName', 'data', 'DatasetClass', 'uint8', ...
                    'ChunkSize', [8 8 4], 'Deflate', 0, 'pixSize', struct('x', 1, 'y', 1, 'z', 1, 't', 1, 'units', 'um', 'tunits', 's'));
                evalc("io.HDF5.image2hdf5(filename, volume, hdfOptions);");
                hdfOptions.Format = 'matlab.hdf5';
                hdfOptions.ColorType = 'multichannel';
                evalc("io.HDF5.saveXMLheader(filename, hdfOptions);");
                testCase.verifyPartsEqualWhole(strrep(filename, '.h5', '.xml'));
            end
        end

        function hdf5WithoutHeader(testCase)
            % loadMetadata asks for the dataset in a dialog, so its file record is made here
            filename = fullfile(testCase.Folder, 'volume.h5');
            stored = uint16(randi(65535, 2, 9, 14, 20));   % [c z x y]
            h5create(filename, '/volume', size(stored), 'Datatype', 'uint16', 'ChunkSize', [2 3 8 8]);
            h5write(filename, '/volume', stored);
            file = struct('filename', filename, 'seriesName', '/volume', 'transMatrix', [4 3 2 1], 'imgClass', 'uint16', ...
                'height', 20, 'width', 14, 'noLayers', 9, 'color', 2, 'time', 1, 'extension', '.h5', 'objecttype', 'hdf5image');
            loader = io.loaders.HDF5NoHeaderLoader(testCase.LoaderOptions);
            source = struct('file', file, 'imginfo', core.MibImage.initializeImgInfo(), 'depth', 9);

            block = loader.readSliceRange(source, 4, 6, testCase.LoaderOptions);

            testCase.verifyEqual(block, permute(stored(:, 4:6, :, :), [4 3 2 1]));
        end

        function hdf5WithoutHeader_datasetAskedOnce(testCase)
            % with reuseDataset the answer of the dialog serves the later files, and a copy of
            % the loader on a parallel worker; a timer presses Continue for the user
            volumes = {uint16(randi(65535, 20, 14, 9)), uint16(randi(65535, 20, 14, 5)), uint16(randi(65535, 20, 14))};
            filenames = cell(1, 3);
            for index = 1:3
                filenames{index} = fullfile(testCase.Folder, sprintf('volume%d.h5', index));
                h5create(filenames{index}, '/volume', size(volumes{index}), 'Datatype', 'uint16');
                h5write(filenames{index}, '/volume', volumes{index});
            end
            options = testCase.LoaderOptions;
            options.reuseDataset = true;
            loader = io.loaders.HDF5NoHeaderLoader(options);
            presser = timer('Period', 0.5, 'ExecutionMode', 'fixedSpacing', 'TimerFcn', @(~, ~) LoaderSliceRangeTest.pressContinue());
            start(presser);
            stopPresser = onCleanup(@() delete(presser));
            loader.loadMetadata(filenames(1), options);
            stop(presser);      % from here a dialog would block the test

            workerFile = fullfile(testCase.Folder, 'loader.mat');
            save(workerFile, 'loader');
            workerLoader = load(workerFile).loader;
            for index = 1:2
                testCase.verifyEqual(controllers.ImageConverter.readWithLoader(workerLoader, filenames{index}, options), ...
                    permute(volumes{index}, [1 2 4 3]));
            end
            testCase.verifyError(@() workerLoader.loadMetadata(filenames(3), options), ...
                'io:HDF5NoHeaderLoader:datasetMismatch');
        end

        function video(testCase)
            filename = fullfile(testCase.Folder, 'video.avi');
            writer = VideoWriter(filename, 'Uncompressed AVI'); %#ok<TNMLP>
            open(writer);
            for frame = 1:9; writeVideo(writer, uint8(randi(255, 20, 16, 3))); end
            close(writer);
            testCase.verifyPartsEqualWhole(filename);
        end

        function bioFormats(testCase)
            % grayscale, and colors stored before or after Z
            utils.ensureJavaLibraries({'bioformats'});
            options = testCase.LoaderOptions;
            options.BioFormatsIndices = 1;
            options.bioFormatsMemoizerMemoDir = testCase.Folder;
            cases = {1, 'XYZCT', true; 2, 'XYCZT', true; 2, 'XYZCT', false};
            for index = 1:size(cases, 1)
                filename = fullfile(testCase.Folder, sprintf('volume%d.ome.tif', index));
                colors = cases{index, 1};
                volume = uint16(randi(65535, [20, 14, 9, colors]));     % [y x z c]
                if strcmp(cases{index, 2}, 'XYCZT'); volume = permute(volume, [1 2 4 3]); end
                evalc("bfsave(volume, filename, 'dimensionOrder', cases{index, 2});");
                if cases{index, 3}
                    testCase.verifyPartsEqualWhole(filename, 'Standard', 'BioFormats', options);
                else
                    testCase.verifyRefused(filename, 'Standard', 'BioFormats', options);
                end
            end
        end

        function scaledClasses_refused(testCase)
            % uint32 images are stretched by the range of the loaded part
            filename = fullfile(testCase.Folder, 'volume.mibImg');
            deepmib.saveImageParFor(filename, uint32(randi(1e6, 20, 14, 9)), true, struct('dimOrder', 'yxzct'));
            testCase.verifyRefused(filename);
            deepmib.saveImageParFor(filename, single(rand(20, 14, 9)), true, struct('dimOrder', 'yxzct'));
            testCase.verifyRefused(filename);
        end

        function uint32WithIntensityRange(testCase)
            % a range given for all files: no dialog, and parts equal the whole read
            filename = fullfile(testCase.Folder, 'volume.mibImg');
            volume = uint32(randi(200000, 20, 14, 9));
            deepmib.saveImageParFor(filename, volume, true, struct('dimOrder', 'yxzct'));
            options = testCase.LoaderOptions;
            options.intensityRange = [1000 150000];
            testCase.verifyPartsEqualWhole(filename, 'Standard', 'Default', options);
            loader = testCase.createLoader(filename, 'Standard', 'Default', options);
            img = controllers.ImageConverter.readWithLoader(loader, filename, options);
            testCase.verifyEqual(squeeze(img), uint16((double(volume) - 1000) * (65535 / 149000)));

            % not scaled at all: labels
            options = testCase.LoaderOptions;
            options.imgStretch = false;
            testCase.verifyPartsEqualWhole(filename, 'Standard', 'Default', options);
            testCase.verifyEqual(squeeze(controllers.ImageConverter.readWithLoader(loader, filename, options)), volume);

            % a uint32 file among others: an error, not a dialog that nobody can answer
            options = testCase.LoaderOptions;
            options.intensityRange = [];
            testCase.verifyRefused(filename, 'Standard', 'Default', options);
            testCase.verifyError(@() controllers.ImageConverter.readWithLoader(loader, filename, options), ...
                'io:BaseImageLoader:noIntensityRange');
        end

        function sampleIntensityRange(testCase)
            % the suggested range: first and last slices and files are in the sample
            filenames = cell(1, 2);
            for index = 1:2
                filenames{index} = fullfile(testCase.Folder, sprintf('volume%d.mibImg', index));
                volume = repmat(uint32(1000 * index), 20, 14, 9);
                volume(3, 4, 1) = 10 * index;
                volume(3, 4, 9) = 100000 * index;
                deepmib.saveImageParFor(filenames{index}, volume, true, struct('dimOrder', 'yxzct'));
            end
            loader = testCase.createLoader(filenames{1}, 'Standard', 'Default', testCase.LoaderOptions);
            testCase.verifyEqual(controllers.ImageConverter.sampleIntensityRange(loader, filenames, testCase.LoaderOptions), [10 200000]);
        end

        function pyramidalTiff_levelGivenForAllFiles(testCase)
            % the level is an option: no dialog, and every file gives the same level
            filename = fullfile(testCase.Folder, 'pyramid.tif');
            fullLevel = uint8(randi(255, 40, 32));
            halfLevel = uint8(randi(255, 20, 16));
            imwrite(fullLevel, filename);
            imwrite(halfLevel, filename, 'WriteMode', 'append');
            options = testCase.LoaderOptions;
            loader = testCase.createLoader(filename, 'Standard', 'Default', options);
            for level = 1:2
                levels = {fullLevel, halfLevel};
                options.BioFormatsIndices = level;
                testCase.verifyEqual(controllers.ImageConverter.readWithLoader(loader, filename, options), levels{level});
                testCase.verifyEqual(controllers.ImageConverter.readDepthWithLoader(loader, filename, options), 1);
                testCase.verifyRefused(filename, 'Standard', 'Default', options);

                % rows are read from the file directly only at full resolution
                datastore = imageDatastore(filename, 'ReadFcn', ...
                    @(name) controllers.ImageConverter.readWithLoader(loader, name, options));
                provider = io.savers.ImageDatastoreSliceProvider(datastore);
                testCase.verifyEqual(provider.SupportsRowReads, level == 1);
                testCase.verifyEqual(provider.getSlice(1, 1), levels{level});
            end
            options.BioFormatsIndices = 3;
            testCase.verifyError(@() controllers.ImageConverter.readWithLoader(loader, filename, options), ...
                'io:ImreadLoader:missingLevel');
        end

        function customSection_tiffPages(testCase)
            % Load part of a dataset: pages 4-6 of a multi-page TIFF, cropped
            filename = fullfile(testCase.Folder, 'pages.tif');
            volume = uint8(randi(255, 20, 14, 9));
            for page = 1:9; imwrite(volume(:, :, page), filename, 'WriteMode', 'append'); end
            testCase.verifyEqual(testCase.loadSection(filename, 'Standard'), volume(3:12, 2:9, 4:6));
        end

        function customSection_nrrdAndMibImg(testCase)
            volume = uint8(randi(255, 20, 14, 9));
            nrrdFile = fullfile(testCase.Folder, 'volume.nrrd');
            evalc("io.NRRD.bitmap2nrrd(nrrdFile, volume, [0 13 0 19 0 8], struct('overwrite', 1, 'showWaitbar', 0));");
            testCase.verifyEqual(testCase.loadSection(nrrdFile, 'Standard'), volume(3:12, 2:9, 4:6));
            mibImgFile = fullfile(testCase.Folder, 'volume.mibImg');
            deepmib.saveImageParFor(mibImgFile, volume, true, struct('dimOrder', 'yxzct'));
            testCase.verifyEqual(testCase.loadSection(mibImgFile, 'Standard'), volume(3:12, 2:9, 4:6));
        end
    end

    methods (Static, Access = private)
        function pressContinue()
            % Press Continue in the visible dataset dialog.
            button = findall(groot, 'Tag', 'continueButton');
            if isscalar(button) && ancestor(button, 'figure').Visible && ~isempty(button.ButtonPushedFcn)
                feval(button.ButtonPushedFcn, button, []);
            end
        end
    end

    methods (Access = private)
        function loader = createLoader(~, filename, mode, reader, options)
            if strcmp(reader, 'BioFormats')    % tif files are not in its list of extensions
                loader = io.loaders.BioFormatsStdLoader(options);
                return;
            end
            registry = io.ExtensionRegistryLoad();
            loader = io.LoaderFactory.create(registry.resolveLoader(filename, mode, reader), options);
        end

        function verifyPartsEqualWhole(testCase, filename, mode, reader, options)
            if nargin < 3; mode = 'Standard'; end
            if nargin < 4; reader = 'Default'; end
            if nargin < 5; options = testCase.LoaderOptions; end
            loader = testCase.createLoader(filename, mode, reader, options);
            whole = controllers.ImageConverter.readWithLoader(loader, filename, options);

            rangeReader = controllers.ImageConverter.sliceRangeReader(loader, options);
            source = rangeReader.open(filename);
            testCase.assertNotEmpty(source, sprintf('%s must be read in parts', filename));
            testCase.verifyEqual(source.depth, 9, filename);
            testCase.verifyEqual(size(whole, 4), 9, filename);
            for range = {[1 1], [3 5], [9 9], [2 9]}
                first = range{1}(1); last = range{1}(2);
                testCase.verifyEqual(rangeReader.read(source, first, last), whole(:, :, :, first:last), ...
                    sprintf('%s, slices %d-%d', filename, first, last));
            end
        end

        function verifyRefused(testCase, filename, mode, reader, options)
            if nargin < 3; mode = 'Standard'; end
            if nargin < 4; reader = 'Default'; end
            if nargin < 5; options = testCase.LoaderOptions; end
            loader = testCase.createLoader(filename, mode, reader, options);
            testCase.verifyEmpty(loader.openSliceRange(filename, options), filename);
        end

        function img = loadSection(testCase, filename, mode)
            % rows 3-12, columns 2-9, slices 4-6, as handleCustomSections sets them
            loader = testCase.createLoader(filename, mode, 'Default', testCase.LoaderOptions);
            [imginfo, files] = loader.loadMetadata({filename}, testCase.LoaderOptions);
            files.yMin = 3; files.yMax = 12; files.xMin = 2; files.xMax = 9; files.zMin = 4; files.zMax = 6;
            files.xyStep = 1; files.height = 10; files.width = 8; files.noLayers = 3;
            img = loader.loadImages(files, imginfo, testCase.LoaderOptions);
        end
    end
end
