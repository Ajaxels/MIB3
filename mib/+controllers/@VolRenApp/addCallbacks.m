function addCallbacks(obj)
% ADDCALLBACKS - Assign the callbacks of the widgets of the *3D Controls* window.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.addCallbacks()
%
% Called from the constructor right after the view is created. Every callback of
% ``views.VolRenAppGUI`` is assigned here, so the mlapp keeps only its layout and
% ``startupFcn``; a callback that is still defined in the mlapp is overwritten.
%
% Callbacks that only forward to a method of this controller call that method with
% the event; the few with logic of their own are the local functions below:
%
% - :func:`sliceSliderChanging` - a slice slider being dragged sets its edit field
%   and moves the slice plane;
% - :func:`stepSlice` - the previous / next slice buttons: one slice, 10 with Shift,
%   the first / last slice with Ctrl (the modifier of this window,
%   ``obj.view.gui.CurrentModifier``, since the key presses of this window do not
%   reach ``MibController``);
% - :func:`setIsovalue` - the isovalue slider and edit field follow each other.
%
% Selecting the *Viewer* tab refreshes the camera fields (:meth:`updateCameraWidgets`),
% which are not updated while another tab is shown.

% Updates
%

handles = obj.view.handles;
obj.view.gui.CloseRequestFcn = @(~, ~) obj.closeWindow();
handles.Help.ValueChangedFcn = @(~, ~) obj.showHelp();
handles.topTabGroup.SelectionChangedFcn = @(~, event) topTabChanged(obj, event);

% menus
handles.menuFileMakeSnapshot.MenuSelectedFcn = @(~, ~) obj.makeSnapshop();
handles.menuFileMakeSpinMovie.MenuSelectedFcn = @(~, ~) obj.makeAnimation('spin');
handles.menuFileMakeAnimationMovie.MenuSelectedFcn = @(~, ~) obj.makeAnimation('timeline');
handles.AnimationeditorMenu.MenuSelectedFcn = @(~, ~) obj.startAnimationEditor();
handles.animationButton.ButtonPushedFcn = @(~, ~) obj.startAnimationEditor();
for menuName = {'menuDefaultView', 'menuXYview', 'menuXZview', 'menuYZview'}
    handles.(menuName{1}).MenuSelectedFcn = @(~, event) obj.menuChangeView(event);
end
for menuName = {'menuBackgroundColor', 'menuBackgroundGradientColor', 'menuBackgroundGradient'}
    handles.(menuName{1}).MenuSelectedFcn = @(~, event) obj.updateBackgroundColor(event);
end

% Viewer tab
cameraFields = {'cameraDistanceEdit', 'cameraZoomEdit', 'cameraPositionX', 'cameraPositionY', 'cameraPositionZ', ...
    'cameraTargetX', 'cameraTargetY', 'cameraTargetZ', 'cameraUpVectorX', 'cameraUpVectorY', 'cameraUpVectorZ'};
for fieldId = 1:numel(cameraFields)
    handles.(cameraFields{fieldId}).ValueChangedFcn = @(~, event) obj.updateCameraPosition(event);
end
for widgetName = {'showScaleBar', 'showOrientationAxes', 'showBox', 'AmbientLight', 'DiffuseLight', 'rotationMode'}
    handles.(widgetName{1}).ValueChangedFcn = @(~, event) obj.toggleViewerSettings(event);
end

% Volume tab
handles.alphaAxes.ButtonDownFcn = @(~, event) obj.alphaAxesButtonDown(event);
handles.invertAlphaCurve.ButtonPushedFcn = @(~, event) obj.alphaCurveOperations(event);
handles.resetAlphaCurve.ButtonPushedFcn = @(~, event) obj.alphaCurveOperations(event);
handles.rendererDropDown.ValueChangedFcn = @(~, ~) obj.updateVolumeRenderingStyle();
handles.showVolumeCheckBox.ValueChangedFcn = @(~, ~) obj.showVolume();
handles.transparentVolumeCheckBox.ValueChangedFcn = @(~, ~) obj.transparentVolume();
handles.isovalueSlider.ValueChangingFcn = @(~, event) setIsovalue(obj, event.Value);
handles.isovalueEdit.ValueChangedFcn = @(~, event) setIsovalue(obj, event.Value);
for widgetName = {'colormapName', 'colormapInvert', 'colormapBlackPoint', 'colormapWhitePoint'}
    handles.(widgetName{1}).ValueChangedFcn = @(~, event) obj.updateColormap(event);
