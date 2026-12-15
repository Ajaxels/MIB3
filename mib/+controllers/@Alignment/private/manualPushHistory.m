function manualPushHistory(obj, pairMatrix, anchors)
% MANUALPUSHHISTORY - Record the state of the current pair before a change, for Ctrl+Z.
%
% Syntax:
%   .. code-block:: matlab
%
%      manualPushHistory(obj)
%      manualPushHistory(obj, pairMatrix, anchors)
%
% Private helper of the Manual mode. Appends ``.pair``, ``.matrix``,
% ``.anchors`` to ``obj.manual.history``; Ctrl+Z (:meth:`manualKeyPress`) pops
% the last entry and puts that state back on its pair, also when another pair
% is shown by then. A drag passes the state it started from, because the live
% drag has already overwritten ``pairs.matrix``. Kept to the last 200 entries.
%
% Input Arguments:
%   - **pairMatrix** *(optional)* - [3x3] transform to record; default: the
%     current one of pair ``obj.manual.pair``
%   - **anchors** *(optional)* - [n x 2] anchors to record; default: the
%     current ones

% Updates
%

pair = obj.manual.pair;
if nargin < 2; pairMatrix = obj.manual.pairs.matrix{pair}; end
if nargin < 3; anchors = obj.manual.pairs.anchors{pair}; end
obj.manual.history(end + 1) = struct('pair', pair, 'matrix', pairMatrix, 'anchors', anchors);
if numel(obj.manual.history) > 200
    obj.manual.history(1) = [];
end
end
