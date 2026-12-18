function fillTileOrderMenu(obj)
% FILLTILEORDERMENU - Fill the pair view's right-click menu for the seam on screen.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.fillTileOrderMenu()
%
% The ``ContextMenuOpeningFcn`` of ``obj.tileOrderMenu`` (set in
% ``addCallbacks``). First the turning points (:meth:`turnState`): *Pin a turning
% point here* at the right-click, *Remove turning points* and the *Lock scaling*
% check (``obj.lockTurnScale``: a turn about one point keeps the tile's scale,
% Shift during the drag inverts it; greyed out for Rigid, which never scales); all
% stay in the menu, greyed out (with the reason in the text) when turning is not
% available or no more points are used. Then one submenu per tile
% of the seam, the tile on top first,
% each with Move to top / Move up / Move down / Move to bottom
% (:meth:`tileOrder_Callback`); a move that would leave the order unchanged
% (:func:`utils.stitch.moveInTileStack` returns the same stack) is greyed out
% rather than hidden, so the four entries keep their place.
%
% The menu is left EMPTY - which keeps it from appearing - when there is nothing
% to offer:
%
% - the right press became a PAN (``obj.rightDragMoved``, set by
%   ``pairViewButtonDown``). The menu opens when the right button is RELEASED,
%   so without this every pan would end with a menu popping up;
% - the Fix Z boundary view, whose two images are mosaic slices, not tiles;
% - a two-click match in progress, or no seam to act on.
%
% The turning point is taken from ``pairAxes.CurrentPoint`` here, when the menu
% opens, and not from the press in ``pairViewButtonDown``: for a right-click that
% does not move, the menu can open BEFORE the image's ``ButtonDownFcn`` of the same
% press has run, so a point stored there is the previous press (or none yet).
% ``CurrentPoint`` is current, as the pair view's ``WindowButtonMotionFcn``
% (:meth:`pairViewMotion`) is always set. Outside the axes limits nothing is pinned.
%
% .. note::
%    Why a real ``ContextMenu``: opening a ``uicontextmenu`` by hand with
%    ``open(menu, x, y)`` from the right-button-up callback was the first
%    implementation, and on Windows nothing ever appears - the menu is built and
%    opened, then dismissed by the window's own right-click handling.
%
% See also utils.stitch.moveInTileStack, controllers.StitchingInspector.tileOrder_Callback

menu = obj.tileOrderMenu;
if isempty(menu) || ~isvalid(menu); return; end
delete(menu.Children);

panned = obj.rightDragMoved;
obj.rightDragMoved = false;   % a right-click outside the images never resets it
if panned || ~obj.dataValid() || isempty(obj.currentEdgeIdx) || ...
        obj.twoClick.active || obj.boundaryModeActive()
    return;
end

edge = obj.stitching.edges(obj.currentEdgeIdx);
layout = obj.stitching.layout;
positions = obj.stitching.positions;
if isempty(positions); positions = reshape([layout.nomOrigin], 3, []).'; end
tileSizes = reshape([layout.tileSize], 4, []).';
stack = obj.currentTileStack();

if find(stack == edge.j, 1) > find(stack == edge.i, 1)
    pairTiles = [edge.j, edge.i];
else
    pairTiles = [edge.i, edge.j];
end
roleNames   = {'on top', 'below'};
actions     = {'top', 'up', 'down', 'bottom'};
actionNames = {'Move to top', 'Move up', 'Move down', 'Move to bottom'};

turn = obj.turnState();
pinText = 'Pin a turning point here';
pinEnable = 'on';
if turn.maxAnchors == 0
    pinText = sprintf('%s - %s', pinText, turn.reason);
    pinEnable = 'off';
elseif size(turn.anchors, 1) >= turn.maxAnchors
    pinText = sprintf('%s - %s uses %d, remove them first', pinText, ...
        [upper(turn.type(1)), turn.type(2:end)], turn.maxAnchors);
    pinEnable = 'off';
end
pairAxes = obj.view.handles.pairAxes;
pressPoint = pairAxes.CurrentPoint(1, 1:2);
if pressPoint(1) < pairAxes.XLim(1) || pressPoint(1) > pairAxes.XLim(2) || ...
        pressPoint(2) < pairAxes.YLim(1) || pressPoint(2) > pairAxes.YLim(2)
    pinEnable = 'off';
end
uimenu(menu, 'Text', pinText, 'Enable', pinEnable, 'Tag', 'pinTurnPointMenu', ...
    'MenuSelectedFcn', @(~, ~) pinTurnPoint(obj, pressPoint));
removeEnable = 'off';
if ~isempty(turn.anchors); removeEnable = 'on'; end
uimenu(menu, 'Text', 'Remove turning points', 'Enable', removeEnable, 'Tag', 'removeTurnPointsMenu', ...
    'MenuSelectedFcn', @(~, ~) removeTurnPoints(obj));
lockEnable = 'off';
if turn.maxAnchors > 0 && ~strcmp(turn.type, 'rigid'); lockEnable = 'on'; end
uimenu(menu, 'Text', 'Lock scaling (override with Shift)', 'Checked', obj.lockTurnScale, ...
    'Enable', lockEnable, 'Tag', 'lockTurnScaleMenu', 'Separator', 'on', ...
    'MenuSelectedFcn', @(~, ~) toggleScaleLock(obj));

for pairIdx = 1:2
    tileIdx = pairTiles(pairIdx);
    tileMenu = uimenu(menu, 'Text', sprintf('Tile %d (%s)', tileIdx, roleNames{pairIdx}));
    if pairIdx == 1; tileMenu.Separator = 'on'; end
    for actionIdx = 1:numel(actions)
        moved = utils.stitch.moveInTileStack(stack, tileIdx, actions{actionIdx}, positions, tileSizes);
        enableState = 'on';
        if isequal(moved, stack); enableState = 'off'; end
        action = actions{actionIdx};
        uimenu(tileMenu, 'Text', actionNames{actionIdx}, 'Enable', enableState, ...
            'MenuSelectedFcn', @(~, ~) obj.tileOrder_Callback(tileIdx, action));
    end
end
end

% =====================================================================
function pinTurnPoint(obj, point)
% PINTURNPOINT - Add a turning point of the seam on screen.
anchors = obj.turnState().anchors;
obj.turnAnchors = struct('edgeIdx', obj.currentEdgeIdx, 'points', [anchors; point]);
obj.drawTurnAnchors();
obj.setStatus('Turning point pinned - drag tile to turn it about the point, Esc removes the point');
end

% =====================================================================
function toggleScaleLock(obj)
% TOGGLESCALELOCK - Lock scaling of a turn on / off.
obj.lockTurnScale = ~obj.lockTurnScale;
if obj.lockTurnScale
    obj.setStatus('Scaling locked - a turn keeps the tile size; hold Shift during the drag to scale');
else
    obj.setStatus('Scaling unlocked - a turn also scales the tile; hold Shift during the drag to keep the size');
end
end

% =====================================================================
function removeTurnPoints(obj)
obj.turnAnchors = [];
obj.drawTurnAnchors();
obj.setStatus('Turning points removed - a drag shifts the tile again');
end
