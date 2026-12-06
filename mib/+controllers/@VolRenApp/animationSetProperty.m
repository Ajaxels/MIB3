function animationSetProperty(obj, propertyId, value)
% ANIMATIONSETPROPERTY - Apply a value of an animatable property to the 3D viewer.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.animationSetProperty(propertyId, value)
%
% Writes the widget and then calls the same method the widget's own callback calls
% (``toggleViewerSettings``, ``updateColormap``, ``updateVolumeRenderingStyle``,
% ``changeSlice``, ``showVolume``, ``modelHideAllMaterials``, ...), so the behaviour of
% a property lives in one place whether the user or an animation changes it. Where the
% callback needs a UI event, a struct with the two fields it reads (``.Source`` - the
% widget, ``.Value``) stands in for it. Rows of the model and surface tables are
% updated the way ``modelTableCellEdit`` / ``surfaceTableCellEdit`` and the table
% context menus do it, including clearing *Hide all* when a row is shown.
%
% :attr:`animationApplying` is ``true`` during the call, so the setters do not fire
% ``AnimationPropertyChanged`` and an animation never records itself.
%
% Values that cannot be applied are skipped silently, because an animation is
% applied frame after frame and may come from another session or dataset:
%
% - a choice that is not among the widget's items;
% - a material that is not in the current model table, a surface that does not exist.
%
% Numeric values are clamped to the limits of their widget; slices are rounded.
%
% Input Arguments:
%   - **propertyId** - [char] property id, see :meth:`animationPropertyList`
%   - **value** - new value in the form of the property's ``valueType``
%
% Errors:
%   - ``MIB:VolRenApp:unknownAnimationProperty`` - not an animatable property
%
% See also: controllers.VolRenApp.animationGetProperty, controllers.VolRenApp.animationApplyFrame

% Updates
%

handles = obj.view.handles;
[propertyName, propertyKey] = strtok(propertyId, ':');
propertyKey = propertyKey(2:end);

previousApplying = obj.animationApplying;
obj.animationApplying = true;
restoreApplying = onCleanup(@() restoreApplyingFlag(obj, previousApplying));

