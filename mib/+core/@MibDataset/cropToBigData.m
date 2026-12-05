function [result, stopStage] = cropToBigData(obj, cropF, options)
% CROPTOBIGDATA - Crop a BigData dataset and write the result to a new Zarr pyramid.
%
% Syntax:
%   .. code-block:: matlab
%
%       result = obj.cropToBigData(cropF, options)
%       [result, stopStage] = obj.cropToBigData(cropF, options)
%
% Writes the full-resolution crop of the image as a new OME-Zarr v3 pyramid at
% ``options.outputPath`` and, when the dataset has a BigData model, the crop of
% the model to a sibling store whose name has a ``Labels_`` prefix:
%
%   - image  -> ``options.outputPath``          (e.g. ``crop.zarr3``)
%   - model  -> ``<dir>/Labels_<stem><ext>``    (e.g. ``Labels_crop.zarr3``)
%
% Neither is read whole: memory stays about one band of rows (per worker) for
% the image and one strip of 128 MB for the model, whatever the size of the crop.
%
% **Image.** Written by ``utils.bigdata.processImageToStore`` with an identity
% block function, ``Region`` = the crop box and ``SliceRange`` = the crop slices
% of level 1: ``io.savers.FilteredSliceProvider`` reads bands of rows and
% ``io.savers.Zarr3Saver.saveStreamResumable`` writes them, on the workers of
% ``options.Pool`` when given. The store keeps its position in the source (its
% bounding box starts at the crop origin). With ``options.Resume`` an
% interrupted crop to the same path, of the same box and settings, continues
% where it stopped.
%
% **Pyramid.** Without ``options.saverOptions`` the crop is written like its
% source (``Zarr3Saver.optionsFromPyramid``: chunk, level count, downsampling
% strategy, sharding), so level ``sN`` of the crop has the scale of level ``sN``
% of the source. Fields ``Levels``, ``ShardSize`` and ``LevelFactors`` missing
% from ``options.saverOptions`` (the answer of ``Zarr3Saver.reviewOptionsDialog``
% omits them for "auto", "no sharding" and a changed strategy) are passed as
% empty, so the values derived from the source do not come back.
%
% **Model.** Copied in strips (the pattern of
% ``controllers.Alignment.applyAlignmentBigData``), on the workers of
% ``options.Pool`` when given, else on the client:
%
%   - level 1: ``readPackedLevel`` of the source over a strip of rows x the
%     crop width x whole Z chunks of the new store - as deep as a source chunk
%     when that is a whole number of them, so a 128-deep source chunk under
%     16-deep new chunks is read once, not 8 times - written with
%     ``writePackedLevel``. Strips of zeros are skipped (the store's fill
%     value). Strips are whole chunks of the new store, so workers never write
%     the same chunk. A region of a MIB model drawn at a coarser zoom exists at
%     level 1 only once read (``materializeForRead``, which writes to the
%     source); those tiles of the crop box are filled on the client first,
%     and the strips read level 1 raw - a worker never writes to the source
%   - every coarser level from the level above it, by nearest decimation with
%     the index map of ``MibBigDataLabels.propagateRegion``
%     (``floor((0:t-1) * s / t) + 1``), in strips of target rows, a level
%     after the whole level above it
%   - a worker opens the two stores from their class and path once per crop
%     and keeps them open; it never closes them (``closeStore`` writes the
%     level map, which the client does at the end)
%   - the level map is then set to level 1 everywhere (``markTiles``), and
%     ``selectionTiles`` to true, so every level reads directly
%
% Its dialog shows the level, its strips, the time spent and the time left
% (projected over voxels), like the image dialog; the image dialog announces
% the copy as its last "Next:" (``Zarr3Saver`` option ``NextStep``).
%
% The store is built from the pyramid of the written image store, so its levels
% equal the image's whatever the saver chose. Its layout follows the source
% (``setLayout(source.containerClass)``: 63 materials in uint8, 16383 objects in
% uint16), and ``objects3D``, the material names, colours, count and
% ``maxIndexUsed`` are carried over.
%
% **Time.** One time point: ``cropF`` must have ``dt == 1``
% (``core:MibDataset:cropToBigDataTime`` otherwise), at any ``t1``.
%
% **Cancel.** With ``options.showWaitbar`` and a valid ``options.UIFigure``:
%
%   - during the image, the saver's dialog is cancelable per band; the partial
%     store is left marked ``mibIncomplete`` with its resume files, for
%     ``Resume`` or for the caller to delete (``stopStage = 'image'``)
%   - during the model, per strip (with a pool after the strips running then
%     have finished); the model store is removed, the complete image store is
%     left (``stopStage = 'model'``)
%
% A failed band raises the saver's error and leaves the image store resumable,
% as a cancel does. An error while copying the model removes the model store and
% is raised again.
%
% Input Arguments:
%   - **cropF** - a vector ``[x1, y1, dx, dy, z1, dz, t1, dt]`` in pixels
%
%     - *x1,* *y1* - top-left corner of the crop region
%     - *dx,* *dy* - width and height of the crop region
%     - *z1,* *dz* - first slice index and number of slices
%     - *t1,* *dt* - first time point and number of time points (1)
%     - when ``numel(cropF)`` < 7, *t1* and *dt* default to ``[1, 1]``
%
%   - **options** - structure with additional parameters
%
%     - ``.outputPath`` - [char] path to the destination zarr folder (required);
%       an existing store there is replaced unless ``.Resume`` is set
%     - ``.showWaitbar`` - logical, show progress dialogs (default: **true**)
%     - ``.UIFigure`` - handle to the parent UIFigure for the dialogs
%     - ``.saverOptions`` - *(optional)* ``Zarr3Saver`` options for the image
%       store; default ``Zarr3Saver.optionsFromPyramid(obj.image.pyramid)``
%     - ``.Pool`` - *(optional)* process ``parallel.Pool`` whose workers read and
%       write the image bands and the model strips, default ``[]`` (the client)
%     - ``.Resume`` - *(optional)* logical, continue an interrupted crop, default false
%     - ``.BandBytes`` - *(optional)* memory budget of one image band, default 256 MB
%
% Output Arguments:
%   - **result** - **1** on success, **0** on cancel
%   - **stopStage** - ``''`` on success, ``'image'`` or ``'model'``: where a
%     cancel stopped the crop
%
% Usage:
%   **Example**
%
%   .. code-block:: matlab
%
%
%     opts.outputPath  = 'C:\data\crop.zarr3';
%     opts.showWaitbar = true;
%     opts.UIFigure    = obj.view.gui;
%     opts.Pool        = gcp('nocreate');
%     result = obj.mibModel.I{id}.cropToBigData(crop_factor, opts);
%

