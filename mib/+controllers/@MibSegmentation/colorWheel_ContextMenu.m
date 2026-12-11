function colorWheel_ContextMenu(obj, menuEntry, selectedData)
% COLORWHEEL_CONTEXTMENU - Callback for color scheme selection context menu.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.colorWheel_ContextMenu(menuEntry, selectedData)
%
% Handles color scheme selection from the color wheel button context menu (``obj.handles.colorWheel``).
% Supports predefined color schemes (default, distinct, random, qualitative, diverging, sequential)
% and MATLAB colormaps (Jet, HSV).
%
% Input Arguments:
%   - **menuEntry** - [matlab.ui.container.Menu] handle to the pressed context menu entry; scheme identifier from ``menuEntry.Tag``
%   - **selectedData** - [matlab.ui.eventdata.MenuSelectedData] event data containing the source button object (``selectedData.ContextObject``)
%
% Output Arguments:
%   None
%
% **Available color schemes (menuEntry.Tag):**
%   - ``'colorWheelContextSchemeDef'`` - default 6-color scheme
%   - ``'colorWheelContextSchemeDist'`` - distinct colors (20 colors)
%   - ``'colorWheelContextSchemeRandom'`` - random color generation
%   - ``'colorWheelContextSchemeSwap'`` - swap current colors
%   - ``'colorWheelContextSchemeClasses'`` - instance model with object
%     classes: the colour-table row of every classified object index gets the
%     colour of its class (``core.ObjectClasses.paintColorTable``, up to
%     ``labels.materialsCount``); unclassified objects keep their colours.
%   - ``'colorWheelContextSchemeClassesVaried'`` - as above, but each object
%     gets its own shade of the class colour (``utils.varyObjectColors``).
%     Both entries are in the "Object class colors" submenu.
%     A one-off recolouring: later class edits do not repaint, and
%     "Random colors" replaces it
%   - ``'colorWheelContextSchemeQMC'`` - qualitative, Monte Carlo Half-Baked (3-12 colors)
%   - ``'colorWheelContextSchemeDDD'`` - diverging, Deep Bronze → Deep Teal (3-11 colors)
%   - ``'colorWheelContextSchemeDRK'`` - diverging, Ripe Plum → Kaitoke Green (3-11 colors)
%   - ``'colorWheelContextSchemeDBG'`` - diverging, Bordeaux → Green Vogue (3-11 colors)
%   - ``'colorWheelContextSchemeDCB'`` - diverging, Carmine → Bay of Many (3-11 colors)
%   - ``'colorWheelContextSchemeSKG'`` - sequential, Kaitoke Green (3-9 colors)
%   - ``'colorWheelContextSchemeSCB'`` - sequential, Catalina Blue (3-9 colors)
%   - ``'colorWheelContextSchemeSM'`` - sequential, Maroon (3-9 colors)
%   - ``'colorWheelContextSchemeSAB'`` - sequential, Astronaut Blue (3-9 colors)
%   - ``'colorWheelContextSchemeSD'`` - sequential, Downriver (3-9 colors)
%   - ``'colorWheelContextSchemeMJ'`` - MATLAB colormap: Jet
%   - ``'colorWheelContextSchemeMH'`` - MATLAB colormap: HSV
%   - ``'colorWheelContextSchemeSetDef'`` - set current scheme as default
%   - ``'colorWheelContextSchemeUpdate'`` - update colors from default scheme
%

arguments (Input)
    obj controllers.MibSegmentation
    menuEntry matlab.ui.container.Menu
    selectedData matlab.ui.eventdata.MenuSelectedData
end

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.MibSegmentation.colorWheel_ContextMenu: context menu for "obj.view.handles.panels.segmentation.handles.colorWheel" -> selected "%s (%s)"\n', menuEntry.Text, menuEntry.Tag);
end

