function manualStop(obj, reason)
% MANUALSTOP - End the Manual alignment session and give the image view back.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.manualStop()
%      obj.manualStop(reason)
%
% Deletes the overlay, the session listeners and the drag in progress, and
% restores what :meth:`Manual_Alignment` took over: ``WindowButtonDownFcn``,
% ``WindowButtonMotionFcn`` and ``Pointer`` of the image document, the axes
% ``SortMethod``, ``disableSegmentation``, the ``keyPressOverride`` (only while
% it is still this controller's), the texts of the Continue (``Apply``) and
% Close (``Cancel``) buttons, and the dataset's ``image.viewPort``
% (``session.savedViewPort``: contrast set in the Display dialog during the
% session was for the overlay only; skipped when the dataset was replaced or
% its channel count changed), refreshing an open Display dialog. The
% collected pair transforms are dropped - :meth:`manualApply` calls this only
% after it has written them. Safe to call without a session.
%
% Input Arguments:
%   - **reason** *(optional)* - [char] shown in a message box when the session
%     ends without being applied (dataset replaced, another algorithm selected).
%     Default ``''`` = no message.

% Updates
%

if nargin < 2; reason = ''; end
if isempty(obj.manual); return; end
session = obj.manual;
obj.manual = [];     % first: the listeners and callbacks below must see no session

if ~isempty(session.drag)
    % detach the drag handlers; they test obj.manual and stop at once
    hFig = session.imageDocument.UIFigure;
    if isvalid(hFig)
        hFig.WindowButtonUpFcn = [];
    end
end
if isfield(session, 'listeners')
    for listenerIndex = 1:numel(session.listeners)
        if ~isempty(session.listeners{listenerIndex}); delete(session.listeners{listenerIndex}); end
    end
end
graphicsNames = {'refGroup', 'movGroup'};
for nameIndex = 1:numel(graphicsNames)
    if isfield(session.graphics, graphicsNames{nameIndex}) && isgraphics(session.graphics.(graphicsNames{nameIndex}))
        delete(session.graphics.(graphicsNames{nameIndex}));
    end
end
if isfield(session, 'banner') && ~isempty(session.banner) && isvalid(session.banner)
    delete(session.banner);
end
if isfield(session.saved, 'axes') && isgraphics(session.saved.axes)
    session.saved.axes.SortMethod = session.saved.SortMethod;
end

imageDocument = session.imageDocument;
if isvalid(imageDocument) && isvalid(imageDocument.UIFigure)
    hFig = imageDocument.UIFigure;
    hFig.WindowButtonDownFcn = @(~, ~) imageDocument.gui_WindowButtonDownFcn();
    hFig.WindowButtonMotionFcn = @(~, ~) imageDocument.gui_WinMouseMotionFcn();
    hFig.WindowScrollWheelFcn = @(~, eventdata) imageDocument.gui_ScrollWheelFcn(eventdata);
    hFig.Pointer = session.saved.Pointer;
end
obj.mibModel.disableSegmentation = session.saved.disableSegmentation;
% contrast changed in the Display dialog during the session was for the overlay only
if ~isempty(session.savedViewPort) && numel(obj.mibModel.I) >= session.id
    datasetImage = obj.mibModel.I{session.id}.image;
    if ~isequal(datasetImage.viewPort, session.savedViewPort) && ...
            numel(datasetImage.viewPort.min) == numel(session.savedViewPort.min)
        datasetImage.viewPort = session.savedViewPort;
        % an open Display dialog still shows the session values
        if ~isempty(obj.mibController) && isvalid(obj.mibController)
            displayIndex = find(strcmp(obj.mibController.childControllersIds, 'controllers.DisplayAdjust'), 1);
            if ~isempty(displayIndex) && displayIndex <= numel(obj.mibController.childControllers)
                try
                    obj.mibController.childControllers{displayIndex}.updateWidgets();
                catch
                    % the dialog is being closed; nothing to refresh
                end
            end
        end
    end
end
if ~isempty(obj.mibController) && isvalid(obj.mibController)
    override = obj.mibController.keyPressOverride;
    if ~isempty(override) && isequal(override.owner, obj)
        obj.mibController.keyPressOverride = [];
    end
end

if ~isempty(obj.view) && isvalid(obj.view.gui)
    if ~isempty(session.saved.continueText)
        obj.view.handles.continueBtn.Text = session.saved.continueText;
    end
    if ~isempty(session.saved.closeText)
        obj.view.handles.closeBtn.Text = session.saved.closeText;
    end
    if manualIsAlgorithm(obj.view.handles.Algorithm.Value)
        obj.algorithm_Callback();     % puts the instructions back into landmarkHelpText
    end
end
notify(obj.mibModel, 'ShowImage');

if ~isempty(reason)
    dlgOpt.MsgBoxOnly = true;
    dlgOpt.Icon = 'puffin_warning';
    dlgOpt.WindowStyle = 'modal';
    dlgOpt.HeaderLines = 2;
    parentFig = obj.mibModel.getProgressBarParent();
    if ~isempty(obj.view) && isvalid(obj.view.gui); parentFig = obj.view.gui; end
    utils.dlgs.inputUniversalDlg(parentFig, reason, {}, {}, 'Manual alignment', dlgOpt);
end
end
