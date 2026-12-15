function source = manualPairSource(obj)
% MANUALPAIRSOURCE - Slices and colour channels of the reference and moving image of the shown pair.
%
% Syntax:
%   .. code-block:: matlab
%
%      source = manualPairSource(obj)
%
% Private helper of the Manual modes (see :meth:`Manual_Alignment`). The pair
% ``obj.manual.pair`` is shown on slice ``obj.manual.z``:
%
%   - ``kind = 'slices'`` - reference slice ``z``, moving slice ``z + 1``, both
%     in channel ``obj.manual.colorChannel`` (``pair == z``)
%   - ``kind = 'channels'`` - reference channel ``obj.manual.referenceChannel``,
%     moving channel ``obj.manual.movingChannels(pair)``, both on slice ``z``
%
% Output Arguments:
%   - **source** - struct: ``.refSlice``, ``.movSlice``, ``.refChannel``,
%     ``.movChannel``

% Updates
%

z = obj.manual.z;
if strcmp(obj.manual.kind, 'channels')
    source = struct('refSlice', z, 'movSlice', z, ...
        'refChannel', obj.manual.referenceChannel, ...
        'movChannel', obj.manual.movingChannels(obj.manual.pair));
else
    source = struct('refSlice', z, 'movSlice', z + 1, ...
        'refChannel', obj.manual.colorChannel, 'movChannel', obj.manual.colorChannel);
end
end
