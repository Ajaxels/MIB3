function manualRender(obj, rebuildTextures)
% MANUALRENDER - Draw or update the overlay of the Manual alignment session.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.manualRender()
%      obj.manualRender(rebuildTextures)
%
% The overlay lives on ``imViewAxes`` of the image document taken over by
% :meth:`Manual_Alignment`, as two ``hgtransform`` groups:
%
%   - ``graphics.refGroup`` - the reference slice ``z`` (``refSurface``), the
%     anchors of the pair (``anchorLine``) and the Shift+click ROI box
%     (``roiBox``); ``Matrix`` = ``L``
%   - ``graphics.movGroup`` - the moving slice ``z + 1`` (``movSurface``, 50 %
%     alpha); ``Matrix`` = ``L`` as well, the pair transform ``P`` is applied to
%     the four corners of ``movSurface`` (:func:`manualPlaceMoving`)
%
% Everything inside the groups is in **reference data coordinates** (pixel
% ``(r, c)`` centred at ``x = c``, ``y = r``). ``L`` (``obj.manual.dataToAxes``,
% 3x3) maps data to axes coordinates; it is linear in both view modes of MIB and
% is derived from :meth:`models.MibModel.convertDataToMouseCoordinates` at two
% points, so it follows zoom, pan and the display stretch. ``P`` is the
% transform of the pair. It is not put into ``movGroup.Matrix``: ``hgtransform``
% warns about any shear (``MATLAB:hg:DiceyTransformMatrix``), which the affine
% type produces. A drag (:meth:`manualButtonDown`) only moves the four corners
% of ``movSurface``, which is why even rotation and scaling follow the mouse
% without resampling. Mouse positions go back through ``L \ point``.
%
% **Textures.** The slices are textured surfaces (``FaceColor =
% 'texturemap'``). Each texture covers the visible area plus half a view on
% every side and is read by :func:`manualReadRegion`:
%
%   - Standard - cut from the full slices cached per pair in
%     ``obj.manual.cache`` (``.refSlice``, ``.movSlice`` - channel
%     ``colorChannel``, ``single``), at full resolution
%   - BigData - read from the store, never a whole slice, at the coarsest
%     pyramid level whose X scale ``s`` does not exceed ``magFactor``; only
%     levels that keep every Z-slice (Z scale 1) are used, since a level that
%     merged slices would show the wrong slice of the pair
%
% The crop is then resized by ``f = max(1, floor(magFactor / s))`` (``s = 1``
% for Standard), so it holds about one texel per screen pixel. ``obj.manual.texture``
% records the covered rectangles (``.refCover``, ``.movCover`` as
% ``[x0 x1 y0 y1]`` pixel edges in full-resolution data coordinates),
% ``.level``, ``.levelScaleXY`` (``[x y]`` scale of the level), ``.factor`` and
% ``.overlayMode``. The reference
% texture is rebuilt for a new pair, a new level / ``f`` / overlay mode, or when
% the view left its rectangle; the moving texture in addition when
% ``rebuildTextures`` is set (``P`` changed) or the view mapped through
% ``inv(P)`` left its rectangle. After a drag only the moving texture is
% therefore read again - for a BigData store on a network that halves the
% wait. Intensities are scaled with the display contrast of the channel
% (``image.viewPort.min / .max``), read once per pair. :meth:`manualCorrelate`
% correlates at ``.level``, the level on screen.
%
% **Colours** - ``obj.manualSettings.overlayMode`` (:meth:`manualSettingsDlg`):
% ``Falsecolor`` = reference green, moving magenta; ``Blend`` = both grey. Space
% hides the moving slice (``obj.manual.movingVisible``).
%
% The groups carry ``Tag = 'hideDuringPan'``: the document hides them when a pan
% starts (the axes coordinates change during the pan) and this method, called on
% ``AxesLimitsChanged`` afterwards, shows them again. The axes ``SortMethod`` is
% set to ``'childorder'`` while the session runs (restored by
% :meth:`manualStop`) and the groups are kept on top, so the overlay is never
% depth-sorted under the image. Nothing in the overlay takes mouse clicks.
%
% Also writes the session status into ``landmarkHelpText``.
%
% Input Arguments:
%   - **rebuildTextures** *(optional)* - [logical] rebuild the moving texture,
%     after a change of ``P``; a change of pair is detected here and rebuilds
%     both. Default ``false``.

