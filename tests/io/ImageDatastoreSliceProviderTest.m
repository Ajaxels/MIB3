classdef ImageDatastoreSliceProviderTest < matlab.unittest.TestCase
% IMAGEDATASTORESLICEPROVIDERTEST - Unit tests for io.savers.ImageDatastoreSliceProvider.
%
% Wraps an imageDatastore (one Z-slice per file, or volumes) so a streaming saver
% can pull slices on demand. Used by ImageConverter to feed Zarr3Saver.saveStream when the
% native (zarrMex) backend writes a Zarr v3 pyramid.

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Static)
        function ds = writeStack(folder, vol)
            % Write each Z-slice of vol [H W D] or [H W C D] as a numbered file.
            if ndims(vol) == 3
                D = size(vol, 3);
                for z = 1:D
                    imwrite(vol(:, :, z), fullfile(folder, sprintf('s_%02d.tif', z)));
                end
            else
                D = size(vol, 4);
                for z = 1:D
                    imwrite(vol(:, :, :, z), fullfile(folder, sprintf('s_%02d.tif', z)));
                end
            end
            ds = imageDatastore(folder, 'FileExtensions', '.tif');
        end

        function ds = writeVolumes(folder, volumes)
            % Write each [H W C Z] array of the cell volumes as a numbered .mat file,
            % read back whole as controllers.ImageConverter.readWithLoader returns a volume.
            for fileIndex = 1:numel(volumes)
                volume = volumes{fileIndex};
                save(fullfile(folder, sprintf('v_%02d.mat', fileIndex)), 'volume', '-v7.3');   % matFileSlices reads parts
            end
            ds = imageDatastore(folder, 'FileExtensions', '.mat', ...
                'ReadFcn', @(filename) getfield(load(filename), 'volume'));
        end

        function depth = matFileDepth(filename)
            % Slices of a file written by writeVolumes, from its variable size.
            details = whos('-file', filename, 'volume');
            depth = 1;
            if numel(details.size) >= 4; depth = details.size(4); end
        end

        function source = openMatFile(filename, canRead)
            % What a range reader returns for a file: [] = single image, or to be read whole.
            source = [];
            depth = ImageDatastoreSliceProviderTest.matFileDepth(filename);
            if depth > 1 && canRead(filename); source = struct('filename', filename, 'depth', depth); end
        end

        function block = matFileSlices(source, first, last)
            % Slices first..last of a file written by writeVolumes, as [H W C n].
            fileContents = matfile(source.filename);
            block = fileContents.volume(:, :, :, first:last);
        end

        function rangeReader = matRangeReader(canRead)
            % A range reader over writeVolumes files; canRead(filename) decides per file.
            rangeReader = struct('open', @(filename) ImageDatastoreSliceProviderTest.openMatFile(filename, canRead), ...
                'read', @ImageDatastoreSliceProviderTest.matFileSlices);
        end

        function ds = withoutWholeReads(ds)
            % The datastore with a reader that fails: the provider must not read a file whole.
            ds.ReadFcn = @(filename) error('test:wholeRead', 'The file was read whole: %s', filename);
        end
    end

    methods (Test, TestTags = {'Unit'})

        function grayscale_sizeAndSlices(testCase)
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            vol = reshape(uint8(mod(0:5*6*4-1, 251) + 1), [5 6 4]);   % [H W D]
            ds  = ImageDatastoreSliceProviderTest.writeStack(tmp.Folder, vol);

            provider = io.savers.ImageDatastoreSliceProvider(ds);

            testCase.verifyEqual(provider.OutputSize, [5 6 4 1 1]);
            testCase.verifyEqual(provider.DataClass, 'uint8');
            testCase.verifyEqual(provider.NumSlices, 4);
            testCase.verifyEqual(provider.NumChannels, 1);

            slice = provider.getSlice(2, 1);
            testCase.verifyEqual(size(slice), [5 6]);
            testCase.verifyEqual(slice, vol(:, :, 2), 'slice 2 must equal source file 2');
        end

        function rgb_channelsExposed(testCase)
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            vol = reshape(uint8(mod(0:4*4*3*3-1, 251) + 1), [4 4 3 3]);   % [H W C D]
            ds  = ImageDatastoreSliceProviderTest.writeStack(tmp.Folder, vol);

            provider = io.savers.ImageDatastoreSliceProvider(ds);

            testCase.verifyEqual(provider.OutputSize, [4 4 3 3 1]);
            testCase.verifyEqual(provider.NumChannels, 3);
            slice = provider.getSlice(1, 1);
            testCase.verifyEqual(size(slice), [4 4 3]);
            testCase.verifyEqual(slice, vol(:, :, :, 1));
        end

        function oneVolume_slicesAlongZ(testCase)
            % a single volume file is Z, not channels (it was written as C = depth)
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            volume = reshape(uint8(mod(0:5*6*1*7-1, 251)), [5 6 1 7]);   % [H W C Z]
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {volume});

            provider = io.savers.ImageDatastoreSliceProvider(ds);

            testCase.verifyEqual(provider.OutputSize, [5 6 7 1 1]);
            testCase.verifyEqual(provider.LargestFileDepth, 7);
            testCase.verifyFalse(provider.SupportsRowReads);
            for z = [1 4 7 2]   % out of order too: a released volume is read again
                testCase.verifyEqual(provider.getSlice(z, 1), volume(:, :, :, z), sprintf('slice %d', z));
            end
        end

        function folderOfVolumes_concatenatedInFileOrder(testCase)
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            first  = reshape(uint16(1:4*3*2*3), [4 3 2 3]);          % 3 slices, 2 channels
            second = reshape(uint16(1000 + (1:4*3*2*5)), [4 3 2 5]); % 5 slices
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {first, second});
            expected = cat(4, first, second);

            withCount = io.savers.ImageDatastoreSliceProvider(ds, @ImageDatastoreSliceProviderTest.matFileDepth);
            byReading = io.savers.ImageDatastoreSliceProvider(ds);

            for provider = {withCount, byReading}
                testCase.verifyEqual(provider{1}.OutputSize, [4 3 8 2 1]);
                testCase.verifyEqual(provider{1}.LargestFileDepth, 5);
                for z = 1:8
                    testCase.verifyEqual(provider{1}.getSlice(z, 1), expected(:, :, :, z), sprintf('slice %d', z));
                end
            end
        end

        function volumeAfterSingleImages_errors(testCase)
            % the first file sets single images: a later volume must not be cut to its first slice
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, ...
                {zeros(4, 4, 'uint8'), zeros(4, 4, 1, 3, 'uint8')});

            provider = io.savers.ImageDatastoreSliceProvider(ds);

            testCase.verifyEqual(provider.NumSlices, 2);
            testCase.verifyError(@() provider.getSlice(2, 1), 'io:ImageDatastoreSliceProvider:depthMismatch');
        end

        function timeSeries_refused(testCase)
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {zeros(4, 4, 1, 3, 2, 'uint8')});

            testCase.verifyError(@() io.savers.ImageDatastoreSliceProvider(ds), ...
                'io:ImageDatastoreSliceProvider:timeSeries');
        end

        function volumesReadInParts_neverReadWhole(testCase)
            % with a range reader a volume is read slice by slice or slab by slab, never whole
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            first  = reshape(uint16(1:5*4*2*3), [5 4 2 3]);           % 3 slices, 2 channels
            second = reshape(uint16(1000 + (1:5*4*2*6)), [5 4 2 6]);  % 6 slices
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {first, second});
            ds = ImageDatastoreSliceProviderTest.withoutWholeReads(ds);
            expected = cat(4, first, second);

            provider = io.savers.ImageDatastoreSliceProvider(ds, @ImageDatastoreSliceProviderTest.matFileDepth, ...
                ImageDatastoreSliceProviderTest.matRangeReader(@(filename) true));

            testCase.verifyTrue(provider.ReadsVolumesInParts);
            testCase.verifyEqual(provider.OutputSize, [5 4 9 2 1]);
            testCase.verifyEqual(provider.DataClass, 'uint16');
            for z = [1 9 4 2]   % single slices, out of order
                testCase.verifyEqual(provider.getSlice(z, 1), expected(:, :, :, z), sprintf('slice %d', z));
            end
        end

        function readAhead_slabAcrossFilesServedFromTheBlock(testCase)
            % readAhead reads the slab once; the slices then come from the block, not the files
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            first  = reshape(uint8(1:5*4*1*3), [5 4 1 3]);
            second = reshape(uint8(100 + (1:5*4*1*6)), [5 4 1 6]);
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {first, second});
            ds = ImageDatastoreSliceProviderTest.withoutWholeReads(ds);
            expected = cat(4, first, second);
            provider = io.savers.ImageDatastoreSliceProvider(ds, @ImageDatastoreSliceProviderTest.matFileDepth, ...
                ImageDatastoreSliceProviderTest.matRangeReader(@(filename) true));

            provider.readAhead(2, 6, 1, 5);   % slices 2-3 of the first file, 1-3 of the second
            delete(fullfile(tmp.Folder, '*.mat'));   % any read now fails
            for z = 2:6
                testCase.verifyEqual(provider.getSlice(z, 1), expected(:, :, :, z), sprintf('slice %d', z));
            end

            provider.readAhead();   % released: a slice is read from the file again, which is gone
            testCase.verifyError(@() provider.getSlice(4, 1), ?MException);
        end

        function rangeReaderRefusesFile_readWhole(testCase)
            % a volume the range reader refuses (e.g. compressed) is read whole, as before
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            first  = reshape(uint8(1:4*3*1*3), [4 3 1 3]);
            second = reshape(uint8(50 + (1:4*3*1*4)), [4 3 1 4]);
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {first, second});
            expected = cat(4, first, second);

            provider = io.savers.ImageDatastoreSliceProvider(ds, @ImageDatastoreSliceProviderTest.matFileDepth, ...
                ImageDatastoreSliceProviderTest.matRangeReader(@(filename) endsWith(filename, 'v_01.mat')));

            testCase.verifyFalse(provider.ReadsVolumesInParts, 'one volume is read whole');
            provider.readAhead(1, 7, 1, 4);
            for z = 1:7
                testCase.verifyEqual(provider.getSlice(z, 1), expected(:, :, :, z), sprintf('slice %d', z));
            end
        end

        function rangeReaderWithoutDepthFcn(testCase)
            % the depth of a volume read in parts comes from the range reader
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            volume = reshape(uint8(1:4*3*1*3), [4 3 1 3]);
            ds = ImageDatastoreSliceProviderTest.writeVolumes(tmp.Folder, {volume});
            ds = ImageDatastoreSliceProviderTest.withoutWholeReads(ds);

            provider = io.savers.ImageDatastoreSliceProvider(ds, [], ...
                ImageDatastoreSliceProviderTest.matRangeReader(@(filename) true));

            testCase.verifyEqual(provider.NumSlices, 3);
            testCase.verifyEqual(provider.getSlice(2, 1), volume(:, :, :, 2));
        end

    end
end
