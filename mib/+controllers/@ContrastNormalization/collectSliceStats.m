function [mean_val, std_val, cancelled] = collectSliceStats(obj, z1, z2, t, colorCh, useMask, options)
% COLLECTSLICESTATS - Compute per-slice mean and std for one color channel.
%
% Syntax:
%   .. code-block:: matlab
%
%      [mean_val, std_val, cancelled] = obj.collectSliceStats(z1, z2, t, colorCh, useMask, options)
%
% Iterates over slices ``z1:z2`` at time point ``t`` and computes mean and
% standard deviation of pixel intensities.  When ``useMask`` is ``true``,
% statistics are restricted to the pixels flagged by ``obj.BatchOpt.MaskLayer``
% (``'selection'`` or ``'mask'``).  Slices where the mask is empty return
% ``NaN``; the caller is responsible for gap-filling.
%
% With a mask, the mask slice is read before the image slice, and an empty
% one skips the image read. For the ``'selection'`` layer the slices that
% hold no selection at all are found first with
% :meth:`core.MibDataset.getSelectionBoundingBox` (max-reductions over the
% whole layer, a few tens of ms per GiB) and are not read: a selection on a
% few slices of a long stack then costs a few slice reads instead of two per
% slice. The ``'mask'`` layer has no such shortcut (its bit in a packed
% ``MibLabels63`` layer is not the top one, so a max-reduction cannot see
% it) and is checked slice by slice.
%
% Input Arguments:
%   - **obj** - :class:`controllers.ContrastNormalization` instance.
%   - **z1** - first slice index (1-based).
%   - **z2** - last slice index (1-based).
%   - **t** - time-point index.
%   - **colorCh** - scalar color-channel index.
%   - **useMask** - logical; ``true`` to restrict stats to the mask layer.
%   - **options** - struct passed to ``getData2D``; must contain ``.id``.
%     The ``.waitbar`` field (``uiprogressdlg`` or ``[]``) is polled for
%     Cancel before every slice.
%
% Output Arguments:
%   - **mean_val** - ``[maxZ x 1]`` double vector; ``NaN`` for empty-mask slices.
%   - **std_val** - ``[maxZ x 1]`` double vector; ``NaN`` for empty-mask slices.
%   - **cancelled** - logical; ``true`` when the user pressed Cancel. The
%     statistics are then incomplete and must not be used. Nothing is
%     written to the dataset by this method, so a cancel here leaves the
%     image unchanged.

maxZ    = obj.mibModel.I{options.id}.image.depth;
getOpt  = options;
getOpt.t = [t t];

mean_val = zeros(maxZ, 1);
std_val  = zeros(maxZ, 1);
cancelled = false;

% Determine the exclusion value (0 = black, maxInt = white, empty = none)
switch obj.BatchOpt.Exculude{1}
    case 'Whole range';   outliers = [];
    case 'Excude blacks'; outliers = 0;
    case 'Excude whites'; outliers = obj.mibModel.I{options.id}.image.maxInt;
end

% slices without selection are known from one reduction over the layer, so
% that only the selected slices are read
slicesToRead = z1:z2;
if useMask && strcmp(obj.BatchOpt.MaskLayer{1}, 'selection')
    selectionBox = obj.mibModel.I{options.id}.getSelectionBoundingBox([t t]);
    mean_val(slicesToRead) = NaN;
    std_val(slicesToRead)  = NaN;
    if isempty(selectionBox); return; end
    slicesToRead = max(z1, selectionBox(5)):min(z2, selectionBox(6));
end

for z = slicesToRead
    if ~isempty(options.waitbar) && options.waitbar.CancelRequested
        cancelled = true;
        return;
    end

    if useMask
        % the mask slice first: an empty one needs no image read
        maskSlice = cell2mat(obj.mibModel.getData2D(obj.BatchOpt.MaskLayer{1}, z, [], colorCh, getOpt));
        if max(maskSlice(:)) == 0
            mean_val(z) = NaN;
            std_val(z)  = NaN;
            continue;
        end
        currentImage = cell2mat(obj.mibModel.getData2D('image', z, [], colorCh, getOpt));
        pixelValues = double(currentImage(maskSlice == 1));
    else
        currentImage = cell2mat(obj.mibModel.getData2D('image', z, [], colorCh, getOpt));
        if isempty(outliers)
            pixelValues = double(currentImage(:));
        elseif outliers == 0
            pixelValues = double(currentImage(currentImage > 0));
        else
            pixelValues = double(currentImage(currentImage < outliers));
        end
    end

    if isempty(pixelValues)
        mean_val(z) = NaN;
        std_val(z)  = NaN;
    else
        mean_val(z) = mean(pixelValues);
        std_val(z)  = std(pixelValues);
    end
end
end