switch propertyName
    % Viewer tab
    case {'Viewer.AmbientLight', 'Viewer.DiffuseLight', 'Viewer.showScaleBar', ...
            'Viewer.showOrientationAxes', 'Viewer.showBox'}
        widget = handles.(propertyName(8:end));
        if isnumeric(widget.Value); value = clampToWidget(value, widget); end
        widget.Value = value;
        obj.toggleViewerSettings(struct('Source', widget, 'Value', value));
    case 'Viewer.backgroundColor'
        obj.Settings.Viewer.backgroundColor = value;
        obj.viewer.BackgroundColor = value;
    case 'Viewer.gradientColor'
        obj.Settings.Viewer.gradientColor = value;
        obj.viewer.GradientColor = value;
    case 'Viewer.backgroundGradient'
        onOff = 'off';
        if value; onOff = 'on'; end
        handles.menuBackgroundGradient.Checked = onOff;
        obj.viewer.BackgroundGradient = onOff;
        obj.Settings.Viewer.backgroundGradient = onOff;

    % Volume tab
    case 'Volume.renderer'
        if ~ismember(value, handles.rendererDropDown.Items); return; end
        handles.rendererDropDown.Value = value;
        obj.updateVolumeRenderingStyle();
    case {'Volume.isosurfaceValue', 'Volume.gradientOpacityValue'}
        value = clampToWidget(value, handles.isovalueSlider);
        if strcmp(propertyName, 'Volume.isosurfaceValue')
            obj.Settings.Volume.isosurfaceValue = value;
            obj.volume.IsosurfaceValue = value;
            styleOfWidget = 'Isosurface';
        else
            obj.Settings.Volume.gradientOpacityValue = value;
            obj.volume.GradientOpacityValue = value;
            styleOfWidget = 'GradientOpacity';
        end
        % the iso-value widgets show the value of the current renderer only
        if strcmp(handles.rendererDropDown.Value, styleOfWidget)
            handles.isovalueSlider.Value = value;
            handles.isovalueEdit.Value = value;
        end
    case 'Volume.showVolume'
        handles.showVolumeCheckBox.Value = logical(value);
        obj.showVolume(logical(value));
    case 'Volume.transparentVolume'
        handles.transparentVolumeCheckBox.Value = logical(value);
        obj.transparentVolume(logical(value));
    case {'Volume.colormapName', 'Volume.colormapInvert', 'Volume.colormapBlackPoint', 'Volume.colormapWhitePoint'}
        widget = handles.(propertyName(8:end));
        if strcmp(propertyName, 'Volume.colormapName') && ~ismember(value, widget.Items); return; end
        if isnumeric(widget.Value); value = clampToWidget(value, widget); end
        widget.Value = value;
        obj.updateColormap(struct('Source', widget, 'Value', value));
    case 'Volume.alphaCurve'
        obj.volumeAlphaCurve.x = value.x;
        obj.volumeAlphaCurve.y = value.y;
        obj.volumeAlphaCurve.activePoint = [];
        % keep a transparent volume transparent; the curve is used when it is made visible
        obj.recalculateAlphamap(logical(handles.transparentVolumeCheckBox.Value));
        obj.plotAlphaPlot();
    case {'Volume.xSlice', 'Volume.ySlice', 'Volume.zSlice'}
        widgetName = [propertyName(8) 'SliderEdit'];
        obj.changeSlice(widgetName, round(clampToWidget(value, handles.(widgetName))));

    % Model tab
    case 'Model.overlayRenderingStyle'
        if ~ismember(value, handles.overlayRenderingStyle.Items); return; end
        handles.overlayRenderingStyle.Value = value;
        obj.updateOverlayRenderingStyle();
    case 'Model.modelHideAll'
        obj.modelHideAllMaterials(logical(value));
    case 'Model.materialAlpha'
        rowId = obj.animationMaterialRow(propertyKey);
        if isempty(rowId); return; end
        obj.overlayAlpha(rowId) = min(max(value, 0), 1);
        setTableCell(handles.modelTable, rowId, 3, obj.overlayAlpha(rowId));
        obj.applyOverlayAlphamap();
    case 'Model.materialShown'
        rowId = obj.animationMaterialRow(propertyKey);
        if isempty(rowId); return; end
        % showing a material makes no sense while everything is hidden
        if value && handles.modelHideAllCheckBox.Value
            handles.modelHideAllCheckBox.Value = false;
        end
        obj.overlayShownMaterials(rowId) = logical(value);
        setTableCell(handles.modelTable, rowId, 4, logical(value));
        obj.applyOverlayAlphamap();

    % Surfaces tab
    case 'Surfaces.surfacesHideAll'
        obj.modelHideAllSurfaces(logical(value));
    case 'Surfaces.surfaceAlpha'
        surfaceId = str2double(propertyKey);
        if isnan(surfaceId) || surfaceId < 1 || surfaceId > numel(obj.surfList); return; end
        value = min(max(value, 0), 1);
        obj.surfList{surfaceId}.Alpha = value;
        obj.surfListAlpha(surfaceId) = value;
        setTableCell(handles.surfaceTable, surfaceId, 3, value);
    case 'Surfaces.surfaceShown'
        surfaceId = str2double(propertyKey);
        if isnan(surfaceId) || surfaceId < 1 || surfaceId > numel(obj.surfList); return; end
        % showing a surface makes no sense while all surfaces are hidden
        if value && obj.surfacesHiddenAll()
            handles.surfacesHideAll.Value = false;
        end
        obj.surfListShown(surfaceId) = logical(value);
        setTableCell(handles.surfaceTable, surfaceId, 4, logical(value));
        obj.applySurfaceVisibility();

    otherwise
        error('MIB:VolRenApp:unknownAnimationProperty', '"%s" is not an animatable property', propertyId);
end
end

function restoreApplyingFlag(obj, previousApplying)
% RESTOREAPPLYINGFLAG - Put animationApplying back, also when a setter errors.
if isvalid(obj); obj.animationApplying = previousApplying; end
end

function value = clampToWidget(value, widget)
% CLAMPTOWIDGET - Clamp a numeric value to the Limits of a slider, spinner or numeric edit field.
if isprop(widget, 'Limits')
    value = min(max(value, widget.Limits(1)), widget.Limits(2));
end
end

function setTableCell(table, rowId, columnId, value)
% SETTABLECELL - Write a cell of a uitable, when the table has that row.
if size(table.Data, 1) >= rowId && size(table.Data, 2) >= columnId
    table.Data(rowId, columnId) = {value};
end
end
