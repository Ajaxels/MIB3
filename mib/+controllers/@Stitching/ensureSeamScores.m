function cancelled = ensureSeamScores(obj, options)
% ENSURESEAMSCORES - Seam scores for the CURRENT placement, computed at most once.
%
% Syntax:
%   .. code-block:: matlab
%
%      cancelled = obj.ensureSeamScores()
%      cancelled = obj.ensureSeamScores(options)
%
% Fills ``obj.edges(k).seamScore`` / ``.dzHint`` with
% :func:`utils.stitch.scoreSeams`, and returns immediately when they already
% describe the current state. Same lazy-cache shape as
% :meth:`controllers.Stitching.ensureIntensityCorrection`, and for the same
% reason: scoring re-reads every overlap from disk, which on a large mosaic is
% the slowest thing the tool does short of fusing.
%
% **What it stops.** Two stages score the seams as part of their own job -
% :meth:`optimizePositions_Callback` after a solve and
% :meth:`buildLayoutFromBatchOpt` after importing a vendor placement - and the
% seam inspector scores them again on the way in
% (:meth:`controllers.StitchingInspector.scoreAndRank`). Importing an Atlas or
% SerialEM stitch and then pressing *Inspect and fix...* therefore read every
% overlap twice, as did every inspector re-solve
% (:meth:`controllers.StitchingInspector.resolveBtn_Callback` calls
% ``optimizePositions_Callback`` and then ``scoreAndRank``). The ranking itself
% is free to recompute - :func:`utils.stitch.rankSeams` touches no pixels.
%
% **What counts as "still current"** (``obj.seamScoresStamp``):
%
%   - the solved ``positions`` are unchanged - the scores ARE a function of the
%     placement, since the strips are cut at the solved origins;
%   - the edge count is unchanged - a re-measure produces a different set;
%   - ``BatchOpt.IntensityCorrection`` is unchanged - the scores are correlations
%     of CORRECTED pixels, so changing the method changes them;
%   - ``zSliceFixes`` is unchanged - the seams are scored where the mosaic puts
%     the tiles (:meth:`scoringPositions`: solved positions plus each tile's
%     Fix Z correction), so a corrected boundary is rated on what Stitch will
%     write;
%   - and every edge actually carries a score, so a partially-scored set (a
%     cancelled pass, or a project saved before scoring existed) is redone.
%
% **What is re-read when the placement did change.** Only the seams whose two
% tiles now sit differently relative to EACH OTHER, in whole pixels (what
% :func:`utils.stitch.scoreSeams` cuts the strips at); the others would return the
% score they have. A fix in one of many separately solved sections moves that
% section only: on 52 sections (416 tiles, 520 seams) all seams were re-read after
% every fix, 27 s from a hard drive, where 10 had changed. The exception is
% ``'Re-exposure damage'``, whose corrected pixels follow the placement of all
% tiles: there any move re-scores everything.
%
% **After a Rigid / Similarity / Affine solve** the seams are scored at the
% per-tile transforms (``obj.tforms``, with the Fix Z shifts added), so a turned
% tile is rated where the mosaic puts it (:func:`utils.stitch.scoreSeams`). The
% transforms are kept with the stamp, and "moved relative to each other" then
% means: a corner of tile j lands half a pixel or more elsewhere in tile i's frame.
%
% Deliberately NOT invalidated by an edge edit that leaves the positions alone:
% excluding a seam, or a manual fix awaiting its re-solve, cannot change any
% seam's pixels. The re-solve that follows moves the positions, and that is what
% triggers the rescore.
%
% Input Arguments:
%   - **options** *(optional)* - struct with fields:
%
%     - ``.parentFigure`` - [handle] progress-dialog parent (default:
%       :meth:`guiFigure`; the inspector passes its own window)
%     - ``.readerFcn`` - [function_handle] reuse an existing tile reader (optional)
%
% Output Arguments:
%   - **cancelled** - [logical] ``true`` when the user cancelled the *Scoring
%     seams...* dialog; the scores are then cleared, the stamp is NOT set, and
%     the next request scores again. ``false`` when scoring ran or was skipped.
%
% See also utils.stitch.scoreSeams, utils.stitch.rankSeams,
% controllers.Stitching.ensureIntensityCorrection

if nargin < 2; options = struct(); end
cancelled = false;

