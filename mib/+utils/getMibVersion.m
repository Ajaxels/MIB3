function [mibVersion, versionText] = getMibVersion()
% GETMIBVERSION - The version string of this MIB installation.
%
% Syntax:
%   .. code-block:: matlab
%
%      mibVersion = getMibVersion()
%      [mibVersion, versionText] = getMibVersion()
%
% This is the single place where the version is written down. ``mib3.m`` passes
% the returned string to :class:`models.MibModel` and
% :class:`controllers.MibController`, and it is also the default value of the
% ``mibVersion`` argument of the ``MibModel`` constructor, so a model built
% outside the application (tests, scripts) reports the same version as the
% application itself. The deployment scripts (``deployment/deploymentScript_*.m``,
% ``deployment/packageMsix_Win.m``) read ``versionText`` from here too, so the
% compiled exe, the installer and the Microsoft Store package carry the same
% number as the running MIB.
%
% .. warning::
%
%    Keeping a second copy of the string anywhere is a bug. The numeric form
%    (:func:`utils.getMibVersionNumberic`) is compared against the version
%    recorded in ``mib3.mat`` to decide how the saved preferences are restored:
%    when the saved version is **newer** than the running one, neither branch of
%    that comparison applies and the saved preferences are silently dropped in
%    favour of the defaults. A stale duplicate of this string therefore makes
%    MIB ignore the user's own preferences, see
%    :func:`models.MibModel.initializePreferences`.
%
% ATTENTION! it is important to have the version number between "ver." and "/"
%
% - Syntax since 2026.12: a release is ``year.MM``, followed by the build date
%   (``ver. 2027.01 / 15.01.2027``). Every development build or fix until the
%   next release adds a running two-digit build number ``NN`` (01-99),
%   ``year.MM.NN`` (``ver. 2027.01.58 / 03.04.2027``); the next release is
%   again without it (``2027.05``). A release written as ``2027.01.00`` is the
%   same version as ``2027.01``. The version need not match the date. Numerically
%   ``2027.01.58`` is ``2027.0158``, see :func:`utils.getMibVersionNumberic`;
%   it must grow with every build, because the Microsoft Store refuses a
%   package version that is not higher than the last upload, and at most 99
%   builds fit between two releases.
% - Older month releases: ``ver. 2026.10 / 04.10.2026``
%
% Output Arguments:
%   - **mibVersion** - [char] version of MIB, for example
%     ``'ver. 2027.01.58 / 03.04.2027'``
%   - **versionText** - [char] only the number between ``ver.`` and ``/``, for
%     example ``'2027.01.58'``; used as the version of the compiled exe and of
%     the installers
%
% Usage:
%   **Example 1** - the numeric version used for the preferences comparison
%
%   .. code-block:: matlab
%
%      versionNumeric = utils.getMibVersionNumberic(utils.getMibVersion());
%
%   **Example 2** - the version for the deployment scripts
%
%   .. code-block:: matlab
%
%      [~, VERSION] = utils.getMibVersion();   % '2027.01.58'
%
% See also: utils.getMibVersionNumberic, utils.formatMibVersion, models.MibModel,
% models.MibModel.initializePreferences

arguments (Output)
    mibVersion (1,:) char
    versionText (1,:) char
end

% ATTENTION! it is important to have the version number between "ver." and "/"
% Syntax: 
% "ver. 2026.12 / 30.12.2026" for the releases as 2026.12, then
% "ver. 2026.12.51 / 15.01.2027" for the development updates of release 2026.12 
%       Website update check version: mib3_*.txt -> 2026.1251

% This is the ONLY place where the version string may be edited: mib3.m, the
% default value of the mibVersion argument of models.MibModel and the deployment
% scripts all read it from here, and a second copy that falls behind makes MIB
% discard the preferences saved by the newer version (see
% models.MibModel.initializePreferences)

mibVersion = 'ver. 2026.12 / 30.12.2026';

versionStart = strfind(mibVersion, 'ver.');
versionEnd = strfind(mibVersion, '/');
versionText = strtrim(mibVersion(versionStart(1)+4:versionEnd(1)-1));

end
