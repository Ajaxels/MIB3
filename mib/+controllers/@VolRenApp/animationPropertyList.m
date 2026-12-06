function propertyList = animationPropertyList(obj)
% ANIMATIONPROPERTYLIST - Properties of the 3D viewer that can be animated by property tracks.
%
% Syntax:
%   .. code-block:: matlab
%
%      propertyList = obj.animationPropertyList()
%
% The list is the contract between VolRenApp and the animation editor: the ids are
% the ``trackId`` of ``core.AnimationTimeline`` tracks, the value types decide how a
% track is interpolated, and :meth:`animationGetProperty` / :meth:`animationSetProperty`
% accept exactly these ids. The ids are ``Group.name``, where the group is the tab of
% the *3D Controls* window holding the widget:
%
% - ``Viewer.AmbientLight``, ``Viewer.DiffuseLight`` - numeric
% - ``Viewer.showScaleBar``, ``Viewer.showOrientationAxes``, ``Viewer.showBox``,
%   ``Viewer.backgroundGradient`` - logical
% - ``Viewer.backgroundColor``, ``Viewer.gradientColor`` - color
% - ``Volume.renderer``, ``Volume.colormapName`` - choice
% - ``Volume.isosurfaceValue``, ``Volume.gradientOpacityValue``,
%   ``Volume.colormapBlackPoint``, ``Volume.colormapWhitePoint``,
%   ``Volume.xSlice``, ``Volume.ySlice``, ``Volume.zSlice`` - numeric
% - ``Volume.showVolume``, ``Volume.transparentVolume``, ``Volume.colormapInvert`` - logical
% - ``Volume.alphaCurve`` - curve (struct ``.x``, ``.y`` in ``[0..1]``)
% - ``Model.overlayRenderingStyle`` - choice; ``Model.modelHideAll`` - logical
% - ``Model.materialAlpha:<key>`` (numeric), ``Model.materialShown:<key>`` (logical) - one
%   pair per row of the model table; ``<key>`` is the real material index, or ``all``
%   for the single row of the cycled color mode (see :meth:`animationMaterialKey`)
% - ``Surfaces.surfacesHideAll`` - logical
% - ``Surfaces.surfaceAlpha:<n>`` (numeric), ``Surfaces.surfaceShown:<n>`` (logical) - one
%   pair per generated surface, ``<n>`` = index in :attr:`surfList`
%
% The camera is not in the list: it has its own track. The rotation mode, lighting
% color, scale bar units and the materials list are not animatable either.
% Per-material and per-surface entries reflect the current tables, so the list
% changes when the overlay is reloaded or surfaces are added or removed.
%
% Output Arguments:
%   - **propertyList** - [struct array] one element per property:
%
%     - ``.id`` - [char] property id
%     - ``.label`` - [char] name for the editor, in the words of the window
%     - ``.group`` - [char] ``'Viewer'``, ``'Volume'``, ``'Model'``, ``'Surfaces'``
%     - ``.valueType`` - [char] ``'numeric'``, ``'logical'``, ``'choice'``, ``'color'``, ``'curve'``
%     - ``.items`` - [cell] allowed values of a choice property, ``{}`` otherwise
%
% See also: core.AnimationTimeline, controllers.VolRenApp.animationGetProperty

% Updates
%

handles = obj.view.handles;
propertyList = struct('id', {}, 'label', {}, 'group', {}, 'valueType', {}, 'items', {});

    function addProperty(id, label, valueType, items)
        if nargin < 4; items = {}; end
        dotPosition = find(id == '.', 1);
        propertyList(end+1).id = id;
        propertyList(end).label = label;
        propertyList(end).group = id(1:dotPosition-1);
        propertyList(end).valueType = valueType;
        propertyList(end).items = items;
    end

% Viewer tab
addProperty('Viewer.AmbientLight', 'Ambient light', 'numeric');
addProperty('Viewer.DiffuseLight', 'Diffuse light', 'numeric');
addProperty('Viewer.showScaleBar', 'Show scale bar', 'logical');
addProperty('Viewer.showOrientationAxes', 'Show orientation axes', 'logical');
addProperty('Viewer.showBox', 'Show box', 'logical');
addProperty('Viewer.backgroundColor', 'Background color', 'color');
addProperty('Viewer.gradientColor', 'Background gradient color', 'color');
addProperty('Viewer.backgroundGradient', 'Background gradient', 'logical');

% Volume tab
addProperty('Volume.renderer', 'Renderer', 'choice', handles.rendererDropDown.Items);
addProperty('Volume.isosurfaceValue', 'Iso-value', 'numeric');
addProperty('Volume.gradientOpacityValue', 'Gradient opacity', 'numeric');
addProperty('Volume.showVolume', 'Show volume', 'logical');
addProperty('Volume.transparentVolume', 'Transparent volume', 'logical');
addProperty('Volume.colormapName', 'Colormap', 'choice', handles.colormapName.Items);
addProperty('Volume.colormapInvert', 'Invert colormap', 'logical');
addProperty('Volume.colormapBlackPoint', 'Black point', 'numeric');
addProperty('Volume.colormapWhitePoint', 'White point', 'numeric');
addProperty('Volume.alphaCurve', 'Alpha curve', 'curve');
addProperty('Volume.xSlice', 'X slice', 'numeric');
addProperty('Volume.ySlice', 'Y slice', 'numeric');
addProperty('Volume.zSlice', 'Z slice', 'numeric');

% Model tab
addProperty('Model.overlayRenderingStyle', 'Overlay rendering style', 'choice', handles.overlayRenderingStyle.Items);
addProperty('Model.modelHideAll', 'Hide all materials', 'logical');
for rowId = 1:numel(obj.overlayRowNames)
    materialKey = obj.animationMaterialKey(rowId);
    addProperty(['Model.materialAlpha:' materialKey], ['Alpha: ' obj.overlayRowNames{rowId}], 'numeric');
    addProperty(['Model.materialShown:' materialKey], ['Show: ' obj.overlayRowNames{rowId}], 'logical');
end

% Surfaces tab
addProperty('Surfaces.surfacesHideAll', 'Hide all surfaces', 'logical');
for surfaceId = 1:numel(obj.surfList)
    surfaceName = obj.surfList{surfaceId}.UserData.Name;
    addProperty(sprintf('Surfaces.surfaceAlpha:%d', surfaceId), ['Alpha: ' surfaceName], 'numeric');
    addProperty(sprintf('Surfaces.surfaceShown:%d', surfaceId), ['Show: ' surfaceName], 'logical');
end
end
