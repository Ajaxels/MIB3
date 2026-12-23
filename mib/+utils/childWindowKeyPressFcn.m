function childWindowKeyPressFcn(controller, hWidget, hData)
% CHILDWINDOWKEYPRESSFCN - Shared keyboard shortcut handler for child dialog controllers.
%
% Syntax:
%
%   .. code-block:: matlab
%
%      childWindowKeyPressFcn(controller, hWidget, hData)
%
% Provides a safe subset of MIB keyboard shortcuts that work correctly
% in child dialog windows (ObjectClassesEditor, DisplayAdjust, etc.) without
% requiring a handle to MibController.  Reads the user's KeyShortcuts
% preferences so custom bindings are respected.  A window where all MIB
% shortcuts should work forwards its keys with the ``KeyPressEvent`` of
% MibModel instead, see ``controllers.Quantification.figureKeyPress``.
%
% Currently supported actions:
%   - Undo/Redo last action - calls mibModel.undo() + fires ShowImage
%
% Additionally handles Escape independently of KeyShortcuts:
%   - Escape - calls controller.closeWindow() if the method exists
%
% Input Arguments:
%   - **controller** - handle to the child controller; must have a ``.mibModel`` property
%   - **hWidget** - the UIFigure that fired the event (passed by WindowKeyPressFcn)
%   - **hData** - KeyData event object with ``.Key`` and ``.Modifier`` fields
%
% Usage:
%
%   **Example 1** - wire in a child controller's ``addCallbacks``
%
%   .. code-block:: matlab
%
%      obj.view.gui.WindowKeyPressFcn = @(h,d) utils.childWindowKeyPressFcn(obj, h, d);
%

% Updates
%

if isempty(hData) || ~isprop(hData, 'Key') || isempty(hData.Key); return; end

% Skip if the focused component is an edit field or text area
focusedComp = hWidget.CurrentObject;
if ~isempty(focusedComp) && isprop(focusedComp, 'Type') && ...
        ismember(focusedComp.Type, {'uieditfield', 'uinumericeditfield', 'uitextarea', 'uispinner'})
    return;
end

char = lower(hData.Key);
modifier = hData.Modifier;

% --- Escape: close the dialog (independent of KeyShortcuts) ---
if strcmp(char, 'escape')
    if ismethod(controller, 'closeWindow')
        controller.closeWindow();
    end
    return;
end

% --- Match against user's KeyShortcuts table ---
if ~isvalid(controller) || ~isprop(controller, 'mibModel'); return; end
mibModel = controller.mibModel;
KeyShortcuts = mibModel.preferences.KeyShortcuts;

ActionId = utils.findKeyShortcut(KeyShortcuts, char, modifier);
if isempty(ActionId); return; end

% --- Handle whitelisted actions ---
switch KeyShortcuts.Action{ActionId}
    case 'Undo/Redo last action'
        if ~mibModel.Backup.enableSwitch; return; end
        if mibModel.Backup.prevUndoIndex == 0; return; end
        mibModel.undo();
        notify(mibModel, 'ShowImage');
end
end
