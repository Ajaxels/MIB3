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
% in ``rigid`` / ``similarity``, the 3rd in ``affine`` (:meth:`manualButtonDown`). The transform of the pair is already stored;
% accepting only moves the view to slice ``z + 1``, i.e. to the pair
% ``(z + 1, z + 2)``, through ``SliceChanged`` - the session listener renders
% it. On the last pair the view stays and the status says to apply.

% Updates
%

z = obj.manual.z;
if z + 1 > obj.manual.depth - 1
    obj.manual.message = 'This was the last pair. Press Continue to apply the alignment.';
    obj.manualRender(false);
    return;
end
obj.manual.message = sprintf('Pair %d -> %d accepted.', z + 1, z);
dataset = obj.mibModel.I{obj.manual.id};
dataset.slices{3} = [z + 1, z + 1];
notify(obj.mibModel, 'SliceChanged');
end
