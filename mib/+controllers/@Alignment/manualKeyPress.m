function consumed = manualKeyPress(obj, key, modifier)
% MANUALKEYPRESS - Keys of the image view during the Manual alignment session.
%
% Syntax:
%   .. code-block:: matlab
%
%      consumed = obj.manualKeyPress(key, modifier)
%
% Registered as ``MibController.keyPressOverride`` by :meth:`Manual_Alignment`:
% ``MibController.gui_WindowKeyPressFcn`` offers every key here first and runs
% MIB's own shortcut only when this returns ``false``. Taken over:
%
% ==========  ===============================================================
% Key         Action
% ==========  ===============================================================
% Enter       accept the pair, go to the next one (:func:`manualAcceptPair`;
%             in a ``'channels'`` session after the last channel back to
%             the first, so every channel can be revisited)
% Esc         cancel the drag in progress; otherwise remove the last anchor
% Ctrl+Z      undo the last change of the session (any pair; the view moves
%             to that pair - its slice, or its channel on the shown slice).
%             MIB's own undo is not reachable during the session - nothing
%             has been written to the dataset yet
% Space       show / hide the moving image (flicker)
% R           reset the pair: identity transform, no anchors
% Shift       (not consumed) show the correlation ROI box at the cursor
% ==========  ===============================================================
%
% Everything else, including the slice keys, reaches MIB unchanged.
%
% Input Arguments:
%   - **key** - [char] lowercase key name of the event
%   - **modifier** - [cell] modifiers held
%
% Output Arguments:
%   - **consumed** - [logical] ``true`` when the key was used here

% Updates
%

consumed = false;
if isempty(obj.manual); return; end
hasControl = any(strcmp(modifier, 'control'));
pair = obj.manual.pair;

switch key
    case 'shift'
        manualUpdateRoiBox(obj);
        return;     % MIB keeps tracking the modifier
    case 'return'
        if ~isempty(obj.manual.drag); return; end
        manualAcceptPair(obj);
    case 'escape'
        if ~isempty(obj.manual.drag)
            obj.manual.drag.cancelFcn();
        elseif ~isempty(obj.manual.pairs.anchors{pair})
            manualPushHistory(obj);
            obj.manual.pairs.anchors{pair}(end, :) = [];
            obj.manual.message = 'Last anchor removed.';
            obj.manualRender(false);
        end
    case 'z'
        if ~hasControl; return; end
        if ~isempty(obj.manual.drag); obj.manual.drag.cancelFcn(); end
        if isempty(obj.manual.history)
            obj.manual.message = 'Nothing to undo.';
            obj.manualRender(false);
        else
            entry = obj.manual.history(end);
            obj.manual.history(end) = [];
            obj.manual.pairs.matrix{entry.pair} = entry.matrix;
            obj.manual.pairs.anchors{entry.pair} = entry.anchors;
            obj.manual.pairs.changed(entry.pair) = ~isequal(entry.matrix, eye(3));
            obj.manual.message = sprintf('Undone (%d more step(s) to undo).', numel(obj.manual.history));
            if entry.pair ~= pair && strcmp(obj.manual.kind, 'channels')
                obj.manual.pair = entry.pair;     % same slice, the channel of that change
                obj.manualRender(true);
            elseif entry.pair ~= pair
                dataset = obj.mibModel.I{obj.manual.id};
                dataset.slices{3} = [entry.pair, entry.pair];
                notify(obj.mibModel, 'SliceChanged');
            else
                obj.manualRender(true);
            end
        end
    case 'space'
        if hasControl; return; end
        obj.manual.movingVisible = ~obj.manual.movingVisible;
        obj.manualRender(false);
    case 'r'
        if hasControl || ~isempty(obj.manual.drag); return; end
        manualPushHistory(obj);
        obj.manual.pairs.matrix{pair} = eye(3);
        obj.manual.pairs.anchors{pair} = zeros(0, 2);
        obj.manual.pairs.changed(pair) = false;
        obj.manual.message = 'Pair reset.';
        obj.manualRender(true);
    otherwise
        return;
end
consumed = true;
end