if isempty(obj.layout) || isempty(obj.edges) || isempty(obj.positions); return; end
if obj.seamScoresAreCurrent(); return; end

if isfield(options, 'parentFigure')
    parentFigure = options.parentFigure;
else
    parentFigure = obj.guiFigure();
end

scoreOptions = struct( ...
    'showWaitbar',  obj.BatchOpt.showWaitbar && ~isempty(parentFigure), ...
    'parentFigure', parentFigure, ...
    'correction',   obj.ensureIntensityCorrection());
if isfield(options, 'readerFcn') && ~isempty(options.readerFcn)
    scoreOptions.readerFcn = options.readerFcn;
end
scoringTforms = {};
if ~isempty(obj.tforms)
    shifts = obj.zFixTileShifts(obj.zSliceFixes);   % Fix Z moves whole tiles in the mosaic
    scoringTforms = obj.tforms;
    for tileIdx = 1:numel(scoringTforms)
        scoringTforms{tileIdx}(1:2, 3) = scoringTforms{tileIdx}(1:2, 3) + shifts(tileIdx, [2 1])';
    end
    scoreOptions.tforms = scoringTforms;
end

% A seam whose two tiles kept their relative position has the score it had: after
% a fix in the inspector only the seams around the moved tiles need new pixels.
toScore = 1:numel(obj.edges);
stamp = obj.seamScoresStamp;
if ~isempty(stamp) && isfield(stamp, 'zSliceFixes') && isequal(size(stamp.positions), size(obj.positions)) && ...
        isequal(round(stamp.positions(:, 3)), round(obj.positions(:, 3))) && ...   % zFixTileShifts reads the current z
        (isequal(stamp.positions, obj.positions) || ~strcmp(stamp.correctionMethod, 'Re-exposure damage')) && ...
        stamp.numEdges == numel(obj.edges) && ...
        strcmp(stamp.correctionMethod, obj.BatchOpt.IntensityCorrection{1}) && ...
        isfield(obj.edges, 'seamScore') && ~any(cellfun(@isempty, {obj.edges.seamScore}))
    before = stamp.positions;
    before(:, 1:2) = before(:, 1:2) + obj.zFixTileShifts(stamp.zSliceFixes);
    now = obj.scoringPositions();
    relativeBefore = before([obj.edges.j], :) - before([obj.edges.i], :);
    relativeNow = now([obj.edges.j], :) - now([obj.edges.i], :);
    toScore = find(any(round(relativeBefore) ~= round(relativeNow), 2))';
    if ~isempty(scoringTforms) || (isfield(stamp, 'tforms') && ~isempty(stamp.tforms))
        if ~isfield(stamp, 'tforms') || numel(stamp.tforms) ~= numel(scoringTforms)
            toScore = 1:numel(obj.edges);
        else
            toScore = find(arrayfun(@(edge) pairMoved(stamp.tforms, scoringTforms, edge, obj.layout), obj.edges));
        end
    end
end

try
    if ~isempty(toScore)
        [scored, ~, cancelled] = utils.stitch.scoreSeams( ...
            obj.layout, obj.edges(toScore), obj.scoringPositions(), scoreOptions);
        [obj.edges(toScore).seamScore] = scored.seamScore;
        [obj.edges(toScore).dzHint] = scored.dzHint;
    end
catch
    % Pixel verification is advisory - never block a solve or an import on it.
    % The stamp stays unset, so the next consumer retries rather than trusting
    % whatever partial state the failure left behind.
    return;
end

if ~cancelled
    obj.seamScoresStamp = obj.currentSeamScoreStamp();
    obj.seamScoresStamp.tforms = scoringTforms;
end

end

% =========================================================================
function moved = pairMoved(tformsBefore, tformsNow, edge, layout)
% PAIRMOVED - Does a corner of tile j land half a pixel or more elsewhere in
% tile i's frame than it did?
sizeJ = layout(edge.j).tileSize;
cornersJ = [1, sizeJ(2), 1, sizeJ(2); 1, 1, sizeJ(1), sizeJ(1); 1, 1, 1, 1];
before = (double(tformsBefore{edge.i}) \ double(tformsBefore{edge.j})) * cornersJ;
now = (double(tformsNow{edge.i}) \ double(tformsNow{edge.j})) * cornersJ;
moved = max(abs(before(:) - now(:))) >= 0.5;
end
