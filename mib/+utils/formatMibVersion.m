function versionText = formatMibVersion(versionNumeric)
% FORMATMIBVERSION - Show a numeric MIB version in the form users see.
%
% Syntax:
%   .. code-block:: matlab
%
%      versionText = utils.formatMibVersion(versionNumeric)
%
% The inverse of :func:`utils.getMibVersionNumberic` for releases. Numeric
% versions are ``year.MMNN`` (release ``year.MM``, build number ``NN``, see
% :func:`utils.getMibVersion`): the build ``2027.0158`` is shown as
% ``'2027.01.58'``, ``2027.0105`` as ``'2027.01.05'``, and a release (build
% ``00``) or an older month release such as ``2026.10`` as ``'2026.10'``. Month
% and build number keep two digits, as written in ``getMibVersion``.
%
% Needed because the first line of the version files on mib.helsinki.fi stays
% numeric (``2027.0158``) for MIB 2026.10/2026.11, which read it with
% ``str2double``; newer MIB shows it to the user in the dotted form.
%
% Input Arguments:
%   - **versionNumeric** - [double] numeric MIB version, ``year.MMNN`` or
%     ``year.MM``
%
% Output Arguments:
%   - **versionText** - [char] the version as shown to the user; ``'NaN'`` for
%     ``NaN``; a value with more than four decimals (a legacy beta number) is
%     printed with four decimals unchanged. MIB2 numbers such as ``2.909`` are
%     not ``year.MMNN`` and come out wrong (``'2.90.90'``); MIB3 never shows them
%
% Usage:
%   **Example 1** - display the version read from a version file
%
%   .. code-block:: matlab
%
%      versionNumeric = utils.getMibVersionNumberic(['ver. ' firstLine ' /']);
%      disp(utils.formatMibVersion(versionNumeric));   % 2027.01.58
%
% See also: utils.getMibVersionNumberic, utils.getMibVersion

arguments (Input)
    versionNumeric (1,1) double
end

arguments (Output)
    versionText (1,:) char
end

if isnan(versionNumeric)
    versionText = 'NaN';
    return;
end

numericText = sprintf('%.4f', versionNumeric);   % '2027.0158'
if abs(str2double(numericText) - versionNumeric) > 1e-9
    versionText = numericText;   % not a year.MMNN number, e.g. a beta
    return;
end
year = floor(versionNumeric);
monthBuild = numericText(end-3:end);
month = str2double(monthBuild(1:2));
buildNumber = str2double(monthBuild(3:4));
if buildNumber == 0
    versionText = sprintf('%d.%02d', year, month);
else
    versionText = sprintf('%d.%02d.%02d', year, month, buildNumber);
end

end