end
for axisName = {'x', 'y', 'z'}
    sliceEdit = [axisName{1} 'SliderEdit'];
    handles.([axisName{1} 'Slider']).ValueChangingFcn = @(~, event) sliceSliderChanging(obj, sliceEdit, event.Value);
    handles.(sliceEdit).ValueChangedFcn = @(~, ~) obj.changeSlice(sliceEdit);
    handles.([axisName{1} 'PrevSlice']).ButtonPushedFcn = @(~, ~) stepSlice(obj, sliceEdit, -1);
    handles.([axisName{1} 'NextSlice']).ButtonPushedFcn = @(~, ~) stepSlice(obj, sliceEdit, 1);
end

% Model tab
handles.modelTable.CellEditCallback = @(~, event) obj.modelTableCellEdit(event);
handles.modelTable.CellSelectionCallback = @(~, event) obj.modelTable_CellSelection(unique(event.Indices(:, 1)));
for menuName = {'modelTable_cm_generateSurface', 'modelTable_cm_generateSurfaceByIndex', 'modelTable_cm_showMaterials', ...
        'modelTable_cm_hideMaterials', 'modelTable_cm_removeMaterials'}
    handles.(menuName{1}).MenuSelectedFcn = @(~, event) obj.modelTable_cm_Callback(event);
end
handles.modelUpdateOverlay.ValueChangedFcn = @(~, ~) obj.modelUpdateOverlay();
handles.overlayMaterialsMode.ValueChangedFcn = @(~, ~) obj.overlayMaterialsModeChanged();
handles.overlayMaterialsList.ValueChangedFcn = @(~, ~) obj.applyOverlayMaterialsList();
handles.addCurrentMaterialButton.ButtonPushedFcn = @(~, ~) obj.addCurrentMaterialToList();
handles.modelHideAllCheckBox.ValueChangedFcn = @(src, ~) obj.modelHideAllMaterials(src.Value);
handles.overlayRenderingStyle.ValueChangedFcn = @(~, ~) obj.updateOverlayRenderingStyle();
handles.liveUpdateCheckBox.ValueChangedFcn = @(~, ~) obj.toggleLiveUpdate();
handles.refreshOverlayButton.ButtonPushedFcn = @(~, ~) obj.refreshOverlay();

% Surfaces tab
handles.surfacesHideAll.ValueChangedFcn = @(src, ~) obj.modelHideAllSurfaces(src.Value);
handles.surfaceTable.CellEditCallback = @(~, event) obj.surfaceTableCellEdit(event);
handles.surfaceTable.CellSelectionCallback = @(~, event) obj.surfaceTable_CellSelection(event.Indices);
for menuName = {'surfaceTable_cm_showSurface', 'surfaceTable_cm_hideSurface', 'surfaceTable_cm_saveSurface', ...
        'surfaceTable_cm_removeSurface'}
    handles.(menuName{1}).MenuSelectedFcn = @(~, event) obj.surfaceTable_cm_Callback(event);
end
end

function topTabChanged(obj, event)
% TOPTABCHANGED - Refresh the camera fields when the Viewer tab is selected.
if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.VolRenApp.topTabChanged(%s): triggered\n', event.NewValue.Tag);
end
if strcmp(event.NewValue.Tag, 'viewerTab'); obj.updateCameraWidgets(); end
end

function setIsovalue(obj, value)
% SETISOVALUE - Show the isovalue in both the slider and the edit field and apply it.
obj.view.handles.isovalueSlider.Value = value;
obj.view.handles.isovalueEdit.Value = value;
obj.updateIsovalue(value);
end

function sliceSliderChanging(obj, sliceEdit, value)
% SLICESLIDERCHANGING - Move the slice plane while its slider is dragged.
obj.view.handles.(sliceEdit).Value = value;
obj.changeSlice(sliceEdit);
end

function stepSlice(obj, sliceEdit, direction)
% STEPSLICE - Previous (direction -1) or next (+1) slice: 1 slice, 10 with Shift, the end with Ctrl.
if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.VolRenApp.stepSlice(%s, %d): triggered\n', sliceEdit, direction);
end
sliceField = obj.view.handles.(sliceEdit);
firstSlice = 1;
lastSlice = sliceField.Limits(2);
modifier = obj.view.gui.CurrentModifier;
if isempty(modifier)
    newSlice = sliceField.Value + direction;
elseif strcmp(modifier{1}, 'shift')
    newSlice = sliceField.Value + 10 * direction;
elseif strcmp(modifier{1}, 'control')
    newSlice = lastSlice;
    if direction < 0; newSlice = firstSlice; end
else
    return;     % as before: other modifiers do nothing
end
newSlice = min(max(newSlice, firstSlice), lastSlice);
if newSlice == sliceField.Value; return; end
sliceField.Value = newSlice;
obj.changeSlice(sliceEdit);
end