% Updates
%

if nargin < 2; rebuildTextures = false; end
if isempty(obj.manual) || ~isvalid(obj.manual.imageDocument); return; end

imViewAxes = obj.manual.imageDocument.handles.imViewAxes;
z = obj.manual.z;
pairMatrix = obj.manual.pairs.matrix{z};

% --- graphics objects (re-created if the axes were rebuilt)
graphics = obj.manual.graphics;
if ~isfield(graphics, 'refGroup') || ~isgraphics(graphics.refGroup) || graphics.refGroup.Parent ~= imViewAxes
    if isfield(graphics, 'refGroup') && isgraphics(graphics.refGroup); delete(graphics.refGroup); end
    if isfield(graphics, 'movGroup') && isgraphics(graphics.movGroup); delete(graphics.movGroup); end
    graphics = struct();
    if ~isfield(obj.manual.saved, 'SortMethod')
        obj.manual.saved.SortMethod = imViewAxes.SortMethod;
        obj.manual.saved.axes = imViewAxes;
    end
    imViewAxes.SortMethod = 'childorder';
    graphics.refGroup = hgtransform(imViewAxes, 'Tag', 'hideDuringPan', 'HitTest', 'off', 'PickableParts', 'none');
    graphics.refSurface = makeSurface(graphics.refGroup, 1);
    graphics.anchorLine = line(graphics.refGroup, NaN, NaN, 'LineStyle', 'none', 'Marker', 'o', ...
        'MarkerSize', 12, 'LineWidth', 2, 'Color', [1 1 0], 'HitTest', 'off', 'PickableParts', 'none');
    graphics.roiBox = line(graphics.refGroup, NaN, NaN, 'LineStyle', '--', 'LineWidth', 1.5, ...
        'Color', [1 1 0], 'Visible', 'off', 'HitTest', 'off', 'PickableParts', 'none');
    graphics.movGroup = hgtransform(imViewAxes, 'Tag', 'hideDuringPan', 'HitTest', 'off', 'PickableParts', 'none');
    graphics.movSurface = makeSurface(graphics.movGroup, 0.5);
    obj.manual.graphics = graphics;
    obj.manual.texture = struct();     % new surfaces: both textures are made below
end

% --- data -> axes mapping
[axesXat, axesYat] = obj.mibModel.convertDataToMouseCoordinates([0 1], [0 1], 'shown');
dataToAxes = [axesXat(2) - axesXat(1), 0, axesXat(1); 0, axesYat(2) - axesYat(1), axesYat(1); 0 0 1];
obj.manual.dataToAxes = dataToAxes;

% --- the pair: full slices (Standard only) and the display contrast
newPair = obj.manual.cache.z ~= z;
if newPair
    colorChannel = obj.manual.colorChannel;
    if ~obj.manual.isBigData
        getDataOptions = struct('blockModeSwitch', 0);
        obj.manual.cache.refSlice = single(cell2mat(obj.mibModel.getData2D('image', z, 3, colorChannel, getDataOptions)));
        obj.manual.cache.movSlice = single(cell2mat(obj.mibModel.getData2D('image', z + 1, 3, colorChannel, getDataOptions)));
    end
    viewPort = obj.mibModel.I{obj.manual.id}.image.viewPort;
    low = double(viewPort.min(colorChannel));
    high = double(viewPort.max(colorChannel));
    if high <= low; high = low + 1; end
    obj.manual.cache.contrast = [low, high];
    obj.manual.cache.z = z;
end

% --- textures, at the pyramid level that matches the zoom (BigData) or at
% full resolution (Standard), resized to about one texel per screen pixel
[axesX, axesY] = obj.mibModel.getAxesLimits();
magFactor = obj.mibModel.getMagFactor();
level = 1;
levelScaleXY = [1 1];
if obj.manual.isBigData
    scales = obj.mibModel.I{obj.manual.id}.image.pyramid.levelScaleFactors;     % [y x z] per level
    usable = find(abs(scales(:, 3) - 1) < 1e-9 & scales(:, 2) <= magFactor * (1 + 1e-6));
    if ~isempty(usable)
        [~, best] = max(scales(usable, 2));
        level = usable(best);
        levelScaleXY = scales(level, [2 1]);
    end