% Updates
% 2026-06-26 created
% 2026-11-19 streamed image (pool, resume) and strip-wise model copy

result = 0;
stopStage = '';

if nargin < 3; options = struct(); end
if ~isfield(options, 'showWaitbar'); options.showWaitbar = true; end
if ~isfield(options, 'UIFigure');    options.UIFigure    = [];   end
if ~isfield(options, 'Pool');        options.Pool        = [];   end
if ~isfield(options, 'Resume');      options.Resume      = false; end
if ~isfield(options, 'BandBytes');   options.BandBytes   = 256e6; end
if ~isfield(options, 'outputPath') || isempty(options.outputPath)
    error('core:MibDataset:cropToBigData', 'options.outputPath is required');
end
outputPath = char(options.outputPath);

if numel(cropF) < 7; cropF(7:8) = [1, 1]; end
x1 = cropF(1);  dx = cropF(3);
y1 = cropF(2);  dy = cropF(4);
z1 = cropF(5);  dz = cropF(6);
t1 = cropF(7);  dt = cropF(8);
if dt ~= 1
    error('core:MibDataset:cropToBigDataTime', ...
        'A crop to BigData writes one time point; %d time points (%d-%d) were requested.', dt, t1, t1 + dt - 1);
end

parentFigure = [];
if options.showWaitbar && ~isempty(options.UIFigure) && all(isvalid(options.UIFigure))
    parentFigure = options.UIFigure;
end

% =========================================================================
%  1. The image: streamed from the source into the new pyramid
% =========================================================================
if isfield(options, 'saverOptions') && ~isempty(options.saverOptions)
    saverOptions = options.saverOptions;
