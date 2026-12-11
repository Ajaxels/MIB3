function objectColors = varyObjectColors(baseColors, objectNumbers)
% VARYOBJECTCOLORS - Give each object its own shade of a base color.
%
% Syntax:
%   .. code-block:: matlab
%
%      objectColors = utils.varyObjectColors(baseColors, objectNumbers)
%
% Input Arguments:
%   - **baseColors** - [N x 3] RGB 0-1, the color each object starts from
%     (its material or object class color), one row per object
%   - **objectNumbers** - [N x 1] numeric, the index of each object
%
% Output Arguments:
%   - **objectColors** - [N x 3] RGB 0-1
%
% Objects of one material or class stay recognisable by their hue, while
% neighbouring objects differ: in HSV the hue is kept and the saturation and
% value are moved by up to +-0.30 and +-0.25. The offsets come from the R2
% low-discrepancy sequence of the object index (``mod(0.5 + k * a, 1)`` with
% the two R2 constants), so objects with nearby indices get clearly different
% shades and the same index always gets the same color - recoloring twice
% gives the same picture. Grays (saturation below 0.05) keep their
% saturation; saturation is kept at 0.2 or above and value at 0.35 or above,
% so no object turns white or black.
%
% Used by controllers.Annotations (``Material color variation`` of the
% conversion to indexed objects), core.ObjectClasses.paintColorTable and the
% Membrane instances plugin (``Seed color variation`` in its
% ``seedMaterialColors``). A change here recolors the results of all three.
%
% Example:
%   .. code-block:: matlab
%
%      colors = utils.varyObjectColors(repmat([0 0.8 0], 3, 1), [1; 2; 3]);   % three greens

objectNumbers = double(reshape(objectNumbers, [], 1));
objectColors = baseColors;
if isempty(baseColors); return; end
hsvColors = rgb2hsv(baseColors);
saturationOffset = mod(0.5 + objectNumbers * 0.7548776662466927, 1);   % R2 sequence, 0-1
valueOffset = mod(0.5 + objectNumbers * 0.5698402909980532, 1);
isColored = hsvColors(:, 2) >= 0.05;                                      % grays keep their saturation
saturation = hsvColors(:, 2) + 0.30 * (2 * saturationOffset - 1);
hsvColors(isColored, 2) = min(1, max(0.2, saturation(isColored)));
hsvColors(:, 3) = min(1, max(0.35, hsvColors(:, 3) + 0.25 * (2 * valueOffset - 1)));
objectColors = hsv2rgb(hsvColors);
end