switch menuEntry.Tag
    case 'colorWheelContextSchemeDef'
        obj.mibModel.setDefaultColorPalette('Default, 6 colors');

    case 'colorWheelContextSchemeDist'
        obj.mibModel.setDefaultColorPalette('Distinct colors, 20 colors');

    case 'colorWheelContextSchemeRandom'
        obj.mibModel.setDefaultColorPalette('Random Colors');

    case 'colorWheelContextSchemeSwap'
        id = obj.mibModel.getActiveId();
        matCount = numel(obj.mibModel.I{id}.labels.materialNames);
        if matCount < 2
            utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), ...
                'At least two materials are required to swap colors!', 'Swap colors');
            return;
        end
        % default indices from the currently selected materials
        mat1def = max(1, obj.mibModel.I{id}.selectedMaterial - 2);
        mat2def = max(1, obj.mibModel.I{id}.selectedAddToMaterial - 2);
        if mat1def == mat2def; mat2def = min(matCount, mat1def + 1); end

        prompts = {sprintf('Index of the first material [1-%d]:', matCount); ...
                   sprintf('Index of the second material [1-%d]:', matCount)};
        defAns = {num2str(mat1def); num2str(mat2def)};
        answer = utils.dlgs.inputUniversalDlg(obj.mibModel.getProgressBarParent(), '', prompts, defAns, 'Swap material colors');
        if isempty(answer); return; end
        mat1 = str2double(answer{1});
        mat2 = str2double(answer{2});
        if isnan(mat1) || isnan(mat2) || mat1 < 1 || mat2 < 1 || mat1 > matCount || mat2 > matCount
            utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), ...
                sprintf('Material indices must be integers between 1 and %d!', matCount), 'Swap colors');
            return;
        end
        if mat1 == mat2; return; end
        colors = obj.mibModel.I{id}.labels.materialColors;
        colors([mat1, mat2], :) = colors([mat2, mat1], :);
        obj.mibModel.I{id}.labels.materialColors = colors;
        eventdata = core.ToggleEventData({'ribbonModel', 'checkboxes'});
        notify(obj.mibModel, 'UpdateGuiWidgets', eventdata);
        notify(obj.mibModel, 'ShowImage');

    case {'colorWheelContextSchemeClasses', 'colorWheelContextSchemeClassesVaried'}
        % instance model: every object gets the colour of its object class, or
        % its own shade of it; objects without a class keep their colours
        id = obj.mibModel.getActiveId();
        labels = obj.mibModel.I{id}.labels;
        if ~obj.mibModel.I{id}.modelExist || labels.maxMaterials < 256 || ~labels.objects3D || ...
                ~labels.objectClasses.hasClasses()
            utils.dlgs.showErrorDialog(obj.mibModel.getProgressBarParent(), ...
                sprintf(['The model has no object classes.\n\nObject classes exist in models with more than 255 materials ' ...
                'with 3D ticked; press F2 and then Classes... to define them']), 'Object class colors');
            return;
        end
        objectClasses = labels.objectClasses;
        objectClasses.varyColors = strcmp(menuEntry.Tag, 'colorWheelContextSchemeClassesVaried');
        labels.objectClasses = objectClasses;    % remembered: a colour change in the editor repaints in this style
        labels.materialColors = objectClasses.paintColorTable(labels.materialColors, labels.materialsCount);
        if isa(labels, 'core.MibBigDataLabels'); labels.writeMaterialMetadata(); end
        eventdata = core.ToggleEventData({'ribbonModel', 'checkboxes'});
        notify(obj.mibModel, 'UpdateGuiWidgets', eventdata);
        notify(obj.mibModel, 'ShowImage');

    case 'colorWheelContextSchemeQMC'
        obj.mibModel.setDefaultColorPalette('Qualitative (Monte Carlo->Half Baked), 3-12 colors');

    case 'colorWheelContextSchemeDDD'
        obj.mibModel.setDefaultColorPalette('Diverging (Deep Bronze->Deep Teal), 3-11 colors');

    case 'colorWheelContextSchemeDRK'
        obj.mibModel.setDefaultColorPalette('Diverging (Ripe Plum->Kaitoke Green), 3-11 colors');

    case 'colorWheelContextSchemeDBG'
        obj.mibModel.setDefaultColorPalette('Diverging (Bordeaux->Green Vogue), 3-11 colors');

    case 'colorWheelContextSchemeDCB'
        obj.mibModel.setDefaultColorPalette('Diverging (Carmine->Bay of Many), 3-11 colors');

    case 'colorWheelContextSchemeSKG'
        obj.mibModel.setDefaultColorPalette('Sequential (Kaitoke Green), 3-9 colors');

    case 'colorWheelContextSchemeSCB'
        obj.mibModel.setDefaultColorPalette('Sequential (Catalina Blue), 3-9 colors');

    case 'colorWheelContextSchemeSM'
        obj.mibModel.setDefaultColorPalette('Sequential (Maroon), 3-9 colors');

    case 'colorWheelContextSchemeSAB'
        obj.mibModel.setDefaultColorPalette('Sequential (Astronaut Blue), 3-9 colors');

    case 'colorWheelContextSchemeSD'
        obj.mibModel.setDefaultColorPalette('Sequential (Downriver), 3-9 colors');

    case 'colorWheelContextSchemeMJ'
        obj.mibModel.setDefaultColorPalette('Matlab Jet');

    case 'colorWheelContextSchemeMH'
        obj.mibModel.setDefaultColorPalette('Matlab HSV');

    case 'colorWheelContextSchemeSetDef'
        obj.mibModel.setDefaultColorPalette('current2default');

    case 'colorWheelContextSchemeUpdate'
        obj.mibModel.setDefaultColorPalette('default2current');

end




end