else
    saverOptions = io.savers.Zarr3Saver.optionsFromPyramid(obj.image.pyramid);
end
% absent means "auto", "no sharding", "the strategy's own levels": say so
% explicitly, or processImageToStore puts back the values derived from the source
for fieldName = {'Levels', 'ShardSize', 'LevelFactors'}
    if ~isfield(saverOptions, fieldName{1}); saverOptions.(fieldName{1}) = []; end
end
hasModel = isa(obj.labels, 'core.MibBigDataLabels') && obj.labels.exists;
if hasModel; saverOptions.NextStep = 'copy of the model'; end   % shown at the end of the image dialog

writtenPath = utils.bigdata.processImageToStore(obj.image, @(block) block, outputPath, ...
    Level = 1, Region = [y1, y1 + dy - 1, x1, x1 + dx - 1], SliceRange = [z1, z1 + dz - 1], ...
    TimePoint = t1, SaverOptions = saverOptions, Resume = options.Resume, Fingerprint = 'crop', ...
    ParentFigure = parentFigure, BandBytes = options.BandBytes, Pool = options.Pool);
if isempty(writtenPath)
    stopStage = 'image';
    return;
end

% =========================================================================
%  2. The model: copied in strips into a store with the image's levels
% =========================================================================
if ~hasModel
    result = 1;
    return;
end
source = obj.labels;
[parentDir, stem, ext] = fileparts(outputPath);
modelStorePath = fullfile(parentDir, ['Labels_' stem ext]);

loaderOptions = struct('datasetMode', 'BigData');
loader = io.loaders.Zarr3VirtualSetupLoader(loaderOptions);
[~, croppedPyramid] = loader.loadMetadata({outputPath}, loaderOptions);

target = core.MibBigDataLabels([], core.MibImage.initializeImgInfo());
target.setLayout(source.containerClass);
target.createStore([dy, dx, dz], modelStorePath, croppedPyramid);

wb = [];
if ~isempty(parentFigure)
    wb = uiprogressdlg(parentFigure, 'Title', 'Crop to BigData', 'Value', 0, 'Cancelable', 'on', ...
        'Message', sprintf('Copying the model\nPreparing...'));
end
try
    copied = localCopyModel(source, target, [y1 x1 z1], [dy dx dz], wb, options.Pool);
catch copyError
    localRemoveStore(target, modelStorePath);
    if ~isempty(wb); delete(wb); end
    rethrow(copyError);
end
if ~copied
    localRemoveStore(target, modelStorePath);
    delete(wb);
    stopStage = 'model';
    return;
end

% every level was written, so each reads directly
target.markTiles([1 dy], [1 dx], [1 dz], 1);
target.selectionTiles(:) = true;      % the strips carry the selection bits too
target.objects3D      = source.objects3D;
target.materialNames  = source.materialNames;
target.materialColors = source.materialColors;
target.materialsCount = source.materialsCount;
target.maxIndexUsed   = source.maxIndexUsed;
target.writeMaterialMetadata();
target.closeStore();                  % persists the level map

if ~isempty(wb); delete(wb); end
result = 1;
end

% =====================================================================
function copied = localCopyModel(source, target, cropOrigin, cropSize, wb, pool)
% Level 1 from the source crop box, then each coarser level from the one above,
% in strips run on the workers of pool (or the client when it is empty).
% Returns false when the dialog was cancelled.
copied = false;
stripBytes = 2^27;                                       % 128 MB per strip
bytesPerVoxel = numel(typecast(zeros(1, target.containerClass), 'uint8'));   % 1, 2 or 4
levelSizes = target.modelLevelSizes;                     % [y x z] per level
numberOfLevels = size(levelSizes, 1);
progress = struct('wb', wb, 'timer', tic, 'voxelsDone', 0, 'totalVoxels', sum(prod(levelSizes, 2)), ...
    'numberOfLevels', numberOfLevels);

% the stores as the strips get them: the objects on the client; on a worker
% their class and path, reopened there once per crop (runId) and kept open
if isempty(pool)
    sourceStore = source;
    targetStore = target;
else
    runId = char(matlab.lang.internal.uuid());
    sourceStore = struct('className', class(source), 'path', char(source.modelStorePath), 'runId', runId);
    targetStore = struct('className', class(target), 'path', char(target.modelStorePath), 'runId', runId);
