function options = normalizeMapping(obj, colorChannel, options)
% NORMALIZEMAPPING - Apply a fixed linear mapping, output = Gain x input + Offset, to every slice and time point.
%
% Syntax:
%   .. code-block:: matlab
%
%      options = obj.normalizeMapping(colorChannel, options)
%
% The *Mapping* mode. Unlike the other modes no statistics are taken from the
% image: each channel gets the same straight line on every slice and time
% point, with ``Gain`` and ``Offset`` from :meth:`channelSetting` (per channel
% with ``PerChannelValues``, else common). The line usually comes from
% :meth:`measureBtn_Callback`, which fits it between the masked region of a
% sample image and that of a reference image, so that it can then be applied
% to any number of images taken under the same conditions without masking
% each of them. ``Exculude``, ``Target`` and ``MaskLayer`` are not used here.
%
% The arithmetic is done in double and written back with ``setData2D``,
% which rounds and saturates to the class of the image (a negative result
% becomes 0, one above ``maxInt`` becomes ``maxInt``). Slices are read in the
% XY orientation whatever the shown one is.
%
% Input Arguments:
%   - **obj** - :class:`controllers.ContrastNormalization` instance.
%   - **colorChannel** - ``[1 x N]`` vector of color-channel indices to process.
%   - **options** - struct with fields:
%
%     - ``.id`` - dataset index.
%     - ``.t1``, ``.t2`` - first and last time point.
%     - ``.waitbar`` - handle to the ``uiprogressdlg``; may be ``[]``.
%     - ``.waitbarOffset`` - base progress value before this target starts.
%     - ``.totalSteps`` - total number of (channel x slice x time point) steps.
%
% Output Arguments:
%   - **options** - the input struct with ``.gainValsStr`` / ``.offsetValsStr``
%     (for the action log) filled in, and with:
%
%     - ``.cancelled`` - set to ``true`` when the user pressed Cancel; the
%       waitbar is polled before every slice
%     - ``.modified`` - set to ``true`` once the first slice has been written

id = options.id;
maxZ = obj.mibModel.I{id}.image.depth;
gainValsStr = '';
offsetValsStr = '';
step = 0;

for chIdx = 1:numel(colorChannel)
    colorCh = colorChannel(chIdx);
    gain = obj.channelSetting('Gain', colorCh);
    offset = obj.channelSetting('Offset', colorCh);
    gainValsStr = appendStatStr(gainValsStr, gain, '%g');
    offsetValsStr = appendStatStr(offsetValsStr, offset, '%.0f');
    fprintf('ContrastNormalization: ColCh %d, Mapping, Gain: %g, Offset: %g\n', colorCh, gain, offset);

    getOpt = options;
    for t = options.t1:options.t2
        getOpt.t = [t t];
        for z = 1:maxZ
            if ~isempty(options.waitbar) && options.waitbar.CancelRequested
                options.cancelled = true;
                return;
            end
            currentImage = cell2mat(obj.mibModel.getData2D('image', z, 3, colorCh, getOpt));
            obj.mibModel.setData2D(double(currentImage) * gain + offset, 'image', z, 3, colorCh, getOpt);
            options.modified = true;

            step = step + 1;
            if ~isempty(options.waitbar)
                options.waitbar.Value = min(1, (options.waitbarOffset + step) / options.totalSteps);
            end
        end
    end
end

options.gainValsStr = gainValsStr;
options.offsetValsStr = offsetValsStr;
end

function str = appendStatStr(str, value, format)
if isempty(str)
    str = sprintf(format, value);
else
    str = sprintf(['%s, ' format], str, value);
end
end