end
levelScale = levelScaleXY(1);
factor = max(1, floor(magFactor / levelScale));
viewRect = [axesX(1), axesX(2), axesY(1), axesY(2)];
viewSize = [viewRect(2) - viewRect(1), viewRect(4) - viewRect(3)];
coverRect = viewRect + [-viewSize(1), viewSize(1), -viewSize(2), viewSize(2)] / 2;
movViewRect = mapRect(viewRect, inv(pairMatrix));
texture = obj.manual.texture;
overlayMode = obj.manualSettings.overlayMode;
falseColor = strcmp(overlayMode, 'Falsecolor');
rebuildReference = newPair || ~isfield(texture, 'factor') || texture.factor ~= factor || ...
    texture.level ~= level || ~strcmp(texture.overlayMode, overlayMode) || ...
    ~covers(texture.refCover, viewRect, obj.manual.width, obj.manual.height, levelScale);
rebuildMoving = rebuildReference || rebuildTextures || ...
    ~covers(texture.movCover, movViewRect, obj.manual.width, obj.manual.height, levelScale);
contrast = obj.manual.cache.contrast;
if rebuildReference
    [crop, edges] = manualReadRegion(obj, 'reference', coverRect, level);
    texture.refCover = setTexture(graphics.refSurface, crop, edges, factor, contrast, falseColor * [0 1 0] + ~falseColor * [1 1 1]);
end
if rebuildMoving
    [crop, edges] = manualReadRegion(obj, 'moving', mapRect(coverRect, inv(pairMatrix)), level);
    texture.movCover = setTexture(graphics.movSurface, crop, edges, factor, contrast, falseColor * [1 0 1] + ~falseColor * [1 1 1]);
    texture.movRect = texture.movCover;     % corners go through P in manualPlaceMoving
end
if rebuildReference || rebuildMoving
    texture.factor = factor;
    texture.level = level;
    texture.levelScaleXY = levelScaleXY;     % for the ROI box and manualCorrelate
    texture.overlayMode = overlayMode;
    obj.manual.texture = texture;
end

% --- transforms, anchors, visibility, order
graphics.refGroup.Matrix = manualToMatrix4(dataToAxes);
graphics.movGroup.Matrix = manualToMatrix4(dataToAxes);     % P goes into the corners, see manualPlaceMoving
manualPlaceMoving(obj, pairMatrix);
anchors = obj.manual.pairs.anchors{z};
if isempty(anchors)
    set(graphics.anchorLine, 'XData', NaN, 'YData', NaN);
else
    set(graphics.anchorLine, 'XData', anchors(:, 1), 'YData', anchors(:, 2));
end
graphics.refGroup.Visible = 'on';
graphics.movGroup.Visible = matlab.lang.OnOffSwitchState(obj.manual.movingVisible);
children = imViewAxes.Children;
ours = ismember(children, [graphics.movGroup; graphics.refGroup]);
if ~isequal(children(1:2), [graphics.movGroup; graphics.refGroup])
    imViewAxes.Children = [graphics.movGroup; graphics.refGroup; children(~ours)];
end

