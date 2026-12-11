function [indices, cancelled] = indicesUnderLayer(obj, layerName, progressFcn)
% INDICESUNDERLAYER - Object indices with at least one voxel inside the mask or
% the selection, over the whole volume of a disk-backed model.
%
% Syntax:
%   .. code-block:: matlab
%
%      indices = obj.indicesUnderLayer('mask')
%      [indices, cancelled] = obj.indicesUnderLayer('selection', progressFcn)
%
% Used by ``controllers.ObjectClassesEditor.classesFromLayer`` on a BigData
% instance model. Only tiles where both the labels and the chosen layer were
% written are read (``matLevel`` of both layers above 0). Nothing is written:
% the store, the level map and the instance index stay as they are. Below,
% "mask" stands for the chosen layer; the selection is handled the same way
% (its own bit and its own plane of ``matLevel``).
%
% **Which level is read.** Each tile is read where both layers hold valid
% data, without materializing anything. A layer is valid at the level it was
% written at (``matLevel``) and at every coarser one (``setData63`` propagates
% writes coarser); finer levels may be stale until ``getData63`` rebuilds them.
% When the two layers of a tile were written at the same level - the usual
% case - that level is read and the answer is exact. When they differ, the
% finer of the two levels is read for the layer written there, and the other
% layer is read at its own (coarser) level and enlarged by nearest neighbour
% to the finer grid: the voxels of the coarser layer then stand for the
% blocks they cover, as they do on screen at that zoom.
%
% The work is done like ``eraseEverywhere``: one tile plane at a time, per
% pair of levels (labels, mask) present in it, in bands of whole tile rows of
% about 6e7 voxels at the finer level.
%
% Input Arguments:
%   - **layerName** - [char] ``'mask'`` or ``'selection'``
%   - **progressFcn** *(optional)* - [function handle | empty] called before
%     each band as ``cancel = progressFcn(fractionDone)``; returning true stops
%     the scan
%
% Output Arguments:
%   - **indices** - [double column] sorted unique object indices; empty when
%     no object touches the layer, and when the scan was cancelled
%   - **cancelled** - [logical] true when ``progressFcn`` asked to stop

if nargin < 3; progressFcn = []; end
switch lower(layerName)
    case 'mask';      layerGroup = 2;
    case 'selection'; layerGroup = 3;
    otherwise; error('MibBigDataLabels:indicesUnderLayer:layer', 'layerName must be ''mask'' or ''selection'', not ''%s''', layerName);
end
indices = zeros(0, 1);
cancelled = false;
if isempty(obj.matLevel); return; end

voxelBudget = 6e7;
tileSize = obj.tileSize;
groupBits = obj.layerGroupBits();     % [labels, mask, selection]
labelsBits = groupBits(1);
maskBits = groupBits(layerGroup);
labelsLevels = obj.matLevel(:, :, :, 1);
maskLevels = obj.matLevel(:, :, :, layerGroup);
bothWritten = labelsLevels > 0 & maskLevels > 0;
planeCount = size(bothWritten, 3);
found = {};

for tilePlane = 1:planeCount
    planeTiles = bothWritten(:, :, tilePlane);
    if ~any(planeTiles, 'all'); continue; end
    planeLabelsLevels = labelsLevels(:, :, tilePlane);
    planeMaskLevels = maskLevels(:, :, tilePlane);
    fullZ = [(tilePlane-1)*tileSize(3)+1, min(tilePlane*tileSize(3), max(1, obj.depth))];
    levelPairs = unique([planeLabelsLevels(planeTiles), planeMaskLevels(planeTiles)], 'rows');
    for pairId = 1:size(levelPairs, 1)
        labelsLevel = double(levelPairs(pairId, 1));
        maskLevel = double(levelPairs(pairId, 2));
        fineLevel = min(labelsLevel, maskLevel);
        coarseLevel = max(labelsLevel, maskLevel);
        pairTiles = planeTiles & planeLabelsLevels == labelsLevel & planeMaskLevels == maskLevel;
        tileRows = find(any(pairTiles, 2));
        tileCols = find(any(pairTiles, 1));
        scaleFactors = obj.modelScaleFactors(fineLevel, :);
        rowVoxels = (tileSize(1) / scaleFactors(1)) * ((tileCols(end) - tileCols(1) + 1) * tileSize(2) / scaleFactors(2)) * ...
            max(1, tileSize(3) / scaleFactors(3));
        rowsPerBand = max(1, floor(voxelBudget / rowVoxels));
        bandStart = 1;
        while bandStart <= numel(tileRows)
            if ~isempty(progressFcn) && progressFcn((tilePlane - 1) / planeCount)
                cancelled = true;
                indices = zeros(0, 1);
                return;
            end
            bandRows = [tileRows(bandStart), min(tileRows(end), tileRows(bandStart) + rowsPerBand - 1)];
            fullY = [(bandRows(1)-1)*tileSize(1)+1, min(bandRows(2)*tileSize(1), obj.height)];
            fullX = [(tileCols(1)-1)*tileSize(2)+1, min(tileCols(end)*tileSize(2), obj.width)];
            [Yl, Xl, Zl] = obj.regionForLevel(fineLevel, fullY, fullX, fullZ);
            fineBlock = obj.readPackedLevel(fineLevel, Yl, Xl, Zl);
            if coarseLevel == fineLevel
                coarseBlock = fineBlock;
            else
                [Yc, Xc, Zc] = obj.regionForLevel(coarseLevel, fullY, fullX, fullZ);
                coarseBlock = core.MibBigDataLabels.resizeBlockNearest( ...
                    obj.readPackedLevel(coarseLevel, Yc, Xc, Zc), size(fineBlock, 1:3));
            end
            if labelsLevel == fineLevel
                objectBlock = bitand(fineBlock, labelsBits);
            else
                objectBlock = bitand(coarseBlock, labelsBits);
            end
            if maskLevel == fineLevel
                underMask = bitand(fineBlock, maskBits) > 0;
            else
                underMask = bitand(coarseBlock, maskBits) > 0;
            end
            % voxels of the tiles of this level pair; [y x] broadcast over z
            inPair = pairTiles(obj.tileIndexOfLevelPixels(fineLevel, 1, Yl), ...
                obj.tileIndexOfLevelPixels(fineLevel, 2, Xl));
            hits = objectBlock(inPair & underMask & objectBlock > 0);
            if ~isempty(hits); found{end+1} = unique(hits); end %#ok<AGROW>
            bandStart = find(tileRows > bandRows(2), 1);
            if isempty(bandStart); break; end
        end
    end
end
if ~isempty(found)
    indices = unique(double(vertcat(found{:})));
end
end
