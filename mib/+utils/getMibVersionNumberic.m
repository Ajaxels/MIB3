function mibVersionNumeric = getMibVersionNumberic(mibVersionString)
% GETMIBVERSIONNUMBERIC - Get MIB version as a numeric value from a version string.
%
% Syntax:
%
%   .. code-block:: matlab
%
%      mibVersionNumeric = getMibVersionNumberic(mibVersionString)
%
% The version is the text between ``'ver.'`` and ``'/'``. Three release forms and
% the legacy beta form are supported:
%
% - Release and build (since 2026.12): ``'ver. 2027.01.58 / 03.04.2027'`` -
%   ``year.MM`` of the release and ``NN``, the build number: ``00`` for the
%   release itself, then a running number for every development build until the
%   next release (see :func:`utils.getMibVersion`). It is mapped to
%   ``year.MMNN``, here ``2027.0158``, built as text and read with ``str2double``
%   so that the value is bit-identical to the one older MIB stored for
%   ``'2027.0158'``. Months 1-9 may be written with or without the leading zero.
% - Month release: ``'ver. 2026.10 / 04.10.2026'`` - read as is, ``2026.10``,
%   which equals the release ``2026.10.00``.
% - Numeric form: ``'ver. 2026.0922 / 22.09.2026'`` - read as is; the same
%   number as ``2026.09.22``. The first line of the version files on
%   mib.helsinki.fi stays in this numeric form, because MIB 2026.10 and 2026.11
%   read it with ``str2double`` and would get ``NaN`` from ``2027.01.58``, never
%   seeing an update.
% - Beta (legacy MIB2 form, not used since 2026.12):
%   ``'ver. 2.909 (beta 07) / 06.08.2024'`` - version minus
%   ``0.01 - beta / 10000``. That offset is a whole month in ``year.MMNN``
%   numbering (``2026.12 (beta 4)`` equals ``2026.11.04``), so betas would need a
%   new offset below one build before they are used again.
%
% A version whose parts are not whole numbers, or whose month is not 1-12, or
% whose build number is not 0-99, gives ``NaN``, like a malformed number does.
%
% Ordering: ``2026.11 < 2026.12 = 2026.12.00 < 2026.12.01 < 2026.12.30 < 2027.01.00``.
%
% Input Arguments:
%   - **mibVersionString** - [char] MIB version string as defined in ``mib3.m``
%
% Output Arguments:
%   - **mibVersionNumeric** - [double] numeric representation of the MIB version
%
% Usage:
%
%   **Example 1** - parse a release version string
%
%   .. code-block:: matlab
%
%      ver = utils.getMibVersionNumberic('ver. 2025.12 / 05.12.2025');
%
%   **Example 2** - parse a development build; ``ver`` is 2027.0158
%
%   .. code-block:: matlab
%
%      ver = utils.getMibVersionNumberic('ver. 2027.01.58 / 03.04.2027');
%
%   **Example 3** - parse the first line of a version file on the website
%
%   .. code-block:: matlab
%
%      ver = utils.getMibVersionNumberic(['ver. ' firstLine ' /']);
%
%   **Example 4** - parse a beta version string
%
%   .. code-block:: matlab
%
%      ver = utils.getMibVersionNumberic('ver. 2025.11 (beta 4) / 04.11.2025');
%

arguments (Input)
    mibVersionString (1,:) char
end

arguments (Output)
    mibVersionNumeric (1,1) double
end

index1 = strfind(mibVersionString, 'ver.');
index2 = strfind(mibVersionString, '/');

% look for beta keyword
% expected syntax "ver. 2.909 (beta 04) / 06.08.2024"
%                 'ver. 2025.11 (beta 4) / 04.11.2025'
index3 = strfind(mibVersionString, 'beta');

if isempty(index3) % release, no beta
    versionText = strtrim(mibVersionString(index1+4:index2-1));
    versionParts = str2double(strsplit(versionText, '.'));
    if numel(versionParts) == 3
        % year.month.build -> year.MMNN, via text so that the double
        % equals str2double of the numeric form stored by older MIB
        isValid = all(versionParts == round(versionParts)) && ...
            versionParts(2) >= 1 && versionParts(2) <= 12 && ...
            versionParts(3) >= 0 && versionParts(3) <= 99;
        if isValid
            mibVersionNumeric = str2double(sprintf('%d.%02d%02d', versionParts));
        else
            mibVersionNumeric = NaN;
        end
    else
        mibVersionNumeric = str2double(versionText);
    end
else % for beta version mibVersionNumeric is calculated as the version - beta/10000
    index4 = strfind(mibVersionString, ')');
    
    % % print the beta version as string:
    % sprintf('%s', str2double(mibVersionString(index1+4:index3-2)) - ...
    %    (.01 - str2double(mibVersionString(index3+4:index4-1))/10000))

    mibVersionNumeric = ...
        str2double(mibVersionString(index1+4:index3-2)) - ...
        (.01 - str2double(mibVersionString(index3+4:index4-1))/10000);
        
end

end
