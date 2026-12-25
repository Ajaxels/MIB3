classdef GetDownsampledSizeTest < matlab.unittest.TestCase
    % Tests for deepmib.getDownsampledSize: size of an image after "Image downsampling"
    % of DeepMIB prediction.

    methods (TestClassSetup)
        function addMibPath(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function factorKeepsAspectRatio(testCase)
            % only the first factor is used; Z changes only for 3D networks
            options = GetDownsampledSizeTest.settings('Downsampling factor', true, [2 5 7], []);
            [newSize, factor] = deepmib.getDownsampledSize([101 200 30], 3, options);
            testCase.verifyEqual(newSize, [51 100 15]);
            testCase.verifyEqual(factor, 2);
            testCase.verifyEqual(deepmib.getDownsampledSize([101 200 30], 2, options), [51 100 30]);
            testCase.verifyEqual(deepmib.getDownsampledSize([101 200 30], 2.5, options), [51 100 30]);
        end

        function separateFactors(testCase)
            % the factors are [x y z], the size is [y x z]
            options = GetDownsampledSizeTest.settings('Downsampling factor', false, [2 4 3], []);
            [newSize, factor] = deepmib.getDownsampledSize([400 200 30], 3, options);
            testCase.verifyEqual(newSize, [100 100 10]);
            testCase.verifyEqual(factor, 3);
        end

        function imageSizeFitsInside(testCase)
            options = GetDownsampledSizeTest.settings('Image size', true, [2 2 2], [768 1024]);
            [newSize, factor] = deepmib.getDownsampledSize([4608 3456 1], 2, options);
            testCase.verifyEqual(newSize, [1024 768 1]);
            testCase.verifyEqual(factor, 4.5);
            testCase.verifyEqual(deepmib.getDownsampledSize([4000 2000 1], 2, options), [1024 512 1]);     % tall
            testCase.verifyEqual(deepmib.getDownsampledSize([1536 3072 1], 2, options), [384 768 1]);      % wide
            testCase.verifyEqual(deepmib.getDownsampledSize([512 384 1], 2, options), [1024 768 1]);       % enlarged
            testCase.verifyEqual(deepmib.getDownsampledSize([2048 1536 20], 3, options), [1024 768 10]);   % depth follows XY
        end

        function imageSizeWithoutAspectRatio(testCase)
            options = GetDownsampledSizeTest.settings('Image size', false, [2 2 4], [500 700]);
            testCase.verifyEqual(deepmib.getDownsampledSize([1400 2000 20], 2, options), [700 500 20]);
            testCase.verifyEqual(deepmib.getDownsampledSize([1400 2000 20], 3, options), [700 500 5]);
        end

        function sizeIsAtLeastOnePixel(testCase)
            options = GetDownsampledSizeTest.settings('Downsampling factor', true, [10 10 10], []);
            testCase.verifyEqual(deepmib.getDownsampledSize([100 3 2], 3, options), [10 1 1]);
        end
    end

    methods (Static, Access = private)
        function options = settings(mode, keepAspectRatio, factor, imageSize)
            options = struct('Mode', mode, 'KeepAspectRatio', keepAspectRatio, 'Factor', factor, 'ImageSize', imageSize);
        end
    end
end
