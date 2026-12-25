function [newSize, factor] = getDownsampledSize(imageSize, dataDimension, downsamplingOpt)
% GETDOWNSAMPLEDSIZE - Size of an image after the downsampling before DeepMIB prediction.
%
% Syntax:
%   .. code-block:: matlab
%
%      [newSize, factor] = deepmib.getDownsampledSize(imageSize, dataDimension, downsamplingOpt)
%
% Used by the Blocked-image prediction (``startPredictionBlockedImage``) and by the
% prediction of zarr images (``predictZarrStore``), when "Image downsampling"
% (``BatchOpt.P_ImageDownsampling``) is on. The images are resized to ``newSize``
% before the prediction, the results back to ``imageSize``.
%
% ``downsamplingOpt.Mode``:
%
%   - ``'Downsampling factor'`` - each side is divided by its factor and rounded. With
%     ``KeepAspectRatio`` the first factor is used for all dimensions;
%   - ``'Image size'`` - with ``KeepAspectRatio`` the image is fitted inside
%     ``ImageSize``: one side gets the requested length, the other one is the same or
%     shorter. Without it both sides get the requested length. An image smaller than
%     ``ImageSize`` is enlarged, so all images reach the network at the same size.
%
% Depth changes only for 3D networks (``dataDimension`` 3); 2D and 2.5D networks predict
% every slice of the image. In the ``'Image size'`` mode the depth follows the XY scale with
% ``KeepAspectRatio``, and ``Factor(3)`` without it.
%
% Input Arguments:
%   - **imageSize** - [1x3 double] ``[height, width, depth]`` of the image, pixels
%   - **dataDimension** - [numeric] 2, 2.5 or 3, dimension of the network
%   - **downsamplingOpt** - struct, see the ``ImageDownsamplingOpt`` property of
%     ``controllers.MibDeep``:
%
%     - ``.Mode`` - [char] ``'Downsampling factor'`` or ``'Image size'``
%     - ``.KeepAspectRatio`` - [logical] same scale for all dimensions
%     - ``.Factor`` - [1x3 double] factors for ``[x, y, z]``
%     - ``.ImageSize`` - [1x2 double] ``[width, height]``, pixels
%
% Output Arguments:
%   - **newSize** - [1x3 double] ``[height, width, depth]`` after the downsampling, at least 1
%   - **factor** - [double] XY factor, the mean of X and Y when they differ; used for
%     smoothing of the results
%
% Usage:
%   **Example 1** - a photo for a network with the input of 768 x 1024 pixels
%
%   .. code-block:: matlab
%
%      downsamplingOpt = struct('Mode', 'Image size', 'KeepAspectRatio', true, ...
%          'Factor', [2 2 2], 'ImageSize', [768 1024]);
%      newSize = deepmib.getDownsampledSize([4608 3456 1], 2, downsamplingOpt);   % [1024 768 1]
%

switch downsamplingOpt.Mode
    case 'Downsampling factor'
        factors = downsamplingOpt.Factor([2 1 3]);  % [x y z] -> [y x z]
        if downsamplingOpt.KeepAspectRatio; factors(:) = downsamplingOpt.Factor(1); end
    case 'Image size'
        factors = [imageSize(1)/downsamplingOpt.ImageSize(2), imageSize(2)/downsamplingOpt.ImageSize(1), downsamplingOpt.Factor(3)];
        if downsamplingOpt.KeepAspectRatio; factors(:) = max(factors(1:2)); end
end
if dataDimension ~= 3; factors(3) = 1; end

newSize = max(1, round(imageSize ./ factors));
factor = mean(factors(1:2));
end
