function [edges, ranking, cancelled] = scoreSeams(layout, edges, positions, options)
% SCORESEAMS - Pixel-based seam quality of every edge at the SOLVED positions.
%
% Syntax:
%   .. code-block:: matlab
%
%      [edges, ranking] = utils.stitch.scoreSeams(layout, edges, positions)
%      [edges, ranking] = utils.stitch.scoreSeams(layout, edges, positions, options)
%      [edges, ranking, cancelled] = utils.stitch.scoreSeams(layout, edges, positions, options)
%
% For every edge, reads the two tiles' overlap strips AT THE SOLVED POSITIONS
% and stores their zero-mean normalised cross-correlation in
% ``edges(k).seamScore`` (range ``[-1, 1]``; higher = better seam). This is the
% inspector's primary ranking metric (see
% ``development/stitching/plan_inspector.md``): a confidently WRONG pairwise
% measurement - RANSAC or phase correlation locked one period off on repetitive
% content - satisfies the solver perfectly on a chain-like graph (zero
% residual), but its pixels do not agree at the solved placement, so only
% re-checking actual pixels catches it. Edges whose tiles do not overlap at all
% at the solved positions get ``seamScore = NaN`` (worst possible).
%
% **3D (z-stack tiles):** the strips are aligned in depth by the solved ``dz``
% and scored as the MEAN of per-slice 2D NCCs over the overlapping slab (the
% same metric ``measureAllPairs`` uses to choose ``dz`` - a volumetric NCC
% would inherit the thick-slab bias and stay high at wrong offsets). A
% cross-layer edge whose tiles TOUCH at the solved ``dz`` (the upper tile starts
% on the slice right after the lower one ends - always the case for a series of
% single-slice sections) is scored on the two facing slices instead, the same
% fallback ``measureAllPairs`` measures it with; adjacent sections differ, so
% such a score runs lower than a true overlap of the same quality. Any other
% lack of slab overlap at the solved ``dz`` scores ``NaN``. Cross-layer (``direction ==
% 'z'``) edges are additionally re-scored at ``dz ± dzScanRadius``: when a
% neighbouring offset beats the solved one by ``dzHintMargin`` the difference
% is stored in ``edges(k).dzHint`` (e.g. ``+2`` = the pixels prefer ``dz + 2``);
% ``dzHint = 0`` means the solved ``dz`` is the local optimum.
%
% The returned ``ranking`` orders edges for worst-first review: pruned
% (``valid = false``) edges first, then by seam score ascending with ``NaN``
% scores leading.
%
% **Rigid / Similarity / Affine solves** (``options.tforms``): the overlap is read
% from tile i as usual, and tile j is SAMPLED where the transforms put it - every
% strip pixel of tile i is mapped into tile j (``inv(T_j) * T_i``) and read there by
% linear interpolation, so the score rates what the fusers will write. Strip pixels
% that fall outside tile j are left out of the correlation. A pair whose relative
% linear part moves no corner of tile j by half a pixel is scored as a translation
% (by its offset in tile i's frame), exactly as without ``tforms``.
%
% Input Arguments:
%   - **layout** - [struct array] tile layout (``.tileSize``, reader fields).
%   - **edges** - [struct array] from :func:`utils.stitch.measureAllPairs`.
%   - **positions** - [N x 3 double] solved ``[y x z]`` origins.
%   - **options** *(optional)* - struct with fields:
%
%     - ``.colorChannel`` - [double|char] channel to score on, or ``'max'``
%       (default: ``1``; same semantics as ``measureAllPairs``)
%     - ``.maxStripPx`` - [double] strips longer than this are downsampled
%       before correlation (default: ``1024``)
%     - ``.maxScoreSlices`` - [double] at most this many z-slices of the
%       overlap slab are correlated, evenly sampled (default: ``16``)
%     - ``.dzScanRadius`` - [double] cross-layer edges are re-scored at
%       ``dz ± radius`` to fill ``dzHint``; ``0`` disables (default: ``2``)
%     - ``.dzHintMargin`` - [double] a neighbouring dz must beat the solved
%       one by this much before it is hinted (default: ``0.05``)
%     - ``.cacheSizeBytes`` - [double] LRU tile-cache budget (default: ``2*1024^3``)
%     - ``.readerFcn`` - [function_handle] reuse an existing tile reader (optional)
%     - ``.tforms`` - [N x 1 cell] per-tile 3x3 tile-local -> global xy transforms
%       of a Rigid / Similarity / Affine solve (:func:`utils.stitch.solveGlobalAffine`);
%       ``{}`` (default) = translation, from ``positions``
%     - ``.showWaitbar`` / ``.parentFigure`` - progress dialog (default: off).
%       The dialog is ``Cancelable``: scoring re-reads every overlap from disk,
%       which on a large mosaic is the slowest advisory step in the tool.
%
% Output Arguments:
%   - **edges** - the input edges with ``.seamScore`` and ``.dzHint`` filled in.
%     **When cancelled, EVERY score is cleared** (``seamScore = []``,
%     ``dzHint = 0``), including the ones already computed and any the input
%     carried. A partial set would be worse than none: the quality chip and the
%     inspector's ranking both take a MINIMUM over the scored seams, so scoring
%     half of them and stopping would rate the mosaic on its better half and
%     silently ignore the seams nobody looked at. Whatever the input scores
%     described, it was a different placement - this function is only ever run
%     after the positions changed.
%   - **ranking** - [1 x M double] edge indices in worst-first review order;
%     plain input order ``1:M`` when cancelled (there is nothing to rank by).
%   - **cancelled** - [logical] ``true`` when the user pressed Cancel on the
%     progress dialog before all edges were scored; ``false`` otherwise (always
%     ``false`` when ``showWaitbar`` is off or no dialog was shown).
%
% **Example** - score and list the three worst seams:
%
%   .. code-block:: matlab
%
%      [edges, ranking] = utils.stitch.scoreSeams(layout, edges, positions);
%      worst = edges(ranking(1:3));

if nargin < 4; options = struct(); end
if ~isfield(options, 'colorChannel');   options.colorChannel = 1; end
if ~isfield(options, 'maxStripPx');     options.maxStripPx = 1024; end
if ~isfield(options, 'maxScoreSlices'); options.maxScoreSlices = 16; end
if ~isfield(options, 'dzScanRadius');   options.dzScanRadius = 2; end
if ~isfield(options, 'dzHintMargin');   options.dzHintMargin = 0.05; end
if ~isfield(options, 'cacheSizeBytes'); options.cacheSizeBytes = 2 * 1024^3; end
if ~isfield(options, 'correction');      options.correction = []; end
if ~isfield(options, 'tforms');         options.tforms = {}; end
if ~isfield(options, 'showWaitbar');    options.showWaitbar = false; end
if ~isfield(options, 'parentFigure');   options.parentFigure = []; end

numEdges = numel(edges);
ranking = 1:numEdges;
cancelled = false;
if numEdges == 0; return; end

if isfield(options, 'readerFcn') && ~isempty(options.readerFcn)
    readerFcn = options.readerFcn;
else
    readerFcn = utils.stitch.makeTileReader(layout, ...
        struct('cacheSizeBytes', options.cacheSizeBytes, 'correction', options.correction));
end

% uiprogressdlg errors on an invisible parent (e.g. a GUI scored during its
% own startup, before the figure is shown) - skip the dialog in that case.
progressDialog = [];
if options.showWaitbar && ~isempty(options.parentFigure) && ...
        isvalid(options.parentFigure) && strcmp(options.parentFigure.Visible, 'on')
    progressDialog = uiprogressdlg(options.parentFigure, 'Value', 0, 'Cancelable', 'on', ...
        'Message', 'Scoring seams...', 'Title', 'Stitching');
end

for k = 1:numEdges
    if ~isempty(progressDialog) && isvalid(progressDialog) && progressDialog.CancelRequested
        cancelled = true;
        break;
    end
    [edges(k).seamScore, edges(k).dzHint] = scoreOne(layout, edges(k), ...
        positions, readerFcn, options);
    if ~isempty(progressDialog) && isvalid(progressDialog)
        progressDialog.Value = k / numEdges;
    end
end
if ~isempty(progressDialog) && isvalid(progressDialog)
    close(progressDialog);
end

if cancelled
    % Drop the partial result rather than hand back a half-scored edge set -
    % see the note on the `edges` output. deal also CREATES the two fields when
    % the cancel came before the first edge was scored.
    [edges.seamScore] = deal([]);
    [edges.dzHint]    = deal(0);
    ranking = 1:numEdges;
    return;
end

% Worst-first review order: pruned edges lead, then seam score ascending with
% NaN (no overlap at solved positions - definitely broken) before everything.
% Shared with every consumer that re-derives the order WITHOUT re-reading pixels.
ranking = utils.stitch.rankSeams(edges);
end

% =====================================================================
function [seamScore, dzHint] = scoreOne(layout, edge, positions, readerFcn, options)
% SCOREONE - Slab NCC of one edge at the solved positions + dz preference hint.
dzHint = 0;
sizeI = layout(edge.i).tileSize;
sizeJ = layout(edge.j).tileSize;
deltaYXZ = round(positions(edge.j, :) - positions(edge.i, :));
deltaYX = deltaYXZ(1:2);
solvedDz = 0;
if numel(deltaYXZ) >= 3; solvedDz = deltaYXZ(3); end
pairTform = [];   % tile j-local -> tile i-local, only when the pair is turned
if ~isempty(options.tforms)
    pairTform = double(options.tforms{edge.i}) \ double(options.tforms{edge.j});
    % in tile i's frame: with tile i itself turned, the global offset is not the local one
    cornerXY = pairTform(1:2, :) * [1; 1; 1] - [1; 1];
    deltaYX = round([cornerXY(2), cornerXY(1)]);
    cornerMove = (pairTform(1:2, 1:2) - eye(2)) * [sizeJ(2), sizeJ(2); sizeJ(1), -sizeJ(1)] / 2;
    if max(abs(cornerMove(:))) < 0.5
        pairTform = [];
    else
        centreJ = [(sizeJ(2) + 1) / 2; (sizeJ(1) + 1) / 2];   % overlap of the turned footprint
        centreShift = pairTform(1:2, 1:2) * centreJ + pairTform(1:2, 3) - centreJ;
        deltaYX = round([centreShift(2), centreShift(1)]);
    end
end

% Overlap in tile-i local coordinates: pixel (r, c) of tile i is pixel
% (r - dy, c - dx) of tile j.
rowRange = [max(1, 1 + deltaYX(1)), min(sizeI(1), sizeJ(1) + deltaYX(1))];
colRange = [max(1, 1 + deltaYX(2)), min(sizeI(2), sizeJ(2) + deltaYX(2))];
if rowRange(2) - rowRange(1) < 3 || colRange(2) - colRange(1) < 3
    seamScore = NaN;   % (nearly) no overlap at the solved placement
    return;
end

bboxA = [rowRange; colRange];
stripA = reduceChannels(readerFcn(edge.i, bboxA), options.colorChannel);
if isempty(pairTform)
    bboxB = [rowRange - deltaYX(1); colRange - deltaYX(2)];
    stripB = reduceChannels(readerFcn(edge.j, bboxB), options.colorChannel);
    % Downsample long strips (XY only) for speed - both by the same factor.
    longestSide = max([size(stripA, 1), size(stripA, 2)]);
    if longestSide > options.maxStripPx
        ratio = options.maxStripPx / longestSide;
        stripA = imresize(stripA, ratio, 'bilinear');
        stripB = imresize(stripB, ratio, 'bilinear');
    end
else
    [stripA, stripB] = sampleTurnedPair(stripA, bboxA, edge.j, sizeJ, pairTform, ...
        readerFcn, options);
    if isempty(stripA)
        seamScore = NaN;   % the turned tile j covers (nearly) none of the overlap
        return;
    end
end

seamScore = slabScore(stripA, stripB, solvedDz, options.maxScoreSlices);
isZEdge = isfield(edge, 'direction') && strcmp(edge.direction, 'z');
if isnan(seamScore) && isZEdge
    seamScore = facingSliceScore(stripA, stripB, solvedDz);
end

% Cross-layer edges: scan dz ± radius so a Z misalignment becomes an
% actionable hint ("the pixels prefer dz+2"), not just a low score.
if isZEdge && options.dzScanRadius > 0 && max(size(stripA, 3), size(stripB, 3)) > 1
    bestScore = seamScore;
    if isnan(bestScore); bestScore = -Inf; end
    bestDz = solvedDz;
    radius = round(options.dzScanRadius);
    for candidateDz = [solvedDz - (1:radius), solvedDz + (1:radius)]
        candidateScore = slabScore(stripA, stripB, candidateDz, options.maxScoreSlices);
        if ~isnan(candidateScore) && candidateScore > bestScore
            bestScore = candidateScore;
            bestDz = candidateDz;
        end
    end
    referenceScore = seamScore;
    if isnan(referenceScore); referenceScore = -Inf; end
    if bestDz ~= solvedDz && bestScore > referenceScore + options.dzHintMargin
        dzHint = bestDz - solvedDz;
    end
end
end

% =====================================================================
function [stripA, stripB] = sampleTurnedPair(stripA, bboxA, tileJ, sizeJ, pairTform, readerFcn, options)
% SAMPLETURNEDPAIR - The overlap strip of tile i and tile j sampled at the same
% points, tile j turned by pairTform (j-local -> i-local). Points outside tile j
% are NaN in both; [] when fewer than 64 remain.
ratio = min(1, options.maxStripPx / max(size(stripA, 1), size(stripA, 2)));
if ratio < 1
    stripA = imresize(stripA, ratio, 'bilinear');
end
% centres of the (downsampled) strip pixels, in tile-i pixels
rowsA = bboxA(1, 1) - 1 + ((1:size(stripA, 1))' - 0.5) / ratio + 0.5;
colsA = bboxA(2, 1) - 1 + ((1:size(stripA, 2)) - 0.5) / ratio + 0.5;
[gridX, gridY] = meshgrid(colsA, rowsA);
pointsJ = pairTform \ [gridX(:)'; gridY(:)'; ones(1, numel(gridX))];
inside = pointsJ(1, :) >= 1 & pointsJ(1, :) <= sizeJ(2) & pointsJ(2, :) >= 1 & pointsJ(2, :) <= sizeJ(1);
if nnz(inside) < 64
    stripA = []; stripB = [];
    return;
end
bboxB = [max(1, floor(min(pointsJ(2, inside)))), min(sizeJ(1), ceil(max(pointsJ(2, inside)))); ...
         max(1, floor(min(pointsJ(1, inside)))), min(sizeJ(2), ceil(max(pointsJ(1, inside))))];
regionB = reduceChannels(readerFcn(tileJ, bboxB), options.colorChannel);
% the same smoothing as tile i: downsample the region, then sample it
regionRatio = min(1, ratio);
if regionRatio < 1
    regionB = imresize(regionB, regionRatio, 'bilinear');
end
sampleX = (pointsJ(1, :) - bboxB(2, 1) + 0.5) * regionRatio + 0.5;
sampleY = (pointsJ(2, :) - bboxB(1, 1) + 0.5) * regionRatio + 0.5;
stripB = nan(size(stripA), 'single');
for slice = 1:size(regionB, 3)
    sampled = interp2(regionB(:, :, slice), sampleX, sampleY, 'linear', NaN);
    stripB(:, :, slice) = reshape(sampled, size(stripA, 1), size(stripA, 2));
end
stripB = stripB(:, :, 1:size(regionB, 3));
outside = reshape(~inside, size(stripA, 1), size(stripA, 2));
stripA(repmat(outside, 1, 1, size(stripA, 3))) = NaN;
end

% =====================================================================
function score = slabScore(stripA, stripB, dz, maxScoreSlices)
% SLABSCORE - Mean per-slice NCC over the depth-overlapping slab at offset dz.
% Depth convention matches the solver / measureAllPairs: tile-i local slice
% ``a`` corresponds to tile-j local slice ``a - dz``. Per-slice (not
% volumetric) correlation: a 3D NCC is dominated by the z-intensity profile
% and stays high at wrong offsets (the thick-slab bias measureAllPairs works
% around the same way).
depthA = size(stripA, 3);
depthB = size(stripB, 3);
aSlices = max(1, 1 + dz):min(depthA, depthB + dz);
if isempty(aSlices)
    score = NaN;   % no depth overlap at this dz
    return;
end
if numel(aSlices) > maxScoreSlices
    aSlices = aSlices(round(linspace(1, numel(aSlices), maxScoreSlices)));
end
sliceScores = zeros(1, numel(aSlices));
for idx = 1:numel(aSlices)
    sliceScores(idx) = zeroMeanNcc(stripA(:, :, aSlices(idx)), ...
        stripB(:, :, aSlices(idx) - dz));
end
score = mean(sliceScores);
end

% =====================================================================
function score = facingSliceScore(stripA, stripB, dz)
% FACINGSLICESCORE - NCC of the two slices that face each other across a Z
% boundary, for tiles that touch at offset dz without sharing a slice. Same
% depth convention as slabScore: tile-i slice ``a`` is tile-j slice ``a - dz``,
% so dz = depthA puts tile j's first slice right above tile i's last, and
% dz = -depthB puts tile j's last slice right below tile i's first. NaN for
% any other dz - the tiles are then genuinely apart in Z.
depthA = size(stripA, 3);
depthB = size(stripB, 3);
if dz == depthA
    score = zeroMeanNcc(stripA(:, :, depthA), stripB(:, :, 1));
elseif dz == -depthB
    score = zeroMeanNcc(stripA(:, :, 1), stripB(:, :, depthB));
else
    score = NaN;
end
end

% =====================================================================
function strip = reduceChannels(strip, colorChannel)
% REDUCECHANNELS - [H W D C] -> single [H W D]: channel select or max-proj
% (same semantics as measureAllPairs); the DEPTH is kept for slab scoring.
if size(strip, 4) > 1
    if ischar(colorChannel) || isstring(colorChannel)
        strip = max(strip, [], 4);
    else
        channel = min(max(round(colorChannel), 1), size(strip, 4));
        strip = strip(:, :, :, channel);
    end
else
    strip = strip(:, :, :, 1);
end
strip = single(strip);
end

% =====================================================================
function ncc = zeroMeanNcc(a, b)
% ZEROMEANNCC - Zero-mean normalised cross-correlation of two equal-size strips.
a = double(a(:));
b = double(b(:));
known = ~isnan(a) & ~isnan(b);   % a turned tile j leaves NaN where it does not reach
a = a(known) - mean(a(known));
b = b(known) - mean(b(known));
denom = norm(a) * norm(b);
if denom < eps
    ncc = 0;   % flat strips: no evidence either way
else
    ncc = (a' * b) / denom;
end
end
