function manualAcceptPair(obj)
% MANUALACCEPTPAIR - Accept the current pair and show the next one.
%
% Syntax:
%   .. code-block:: matlab
%
%      manualAcceptPair(obj)
%
% Private helper of the Manual mode, called by ``Enter``
% (:meth:`manualKeyPress`) and by the last anchor of an anchor type - the 2nd
% in ``rigid`` / ``similarity``, the 3rd in ``affine`` (:meth:`manualButtonDown`).
% The transform of the pair is already stored; accepting only shows the next
% pair:
%
%   - ``'slices'`` - the view moves to slice ``z + 1``, i.e. to the pair
%     ``(z + 1, z + 2)``, through ``SliceChanged`` - the session listener
%     renders it
%   - ``'channels'`` - the next moving channel on the same slice; after the
%     last channel the first one again, which is the only way back to an
%     earlier channel besides Ctrl+Z (the slice keys browse slices)
%
% On the last slice pair the view stays and the status says to apply.

% Updates
%

pair = obj.manual.pair;
numberOfPairs = numel(obj.manual.pairs.changed);
if strcmp(obj.manual.kind, 'channels')
    source = manualPairSource(obj);
    if pair < numberOfPairs
        obj.manual.message = sprintf('Channel %d -> %d accepted.', source.movChannel, source.refChannel);
        obj.manual.pair = pair + 1;
    elseif numberOfPairs > 1
        obj.manual.message = sprintf(['Channel %d -> %d accepted; this was the last channel, ' ...
            'back to the first one. Press Continue to apply the alignment.'], source.movChannel, source.refChannel);
        obj.manual.bannerNote = 'All channels done - back to the first one';     % shown by manualRender
        obj.manual.bannerNotePair = 1;
        obj.manual.pair = 1;
    else
        obj.manual.message = 'Channel accepted. Press Continue to apply the alignment.';
        obj.manual.bannerNote = 'Channel accepted - press Continue to apply';
        obj.manual.bannerNotePair = pair;
    end
    obj.manualRender(true);
    return;
end
if pair + 1 > numberOfPairs
    obj.manual.message = 'This was the last pair. Press Continue to apply the alignment.';
    obj.manual.bannerNote = 'Last pair - press Continue to apply';
    obj.manual.bannerNotePair = pair;
    obj.manualRender(false);
    return;
end
z = obj.manual.z;
obj.manual.message = sprintf('Pair %d -> %d accepted.', z + 1, z);
dataset = obj.mibModel.I{obj.manual.id};
dataset.slices{3} = [z + 1, z + 1];
notify(obj.mibModel, 'SliceChanged');
end
