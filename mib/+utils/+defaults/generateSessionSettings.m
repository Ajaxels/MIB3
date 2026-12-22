function sessionSettings = generateSessionSettings()
% GENERATESESSIONSETTINGS - Generate the default MIB session settings structure.
%
% Syntax:
%   .. code-block:: matlab
%
%      sessionSettings = generateSessionSettings()
%
% Input Arguments:
%   - **mibPath** - path to MIB installation directory
%
% Output Arguments:
%   - **sessionSettings** - struct with default session settings for MIB
%
% Usage:
%
%   **Example 1** - initialise session settings at startup
%
%   .. code-block:: matlab
%
%      obj.mibModel.sessionSettings = utils.defaults.generateSessionSettings();
%

%% Define session settings structure
% define default parameters for filters
sessionSettings.prevCursorCoordinate = 0; % previous coordinate of mouse over the image axes to calculate mouse travel distance

% add CLAHE to session settings
sessionSettings.CLAHE.Mode = 'Current stack (3D)';
sessionSettings.CLAHE.NumTiles = [8 8];
sessionSettings.CLAHE.ClipLimit = 0.01;
sessionSettings.CLAHE.NBins = 256;
sessionSettings.CLAHE.Distribution = 'uniform';
sessionSettings.CLAHE.Alpha = 0.4;

% content-aware fill session settings
sessionSettings.contentAwareFill.Method      = 'inpaintCoherent';
sessionSettings.contentAwareFill.DatasetType = 'Shown slice (2D)';
sessionSettings.contentAwareFill.Mask        = 'selection';
sessionSettings.contentAwareFill.Radius      = 9;
sessionSettings.contentAwareFill.SmoothingFactor = 4;
sessionSettings.contentAwareFill.FillOrder   = 'gradient';

% NOTE: sessionSettings.stitching is deliberately absent. The Stitching dialog
% writes it on close and reads it on open (controllers.Stitching), so seeding
% defaults here would duplicate its BatchOpt defaults and the two would drift.

% NOTE: sessionSettings.stitchingInspector is absent for the same reason - the
% seam inspector writes it on close and reads it on open
% (controllers.StitchingInspector.storeSessionSettings / restoreSessionSettings);
% its defaults are the mlapp's and addCallbacks'.

% NOTE: sessionSettings.stitchInstances2Dto3D is absent for the same reason - the
% 2D-to-3D instance stitching dialog owns it, writing it after a run and reading
% it back to reopen on the last values. One key, shared by both entry points
% (models.MibModel.stitchModelInstances and controllers.MibDeep.mergeInstancesTo3D),
% because they show the same dialog for the same algorithm.

% NOTE: sessionSettings.Saving is absent for the same reason - the settings dialogs
% shown while saving images, models and masks own it. The savers keep their answers in
% .Saving.(layerType).(dialogName) (io.savers.BaseSaver.recallDialogSettings /
% storeDialogSettings), models.MibModel.saveImage the pyramid level in .Saving.PyramidLevel.

% add physical pixel size in meters
pixelsPerInch = get(0, 'ScreenPixelsPerInch');
sessionSettings.metersPerPixel = 0.0254/pixelsPerInch;

% NOTE: the "do not show again" registry moved to a persistent location:
% preferences.DoNotShowDialogs (see utils.defaults.generatePreferences), so the
% choice survives across sessions.
% The one exception is kept here, for this session only: the notice shown when
% a change of a locked layer is refused (models.MibModel.showLockedNotice),
% fields .LockedImage and .LockedLabels. A lock is a per-session safety net,
% so silencing its notice must not outlive the session either.
sessionSettings.DoNotShowDialogs = struct();
% throttle of that notice: .isOpen while it is shown, .closedAt = tic when it closed
sessionSettings.LockedNotice = struct('isOpen', false, 'closedAt', []);

end
