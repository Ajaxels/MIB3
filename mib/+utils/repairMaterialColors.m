function [colors, numberOfRepairedRows] = repairMaterialColors(colors)
% REPAIRMATERIALCOLORS - give random colors to runs of black rows in a material color table.
%
% Syntax:
%   .. code-block:: matlab
%
%      [colors, numberOfRepairedRows] = utils.repairMaterialColors(colors)
%
% A material color table grown by indexed assignment, ``colors(n, :) = rand(1, 3)``
% with ``n`` beyond the next row, is padded by MATLAB with ``[0 0 0]`` rows. Every
% material that falls into the padding is drawn in black over the image and looks
% missing. Opening the Preferences dialog copies the colors of the current model into
% ``preferences.Colors.ModelMaterialColors`` (``home_Callbacks``, and
% ``setDefaultColorPalette('current2default')`` does the same), and those preferences
% are saved on exit, so one padded model used to spread the padding to every model
% that later took its colors from the preferences - for example a BigData label store
% without its own color metadata, where only material 1 stayed visible.
%
% Padding is recognised as **two or more consecutive** pure black rows; each row of
% such a run gets a random color. A single black row is kept, since it can be a color
% chosen on purpose in the Preferences dialog. Rows that are only dark are never
% touched: the test is exact equality to ``[0 0 0]``.
%
% Input Arguments:
%   - **colors** - [N x 3 double] RGB colors, values 0-1, one row per material. Anything
%     that is not an N x 3 numeric matrix (including ``[]``) is returned unchanged.
%
% Output Arguments:
%   - **colors** - [N x 3 double] the same table with every run of black rows recolored
%   - **numberOfRepairedRows** - [double] number of rows that were recolored, 0 when the
%     table had no run of black rows
%
% Usage:
%   **Example 1** - repair the default palette of the model materials
%
%   .. code-block:: matlab
%
%      obj.preferences.Colors.ModelMaterialColors = ...
%          utils.repairMaterialColors(obj.preferences.Colors.ModelMaterialColors);
%
% See also: core.MibDataset.addMaterial, models.MibModel.setDefaultColorPalette

numberOfRepairedRows = 0;
if ~isnumeric(colors) || ~ismatrix(colors) || size(colors, 2) ~= 3 || size(colors, 1) < 2
    return;
end

isBlack = ~any(colors, 2);
% a black row belongs to a run of two or more when a neighbour is black as well
isInBlackRun = isBlack & ([isBlack(2:end); false] | [false; isBlack(1:end-1)]);
numberOfRepairedRows = nnz(isInBlackRun);
if numberOfRepairedRows == 0; return; end

colors(isInBlackRun, :) = rand(numberOfRepairedRows, 3);
end
