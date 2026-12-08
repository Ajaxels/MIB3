function manualReassertMouse(obj)
% MANUALREASSERTMOUSE - Take the mouse of the image view for the Manual session (again).
%
% Syntax:
%   .. code-block:: matlab
%
%      manualReassertMouse(obj)
%
% Private helper of the Manual mode (see :meth:`Manual_Alignment`). Installs on
% the image document:
%
%   - ``WindowButtonDownFcn`` - :meth:`manualButtonDown`
%   - ``WindowButtonMotionFcn`` - the document's own ``gui_WinMouseMotionFcn``
%     (status bar, cursor), then :func:`manualUpdateRoiBox`
%   - ``WindowScrollWheelFcn`` - **Shift + wheel** resizes the Shift+click area
%     (``obj.manualSettings.roiSize``, x1.25 per notch, wheel up = larger,
%     16 px to the smaller image side or 2048 px; pixels of the level on screen
%     for BigData, see :meth:`manualCorrelate`) while the area can be used,
%     and stores it in ``sessionSettings.Alignment.Manual``; everything else
%     goes to the document's ``gui_ScrollWheelFcn`` (slices, zoom). Shift +
%     wheel normally browses slices in larger steps; in the session the box
%     is on screen while Shift is held, so the wheel sizes it instead
%
% MIB reinstalls its own handlers after every refresh
% (``MibController.updateGuiWidgets``) and at the end of a pan
% (``MibImageDocument.gui_WindowButtonUpFcn``), so this is called again from
% both places - the problem ``InstanceEditor.reassertPickMode`` solves. A drag
% switches the wheel off and puts this handler back on release. No-op without
% a session.

% Updates
%

if isempty(obj.manual) || ~isvalid(obj.manual.imageDocument); return; end
imageDocument = obj.manual.imageDocument;
hFig = imageDocument.UIFigure;
hFig.WindowButtonDownFcn = @(~, ~) obj.manualButtonDown();
hFig.WindowButtonMotionFcn = @(~, ~) motion(obj, imageDocument);
hFig.WindowScrollWheelFcn = @(~, eventData) scrollWheel(obj, imageDocument, eventData);
hFig.Pointer = 'crosshair';
end

% =========================================================================
function motion(obj, imageDocument)
imageDocument.gui_WinMouseMotionFcn();
manualUpdateRoiBox(obj);
end

% =========================================================================
function scrollWheel(obj, imageDocument, eventData)
if isempty(obj.manual) || ~any(strcmp(obj.mibController.currentModifier, 'shift')) || ...
        ~isfield(obj.manual.graphics, 'roiBox') || ~isgraphics(obj.manual.graphics.roiBox) || ...
        strcmp(obj.manual.graphics.roiBox.Visible, 'off')
    imageDocument.gui_ScrollWheelFcn(eventData);
    return;
end
scaleXY = [1 1];      % the size is in pixels of the level on screen (BigData)
if isfield(obj.manual.texture, 'levelScaleXY'); scaleXY = obj.manual.texture.levelScaleXY; end
maxSize = floor(min([2048, obj.manual.width / scaleXY(1), obj.manual.height / scaleXY(2)]));
newSize = round(obj.manualSettings.roiSize * 1.25 ^ (-eventData.VerticalScrollCount));
obj.manualSettings.roiSize = min(max(newSize, 16), max(16, maxSize));
obj.mibModel.sessionSettings.Alignment.Manual = obj.manualSettings;
manualUpdateRoiBox(obj);
searchRadius = obj.manualSettings.searchRadius;
if searchRadius <= 0; searchRadius = ceil(obj.manualSettings.roiSize / 2); end
obj.manual.message = sprintf('Correlation area %d px, search radius %d px.', obj.manualSettings.roiSize, searchRadius);
obj.manualRender(false);
end