end

% --- level 1: the crop box of the source, full resolution -----------------
% Strips are whole chunks of the new store, so no two write the same chunk.
% A strip is as deep as a source chunk when that is a whole number of new
% chunks: every strip reads whole source chunks, and a source chunk 128 deep
% under new chunks 16 deep is not downloaded 8 times (once per 16 planes).
chunkShape = double(target.modelArrays{1}.info().chunkShape);   % [y x z]
planesPerStrip = chunkShape(3);
sourceChunkDepth = localSourceChunkDepth(source);
if sourceChunkDepth > planesPerStrip && mod(sourceChunkDepth, planesPerStrip) == 0
    planesPerStrip = sourceChunkDepth;
end
planesPerStrip = min(planesPerStrip, cropSize(3));
rowsPerStrip = max(chunkShape(1), ...
    floor(stripBytes / (cropSize(2) * planesPerStrip * bytesPerVoxel) / chunkShape(1)) * chunkShape(1));
[rowFirsts, planeFirsts] = ndgrid(1:rowsPerStrip:cropSize(1), 1:planesPerStrip:cropSize(3));
strips = [rowFirsts(:), min(rowFirsts(:) + rowsPerStrip - 1, cropSize(1)), ...
    planeFirsts(:), min(planeFirsts(:) + planesPerStrip - 1, cropSize(3))];   % [row1 row2 plane1 plane2]
cropColumns = cropOrigin(2) - 1 + [1, cropSize(2)];

% A MIB model keeps an edit drawn zoomed out at the coarser levels only, and
% fills level 1 under it when level 1 is read (materializeForRead, which
% writes to the source). The strips read level 1 directly, so those tiles are
% filled here first, on the client - workers must not write to the source.
if ~isempty(source.matLevel)
    [tilesY, tilesX, tilesZ] = source.tilesForFullRegion(cropOrigin(1) - 1 + [1 cropSize(1)], cropColumns, ...
        cropOrigin(3) - 1 + [1 cropSize(3)]);
    if any(source.matLevel(tilesY(1):tilesY(2), tilesX(1):tilesX(2), tilesZ(1):tilesZ(2), :) > 1, 'all')
        for stripIndex = 1:size(strips, 1)
            if ~isempty(wb) && wb.CancelRequested; return; end
            localShowProgress(progress, 'Preparing level 0', stripIndex - 1, size(strips, 1));
            source.materializeForRead(1, cropOrigin(1) - 1 + strips(stripIndex, 1:2), cropColumns, ...
                cropOrigin(3) - 1 + strips(stripIndex, 3:4));
        end
    end
end

stripArguments = cell(size(strips, 1), 1);
for stripIndex = 1:size(strips, 1)
    stripArguments{stripIndex} = {sourceStore, targetStore, cropOrigin(1) - 1 + strips(stripIndex, 1:2), cropColumns, ...
        cropOrigin(3) - 1 + strips(stripIndex, 3:4), strips(stripIndex, 1:2), [1 cropSize(2)], strips(stripIndex, 3:4)};
end
stripVoxels = (strips(:, 2) - strips(:, 1) + 1) .* (strips(:, 4) - strips(:, 3) + 1) * cropSize(2);
[progress, cancelled] = localRunStrips(@localCopySourceStrip, stripArguments, stripVoxels, pool, progress, 'Level 0');
if cancelled; return; end

