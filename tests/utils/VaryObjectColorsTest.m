classdef VaryObjectColorsTest < matlab.unittest.TestCase
% VARYOBJECTCOLORSTEST - Tests for utils.varyObjectColors, the per-object shade of a base color.
%
% The shade keeps the hue, differs between neighbouring indices, is the same
% for the same index, keeps grays gray and never reaches black.
%
% See also: utils.varyObjectColors, core.ObjectClasses.paintColorTable

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})

        function neighboursDifferButKeepTheHue(testCase)
            green = [0.1 0.8 0.2];
            colors = utils.varyObjectColors(repmat(green, 4, 1), (101:104)');
            testCase.verifySize(colors, [4 3]);
            testCase.verifyEqual(size(unique(round(colors, 6), 'rows'), 1), 4, 'each object has its own shade');
            hues = rgb2hsv(colors);
            baseHue = rgb2hsv(green);
            testCase.verifyEqual(hues(:, 1), repmat(baseHue(1), 4, 1), 'AbsTol', 1e-9);
        end

        function theSameIndexGetsTheSameShade(testCase)
            first = utils.varyObjectColors([0.9 0.2 0.2; 0.9 0.2 0.2], [7 7]);
            testCase.verifyEqual(first(1, :), first(2, :));
            again = utils.varyObjectColors([0.9 0.2 0.2], 7);
            testCase.verifyEqual(again, first(1, :));
        end

        function graysStayGrayAndNothingTurnsBlack(testCase)
            colors = utils.varyObjectColors(repmat([0.02 0.02 0.02; 0.5 0.5 0.5], 50, 1), (1:100)');
            hsvColors = rgb2hsv(colors);
            testCase.verifyLessThan(max(hsvColors(:, 2)), 0.05, 'grays keep their saturation');
            testCase.verifyGreaterThanOrEqual(min(hsvColors(:, 3)), 0.35 - 1e-9);
        end

        function anEmptyListGivesAnEmptyList(testCase)
            testCase.verifyEmpty(utils.varyObjectColors(zeros(0, 3), zeros(0, 1)));
        end
    end
end
