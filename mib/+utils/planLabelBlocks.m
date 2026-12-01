function [blockCounts, maxBlockVoxels] = planLabelBlocks(volumeSize, options)
% PLANLABELBLOCKS - Number of overlapping blocks to cut a 3D volume into for utils.labelsInBlocks.
%
% Syntax:
%   .. code-block:: matlab
%
%      blockCounts = utils.planLabelBlocks(volumeSize, options)
%      [blockCounts, maxBlockVoxels] = utils.planLabelBlocks(volumeSize, options)
%
% The blocks of :func:`utils.labelsInBlocks` are planned so that
%
% - there are at least ``options.minBlocks`` of them (one per worker of the pool,
%   so that every worker gets work);
% - all the blocks that run at the same time fit into 80% of the physical memory
%   that is free when the function is called, minus what the client keeps for the
%   whole run (``assembledBytes`` per voxel of the volume, the assembled labels);
% - the longest side is cut first, and a core is never shorter than twice the
%   overlap (at least 32 voxels), below which most of a block would be overlap.
%   The cutting stops there even when the blocks are still larger than the memory
%   allows, and a volume too small to be cut stays in one piece (``[1 1 1]``).
%
% A block, overlap included, is planned at ``workerBytes`` per voxel (its inputs
% plus the peak of the calculation on the worker), plus with a pool
% ``2 x (sentBytes + 4)`` on the client: up to two blocks per worker are sent or
% waiting there, each holding either its inputs (kept by the future until its
% outputs are fetched) or the labels of its core that came back before an earlier
% block (counted as uint32, 4 bytes). Measured on 1.0e9 voxels with 12 workers by
% the *Membranes to instances* plugin (2026-11-22): the client took 10.5 GB on top
% of the 11.1 GB of the workers, which the plan without this term missed.
%
% Where the free memory cannot be read (``memory`` exists on Windows only) only
% ``minBlocks`` applies, unless ``options.memoryLimit`` gives the limit.
%
% Input Arguments:
%   - **volumeSize** - [1 x 3] ``[height, width, depth]`` of the volume
%   - **options** - structure:
%
%     - ``.pool`` - ``parallel.Pool`` (or any structure with ``.NumWorkers``) or
%       ``[]`` (default) when the blocks run one after the other on the client
%     - ``.minBlocks`` - fewest blocks; default ``pool.NumWorkers``, 1 without a pool
%     - ``.overlap`` - voxels of the neighbours around every block; default 16
%     - ``.workerBytes`` - bytes per voxel of a block on the worker, inputs
%       included (required)
%     - ``.sentBytes`` - bytes per voxel of the inputs sent with a block; default 1
%     - ``.assembledBytes`` - bytes per voxel of the volume that the client keeps
%       during the run; default 0
%     - ``.memoryLimit`` - bytes to plan for instead of the free physical memory;
%       default ``[]``. For tests, and to leave room to other programs
%
% Output Arguments:
%   - **blockCounts** - [1 x 3] blocks along rows, columns and slices
%   - **maxBlockVoxels** - the largest block, overlap included, that the memory
%     allows; ``Inf`` when the memory is not known
%
% See also: utils.labelsInBlocks

% Copyright (C) 2026 Ilya Belevich, University of Helsinki (ilya.belevich @ helsinki.fi)
% part of Microscopy Image Browser, http:\\mib.helsinki.fi
% This program is free software; you can redistribute it and/or
% modify it under the terms of the GNU General Public License
% as published by the Free Software Foundation; either version 2
% of the License, or (at your option) any later version.

if ~isfield(options, 'pool');           options.pool = []; end
if ~isfield(options, 'overlap');        options.overlap = 16; end
if ~isfield(options, 'sentBytes');      options.sentBytes = 1; end
if ~isfield(options, 'assembledBytes'); options.assembledBytes = 0; end
if ~isfield(options, 'memoryLimit');    options.memoryLimit = []; end
numConcurrent = 1;
if ~isempty(options.pool); numConcurrent = options.pool.NumWorkers; end
if ~isfield(options, 'minBlocks');      options.minBlocks = numConcurrent; end
volumeSize = [volumeSize(:)', ones(1, 3 - numel(volumeSize))];

% the largest block of which numConcurrent can be calculated at the same time
clientBytes = 0;
if ~isempty(options.pool); clientBytes = 2 * (options.sentBytes + 4); end
memoryLimit = options.memoryLimit;
maxBlockVoxels = inf;
if isempty(memoryLimit)
    try
        [~, systemView] = memory;
        % physical memory: a calculation that pages to the disk does not finish
        memoryLimit = systemView.PhysicalMemory.Available;
    catch
        memoryLimit = [];
    end
end
if ~isempty(memoryLimit)
    budget = 0.8 * memoryLimit - options.assembledBytes * prod(volumeSize);
    maxBlockVoxels = max(0, budget) / (numConcurrent * (options.workerBytes + clientBytes));
end

% the longest side is cut first
blockCounts = [1 1 1];
shortestCore = max(2 * options.overlap, 32);
largestBlock = @(counts) prod(min(volumeSize, ceil(volumeSize ./ counts) + 2 * options.overlap * (counts > 1)));
while prod(blockCounts) < options.minBlocks || largestBlock(blockCounts) > maxBlockVoxels
    coreSize = volumeSize ./ blockCounts;
    coreSize(volumeSize ./ (blockCounts + 1) < shortestCore) = 0;
    [longestCore, dimension] = max(coreSize);
    if longestCore == 0; break; end
    blockCounts(dimension) = blockCounts(dimension) + 1;
end
end
