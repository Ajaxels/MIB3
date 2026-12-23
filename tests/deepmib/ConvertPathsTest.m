classdef ConvertPathsTest < matlab.unittest.TestCase
    % Tests of deepmib.convertAbsoluteToRelativePath and its reverse, used for the directories in DeepMIB configs.
    % The cases with forward slashes and different network servers never returned before December 2026, so saving
    % of a config stopped responding.

    properties (TestParameter)
        % {absolute path, directory of the config, expected relative path}
        paths = struct( ...
            'SameDir', {{'C:\a\b\net.mibDeep', 'C:\a\b', '[RELATIVE]\net.mibDeep'}}, ...
            'ParentDir', {{'C:\a\x\net.mibDeep', 'C:\a\b\c', '[RELATIVE]\..\..\x\net.mibDeep'}}, ...
            'CommonRootOnly', {{'C:\q\net.mibDeep', 'C:\a\b', '[RELATIVE]\..\..\q\net.mibDeep'}}, ...
            'OtherDrive', {{'D:\q\n', 'C:\a', 'D:\q\n'}}, ...
            'ForwardSlashes', {{'C:\a\b\net.mibDeep', 'C:/a/b', '[RELATIVE]\net.mibDeep'}}, ...
            'SameShare', {{'\\srv1\d\n', '\\srv1\d\e\f', '[RELATIVE]\..\..\n'}}, ...
            'OtherServer', {{'\\srv1\d\n', '\\srv2\e\f', '\\srv1\d\n'}});
    end

    methods (TestClassSetup)
        function addMibPath(testCase)
            testCase.assumeTrue(ispc, 'the paths of this test are Windows paths');
            mibPath = fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))), 'mib');
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(mibPath));
        end
    end

    methods (Test)
        function convertAndRestore(testCase, paths)
            relativePath = deepmib.convertAbsoluteToRelativePath(paths{1}, paths{2}, '[RELATIVE]');
            testCase.verifyEqual(relativePath, paths{3});
            configDir = strrep(paths{2}, '/', '\');
            testCase.verifyEqual(deepmib.convertRelativeToAbsolutePath(relativePath, configDir, '[RELATIVE]'), paths{1});
        end
    end
end
