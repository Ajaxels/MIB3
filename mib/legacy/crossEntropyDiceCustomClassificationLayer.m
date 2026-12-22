% This program is free software: you can redistribute it and/or modify
% it under the terms of the GNU General Public License as published by
% the Free Software Foundation, either version 3 of the License, or
% (at your option) any later version.
%
% This program is distributed in the hope that it will be useful,
% but WITHOUT ANY WARRANTY; without even the implied warranty of
% MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
% GNU General Public License for more details.
% You should have received a copy of the GNU General Public License
% along with this program.  If not, see <https://www.gnu.org/licenses/>

% Author: Ilya Belevich, University of Helsinki (ilya.belevich @ helsinki.fi)
% part of Microscopy Image Browser, http:\\mib.helsinki.fi 
% Date: 22.12.2026

classdef crossEntropyDiceCustomClassificationLayer < nnet.layer.ClassificationLayer
    % This layer implements cross-entropy plus Dice averaged over the classes of the batch
    % for training semantic segmentation networks with trainNetwork; the calculation and its
    % rationale are in deepmib.customCrossEntropyDiceLoss

    properties
        dataDimension   % value defining dimension of the data: 2, 2.5, 3
    end

    methods
        function layer = crossEntropyDiceCustomClassificationLayer(name, dataDimension)
            % layer = crossEntropyDiceCustomClassificationLayer(name, dataDimension) creates the output
            % layer with the specified name for 2D (2), 2.5D (2.5) or 3D (3) data
            layer.Name = name;
            layer.dataDimension = dataDimension;
            layer.Description = 'Custom cross-entropy + Dice loss';
        end

        function loss = forwardLoss(layer, Y, T)
            % loss = forwardLoss(layer, Y, T) returns the loss between
            % the predictions Y and the training targets T
            loss = deepmib.customCrossEntropyDiceLoss(Y, T, layer.dataDimension);
        end
    end
end
