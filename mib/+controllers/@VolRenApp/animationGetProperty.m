function value = animationGetProperty(obj, propertyId)
% ANIMATIONGETPROPERTY - Current value of an animatable property of the 3D viewer.
%
% Syntax:
%   .. code-block:: matlab
%
%      value = obj.animationGetProperty(propertyId)
%
% Used by the *Record* mode of the animation editor: when ``AnimationPropertyChanged``
% fires, the editor reads the new value here and stores it as a key at the playhead.
% Values are read from the place the window itself treats as the truth - the
% ``Settings`` field where the setter keeps one, the widget otherwise, and the
% per-row vectors (:attr:`overlayAlpha`, :attr:`overlayShownMaterials`,
% :attr:`surfListShown`) for the tables. A surface alpha is read from the surface itself.
%
% Input Arguments:
%   - **propertyId** - [char] property id, see :meth:`animationPropertyList`
%
% Output Arguments:
%   - **value** - value in the form of its ``valueType``: numeric scalar, logical
%     scalar, char (choice), ``[r g b]`` (color), struct ``.x``, ``.y`` (curve)
%
% Errors:
%   - ``MIB:VolRenApp:unknownAnimationProperty`` - not an animatable property
%   - ``MIB:VolRenApp:animationPropertyMissing`` - the material or surface is not in
%     the current table
%
% See also: controllers.VolRenApp.animationSetProperty, controllers.VolRenApp.animationPropertyList

% Updates
%

handles = obj.view.handles;
[propertyName, propertyKey] = strtok(propertyId, ':');
propertyKey = propertyKey(2:end);

switch propertyName
    % Viewer tab
    case {'Viewer.AmbientLight', 'Viewer.DiffuseLight', 'Viewer.showScaleBar', ...
            'Viewer.showOrientationAxes', 'Viewer.showBox'}
        value = obj.Settings.Viewer.(propertyName(8:end));
    case 'Viewer.backgroundColor'
        value = obj.Settings.Viewer.backgroundColor;
    case 'Viewer.gradientColor'
        value = obj.Settings.Viewer.gradientColor;
    case 'Viewer.backgroundGradient'
        gradientSetting = obj.Settings.Viewer.backgroundGradient;     % 'on' / 'off', or a logical/OnOffSwitchState
        if ischar(gradientSetting) || isstring(gradientSetting)
            value = strcmp(gradientSetting, 'on');
        else
            value = logical(gradientSetting);
        end

    % Volume tab
    case 'Volume.renderer'
        value = handles.rendererDropDown.Value;
    case 'Volume.isosurfaceValue'
        value = obj.Settings.Volume.isosurfaceValue;
    case 'Volume.gradientOpacityValue'
        value = obj.Settings.Volume.gradientOpacityValue;
    case 'Volume.showVolume'
        value = logical(handles.showVolumeCheckBox.Value);
    case 'Volume.transparentVolume'
        value = logical(handles.transparentVolumeCheckBox.Value);
    case {'Volume.colormapName', 'Volume.colormapInvert', 'Volume.colormapBlackPoint', 'Volume.colormapWhitePoint'}
        value = obj.Settings.Volume.(propertyName(8:end));
    case 'Volume.alphaCurve'
        value = struct('x', obj.volumeAlphaCurve.x(:)', 'y', obj.volumeAlphaCurve.y(:)');
    case {'Volume.xSlice', 'Volume.ySlice', 'Volume.zSlice'}
        value = handles.([propertyName(8) 'SliderEdit']).Value;

    % Model tab
    case 'Model.overlayRenderingStyle'
        value = handles.overlayRenderingStyle.Value;
    case 'Model.modelHideAll'
        value = logical(handles.modelHideAllCheckBox.Value);
    case {'Model.materialAlpha', 'Model.materialShown'}
        rowId = obj.animationMaterialRow(propertyKey);
        if isempty(rowId)
            error('MIB:VolRenApp:animationPropertyMissing', 'Material "%s" is not in the model table', propertyKey);
        end
        if strcmp(propertyName, 'Model.materialAlpha')
            value = obj.overlayAlpha(rowId);
        else
            value = logical(obj.overlayShownMaterials(rowId));
        end

    % Surfaces tab
    case 'Surfaces.surfacesHideAll'
        value = obj.surfacesHiddenAll();
    case {'Surfaces.surfaceAlpha', 'Surfaces.surfaceShown'}
        surfaceId = str2double(propertyKey);
        if isnan(surfaceId) || surfaceId < 1 || surfaceId > numel(obj.surfList)
            error('MIB:VolRenApp:animationPropertyMissing', 'There is no surface %s', propertyKey);
        end
        if strcmp(propertyName, 'Surfaces.surfaceAlpha')
            value = obj.surfList{surfaceId}.Alpha;
        else
            value = surfaceId <= numel(obj.surfListShown) && obj.surfListShown(surfaceId);
        end

    otherwise
        error('MIB:VolRenApp:unknownAnimationProperty', '"%s" is not an animatable property', propertyId);
end
end