% --- coarser levels: nearest decimation of the level above ----------------
for level = 2:size(levelSizes, 1)
    sourceSize = levelSizes(level - 1, :);
    targetSize = levelSizes(level, :);
    yMap = min(sourceSize(1), max(1, floor((0:targetSize(1)-1) * sourceSize(1) / targetSize(1)) + 1));
    xMap = min(sourceSize(2), max(1, floor((0:targetSize(2)-1) * sourceSize(2) / targetSize(2)) + 1));
    zMap = min(sourceSize(3), max(1, floor((0:targetSize(3)-1) * sourceSize(3) / targetSize(3)) + 1));
    chunkShape = double(target.modelArrays{level}.info().chunkShape);
    planesPerStrip = min(chunkShape(3), targetSize(3));
    % source voxels read per target row of a strip: the rows and planes it decimates
    sourceRowsPerRow = sourceSize(1) / targetSize(1);
    sourcePlanes = planesPerStrip * sourceSize(3) / targetSize(3);
    rowsPerStrip = max(chunkShape(1), floor(stripBytes / ...
        (sourceSize(2) * sourcePlanes * sourceRowsPerRow * bytesPerVoxel) / chunkShape(1)) * chunkShape(1));
    % every strip of a level after the whole level above is written: it reads that level
    [rowFirsts, planeFirsts] = ndgrid(1:rowsPerStrip:targetSize(1), 1:planesPerStrip:targetSize(3));
    strips = [rowFirsts(:), min(rowFirsts(:) + rowsPerStrip - 1, targetSize(1)), ...
        planeFirsts(:), min(planeFirsts(:) + planesPerStrip - 1, targetSize(3))];
    stripArguments = cell(size(strips, 1), 1);
    for stripIndex = 1:size(strips, 1)
        stripArguments{stripIndex} = {targetStore, level, yMap(strips(stripIndex, 1):strips(stripIndex, 2)), xMap, ...
            zMap(strips(stripIndex, 3):strips(stripIndex, 4)), sourceSize(2), strips(stripIndex, 1:2), ...
            [1 targetSize(2)], strips(stripIndex, 3:4)};
    end
    stripVoxels = (strips(:, 2) - strips(:, 1) + 1) .* (strips(:, 4) - strips(:, 3) + 1) * targetSize(2);
    [progress, cancelled] = localRunStrips(@localDecimateStrip, stripArguments, stripVoxels, pool, progress, ...
        sprintf('Pyramid level %d of %d', level - 1, numberOfLevels - 1));
    if cancelled; return; end
end
copied = true;
end

% =====================================================================
function localCopySourceStrip(sourceStore, targetStore, sourceRows, sourceColumns, sourcePlanes, rows, columns, planes)
% One level-1 strip: the source's packed voxels of the crop box into the new store.
% readPackedLevel, not getData63: the stale tiles were filled by the client,
% and getData63 would fill them itself - a write to the source from a worker.
source = localOpenStore(sourceStore);
target = localOpenStore(targetStore);
block = source.readPackedLevel(1, sourceRows, sourceColumns, sourcePlanes);
if any(block(:))       % zeros are the fill value of the new store
    target.writePackedLevel(1, block, rows, columns, planes);
end
end

% =====================================================================
function localDecimateStrip(targetStore, level, sourceY, xMap, sourceZ, sourceWidth, rows, columns, planes)
% One strip of a coarser level: nearest decimation of the level above, read
% from the new store (index maps of MibBigDataLabels.propagateRegion).
target = localOpenStore(targetStore);
strip = target.readPackedLevel(level - 1, [sourceY(1) sourceY(end)], [1 sourceWidth], [sourceZ(1) sourceZ(end)]);
block = strip(sourceY - sourceY(1) + 1, xMap, sourceZ - sourceZ(1) + 1);
if any(block(:))
    target.writePackedLevel(level, block, rows, columns, planes);
end
end

% =====================================================================
function store = localOpenStore(store)
% The labels object of a strip: as given on the client; on a worker reopened
% from its class and path once per crop and kept, so the strips of a worker
% do not each reread the store's metadata (a remote one costs a request per
% file). The key carries the crop's runId: a later crop to the same path is
% a new store. Reopened objects are never closed - closeStore writes the
% level map, which only the client may do.
persistent openedKeys openedStores
if ~isstruct(store); return; end
key = [store.runId '|' store.path];
if isempty(openedKeys); openedKeys = {}; openedStores = {}; end
hit = find(strcmp(openedKeys, key), 1);
if ~isempty(hit); store = openedStores{hit}; return; end
spec = store;
store = feval(spec.className, [], core.MibImage.initializeImgInfo());
store.openStore(spec.path);
openedKeys = [openedKeys(max(1, end - 2):end), {key}];      % the last four: two crops' source and target
openedStores = [openedStores(max(1, end - 2):end), {store}];
end

