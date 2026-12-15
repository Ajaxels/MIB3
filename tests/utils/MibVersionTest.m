classdef MibVersionTest < matlab.unittest.TestCase
% MIBVERSIONTEST - utils.getMibVersionNumberic, utils.formatMibVersion, utils.getMibVersion.
%
% Versions "2027.01.58" (release 2027.01, build 58) are numerically year.MMNN
% (2027.0158), the same number older MIB stored for its numeric previews, so the
% order of every version ever released and of the versions saved in mib3.mat is
% kept. The first line of the website version files stays numeric for MIB
% 2026.10/11.
%
% See also: utils.getMibVersionNumberic, utils.formatMibVersion, utils.getMibVersion

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})
        function buildIsYearMonthBuild(testCase)
            versionNumeric = utils.getMibVersionNumberic('ver. 2026.12.11 / 11.12.2026');
            % bit-identical to the numeric form older MIB wrote to mib3.mat,
            % so the == branch of initializePreferences still applies
            testCase.verifyEqual(versionNumeric, str2double('2026.1211'));
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2027.01.58 / 03.04.2027'), str2double('2027.0158'));
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2027.1.5 / 05.01.2027'), str2double('2027.0105'));
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2027.01.05 / 05.01.2027'), str2double('2027.0105'));
            % a release is build 00 and equals the month form
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2027.01.00 / 15.01.2027'), ...
                utils.getMibVersionNumberic('ver. 2027.01 / 15.01.2027'));
        end

        function olderFormsAreUnchanged(testCase)
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2026.10 / 04.10.2026'), 2026.10);
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2026.0922 / 22.09.2026'), 2026.0922);
            testCase.verifyEqual(utils.getMibVersionNumberic('ver. 2.909 / 06.08.2024'), 2.909);
        end

        function versionsKeepTheirOrder(testCase)
            % release 2027.01.00, its development builds, then the next release
            ordered = {'ver. 2026.0922 /', 'ver. 2026.10 /', 'ver. 2026.11 /', 'ver. 2026.11.43 /', ...
                'ver. 2026.12 /', 'ver. 2026.12.01 /', 'ver. 2026.12.10 /', 'ver. 2026.12.99 /', ...
                'ver. 2027.01.00 /', 'ver. 2027.01.01 /', 'ver. 2027.01.58 /', 'ver. 2027.05.00 /', ...
                'ver. 2027.10.01 /'};
            numbers = cellfun(@utils.getMibVersionNumberic, ordered);
            testCase.verifyTrue(all(diff(numbers) > 0), mat2str(numbers, 8));
        end

        function websiteFirstLineInBothForms(testCase)
            % checkForUpdate/UpdateCheck wrap line 1 of mib3_*.txt like this
            numericLine = utils.getMibVersionNumberic(['ver. ' '2027.0158' ' /']);
            dottedLine = utils.getMibVersionNumberic(['ver. ' '2027.01.58' ' /']);
            testCase.verifyEqual(numericLine, dottedLine);
            % the file is unreachable: dialog falls back to a text without a version
            testCase.verifyTrue(isnan(utils.getMibVersionNumberic(['ver. ' '' ' /'])));
        end

        function malformedVersionIsNaN(testCase)
            for versionText = ["2026.13.1", "2026.12.100", "2026.12.x", "2026.12.1.5", "2026.12.1.5.1"]
                versionNumeric = utils.getMibVersionNumberic(char("ver. " + versionText + " /"));
                testCase.verifyTrue(isnan(versionNumeric), versionText);
            end
        end

        function formatIsTheInverse(testCase)
            testCase.verifyEqual(utils.formatMibVersion(str2double('2026.1211')), '2026.12.11');
            testCase.verifyEqual(utils.formatMibVersion(str2double('2026.1201')), '2026.12.01');
            testCase.verifyEqual(utils.formatMibVersion(str2double('2027.0105')), '2027.01.05');
            testCase.verifyEqual(utils.formatMibVersion(str2double('2027.0100')), '2027.01');
            testCase.verifyEqual(utils.formatMibVersion(2026.10), '2026.10');
            testCase.verifyEqual(utils.formatMibVersion(NaN), 'NaN');
            for versionText = ["2026.12.01", "2026.12.30", "2027.01.05", "2027.01.58", "2026.10"]
                versionNumeric = utils.getMibVersionNumberic(char("ver. " + versionText + " /"));
                testCase.verifyEqual(utils.formatMibVersion(versionNumeric), char(versionText));
            end
        end

        function getMibVersionReturnsTheNumber(testCase)
            [mibVersion, versionText] = utils.getMibVersion();
            testCase.verifyEqual(utils.getMibVersionNumberic(mibVersion), ...
                utils.getMibVersionNumberic(['ver. ' versionText ' /']));
            testCase.verifyEmpty(regexp(versionText, '\s', 'once'));
            testCase.verifyFalse(isnan(utils.getMibVersionNumberic(mibVersion)));
        end
    end
end
