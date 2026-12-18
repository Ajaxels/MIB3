function drawTurnAnchors(obj)
% DRAWTURNANCHORS - Mark the turning points of the seam on screen in the pair view.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.drawTurnAnchors()
%
% Called after every render of the pair view (:meth:`renderPairView`) and when a
% drag starts (:meth:`pairViewButtonDown`), both of which clear the axes. The
% markers ignore the mouse, so a press on one still reaches the tile below.
%
% See also controllers.StitchingInspector.turnState

if ~obj.hasWidget('pairAxes'); return; end
pairAxes = obj.view.handles.pairAxes;
delete(findobj(pairAxes, 'Tag', 'turnAnchor'));
anchors = obj.turnState().anchors;
if isempty(anchors); return; end
holdState = ishold(pairAxes);
hold(pairAxes, 'on');
markerColor = [1 0.85 0];
line(pairAxes, anchors(:, 1), anchors(:, 2), 'LineStyle', 'none', 'Marker', 'o', ...
    'MarkerSize', 12, 'LineWidth', 2, 'Color', markerColor, 'Tag', 'turnAnchor', ...
    'HitTest', 'off', 'PickableParts', 'none');
line(pairAxes, anchors(:, 1), anchors(:, 2), 'LineStyle', 'none', 'Marker', '+', ...
    'MarkerSize', 12, 'LineWidth', 1, 'Color', markerColor, 'Tag', 'turnAnchor', ...
    'HitTest', 'off', 'PickableParts', 'none');
if ~holdState; hold(pairAxes, 'off'); end
end
