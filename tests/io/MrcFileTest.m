classdef MrcFileTest < matlab.unittest.TestCase
% MRCFILETEST - io.MrcFile, io.loaders.ImodLoader and io.loaders.MrcVirtualLoader on synthetic MRC files.
%
% Every file is written by ``writeMrc`` below from a known stored array
% ``[nX nY nZ]``, so the expected MIB image is always
% ``flip(pagetranspose(stored), 1)`` - rows flipped, x/y swapped - and every
% assertion compares against that raw ground truth.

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

        function storedModesReadRawInMibOrientation(testCase)
            % modes 0, 1, 2, 6: raw read = stored values, rows flipped, x/y swapped
            rng(3);
            storedByMode = {0, uint8(randi([0 255], 37, 23, 5)); ...
                            1, int16(randi([-3000 3000], 37, 23, 5)); ...
                            2, single(randn(37, 23, 5)); ...
                            6, uint16(randi([0 65535], 37, 23, 5))};
            for caseIndex = 1:size(storedByMode, 1)
                [mode, stored] = storedByMode{caseIndex, :};
                filename = testCase.writeMrc(stored, mode);
                mrc = io.MrcFile(filename);
                pixels = mrc.read(Conversion=io.MrcFile.rawConversion());
                testCase.verifyEqual(pixels, MrcFileTest.toMib(stored), sprintf('mode %d', mode));
                testCase.verifyEqual([mrc.Header.nX mrc.Header.nY mrc.Header.nZ], [37 23 5]);
            end
        end

        function writeRoundTripsEveryClass(testCase)
            % class -> mode, and the raw read gives the written MIB image back
            rng(11);
            imagesByMode = {uint8(randi([0 255], 23, 37, 4)), 0; ...
                            int16(randi([-3000 3000], 23, 37, 4)), 1; ...
                            uint16(randi([0 65535], 23, 37, 4)), 6; ...
                            single(randn(23, 37, 4)), 2; ...
                            randn(23, 37, 4), 2; ...
                            rand(23, 37, 4) > 0.5, 0; ...
                            uint32(randi([0 60000], 23, 37, 4)), 6; ...
                            uint32(randi([0 4e6], 23, 37, 4)), 2};
            for caseIndex = 1:size(imagesByMode, 1)
                [mibImage, mode] = imagesByMode{caseIndex, :};
                label = sprintf('%s -> mode %d', class(mibImage), mode);
                filename = fullfile(testCase.TempDir, sprintf('written_%d.mrc', caseIndex));
                testCase.verifyTrue(io.MrcFile.write(filename, mibImage), label);
                mrc = io.MrcFile(filename);
                testCase.verifyEqual(mrc.Header.mode, mode, label);
                testCase.verifyEqual([mrc.Header.nX mrc.Header.nY mrc.Header.nZ], [37 23 4], label);
                pixels = mrc.read(Conversion=io.MrcFile.rawConversion());
                testCase.verifyEqual(double(pixels), double(single(mibImage)), label);
            end
        end

        function writeRefusesValuesWithoutAnExactMode(testCase)
            filename = fullfile(testCase.TempDir, 'huge.mrc');
            testCase.verifyError(@() io.MrcFile.write(filename, uint32([0 2^25])), 'io:MrcFile:valueRange');
            testCase.verifyError(@() io.MrcFile.write(filename, zeros(4, 4, 1, 3, 'uint8')), 'io:MrcFile:notGrayscale');
        end

        function writeIsIndependentOfTheSlabSize(testCase)
            rng(12);
            mibImage = uint16(randi([0 65535], 31, 17, 6));
            wholeFile = fullfile(testCase.TempDir, 'whole.mrc');
            slabFile = fullfile(testCase.TempDir, 'slabs.mrc');
            io.MrcFile.write(wholeFile, mibImage);
            io.MrcFile.write(slabFile, mibImage, SlabBytes=1);
            wholeBytes = MrcFileTest.fileBytes(wholeFile);
            slabBytes = MrcFileTest.fileBytes(slabFile);
            % the first label holds the time of writing, compare everything else
            labelBytes = 225:304;
            wholeBytes(labelBytes) = [];
            slabBytes(labelBytes) = [];
            testCase.verifyEqual(slabBytes, wholeBytes);
        end

        function writeStoresStatisticsAndPixelSize(testCase)
            mibImage = int16(reshape(-50:49, 10, 10, 1));
            filename = fullfile(testCase.TempDir, 'stats.mrc');
            io.MrcFile.write(filename, mibImage, PixelSizeA=[40 40 600], Labels={'second label'});
            header = io.MrcFile(filename).Header;
            testCase.verifyEqual([header.minDensity header.maxDensity header.meanDensity], [-50 49 -0.5]);
            testCase.verifyEqual(header.densityRMS, std(double(mibImage(:)), 1), 'RelTol', 1e-6);
            testCase.verifyEqual([header.cellDimensionX header.cellDimensionY header.cellDimensionZ], [400 400 600]);
            testCase.verifyEqual(strtrim(header.labels{2}), 'second label');
            testCase.verifyEqual(header.imodStamp, io.MrcFile.IMOD_STAMP);
        end

        function writeCancelLeavesNoFile(testCase)
            filename = fullfile(testCase.TempDir, 'cancelled.mrc');
            completed = io.MrcFile.write(filename, uint8(ones(8, 8, 5)), SlabBytes=1, ...
                CancelFcn=@() true);
            testCase.verifyFalse(completed);
            testCase.verifyFalse(isfile(filename));
        end

        function mibImage2mrcPixelSizeRoundTrips(testCase)
            % [H W 1 D] input, um pixel size -> ImodLoader reads both back
            mibImage = uint8(randi([0 255], 12, 9, 1, 4));
            filename = fullfile(testCase.TempDir, 'exported.mrc');
            options = struct('volumeFilename', filename, 'showWaitbar', false, ...
                'pixSize', struct('x', 0.004, 'y', 0.004, 'z', 0.06, 'units', 'um'));
            testCase.verifyEqual(io.mibImage2mrc(mibImage, options), 1);

            loader = io.loaders.ImodLoader(struct('waitbar', false, 'silentMode', true));
            [imginfo, files] = loader.loadMetadata({filename}, struct('waitbar', false));
            pixSize = imginfo{"pixSize"};
            testCase.verifyEqual([pixSize.x pixSize.y pixSize.z], [0.004 0.004 0.06], 'AbsTol', 1e-9);
            img = loader.loadImages(files, imginfo, struct('waitbar', false, 'silentMode', true));
            testCase.verifyEqual(img, squeeze(mibImage));
        end

        function mibImage2mrcBoundingBoxRoundTrips(testCase)
            % bounding-box minimum -> header origin (Angstrom, first-voxel convention) -> back
            filename = fullfile(testCase.TempDir, 'shifted.mrc');
            pixSize = struct('x', 0.004, 'y', 0.004, 'z', 0.06, 'units', 'um');
            boundingBox = [1.5, 1.5 + 8 * 0.004, -0.25, -0.25 + 11 * 0.004, 3, 3 + 3 * 0.06];
            options = struct('volumeFilename', filename, 'showWaitbar', false, ...
                'pixSize', pixSize, 'boundingBox', boundingBox);
            testCase.verifyEqual(io.mibImage2mrc(uint8(randi([0 255], 12, 9, 4)), options), 1);

            header = io.MrcFile(filename).Header;
            testCase.verifyEqual([header.xOrigin header.yOrigin header.zOrigin], [15000 -2500 30000], 'RelTol', 1e-6);
            testCase.verifyEqual(bitand(header.imodFlags, 4), 4);
            testCase.verifyEqual(MrcFileTest.loadedBoundingBox(filename), boundingBox, 'AbsTol', 1e-5);
        end

        function originSignFollowsTheImodFlag(testCase)
            % first-voxel coordinate: +origin without IMOD stamp or with imodFlags bit 2,
            % -origin for IMOD headers before 4.11 (bit 2 clear)
            stored = uint8(zeros(10, 8, 2));
            originA = [2000 -500 1000];
            cases = {[], 1; 4, 1; 0, -1};
            for caseIndex = 1:size(cases, 1)
                [imodFlags, sign] = cases{caseIndex, :};
                filename = testCase.writeMrc(stored, 0, ImodFlags=imodFlags, OriginA=originA);
                boundingBox = MrcFileTest.loadedBoundingBox(filename);
                testCase.verifyEqual(boundingBox([1 3 5]), sign * originA / 10000, 'AbsTol', 1e-9, ...
                    sprintf('imodFlags %s', mat2str(imodFlags)));
            end
        end

        function rangesAndStepEqualIndexingTheFullImage(testCase)
            rng(5);
            stored = int16(randi([-500 500], 41, 29, 9));
            filename = testCase.writeMrc(stored, 1);
            mrc = io.MrcFile(filename);
            full = mrc.read(Conversion=io.MrcFile.rawConversion());

            part = mrc.read(ZRange=[3 7], YRange=[4 20], XRange=[10 33], Conversion=io.MrcFile.rawConversion());
            testCase.verifyEqual(part, full(4:20, 10:33, 3:7));

            stepped = mrc.read(ZRange=[2 2], YRange=[2 27], XRange=[1 41], XYStep=3, ...
                Conversion=io.MrcFile.rawConversion());
            testCase.verifyEqual(stepped, full(2:3:27, 1:3:41, 2));

            slabbed = mrc.read(SlabBytes=1, Conversion=io.MrcFile.rawConversion());   % one section per fread
            testCase.verifyEqual(slabbed, full);
        end

        function int16IsShiftedByTheHeaderMinimum(testCase)
            stored = int16(reshape(-1000:1000 - 1, 50, 40, 1));
            filename = testCase.writeMrc(stored, 1);
            img = io.MrcFile(filename).read();
            testCase.verifyClass(img, 'uint16');
            testCase.verifyEqual(img, uint16(int32(MrcFileTest.toMib(stored)) + 1000));
        end

        function int16WithoutStatisticsIsShiftedLosslessly(testCase)
            % DMAX < DMIN: statistics undetermined -> +32768, no scan
            stored = int16(reshape(-1000:1000 - 1, 50, 40, 1));
            filename = testCase.writeMrc(stored, 1, DensityRange=[0 -1]);
            mrc = io.MrcFile(filename);
            testCase.verifyFalse(mrc.defaultConversion().needsScan);
            testCase.verifyEqual(mrc.read(), uint16(int32(MrcFileTest.toMib(stored)) + 32768));
        end

        function nonNegativeInt16KeepsItsValues(testCase)
            % a range 1000..1200 must not be squeezed into uint8 and clipped
            stored = int16(1000 + randi([0 200], 20, 10, 2));
            filename = testCase.writeMrc(stored, 1);
            img = io.MrcFile(filename).read();
            testCase.verifyClass(img, 'uint16');
            testCase.verifyEqual(img, uint16(MrcFileTest.toMib(stored)));
        end

        function normalisedFloatKeepsItsGreyLevels(testCase)
            % regression: a mean-0 sd-1 tomogram became ~10 grey levels
            rng(6);
            stored = single(randn(64, 64, 2));
            filename = testCase.writeMrc(stored, 2);
            img = io.MrcFile(filename).read();
            testCase.verifyClass(img, 'uint16');
            testCase.verifyGreaterThan(numel(unique(img)), 3000);
            [lowest, highest] = bounds(double(img(:)));
            testCase.verifyEqual([lowest highest], [0 65535], 'AbsTol', 1);
        end

        function floatCountsKeepTheirIntegerPart(testCase)
            stored = single(reshape(100:100 + 2999, 50, 60, 1) + 0.7);
            filename = testCase.writeMrc(stored, 2);
            img = io.MrcFile(filename).read();
            testCase.verifyEqual(img, uint16(fix(MrcFileTest.toMib(stored))));
        end

        function floatWithoutStatisticsIsScanned(testCase)
            stored = single(reshape(linspace(-5, 5, 2000), 50, 40, 1));
            filename = testCase.writeMrc(stored, 2, DensityRange=[0 0]);
            mrc = io.MrcFile(filename);
            testCase.verifyTrue(mrc.defaultConversion().needsScan);
            img = mrc.read();
            [lowest, highest] = bounds(double(img(:)));
            testCase.verifyEqual([lowest highest], [0 65535], 'AbsTol', 1);
        end

        function floatDropAboveUint16KeepsCountsInUint32(testCase)
            stored = single(reshape(linspace(0, 200000, 600), 30, 20, 1) + 0.4);
            filename = testCase.writeMrc(stored, 2);
            conversion = io.MrcFile.floatConversion(0, 200000.4, 'drop');
            testCase.verifyEqual(conversion.outputClass, 'uint32');
            img = io.MrcFile(filename).read(Conversion=conversion);
            testCase.verifyEqual(img, uint32(fix(MrcFileTest.toMib(stored))));
        end

        function floatSeriesSharesOneConversion(testCase)
            % two float files with different ranges are stretched with one mapping,
            % so the same density gets the same grey level in both
            first = single(reshape(linspace(-1, 1, 600), 30, 20, 1));
            second = single(reshape(linspace(0, 3, 600), 30, 20, 1));
            filenames = {testCase.writeMrc(first, 2), testCase.writeMrc(second, 2)};
            loader = io.loaders.ImodLoader(struct('waitbar', false, 'silentMode', true));
            [imginfo, files] = loader.loadMetadata(filenames, struct('waitbar', false));
            img = loader.loadImages(files, imginfo, struct('waitbar', false, 'silentMode', true));

            testCase.verifyClass(img, 'uint16');
            scale = 65535 / 4;      % combined range -1 .. 3
            expected = cat(3, uint16((MrcFileTest.toMib(first) + 1) * scale), ...
                uint16((MrcFileTest.toMib(second) + 1) * scale));
            testCase.verifyEqual(double(img), double(expected), 'AbsTol', 1);
        end

        function bigEndianFile(testCase)
            stored = int16(reshape(-300:299, 30, 20, 1));
            filename = testCase.writeMrc(stored, 1, Endianness='ieee-be');
            mrc = io.MrcFile(filename);
            testCase.verifyEqual(mrc.Endianness, 'ieee-be');
            testCase.verifyEqual(mrc.read(Conversion=io.MrcFile.rawConversion()), MrcFileTest.toMib(stored));
        end

        function extendedHeaderIsSkipped(testCase)
            stored = uint8(randi([0 255], 16, 12, 3));
            filename = testCase.writeMrc(stored, 0, ExtendedBytes=1000, ExtType='SERI');
            mrc = io.MrcFile(filename);
            testCase.verifyEqual(mrc.DataOffset, 2024);
            testCase.verifyEqual(mrc.Header.extType, 'SERI');
            testCase.verifyEqual(mrc.read(), MrcFileTest.toMib(stored));
        end

        function signedBytesFromImodFlagAreShifted(testCase)
            signedValues = int8(reshape(-128:127, 16, 16, 1));
            stored = typecast(signedValues(:), 'uint8');
            stored = reshape(stored, 16, 16, 1);
            filename = testCase.writeMrc(stored, 0, ImodFlags=1, DensityRange=[-128 127]);
            mrc = io.MrcFile(filename);
            testCase.verifyTrue(mrc.IsSignedByte);
            expected = uint8(int16(MrcFileTest.toMib(signedValues)) + 128);
            testCase.verifyEqual(mrc.read(), expected);
        end

        function float16IsDecoded(testCase)
            % 0, 1, -2, 0.5, 65504 (max), 2^-24 (smallest subnormal), Inf, NaN
            bits = uint16([0 15360 49152 14336 31743 1 31744 32256]);
            expected = single([0 1 -2 0.5 65504 2^-24 Inf NaN]);
            stored = reshape(bits, 8, 1, 1);
            filename = testCase.writeMrc(stored, 12, DensityRange=[-2 65504]);
            pixels = io.MrcFile(filename).read(Conversion=io.MrcFile.rawConversion());
            testCase.verifyEqual(pixels(:).', expected);
        end

        function rgbHasThreeChannels(testCase)
            rng(7);
            channels = uint8(randi([0 255], 3, 10, 6, 2));            % [rgb x y z]
            filename = testCase.writeMrc(channels, 16, Dimensions=[10 6 2]);
            mrc = io.MrcFile(filename);
            testCase.verifyEqual(mrc.Colors, 3);
            img = mrc.read();
            testCase.verifySize(img, [6 10 2 3]);
            for channel = 1:3
                testCase.verifyEqual(img(:, :, :, channel), MrcFileTest.toMib(squeeze(channels(channel, :, :, :))));
            end
        end

        function fourBitIsUnpackedLowNibbleFirst(testCase)
            % 5 pixels per row -> 3 bytes per row, the last high nibble is padding
            pixelValues = uint8(randi([0 15], 5, 4, 1));
            padded = [pixelValues; zeros(1, 4, 'uint8')];
            packed = bitor(padded(1:2:end, :), bitshift(padded(2:2:end, :), 4));
            filename = testCase.writeMrc(packed, 101, Dimensions=[5 4 1]);
            img = io.MrcFile(filename).read();
            testCase.verifyEqual(img, MrcFileTest.toMib(pixelValues));
        end

        function unsupportedFilesAreRefused(testCase)
            complexFile = testCase.writeMrc(single(zeros(8, 4, 1)), 4, Dimensions=[4 4 1]);
            testCase.verifyError(@() io.MrcFile(complexFile), 'io:MrcFile:unsupportedMode');

            swappedAxes = testCase.writeMrc(uint8(zeros(4, 4, 1)), 0, AxisOrder=[3 2 1]);
            testCase.verifyError(@() io.MrcFile(swappedAxes), 'io:MrcFile:axisOrder');

            truncated = testCase.writeMrc(uint8(zeros(4, 4, 1)), 0, Dimensions=[4 4 2]);
            testCase.verifyError(@() io.MrcFile(truncated), 'io:MrcFile:truncated');
        end

        function cancelReturnsEmpty(testCase)
            filename = testCase.writeMrc(uint8(zeros(8, 8, 4)), 0);
            img = io.MrcFile(filename).read(CancelFcn=@() true);
            testCase.verifyEmpty(img);
        end

        function imodLoaderReadsOnlyTheCustomSection(testCase)
            % regression: z 3-4 used to return sections 1-2, the XY crop the top-left corner
            rng(8);
            stored = int16(randi([-100 100], 30, 20, 6));
            filename = testCase.writeMrc(stored, 1);
            loader = io.loaders.ImodLoader(struct('waitbar', false, 'silentMode', true));
            [imginfo, files] = loader.loadMetadata({filename}, struct('waitbar', false));
            files.xMin = 5; files.xMax = 24; files.yMin = 3; files.yMax = 18;
            files.zMin = 3; files.zMax = 4; files.xyStep = 2;
            files.width = 10; files.height = 8; files.noLayers = 2;
            img = loader.loadImages(files, imginfo, struct('waitbar', false, 'silentMode', true));

            % range <= 200 values -> uint8, shifted by the header (= data) minimum
            expected = uint8(int32(MrcFileTest.toMib(stored)) - int32(min(stored(:))));
            testCase.verifyEqual(img, expected(3:2:18, 5:2:24, 3:4));
        end

        function imodLoaderPixelSizeFromCellAndSampling(testCase)
            filename = testCase.writeMrc(uint8(zeros(10, 8, 4)), 0, PixelSizeA=[40 40 600]);
            loader = io.loaders.ImodLoader(struct('waitbar', false));
            imginfo = loader.loadMetadata({filename}, struct('waitbar', false));
            pixSize = imginfo{"pixSize"};
            testCase.verifyEqual([pixSize.x pixSize.y pixSize.z], [0.004 0.004 0.06], 'AbsTol', 1e-9);
        end

        function virtualSetupAndRegionReads(testCase)
            rng(9);
            stored = int16(randi([-2000 2000], 40, 30, 7));
            filename = testCase.writeMrc(stored, 1);
            loader = io.loaders.ImodLoader(struct('waitbar', false, 'datasetMode', 'Virtual'));
            [imginfo, files] = loader.loadMetadata({filename}, struct('waitbar', false));
            [paths, imginfo] = loader.loadImages(files, imginfo, struct('waitbar', false));

            testCase.verifyEqual(paths, {filename});
            virtualInfo = imginfo{"Virtual"};
            testCase.verifyEqual(virtualInfo.objectType, {'mrc'});
            testCase.verifyEqual(virtualInfo.readerId, ones(7, 1));

            regionLoader = io.loaders.MrcVirtualLoader(filename, virtualInfo.seriesName{1});
            block = regionLoader.readRegion([5 25], [11 30], 2, 3, 1, [1 1], 'uint16');
            standard = io.MrcFile(filename).read();
            testCase.verifyEqual(block, standard(5:25, 11:30, 2:4));

            regionLoader.close();   % a closed loader reopens on the next read
            testCase.verifyEqual(regionLoader.readRegion([1 30], [1 40], 7, 1, 1, [1 1], 'uint16'), standard(:, :, 7));
        end

        function virtualImageServesSlicesThroughGetData(testCase)
            rng(10);
            stored = uint16(randi([0 65535], 24, 18, 5));
            filename = testCase.writeMrc(stored, 6);
            loader = io.loaders.ImodLoader(struct('waitbar', false, 'datasetMode', 'Virtual'));
            [imginfo, files] = loader.loadMetadata({filename}, struct('waitbar', false));
            [paths, imginfo] = loader.loadImages(files, imginfo, struct('waitbar', false));

            virtualImage = core.MibVirtualImage(paths, imginfo);
            testCase.addTeardown(@() virtualImage.closeVirtualDataset());
            slab = virtualImage.getData('image', 3, 1, struct('z', [2 4], 'y', [3 10], 'x', [5 20], ...
                'showWaitbar', false));
            expected = MrcFileTest.toMib(stored);
            testCase.verifyEqual(squeeze(slab), expected(3:10, 5:20, 2:4));
        end
    end

    methods (Static, Access = private)
        function bytes = fileBytes(filename)
            % FILEBYTES - Whole file as a uint8 column.
            fileId = fopen(filename, 'r');
            bytes = fread(fileId, Inf, '*uint8');
            fclose(fileId);
        end

        function mibImage = toMib(stored)
            % TOMIB - Stored [x y z] -> MIB [row col z], rows flipped (MRC rows run bottom-up).
            mibImage = flip(pagetranspose(stored), 1);
        end

        function boundingBox = loadedBoundingBox(filename)
            % LOADEDBOUNDINGBOX - Bounding box ImodLoader puts into ImageDescription.
            loader = io.loaders.ImodLoader(struct('waitbar', false, 'silentMode', true));
            imginfo = loader.loadMetadata({filename}, struct('waitbar', false));
            description = imginfo{'ImageDescription'};
            boundingBox = sscanf(extractAfter(description, 'BoundingBox'), '%f', 6)';
        end
    end

    methods (Access = private)
        function filename = writeMrc(testCase, stored, mode, options)
            % WRITEMRC - Write a minimal MRC2014 file from stored samples.
            %
            % ``stored`` is written as is, x fastest; ``Dimensions`` overrides
            % NX NY NZ for packed modes (16, 101) and the refusal cases.
            arguments
                testCase
                stored
                mode (1,1) double
                options.Dimensions = []
                options.DensityRange = []
                options.Endianness char = 'ieee-le'
                options.ExtendedBytes (1,1) double = 0
                options.ExtType char = '    '
                options.ImodFlags = []
                options.AxisOrder (1,3) double = [1 2 3]
                options.PixelSizeA (1,3) double = [10 10 10]
                options.OriginA (1,3) double = [0 0 0]
            end
            dimensions = options.Dimensions;
            if isempty(dimensions)
                dimensions = [size(stored, 1) size(stored, 2) size(stored, 3)];
            end
            densityRange = options.DensityRange;
            if isempty(densityRange)
                finiteValues = double(stored(isfinite(double(stored))));
                densityRange = [min(finiteValues) max(finiteValues)];
            end

            filename = [tempname(testCase.TempDir) '.mrc'];
            fileId = fopen(filename, 'w', options.Endianness);
            fwrite(fileId, [dimensions mode 0 0 0 dimensions], 'int32');            % 0-39
            fwrite(fileId, options.PixelSizeA .* dimensions, 'float32');             % CELLA
            fwrite(fileId, [90 90 90], 'float32');                                   % CELLB
            fwrite(fileId, options.AxisOrder, 'int32');                              % MAPC/R/S
            fwrite(fileId, [densityRange mean(densityRange)], 'float32');            % DMIN DMAX DMEAN
            fwrite(fileId, [0 options.ExtendedBytes], 'int32');                      % ISPG NSYMBT
            fwrite(fileId, zeros(1, 8, 'uint8'), 'uint8');                           % 96-103
            fwrite(fileId, options.ExtType(1:4), 'char');                            % EXTTYP 104
            fwrite(fileId, 20140, 'int32');                                          % NVERSION 108
            fwrite(fileId, zeros(1, 40, 'uint8'), 'uint8');                          % 112-151
            if isempty(options.ImodFlags)
                fwrite(fileId, [0 0], 'int32');                                      % no IMOD stamp
            else
                fwrite(fileId, [io.MrcFile.IMOD_STAMP options.ImodFlags], 'int32');
            end
            fwrite(fileId, zeros(1, 36, 'uint8'), 'uint8');                          % 160-195
            fwrite(fileId, options.OriginA, 'float32');                              % ORIGIN
            fwrite(fileId, 'MAP ', 'char');                                          % MAP 208
            if strcmp(options.Endianness, 'ieee-be')
                fwrite(fileId, uint8([17 17 0 0]), 'uint8');                         % MACHST
            else
                fwrite(fileId, uint8([68 68 0 0]), 'uint8');
            end
            fwrite(fileId, 0, 'float32');                                            % RMS
            fwrite(fileId, 1, 'int32');                                              % NLABL
            label = sprintf('%-80s', 'MrcFileTest synthetic file');
            fwrite(fileId, label, 'char');
            fwrite(fileId, zeros(1, 720, 'uint8'), 'uint8');                         % labels 2-10
            fwrite(fileId, zeros(1, options.ExtendedBytes, 'uint8'), 'uint8');
            switch class(stored)
                case 'single'; precision = 'float32';
                otherwise;     precision = class(stored);
            end
            fwrite(fileId, stored, precision);
            fclose(fileId);
        end
    end
end
