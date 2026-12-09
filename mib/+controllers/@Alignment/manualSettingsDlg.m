function manualSettingsDlg(obj)
% MANUALSETTINGSDLG - Settings dialog of the Manual alignment mode.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.manualSettingsDlg()
%
% Opened by ``previewFeaturesBtn`` while ``Algorithm = 'Manual'`` (the button
% then shows the settings icon, see :meth:`algorithm_Callback`). Edits
% ``obj.manualSettings``:
%
%   - ``.roiSize`` - [px] edge of the square compared by Shift+click
%     (:meth:`manualCorrelate`); also changed with Shift + mouse wheel in the
%     image view during a session (:func:`manualReassertMouse`). Limits 16-2048
%   - ``.searchRadius`` - [px] how far, per side, the match is searched from the
%     current position, i.e. the largest correction one Shift+click can make.
%     ``0`` = half of ``.roiSize`` (the 128 / 64 ratio of the Stitching
%     inspector): the user drags the slice roughly into place first, so the
%     remaining offset scales with the structure the box is sized to
%   - ``.minProminence`` - by how much the NCC of the best match must exceed
%     the best value outside the hill of that peak (``minProminence`` of
%     :func:`utils.stitch.localCorrelate`, which sizes the hill to the peak
%     width), default ``0.05``, limits 0-0.5; ``0`` switches the check off.
%     The check rejects repetitive content; lower it when two structures
%     match almost equally and the user still wants the best one. A wrong
%     snap is undone with Ctrl+Z. The minimum peak stays at 0.5
%   - ``.overlayMode`` - ``'Falsecolor'`` (reference green, moving magenta) or
%     ``'Blend'`` (both grey)
%
% The values are written to ``mibModel.sessionSettings.Alignment.Manual`` at
% once, so reopening the Alignment window restores them (RAM only, a restart
% of MIB returns to 128 / 0 / 0.05 / Falsecolor). A running session is re-rendered.

% Updates
%

settings = obj.manualSettings;
overlayModes = {'Falsecolor', 'Blend'};
overlayIndex = find(strcmp(overlayModes, settings.overlayMode), 1);
if isempty(overlayIndex); overlayIndex = 1; end

prompts = {
    sprintf('Size of the area compared by Shift+click, px\n(also Shift + mouse wheel while aligning)'), ...
    sprintf('Search radius, px: the largest shift one Shift+click can make\n(0 = half of the area size)'), ...
    sprintf(['Correlation threshold: how much better the best match must be than any other position\n' ...
    '(lower it when a good match is reported as weak; 0 = off)']), ...
    'Overlay colours'};
defAns = {
    struct('Spinner', true, 'Value', settings.roiSize, 'Limits', [16 2048], 'Step', 16, 'Round', true), ...
    struct('Spinner', true, 'Value', settings.searchRadius, 'Limits', [0 4096], 'Step', 8, 'Round', true), ...
    struct('Spinner', true, 'Value', settings.minProminence, 'Limits', [0 0.5], 'Step', 0.01, 'ValueDisplayFormat', '%.3f'), ...
    [overlayModes, {overlayIndex}]};
dlgOpt.WindowStyle = 'modal';
dlgOpt.LabelPosition = 'top';
dlgOpt.WindowWidth = 560;
dlgOpt.WindowHeight = 290;
dlgOpt.Icon = 'puffin_question';
answer = utils.dlgs.inputUniversalDlg(obj.view.gui, '', prompts, defAns, 'Manual alignment settings', dlgOpt);
if isempty(answer); return; end

obj.manualSettings.roiSize = answer{1};
obj.manualSettings.searchRadius = answer{2};
obj.manualSettings.minProminence = answer{3};
obj.manualSettings.overlayMode = answer{4};
obj.mibModel.sessionSettings.Alignment.Manual = obj.manualSettings;
if ~isempty(obj.manual)
    obj.manualRender(false);
end
end