% --- status in the dialog
if ~isempty(obj.view) && isvalid(obj.view.gui) && isfield(obj.view.handles, 'landmarkHelpText')
    transformationType = obj.BatchOpt.TransformationType{1};
    if strcmp(transformationType, 'translation')
        instructions = 'Drag: move | Shift+click: correlate | Enter: accept, next pair';
    elseif isempty(anchors)
        instructions = 'Drag: move | Right click: anchor 1 | Shift+click: correlate | Enter: accept';
    elseif strcmp(transformationType, 'rigid')
        instructions = 'Drag or Shift+click: rotate about anchor 1 | Right click: anchor 2 and accept';
    elseif strcmp(transformationType, 'similarity')
        instructions = 'Drag or Shift+click: rotate and scale about anchor 1 | Right click: anchor 2 and accept';
    elseif size(anchors, 1) == 1
        instructions = 'Drag or Shift+click: rotate and scale about anchor 1 | Right click: anchor 2 | Enter: accept';
    else
        instructions = 'Drag or Shift+click: shear with anchors 1, 2 fixed | Right click: anchor 3 and accept';
    end
    levelText = '';
    if obj.manual.isBigData
        levelText = sprintf(', shown at pyramid level s%d', level - 1);
    end
    statusText = sprintf('Slices %d -> %d of %d (%d pair(s) aligned%s)\n%s\nSpace: flicker | Ctrl+Z: undo | R: reset | Continue: apply', ...
        z + 1, z, obj.manual.depth, nnz(obj.manual.pairs.changed), levelText, instructions);
    if isfield(obj.manual, 'message') && ~isempty(obj.manual.message)
        statusText = sprintf('%s\n%s', obj.manual.message, statusText);
    end
    obj.view.handles.landmarkHelpText.Text = statusText;
    obj.view.handles.landmarkHelpText.Tooltip = statusText;
end
end

% =========================================================================
function surfaceHandle = makeSurface(parent, faceAlpha)
surfaceHandle = surface(parent, 'XData', [0 1; 0 1], 'YData', [0 0; 1 1], 'ZData', zeros(2), ...
    'CData', zeros(2, 2, 3), 'FaceColor', 'texturemap', 'EdgeColor', 'none', 'FaceAlpha', faceAlpha, ...
    'HitTest', 'off', 'PickableParts', 'none');
end

% =========================================================================
function cover = setTexture(surfaceHandle, crop, edges, factor, contrast, colour)
% Put a crop (from manualReadRegion) on the surface: resize by 1/factor, scale
% to [0 1] with the contrast and tint with colour. XData / YData are set to the
% crop's pixel edges (full-resolution data coordinates), which are returned as
% the covered rectangle [x0 x1 y0 y1]; for the moving surface manualPlaceMoving
% replaces the corners. An empty crop hides the surface and covers nothing.
if isempty(crop)
    surfaceHandle.Visible = 'off';
    cover = [];
    return;
end
if factor > 1 && min(size(crop)) > 2 * factor
    crop = imresize(crop, 1 / factor, 'bilinear');
end
crop = min(max((crop - contrast(1)) / (contrast(2) - contrast(1)), 0), 1);
surfaceHandle.CData = cat(3, crop * colour(1), crop * colour(2), crop * colour(3));
surfaceHandle.XData = [edges(1), edges(2); edges(1), edges(2)];
surfaceHandle.YData = [edges(3), edges(3); edges(4), edges(4)];
surfaceHandle.Visible = 'on';
cover = edges;
end

% =========================================================================
function tf = covers(cover, rect, width, height, tolerance)
% Is the part of rect that lies inside the slice within the covered rectangle?
% Both are [x0 x1 y0 y1] in data coordinates (pixel edges for the cover). The
% tolerance (one level pixel) absorbs the last pyramid pixel, which can stop
% short of the image edge when the image size is not a multiple of the scale.
rect = [max(0.5, rect(1)), min(width + 0.5, rect(2)), max(0.5, rect(3)), min(height + 0.5, rect(4))];
if rect(2) <= rect(1) || rect(4) <= rect(3); tf = true; return; end   % nothing of the slice in view
if isempty(cover); tf = false; return; end
tf = rect(1) >= cover(1) - tolerance && rect(2) <= cover(2) + tolerance && ...
    rect(3) >= cover(3) - tolerance && rect(4) <= cover(4) + tolerance;
end

% =========================================================================
function rectOut = mapRect(rect, matrix)
% Bounding box of a rectangle [x0 x1 y0 y1] mapped through a 3x3 transform.
corners = matrix * [rect([1 2 2 1]); rect([3 3 4 4]); ones(1, 4)];
rectOut = [min(corners(1, :)), max(corners(1, :)), min(corners(2, :)), max(corners(2, :))];
end