% =====================================================================
function depth = localSourceChunkDepth(source)
% Z extent of a level-1 chunk of the source model, 0 when unknown. A MIB
% store's arrays are [y x z]; a foreign one has its own axis order.
depth = 0;
try
    chunk = double(source.modelArrays{1}.info().chunkShape);
    zAxis = 3;
    if isprop(source, 'modelAxisOrder'); zAxis = find(source.modelAxisOrder == 'z', 1); end
    if ~isempty(zAxis) && zAxis <= numel(chunk); depth = chunk(zAxis); end
catch
end
end

% =====================================================================
function [progress, cancelled] = localRunStrips(stripFunction, stripArguments, stripVoxels, pool, progress, stage)
% Run the strips of one level on the client, or on the pool and collect them
% in order, showing the progress and honouring Cancel. On Cancel or an error
% with a pool, the strips still running are waited for: the caller deletes
% the new store next, and a worker writing after that would bring files back.
cancelled = false;
wb = progress.wb;
numberOfStrips = numel(stripArguments);
if isempty(pool)
    for stripIndex = 1:numberOfStrips
        if ~isempty(wb) && wb.CancelRequested; cancelled = true; return; end
        localShowProgress(progress, stage, stripIndex - 1, numberOfStrips);
        stripFunction(stripArguments{stripIndex}{:});
        progress.voxelsDone = progress.voxelsDone + stripVoxels(stripIndex);
    end
    return;
end
futures = parallel.FevalFuture.empty;
for stripIndex = 1:numberOfStrips
    futures(stripIndex) = parfeval(pool, stripFunction, 0, stripArguments{stripIndex}{:});
end
for stripIndex = 1:numberOfStrips
    while ~wait(futures(stripIndex), 'finished', 0.5)
        localShowProgress(progress, stage, stripIndex - 1, numberOfStrips);
        if ~isempty(wb) && wb.CancelRequested
            cancel(futures);
            wait(futures);
            cancelled = true;
            return;
        end
    end
    if ~isempty(futures(stripIndex).Error)
        cancel(futures);
        wait(futures);
        error('core:MibDataset:cropToBigDataModel', 'Copying the model failed: %s', ...
            futures(stripIndex).Error.message);
    end
    progress.voxelsDone = progress.voxelsDone + stripVoxels(stripIndex);
    localShowProgress(progress, stage, stripIndex, numberOfStrips);
end
end

% =====================================================================
function localShowProgress(progress, stage, stripsDone, numberOfStrips)
% The model copy in the dialog, laid out like the image's (Zarr3Saver.runTasks):
% the level, its strips, the time spent and left, the levels still to come.
% The time left is projected over voxels; a coarser-level voxel is read from the
% local new store, cheaper than a level-0 voxel read from the source, so during
% level 0 it overstates a little (the coarser levels are ~14-33 % of the voxels).
wb = progress.wb;
if isempty(wb); return; end
seconds = toc(progress.timer);
message = sprintf('Copying the model\n%s: %d of %d parts\nElapsed %s', stage, stripsDone, numberOfStrips, ...
    localDurationText(seconds));
if progress.voxelsDone > 0
    message = sprintf('%s, about %s left', message, ...
        localDurationText(max(0, seconds / progress.voxelsDone * progress.totalVoxels - seconds)));
end
if contains(stage, 'level 0', 'IgnoreCase', true) && progress.numberOfLevels > 1
    message = sprintf('%s\nNext: lower-resolution pyramid levels 1-%d', message, progress.numberOfLevels - 1);
end
wb.Message = message;
wb.Value = min(1, progress.voxelsDone / progress.totalVoxels);
drawnow limitrate;
end

% =====================================================================
function text = localDurationText(seconds)
% h:mm:ss, as in the image dialog
text = char(duration(0, 0, round(seconds), 'Format', 'hh:mm:ss'));
if startsWith(text, '0') && numel(text) > 7; text = text(2:end); end
end

% =====================================================================
function localRemoveStore(labels, storePath)
% Close and delete the model store this crop created, with its level map
try labels.closeStore(); catch; end %#ok<CTCH>
if isfolder(storePath); rmdir(storePath, 's'); end
levelMapPath = core.MibBigDataLabels.levelMapPathFor(storePath);
if isfile(levelMapPath); delete(levelMapPath); end
end
