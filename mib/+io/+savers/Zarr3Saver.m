classdef Zarr3Saver < io.savers.BaseSaver
% ZARR3SAVER - write an image as an OME-Zarr v3 multi-resolution (multiscales) pyramid.
%
% Produces a chunked OME-Zarr v3 group with one downsampled level per
% pyramid step, written through the native zarr-matlab engine
% (``ZarrArray``/``ZarrGroup``). The result is readable by MIB's
% ``io.loaders.Zarr3VirtualSetupLoader`` (and thus openable as a **BigData**
% dataset) and by other OME-Zarr tools.
%
% **Primary use - ingest/convert:** turn an in-memory (Standard) dataset into
% a zarr3 BigData pyramid on disk, so large datasets can be moved into the
% BigData segmentation workflow. (A non-zarr Virtual/BioFormats source must
% first be gathered to memory or streamed level-by-level - future.)
%
% **Axis order.** Arrays are declared with the shape of the native MATLAB
% ``[y, x, z, c, t]`` array, and read/write return that order. The
% ``multiscales.axes`` are declared to match (``y, x, z`` plus ``c`` and/or
% ``t`` only when those dimensions are > 1). ``Zarr3VirtualSetupLoader`` reads
% ``axes.name`` to recover this order, and ``Zarr3VirtualLoader`` applies the
% (identity) permutation - so the round-trip is exact.
%
% **Chunk byte order.** Arrays are created with ``'filters', 'none'``: chunks
% hold their bytes in C order (v3 codecs ``bytes`` + compressor, v2
% ``order: C``), without the zarr-matlab default transpose codec. The logical
% array is the same either way - only the byte layout inside a chunk differs -
% and every zarr reader decodes both. C order is chosen for speed: zarrMex
% writes it ~2.5x faster than through the transpose codec (measured,
% development/bigdata/plan_imageconverter_zarr.md), and it is the layout other
% tools expect. Stores written earlier with the transpose codec stay readable.
%
% **Pyramid.** Level 0 = full resolution; each further level halves Y and X
% by resizing the level above by exactly 0.5, and halves Z too (mean of each
% pair of slices) when ``DownsampleStrategy`` is ``'Anisotropy-preserving'`` and
% the voxels have become coarser in XY than in Z (``computeLevelPlan``). All
% writers - ``save``, ``saveStream``, ``saveStreamResumable`` - produce the same
% pyramid from the same data (interpolating methods). The per-level
% ``scale`` coordinate transformation encodes the physical voxel size
% (``pixSize`` × 2^level in XY), which the loader turns into the
% magnification→level mapping.
%
% **Examples**
%
% **Example 1** - convert the active dataset to a BigData pyramid:
%
%   .. code-block:: matlab
%
%      ds   = mibModel.I{mibModel.getActiveId()};
%      data = ds.getData4D('image', 3, NaN);          % returns a cell; {1} = [y x z c t]
%      data = data{1};
%      meta = struct('pixSize', ds.image.pixSize);
%      io.savers.Zarr3Saver().save(data, meta, 'C:\data\out.zarr3');
%      % then open 'C:\data\out.zarr3' in BigData mode
%
% **Example 2** - minimal call (no metadata, default options ⇒ voxel size 1):
%
%   .. code-block:: matlab
%
%      vol = uint16(rand(800, 600, 20) * 1000);       % [y x z]
%      io.savers.Zarr3Saver().save(vol, struct(), 'C:\data\vol.zarr3');
%
% **Example 3** - force a fixed number of pyramid levels:
%
%   .. code-block:: matlab
%
%      opt = struct('Levels', 4);                     % level 0..3 (full, /2, /4, /8 in XY)
%      io.savers.Zarr3Saver().save(vol, meta, 'C:\data\vol.zarr3', opt);
%
% **Example 4** - control where the auto-pyramid stops and its chunking:
%
%   .. code-block:: matlab
%
%      opt = struct('MinLevelSize', 512, ...          % stop once min(Y,X) < 512
%                   'MaxLevels',   6, ...             % never exceed 6 levels
%                   'ChunkSize',   [512 512 8]);      % [y x z] zarr chunk
%      io.savers.Zarr3Saver().save(vol, meta, 'C:\data\vol.zarr3', opt);
%
% **Example 5** - mode downsampling for label/model pyramids (majority-vote per output pixel):
%
%   .. code-block:: matlab
%
%      opt = struct('DownsampleMethod', 'mode');      % dominant label in each source block
%      io.savers.Zarr3Saver().save(labelVol, meta, 'C:\data\labels.zarr3', opt);
%
% **Example 6** - multichannel image (axes become ``yxzc``, colours preserved):
%
%   .. code-block:: matlab
%
%      rgb = uint8(rand(512, 512, 10, 3) * 255);      % [y x z c]
%      io.savers.Zarr3Saver().save(rgb, struct('pixSize', struct('x',.1,'y',.1,'z',.5)), ...
%                                  'C:\data\rgb.zarr3');
%
% **Example 7** - export ONE pyramid level of a BigData dataset back to zarr3
% (gather the level you want, then write it as a fresh single/low pyramid):
%
%   .. code-block:: matlab
%
%      ds    = mibModel.I{mibModel.getActiveId()};                 % BigData
%      level = ds.getData4D('image', 3, NaN, struct('pyramidLevel', 3));   % coarse level
%      level = level{1};
%      io.savers.Zarr3Saver().save(level, struct('pixSize', ds.image.pixSize), ...
%                                  'C:\data\level3.zarr3', struct('Levels', 1));
%
% **Example 8** - round-trip check (write, reopen via the BigData loader):
%
%   .. code-block:: matlab
%
%      io.savers.Zarr3Saver().save(vol, meta, 'C:\data\vol.zarr3');
%      lo = struct('datasetMode', 'BigData');
%      L  = io.loaders.Zarr3VirtualSetupLoader(lo);
%      [info, files] = L.loadMetadata({'C:\data\vol.zarr3'}, lo);
%      % files.levelImageSizes / files.levelScaleFactors describe the pyramid

    methods
        function obj = Zarr3Saver(options)
            % ZARR3SAVER - Constructor (accepts the optional saver options struct).
            if nargin < 1; options = struct(); end
            obj.Options = options;
            obj.initBaseProps(options);
        end

        function formats = getSupportedFormats(~)
            % GETSUPPORTEDFORMATS - format strings handled by Zarr3Saver.
            formats = {'OME-Zarr v3 (*.zarr3)', 'OME-Zarr v2 (*.zarr2)'};
        end

        function fnOut = save(obj, data, metadata, filename, options)
            % SAVE - write ``data`` as an OME-Zarr multiscales pyramid.
            %
            % Writes zarr v3 by default and zarr v2 when the output path ends in
            % ``.zarr2``; the pyramid, chunking and metadata are otherwise
            % identical. Sharding is v3-only and is refused for a v2 output.
            %
            % **Pyramid.** For the interpolating methods each level is computed
            % from the level above: XY by exactly 0.5 (``imresize(..., 0.5)``, the
            % ``2^k`` scale written in the metadata; resizing to ``[Yl Xl]`` would
            % stretch an odd size by ``size/Yl``), and where the level halves Z,
            % the mean of each pair of slices (``reduceZBuffer``; a trailing
            % single slice is kept). ``'nearest'`` takes one slice of each pair
            % instead of the mean, so label indices are never blended. This is the pyramid ``saveStreamResumable``
            % writes, so the same data gives the same store from memory and by
            % streaming. ``'mode'``/``'median'`` reduce blocks of the
            % full-resolution data (``blockReduce2D``/``blockReduce3D``).
            %
            % Input Arguments:
            %   - **data** - [y x z c t] numeric image array (full resolution).
            %   - **metadata** - struct; uses ``.pixSize`` (``.x .y .z``) when present, and
            %     ``.boundingBox`` (``[xmin xmax ymin ymax zmin zmax]``) when it has 6 values,
            %     stored as ``mibBoundingBox`` plus a per-level ``translation``. Without
            %     it the store opens with its origin at 0.
            %   - **filename** - [char] output ``.zarr3``/``.zarr2`` group path
            %     (overwritten if it exists).
            %   - **options** - *(optional)* struct:
            %
            %     - ``.ZarrFormat`` - 2 or 3; overrides the format implied by the extension
            %     - ``.Levels`` - explicit number of pyramid levels (default: auto)
            %     - ``.MinLevelSize`` - stop auto-pyramid when min(Y,X) < this (default 256)
            %     - ``.MaxLevels`` - cap on auto levels (default 8)
            %     - ``.ChunkSize`` - [y x z] chunk shape (default [256 256 16], clamped)
            %     - ``.ShardSize`` - [y x z] chunk multipliers; ``[]`` = no sharding. Each
            %       value says how many chunks to bundle per axis (e.g. [4 4 1])
            %     - ``.Compressors`` - codec spec for ZarrArray.create (default 'zstd')
            %     - ``.DownsampleMethod`` - 'bicubic', 'bilinear', 'nearest', 'cubic', 'median', 'mode', or
            %       'max' (default 'bicubic'; label layers always 'nearest' unless 'mode'). Bicubic
            %       since 2026-12-08: the antialiasing of 'bilinear' left a level about 10 % less
            %       sharp than the standard view zoomed out to the same scale (mean gradient,
            %       SBEM 40 -> 80 nm). ``'max'`` is max pooling: the maximum of each block of
            %       source pixels in XY and of each pair of slices in Z (``resizeXY``, ``reduceZBuffer``).
            %       ``'median'`` picks the median value per block (noise-robust, image data).
            %       ``'mode'`` picks the dominant value per block (categorical label data).
            %
            % Output Arguments:
            %   - **fnOut** - [char] the written group path.

            if nargin < 5; options = struct(); end
            if nargin < 4 || isempty(filename); error('io:Zarr3Saver:noFilename', 'Output filename is required'); end

            % Interactive GUI save → collect pyramid/chunk/compression settings (same
            % dialog as the "Export to Zarr3" ribbon action); cancel aborts the save.
            [options, cancelled] = obj.resolveExportOptions(options, metadata, size(data, 1:3));
            if cancelled; fnOut = []; return; end

            if ~isfield(options, 'Levels');             options.Levels = []; end
            if ~isfield(options, 'MinLevelSize');       options.MinLevelSize = 256; end
            if ~isfield(options, 'MaxLevels');          options.MaxLevels = 8; end
            if ~isfield(options, 'ChunkSize');          options.ChunkSize = [256 256 16]; end
            if ~isfield(options, 'ShardSize');          options.ShardSize = []; end
            if ~isfield(options, 'Compressors');        options.Compressors = 'zstd'; end
            if ~isfield(options, 'DownsampleMethod');   options.DownsampleMethod = 'bicubic'; end
            if ~isfield(options, 'DownsampleStrategy'); options.DownsampleStrategy = 'XY only'; end

            % Label layers are categorical - prevent interpolating methods; allow 'mode'
            % (majority vote) as the accurate alternative to 'nearest'.
            isLabelLayer = (isfield(options,'layerType') && strcmp(options.layerType,'labels')) || ...
                (isstruct(metadata) && isfield(metadata,'materialNames') && ~isempty(metadata.materialNames));
            if isLabelLayer && ~ismember(options.DownsampleMethod, {'nearest', 'mode'})
                options.DownsampleMethod = 'nearest';
            end

            % physical voxel size (default 1)
            pixSize = struct('x', 1, 'y', 1, 'z', 1);
            if isstruct(metadata) && isfield(metadata, 'pixSize') && ~isempty(metadata.pixSize)
                ps = metadata.pixSize;
                if isfield(ps, 'x'); pixSize.x = ps.x; end
                if isfield(ps, 'y'); pixSize.y = ps.y; end
                if isfield(ps, 'z'); pixSize.z = ps.z; end
            end

            sz = size(data, 1:5);
            Y = sz(1); X = sz(2); Z = sz(3); C = sz(4); T = sz(5);
            imgClass = class(data);

            % axes declared to match the kept (non-trailing-singleton) dims
            axesNames = {'y', 'x', 'z'};
            axesTypes = {'space', 'space', 'space'};
            if C > 1; axesNames{end+1} = 'c'; axesTypes{end+1} = 'channel'; end
            if T > 1; axesNames{end+1} = 't'; axesTypes{end+1} = 'time'; end
            nKeep = numel(axesNames);

            % build per-level size/scale plan (honours DownsampleStrategy)
            plan    = io.savers.Zarr3Saver.computeLevelPlan(Y, X, Z, pixSize, options);
            nLevels = numel(plan);

            % fresh group
            filename = char(filename);
            zarrFormat = io.savers.Zarr3Saver.resolveZarrFormat(filename, options);
            if isfolder(filename); rmdir(filename, 's'); end
            % bulk writes follow io.zarr.Config backend; levels inherit the format
            grp = io.zarr.Group.create(filename, 'zarrFormat', zarrFormat);

            datasets = cell(1, nLevels);
            levelData = cell(1, nLevels);   % levels still needed as the source of a later one
            for L = 1:nLevels
                Yl = plan(L).Yl;
                Xl = plan(L).Xl;
                Zl = plan(L).Zl;

                if L == 1
                    lvl = data;
                elseif ismember(options.DownsampleMethod, {'mode', 'median'})
                    % block reduction from the full-resolution data
                    reduceFcn = str2func(options.DownsampleMethod);
                    lvl = zeros(Yl, Xl, Zl, C, T, imgClass);
                    for t = 1:T
                        for c = 1:C
                            if Zl == Z
                                for z = 1:Z
                                    lvl(:,:,z,c,t) = io.savers.Zarr3Saver.blockReduce2D( ...
                                        data(:,:,z,c,t), Yl, Xl, reduceFcn);
                                end
                            else
                                lvl(:,:,:,c,t) = io.savers.Zarr3Saver.blockReduce3D( ...
                                    data(:,:,:,c,t), Yl, Xl, Zl, reduceFcn);
                            end
                        end
                    end
                else
                    % From the level above: XY by exactly 0.5 - the 2x scale of the
                    % metadata - and, where the level halves Z, the mean of each
                    % pair of slices (reduceZBuffer, a trailing single slice kept).
                    % The same pyramid as saveStreamResumable (buildLevelBand), so
                    % a dataset saved from memory equals one converted by streaming.
                    % The source level is the level above, except for the isotropic level
                    % (plan(L).sourceLevel, step plan(L).relXY).
                    sourceLevel = levelData{plan(L).sourceLevel};
                    zFactor = round(plan(L).cumZFactor / plan(plan(L).sourceLevel).cumZFactor);
                    previousDepth = size(sourceLevel, 3);
                    lvl = zeros(Yl, Xl, Zl, C, T, imgClass);
                    for t = 1:T
                        for c = 1:C
                            resized = zeros(Yl, Xl, previousDepth, imgClass);
                            for z = 1:previousDepth
                                resized(:,:,z) = io.savers.Zarr3Saver.resizeXY( ...
                                    sourceLevel(:,:,z,c,t), plan(L).relXY, [Yl Xl], options.DownsampleMethod);
                            end
                            if zFactor == 1
                                lvl(:,:,:,c,t) = resized;
                            else
                                for outputIndex = 1:Zl
                                    groupSlices = (outputIndex-1)*zFactor+1 : min(outputIndex*zFactor, previousDepth);
                                    group = arrayfun(@(z) resized(:,:,z), groupSlices, 'UniformOutput', false);
                                    lvl(:,:,outputIndex,c,t) = io.savers.Zarr3Saver.reduceZBuffer( ...
                                        group, options.DownsampleMethod, imgClass, Yl, Xl, 1);
                                end
                            end
                        end
                    end
                end
                % [y x z c t], before the singleton c/t are dropped. Kept while a later
                % level is built from it (the level above, and the source of the isotropic level)
                levelData{L} = lvl;
                laterSources = [plan(L+1:end).sourceLevel];
                for keptLevel = 1:L - 1
                    if ~any(laterSources == keptLevel); levelData{keptLevel} = []; end
                end

                % drop trailing singleton c/t to match the declared axes
                keepShape = [Yl, Xl, Zl];
                if C > 1; keepShape(end+1) = C; end %#ok<AGROW>
                if T > 1; keepShape(end+1) = T; end %#ok<AGROW>
                lvl = reshape(lvl, keepShape);

                % chunk: clamp [y x z] to level size; full extent for c/t
                chunk = min(options.ChunkSize(1:3), keepShape(1:3));
                chunk = max(chunk, [1 1 1]);
                if numel(keepShape) > 3; chunk = [chunk, keepShape(4:end)]; end %#ok<AGROW>

                name = num2str(L - 1);
                % C byte order, no transpose codec - see "Chunk byte order" in the class help
                createArgs = {'chunkShape', chunk, 'compressors', options.Compressors, 'filters', 'none'};
                if ~isempty(options.ShardSize)
                    createArgs = [createArgs, {'shardShape', io.savers.Zarr3Saver.computeShard(chunk, options.ShardSize, keepShape)}]; %#ok<AGROW>
                end
                arr = grp.createArray(name, keepShape, imgClass, createArgs{:});
                if ndims(lvl) < numel(keepShape)
                    % a single slice: the array is declared [Y X 1] but MATLAB drops
                    % the trailing singleton of lvl, and zarrMex refuses a 2-D block
                    % for a 3-D array unless the region is given explicitly
                    arr.write(lvl, [ones(numel(keepShape), 1), keepShape(:) + 1]);
                else
                    arr.write(lvl);
                end

                % per-level physical scale (actual values from the plan, not 2^(L-1))
                scaleVec = [plan(L).physScaleY, plan(L).physScaleX, plan(L).physScaleZ];
                if C > 1; scaleVec(end+1) = 1; end %#ok<AGROW>
                if T > 1; scaleVec(end+1) = 1; end %#ok<AGROW>
                datasets{L} = struct('path', name, ...
                    'coordinateTransformations', {{struct('type', 'scale', 'scale', scaleVec)}});
            end

            % OME-NGFF multiscales attribute
            axesCells = cell(1, nKeep);
            for a = 1:nKeep
                axesCells{a} = struct('name', axesNames{a}, 'type', axesTypes{a});
            end
            ms = struct('version', '0.4', 'axes', {axesCells}, 'datasets', {datasets});
            attrStruct = struct('multiscales', {{ms}});
            % persist material names/colours for label layers (model round-trip)
            if isLabelLayer && isstruct(metadata) && isfield(metadata,'materialNames') && ~isempty(metadata.materialNames)
                mm = struct('materialNames', {metadata.materialNames});
                if isfield(metadata,'materialColors') && ~isempty(metadata.materialColors)
                    mm.materialColors = metadata.materialColors;
                end
                attrStruct.mibMaterials = mm;
            end
            attrStruct = io.savers.Zarr3Saver.addBoundingBox(attrStruct, metadata);
            grp.setAttributes(attrStruct);

            fnOut = filename;
        end

        function fnOut = saveStream(obj, provider, metadata, filename, options)
            % SAVESTREAM - write an OME-Zarr pyramid streaming one Z-slice at a time.
            %
            % Memory-bounded twin of ``save``: instead of a full ``[y x z c t]`` array
            % it pulls each Z-slice from ``provider`` (an ``io.savers.SliceProvider``),
            % writes it to level 0, and writes its XY-downsampled copies to the coarser
            % levels - all via region (``bbox``) writes - so the whole volume is never
            % resident. This is the out-of-core ingest path (e.g. a large source → zarr).
            %
            % Chooses the zarr format exactly as ``save`` does: from the output
            % extension, or from ``options.ZarrFormat`` when given. Takes the options
            % of ``save``, plus:
            %
            %   - ``.MaterialNamesFromData`` - *(label layers only, default false)*
            %     when ``metadata`` carries no ``materialNames``, name materials
            %     ``Material 1..N`` from the largest label value met while
            %     streaming, so the source is read only once. Opt-in: a stream of
            %     instance ids would otherwise get one material per instance.
            %
            % **Memory.** Output slices are buffered per level up to the depth of
            % one write: the chunk Z-thickness, or the shard Z-thickness when
            % sharded (a partial-shard write re-reads and rewrites the whole shard,
            % measured 3.4x slower). Peak memory is therefore about
            % ``3 x writeDepth`` full-resolution slices (the buffer, the
            % concatenated write array and the copy zarrMex makes while encoding)
            % plus the coarser levels' smaller buffers -
            % callers converting very large slices should check it first (see
            % ``controllers.ImageConverter.confirmZarrMemory``).
            %
            % **Interrupted writes.** The group attributes are written before the
            % first slice with ``mibIncomplete = true`` and rewritten without it after
            % the last one, so a store left by a cancel, an error or a crash opens
            % with the full pyramid declared and the Zarr loaders warn that it is
            % incomplete. A cancel returns ``[]`` and leaves that partial store.
            %
            % Each level is computed from the output slices of the level above
            % (cascaded, ~2.6x cheaper than resizing the full slice for every
            % level): XY by exactly 0.5 for the interpolating methods, and where
            % the level halves Z, the mean of each pair of those slices.
            % ``'mode'``/``'median'`` reduce blocks of the full slice while the
            % level keeps the full Z (``reduceSliceXY``); their levels that reduce
            % Z are built after all slices are written, from blocks of level 0 read
            % back from the store (``buildBlockReducedLevel``, a second Cancel
            % point per output slab). This is the pyramid of ``save`` and
            % ``saveStreamResumable``, so the three writers produce the same store.
            %
            % See ``io.savers.BaseSaver.saveStream``.
            %
            % **Example** - stream a volume into a fresh OME-Zarr v3 pyramid:
            %
            %   .. code-block:: matlab
            %
            %      vol      = uint16(rand(900, 800, 6) * 1000);            % [y x z]
            %      provider = io.savers.InMemorySliceProvider(reshape(vol, 900, 800, 6, 1, 1));
            %      meta     = struct('pixSize', struct('x',0.02,'y',0.02,'z',0.1));
            %      io.savers.Zarr3Saver(struct()).saveStream(provider, meta, 'C:\out\vol.zarr3', ...
            %          struct('showWaitbar', false));
            %      % reopen via io.loaders.Zarr3VirtualSetupLoader (datasetMode = 'BigData')
            if nargin < 5; options = struct(); end
            if nargin < 4 || isempty(filename); error('io:Zarr3Saver:noFilename', 'Output filename is required'); end

            % Interactive GUI save → show the export-settings dialog (cancel aborts).
            [options, cancelled] = obj.resolveExportOptions(options, metadata, provider.OutputSize(1:3));
            if cancelled; fnOut = []; return; end

            [options, isLabelLayer, pixSize] = io.savers.Zarr3Saver.streamDefaults(options, metadata);

            sz = provider.OutputSize;
            Y = sz(1); X = sz(2); Z = sz(3); C = sz(4); T = sz(5);
            imgClass = provider.DataClass;

            % build per-level size/scale plan (honours DownsampleStrategy)
            plan    = io.savers.Zarr3Saver.computeLevelPlan(Y, X, Z, pixSize, options);
            nLevels = numel(plan);

            % every level array created up front, attributes flagged mibIncomplete
            filename = char(filename);
            [grp, levelInfo, attrStruct] = io.savers.Zarr3Saver.createStreamStore( ...
                filename, plan, C, T, imgClass, options, metadata, isLabelLayer);

            % label stores without names: track the largest label while streaming
            trackMaxLabel = isLabelLayer && ~isfield(attrStruct, 'mibMaterials') && ...
                isfield(options, 'MaterialNamesFromData') && options.MaterialNamesFromData;
            maxLabel = 0;

            % --- stream slices: write each (z,t) to every level ---
            % The levels form a cascade: level L takes the output slices of level
            % L-1, reduces each in XY and averages every group of zFactor(L) of
            % them in Z (zFactor = cumZFactor(L) / cumZFactor(L-1), 1 or 2) into
            % one output slice - the pyramid of save and saveStreamResumable
            % (buildLevelBand). A level that produced no output for this source
            % slice (its Z group is still filling) leaves the deeper levels idle.
            %
            % Output slices are NOT written to disk one at a time: a zarr chunk is
            % compressed as a unit, so a 1-slice-thick region write forces a full
            % decompress + splice + recompress of the ENTIRE chunk it lands in -
            % repeated once per Z-slice inside that chunk (chunkZ-fold redundant
            % work). Instead, output slices are buffered per level up to that
            % level's chunk Z-thickness (``levelInfo(L).chunkZ``) and flushed as one
            % region write per full chunk, mirroring how the legacy Python pipeline
            % (controllers.ImageConverter.processZChunk) always writes whole Z-chunks.
            cumZFactors = [plan.cumZFactor];
            sourceLevels = [plan.sourceLevel];   % the level above, except for the isotropic level
            relSteps    = [plan.relXY];
            zFactors    = [1, round(cumZFactors(2:end) ./ cumZFactors(sourceLevels(2:end)))];   % per level, from its source level
            zBuffers    = cell(1, nLevels);   % {Yl×Xl×C} XY-reduced slices of level L-1 pending Z-averaging, per level
            writeBatch  = cell(1, nLevels);   % {Yl×Xl×C} output slices pending a chunk-aligned write, per level
            writeStart  = ones(1, nLevels);   % 1-based Z index where the pending writeBatch{L} begins
            % 'mode'/'median' levels that reduce Z are built after the slices, from
            % blocks of level 0 (buildBlockReducedLevel), not in the cascade;
            % cumZFactor never decreases, so they are the last levels
            blockReducedLevels = ismember(options.DownsampleMethod, {'mode', 'median'}) & cumZFactors > 1;

            wb = obj.createProgressDialog('Saving Zarr3...', sprintf('Writing %s', filename), true);
            total = Z * T; done = 0;
            for t = 1:T
                for L = 1:nLevels; zBuffers{L} = {}; writeBatch{L} = {}; end
                writeStart(:) = 1;

                for z = 1:Z
                    if ~isempty(wb)
                        drawnow limitrate;   % process the Cancel button press
                        if wb.CancelRequested; delete(wb); fnOut = []; return; end
                    end
                    slice = provider.getSlice(z, t);   % [Y X C]
                    if trackMaxLabel; maxLabel = max(maxLabel, double(max(slice, [], 'all'))); end

                    levelOutputs = cell(1, nLevels);   % output slice of each level for this source slice, [] when it produced none
                    for L = 1:nLevels
                        if blockReducedLevels(L); break; end   % built from level 0 after the slices
                        Yl = levelInfo(L).Yl; Xl = levelInfo(L).Xl;
                        if L == 1
                            outputSlice = slice;
                        else
                            if isempty(levelOutputs{sourceLevels(L)}); break; end   % its source level is still filling a Z group
                            xySlice = io.savers.Zarr3Saver.reduceSliceXY(levelOutputs{sourceLevels(L)}, slice, Yl, Xl, ...
                                cumZFactors(L), options.DownsampleMethod, relSteps(L));
                            if zFactors(L) == 1
                                outputSlice = xySlice;
                            else
                                zBuffers{L}{end+1} = xySlice;
                                outputSlice = [];
                                if numel(zBuffers{L}) == zFactors(L)
                                    outputSlice = io.savers.Zarr3Saver.reduceZBuffer( ...
                                        zBuffers{L}, options.DownsampleMethod, imgClass, Yl, Xl, C);
                                    zBuffers{L} = {};
                                end
                            end
                        end

                        if ~isempty(outputSlice)
                            writeBatch{L}{end+1} = outputSlice;
                            if numel(writeBatch{L}) == levelInfo(L).chunkZ
                                io.savers.Zarr3Saver.writeStreamBatch( ...
                                    levelInfo(L).arr, writeBatch{L}, writeStart(L), t, C, T, Yl, Xl, imgClass);
                                writeStart(L) = writeStart(L) + numel(writeBatch{L});
                                writeBatch{L} = {};
                            end
                        end
                        levelOutputs{L} = outputSlice;
                    end

                    done = done + 1;
                    if ~isempty(wb); wb.Value = done/total; end
                end

                % Trailing partial Z groups, level by level down the cascade: the
                % last output of level L-1 (if its group was partial) joins the
                % buffer of level L before that buffer is averaged in turn; then
                % flush the remaining partial write batch (number of output slices
                % not divisible by chunkZ).
                levelOutputs = cell(1, nLevels);
                for L = 1:nLevels
                    if blockReducedLevels(L); break; end   % built from level 0 after the slices
                    Yl = levelInfo(L).Yl; Xl = levelInfo(L).Xl;
                    outputSlice = [];
                    if L > 1
                        if ~isempty(levelOutputs{sourceLevels(L)})
                            xySlice = io.savers.Zarr3Saver.reduceSliceXY(levelOutputs{sourceLevels(L)}, [], Yl, Xl, ...
                                cumZFactors(L), options.DownsampleMethod, relSteps(L));
                            if zFactors(L) == 1
                                outputSlice = xySlice;
                            else
                                zBuffers{L}{end+1} = xySlice;
                            end
                        end
                        if ~isempty(zBuffers{L})
                            outputSlice = io.savers.Zarr3Saver.reduceZBuffer( ...
                                zBuffers{L}, options.DownsampleMethod, imgClass, Yl, Xl, C);
                            zBuffers{L} = {};
                        end
                        if ~isempty(outputSlice); writeBatch{L}{end+1} = outputSlice; end
                    end
                    if ~isempty(writeBatch{L})
                        io.savers.Zarr3Saver.writeStreamBatch( ...
                            levelInfo(L).arr, writeBatch{L}, writeStart(L), t, C, T, Yl, Xl, imgClass);
                    end
                    levelOutputs{L} = outputSlice;
                end
            end

            % 'mode'/'median' levels that reduce Z: from blocks of level 0, now complete
            blockReducedIndices = find(blockReducedLevels);
            if ~isempty(blockReducedIndices)
                levelParts = arrayfun(@(L) ceil(levelInfo(L).Zl / levelInfo(L).chunkZ), blockReducedIndices);
                partsTotal = T * sum(levelParts);
                partsDone = 0;
                if ~isempty(wb); wb.Message = sprintf('Writing %s\nBuilding the lower-resolution levels from full-resolution blocks...', filename); end
                for t = 1:T
                    for L = blockReducedIndices
                        for zOutFirst = 1:levelInfo(L).chunkZ:levelInfo(L).Zl
                            if ~isempty(wb)
                                drawnow limitrate;   % process the Cancel button press
                                if wb.CancelRequested; delete(wb); fnOut = []; return; end
                            end
                            zOutLast = min(zOutFirst + levelInfo(L).chunkZ - 1, levelInfo(L).Zl);
                            io.savers.Zarr3Saver.buildBlockReducedLevel(filename, levelInfo(1).name, levelInfo(L).name, ...
                                [Y X Z], [levelInfo(L).Yl, levelInfo(L).Xl, levelInfo(L).Zl], zOutFirst, zOutLast, ...
                                C, T, t, imgClass, options.DownsampleMethod);
                            partsDone = partsDone + 1;
                            if ~isempty(wb); wb.Value = partsDone / partsTotal; end
                        end
                    end
                end
            end
            if ~isempty(wb); delete(wb); end

            if trackMaxLabel && maxLabel > 0 && maxLabel <= 65535   % uint32 object indices get no names
                attrStruct.mibMaterials = struct('materialNames', ...
                    {arrayfun(@(k) sprintf('Material %d', k), (1:maxLabel)', 'UniformOutput', false)});
            end
            grp.setAttributes(attrStruct);   % replaces the attributes: drops mibIncomplete

            fnOut = filename;
            fprintf('Zarr3Saver: streamed → %s\n', filename);
        end

        function fnOut = saveStreamResumable(obj, provider, metadata, filename, options, pool)
            % SAVESTREAMRESUMABLE - write an OME-Zarr pyramid in independent slab tasks that can be resumed.
            %
            % Twin of ``saveStream`` with the same options and the same store
            % (``createStreamStore``), but the work is split into tasks, run on the
            % workers of ``pool`` or, without a pool, one after the other on the
            % client. Every finished task is recorded in the store, so a
            % conversion that was cancelled, failed or crashed continues where it
            % stopped (``options.Resume``):
            %
            %   1. **Level-0 slabs.** Each task reads its Z-slab of source slices
            %      (on a worker the provider arrives once, through
            %      ``parallel.pool.Constant``), writes it to level 0 and to every
            %      further level that keeps the full Z (``cumZFactor == 1``),
            %      downsampling XY per slice. The slab depth is the level-0 write
            %      depth (chunk Z, or shard Z when sharded), so every task writes
            %      whole chunks/shards and no two tasks touch the same one.
            %   2. **Z-downsampled levels**, one after the other: each task reads a
            %      chunk-aligned block of the level above back from the store,
            %      downsamples it in XY and Z, and writes one write depth of the
            %      level. Level ``L`` needs level ``L-1`` complete, hence the order.
            %
            % No pixel crosses a process boundary with a pool.
            %
            % **Bands of rows** (``options.BandHeight > 0``, smaller than the slice
            % height). For slices whose slab does not fit in memory: level 0 is
            % written in tasks of one Z-slab x one band of ``BandHeight`` rows
            % (rounded down to whole chunk - or shard - rows of level 0, at least
            % one), read with ``provider.getSliceRows``; then every coarser level
            % is built band by band from the level above (``buildLevelBand``),
            % each band reading about as much as a level-0 band. Memory per task
            % no longer depends on the slice height. Bands need a provider that
            % reads rows (``getSliceRows``, and ``SupportsRowReads`` when it has
            % that property) and an interpolating downsampling method; otherwise
            % ``io:Zarr3Saver:bandsUnsupported``. A banded store equals an
            % unbanded one: every resize is by exactly 0.5 and a band reads enough
            % rows around it to resize exactly like the whole slice.
            %
            % **Remote source copied layer by layer.** A provider that offers
            % ``stagingPlan`` (``io.savers.FilteredSliceProvider``) and reads a
            % remote store whose chunk layers feed more than one slab each (chunks
            % deeper than a slab, or slabs off the chunk grid in Z) gets its level 0
            % written by ``runStagedLevel0``: each chunk layer of the source is
            % copied once into ``<filename>/.mib_staging``, the slabs it feeds are
            % written from the copy, and the layer is deleted. Every source chunk is
            % downloaded once instead of once per slab (8 times for 128-deep chunks
            % and 16-deep slabs, twice for 128-deep slabs off the grid); disk holds
            % at most the layers one slab reads, of the read region; the folder
            % is removed when level 0 is complete and kept for a resume otherwise.
            %
            % **XY downsampling** is by exactly 0.5 per level (``imresize(...,
            % 0.5)``), matching the ``2^k`` scale in the metadata; for an odd size
            % this differs from resizing to ``[Yl Xl]``, which stretches by
            % ``size/Yl``.
            %
            % **Resume.** Two files in the store root drive it, both removed when
            % the conversion completes:
            %
            %   - ``.mib_resume.json`` - written once at the start: what the store
            %     is (source and pyramid sizes, level plan, chunk, shard, codec,
            %     zarr format, downsampling method) plus
            %     ``options.SourceFingerprint``, which the caller sets to identify
            %     its source (e.g. names, sizes and dates of the source files), and
            %     the band height. A resume compares the first part and takes the
            %     band height from the record, whatever ``BandHeight`` it is given:
            %     the task keys depend on it, and a caller that sizes bands from the
            %     free memory would otherwise refuse its own resume
            %   - ``.mib_progress.log`` - one line ``<task key> <largest value>``
            %     appended on the client after each finished task
            %
            % With ``options.Resume = true`` the existing store is reopened
            % instead of replaced; the recorded tasks are skipped, the others run
            % (a task interrupted while writing rewrites its whole chunks, so a
            % half-written slab is harmless). The store must carry both files and
            % a ``.mib_resume.json`` equal to the one this call would write -
            % otherwise ``io:Zarr3Saver:cannotResume`` is raised with the reason,
            % and nothing is changed. Tasks are recorded in submission order, so
            % with a pool a few finished tasks may be redone after a crash.
            %
            % The store equals the one ``saveStream`` writes: both build each
            % level from the level above. Only one time point (``T == 1``) is
            % supported. With a pool
            % ``provider`` is serialised, so it must not hold a pool or open file
            % handles (e.g. ``ImageDatastoreSliceProvider``). Progress and Cancel
            % act between tasks, i.e. per slab.
            %
            % **Time.** The progress dialog shows the stage (level 0, then the
            % coarser levels), its parts done, the time since the run started and
            % the time left of the stage, each stage timed on its own (see
            % ``runTasks``); during level 0 it names the coarser levels that
            % follow, as their time is not known yet. The console line printed
            % at the end gives the time of the run (of this session, after a
            % resume, with the parts written before); a cancel prints the time
            % and the parts written.
            %
            % **Memory.** Per worker (or on the client without a pool), phase 1
            % holds the slab of every full-Z level (~1.33 x writeDepth full slices)
            % plus the copy zarrMex makes while writing; phase 2 a block of
            % ``writeDepth x factor`` slices of the level above.
            %
            % Cancel and errors as in ``saveStream``: the store keeps
            % ``mibIncomplete`` and the resume files; cancel returns ``[]``, a
            % failed task cancels the remaining ones and raises
            % ``io:Zarr3Saver:taskFailed`` naming the level and Z range.
            %
            % Input Arguments:
            %   - **provider** - ``io.savers.SliceProvider``
            %   - **metadata**, **filename** - as for ``saveStream``
            %   - **options** - as for ``saveStream``, plus:
            %
            %     - ``.Resume`` - [logical] continue an interrupted conversion, default false
            %     - ``.SourceFingerprint`` - struct or char identifying the source,
            %       compared on resume; default empty
            %     - ``.BandHeight`` - rows of a level-0 band, ``0`` (default) or at
            %       least the slice height for whole slices
            %     - ``.reportDone`` - [logical] print the one-line "written ... in ..."
            %       summary to the command window when finished, default true; a caller
            %       that reports the result itself (``controllers.ImageConverter``) sets it false
            %     - ``.NextStep`` - [char] the caller's step after this store, shown
            %       as "Next: ..." during the last stage of the dialog (``'copy of the
            %       model'`` from ``core.MibDataset.cropToBigData``), default none
            %
            %   - **pool** - *(optional)* process-based ``parallel.Pool``; ``[]`` runs
            %     the tasks on the client
            %
            % Output Arguments:
            %   - **fnOut** - [char] the written group path, ``[]`` if cancelled
            %
            % **Example** - a folder of TIFFs, written by 4 workers, then resumed:
            %
            %   .. code-block:: matlab
            %
            %      provider = io.savers.ImageDatastoreSliceProvider(imageDatastore('C:\slices'));
            %      meta = struct('pixSize', struct('x',0.01,'y',0.01,'z',0.03));
            %      saver = io.savers.Zarr3Saver(struct());
            %      saver.saveStreamResumable(provider, meta, 'C:\out\stack.zarr3', struct('silent', true), parpool(4));
            %      % ... interrupted; later, with the same settings:
            %      saver.saveStreamResumable(provider, meta, 'C:\out\stack.zarr3', ...
            %          struct('silent', true, 'Resume', true), gcp);
            if nargin < 5 || isempty(options); options = struct(); end
            if nargin < 6; pool = []; end
            if nargin < 4 || isempty(filename); error('io:Zarr3Saver:noFilename', 'Output filename is required'); end
            resumeConversion = isfield(options, 'Resume') && options.Resume;
            sourceFingerprint = '';
            if isfield(options, 'SourceFingerprint'); sourceFingerprint = options.SourceFingerprint; end

            [options, cancelled] = obj.resolveExportOptions(options, metadata, provider.OutputSize(1:3));
            if cancelled; fnOut = []; return; end
            [options, isLabelLayer, pixSize] = io.savers.Zarr3Saver.streamDefaults(options, metadata);

            sz = provider.OutputSize;
            Y = sz(1); X = sz(2); Z = sz(3); C = sz(4); T = sz(5);
            if T > 1
                error('io:Zarr3Saver:resumableTimeSeries', ...
                    'saveStreamResumable writes a single time point; use saveStream for time series.');
            end
            imgClass = provider.DataClass;

            plan = io.savers.Zarr3Saver.computeLevelPlan(Y, X, Z, pixSize, options);
            nLevels = numel(plan);
            filename = char(filename);
            resumeFile = fullfile(filename, '.mib_resume.json');
            progressFile = fullfile(filename, '.mib_progress.log');

            % what the store is: a resume must find exactly this
            resumeInfo = struct('sizeYXZC', [Y X Z C], 'dataClass', imgClass, ...
                'levelsYXZ', [[plan.Yl]', [plan.Xl]', [plan.Zl]'], 'cumZFactor', [plan.cumZFactor], ...
                'chunkSize', options.ChunkSize, 'shardSize', options.ShardSize, ...
                'compressors', options.Compressors, 'downsampleMethod', options.DownsampleMethod, ...
                'zarrFormat', io.savers.Zarr3Saver.resolveZarrFormat(filename, options), ...
                'source', sourceFingerprint);
            resumeText = jsonencode(resumeInfo);

            bandHeight = 0;
            if isfield(options, 'BandHeight') && ~isempty(options.BandHeight); bandHeight = options.BandHeight; end
            finishedTasks = dictionary(string.empty, double.empty);   % task key -> largest value of the task
            if resumeConversion
                if ~isfile(resumeFile) || ~isfile(progressFile)
                    error('io:Zarr3Saver:cannotResume', ...
                        'Cannot resume %s: it holds no record of an interrupted conversion.', filename);
                end
                recorded = jsondecode(fileread(resumeFile));
                if ~isfield(recorded, 'conversion') || ~isequal(recorded.conversion, jsondecode(resumeText))
                    error('io:Zarr3Saver:cannotResume', ['Cannot resume %s: the source or the settings ' ...
                        'differ from those of the interrupted conversion.'], filename);
                end
                % the recorded bands, whatever this call asks for: the task keys depend on them
                bandHeight = recorded.bandHeight;
                progressLines = splitlines(strtrim(fileread(progressFile)));
                for lineIndex = 1:numel(progressLines)
                    parts = split(strtrim(progressLines{lineIndex}));
                    if numel(parts) == 2; finishedTasks(parts(1)) = str2double(parts(2)); end
                end
                [grp, levelInfo, attrStruct] = io.savers.Zarr3Saver.createStreamStore( ...
                    filename, plan, C, T, imgClass, options, metadata, isLabelLayer, false);
            else
                [grp, levelInfo, attrStruct] = io.savers.Zarr3Saver.createStreamStore( ...
                    filename, plan, C, T, imgClass, options, metadata, isLabelLayer);
            end

            % --- bands of rows: level-0 band height in whole chunk (shard) rows ---
            useBands = bandHeight > 0 && bandHeight < Y;
            if useBands
                if ~ismethod(provider, 'getSliceRows') || ...
                        (isprop(provider, 'SupportsRowReads') && ~provider.SupportsRowReads)
                    error('io:Zarr3Saver:bandsUnsupported', ...
                        'The source cannot be read in bands of rows; use BandHeight = 0.');
                end
                if ismember(options.DownsampleMethod, {'mode', 'median'})
                    error('io:Zarr3Saver:bandsUnsupported', ...
                        'Bands of rows support the interpolating downsampling methods only, not ''%s''.', options.DownsampleMethod);
                end
                bandHeight = max(1, floor(bandHeight / levelInfo(1).rowAlign)) * levelInfo(1).rowAlign;
                useBands = bandHeight < Y;
            end
            if ~useBands; bandHeight = 0; end
            if ~resumeConversion
                resumeRecord = struct('conversion', resumeInfo, 'bandHeight', bandHeight);
                fileId = fopen(resumeFile, 'w'); fwrite(fileId, jsonencode(resumeRecord), 'char'); fclose(fileId);
                fileId = fopen(progressFile, 'w'); fclose(fileId);
            end
            trackMaxLabel = isLabelLayer && ~isfield(attrStruct, 'mibMaterials') && ...
                isfield(options, 'MaterialNamesFromData') && options.MaterialNamesFromData;

            levelNames = {levelInfo.name};
            levelSizes = [[levelInfo.Yl]', [levelInfo.Xl]'];
            slabDepth = levelInfo(1).chunkZ;
            numberOfWorkers = 0;    % 0: the client writes, see runTasks
            if ~isempty(pool); numberOfWorkers = pool.NumWorkers; end
            % a remote source whose chunk layers feed several slabs is copied locally layer by
            % layer (runStagedLevel0), before the provider is sent to the workers
            staging = [];
            if ismethod(provider, 'stagingPlan')
                staging = provider.stagingPlan(slabDepth, max(1, numberOfWorkers));
            end
            if ~isempty(staging)
                staging.path = fullfile(filename, '.mib_staging');
                provider.enableStaging(staging.path, staging, slabDepth);
                % the caller's provider reads its source again after the run
                restoreProvider = onCleanup(@() provider.disableStaging());
            end
            if isempty(pool)
                providerArgument = struct('Value', provider);   % same .Value access as a pool Constant
            else
                providerArgument = parallel.pool.Constant(provider);
            end
            zFirsts = 1:slabDepth:Z;
            zLasts = min(zFirsts + slabDepth - 1, Z);

            % --- task list: level 0, then one group per level built from the level above ---
            if useBands
                % level 0 slab by slab and band by band; every coarser level is
                % then built from the level above, in bands as well
                numberOfDirectLevels = 1;
                yFirsts = 1:bandHeight:Y;
                yLasts = min(yFirsts + bandHeight - 1, Y);
                [slabIndex, bandIndex] = ndgrid(1:numel(zFirsts), 1:numel(yFirsts));
                slabIndex = slabIndex(:)'; bandIndex = bandIndex(:)';
                taskGroups = {struct( ...
                    'key', arrayfun(@(s, b) sprintf('L0_Z%d_Y%d', zFirsts(s), yFirsts(b)), slabIndex, bandIndex, 'UniformOutput', false), ...
                    'slices', arrayfun(@(s) [zFirsts(s) zLasts(s)], slabIndex, 'UniformOutput', false), ...
                    'label', arrayfun(@(s, b) sprintf('level 0, Z %d-%d, Y %d-%d', zFirsts(s), zLasts(s), yFirsts(b), yLasts(b)), ...
                        slabIndex, bandIndex, 'UniformOutput', false), ...
                    'function', @io.savers.Zarr3Saver.writeLevel0Band, 'numberOfOutputs', 1, ...
                    'arguments', arrayfun(@(s, b) {filename, levelNames{1}, providerArgument, ...
                        zFirsts(s), zLasts(s), yFirsts(b), yLasts(b), trackMaxLabel}, slabIndex, bandIndex, 'UniformOutput', false))};
            else
                % levels keeping the full Z are written with level 0; the others are
                % built from the level above (cumZFactor never decreases with L)
                numberOfDirectLevels = find([plan.cumZFactor] > 1, 1) - 1;
                if isempty(numberOfDirectLevels); numberOfDirectLevels = nLevels; end
                taskGroups = {struct('key', arrayfun(@(first) sprintf('L0_Z%d', first), zFirsts, 'UniformOutput', false), ...
                    'slices', arrayfun(@(first, last) [first last], zFirsts, zLasts, 'UniformOutput', false), ...
                    'label', arrayfun(@(first, last) sprintf('level 0, Z %d-%d', first, last), zFirsts, zLasts, 'UniformOutput', false), ...
                    'function', @io.savers.Zarr3Saver.writeDirectSlab, 'numberOfOutputs', 1, ...
                    'arguments', arrayfun(@(first, last) {filename, levelNames(1:numberOfDirectLevels), ...
                        levelSizes(1:numberOfDirectLevels, :), providerArgument, first, last, C, imgClass, ...
                        options.DownsampleMethod, trackMaxLabel, [plan(1:numberOfDirectLevels).sourceLevel], ...
                        [plan(1:numberOfDirectLevels).relXY]}, zFirsts, zLasts, 'UniformOutput', false))};
            end
            for L = numberOfDirectLevels+1:nLevels
                if ismember(options.DownsampleMethod, {'mode', 'median'})
                    % from blocks of level 0, see buildBlockReducedLevel (bands are refused
                    % for these methods above). The '_B' key suffix keeps a resume from
                    % taking a slab written before 2026-12-10 from the level above.
                    outFirsts = 1:levelInfo(L).chunkZ:levelInfo(L).Zl;
                    outLasts = min(outFirsts + levelInfo(L).chunkZ - 1, levelInfo(L).Zl);
                    taskGroups{end+1} = struct( ...
                        'key', arrayfun(@(first) sprintf('L%d_Z%d_B', L - 1, first), outFirsts, 'UniformOutput', false), ...
                        'label', arrayfun(@(first, last) sprintf('level %d, Z %d-%d', L - 1, first, last), outFirsts, outLasts, 'UniformOutput', false), ...
                        'function', @io.savers.Zarr3Saver.buildBlockReducedLevel, 'numberOfOutputs', 0, ...
                        'arguments', arrayfun(@(first, last) {filename, levelNames{1}, levelNames{L}, [Y X Z], ...
                            [levelInfo(L).Yl, levelInfo(L).Xl, levelInfo(L).Zl], first, last, C, 1, 1, imgClass, ...
                            options.DownsampleMethod}, outFirsts, outLasts, 'UniformOutput', false)); %#ok<AGROW>
                    continue;
                end
                % built from its source level: the level above, except for the isotropic level
                sourceLevel = plan(L).sourceLevel;
                zFactor = round(plan(L).cumZFactor / plan(sourceLevel).cumZFactor);
                if useBands
                    % the source block of a band (relXY rows per output row at the width
                    % of the source level, writeDepth x zFactor deep) stays about the
                    % size of a level-0 band
                    rowsPerBand = floor(bandHeight * X * slabDepth / ...
                        (plan(L).relXY * levelSizes(sourceLevel, 2) * levelInfo(L).chunkZ * zFactor));
                    rowsPerBand = max(1, floor(rowsPerBand / levelInfo(L).rowAlign)) * levelInfo(L).rowAlign;
                    rowsPerBand = min(rowsPerBand, levelInfo(L).Yl);
                else
                    rowsPerBand = levelInfo(L).Yl;
                end
                outFirsts = 1:levelInfo(L).chunkZ:levelInfo(L).Zl;
                outLasts = min(outFirsts + levelInfo(L).chunkZ - 1, levelInfo(L).Zl);
                rowFirsts = 1:rowsPerBand:levelInfo(L).Yl;
                rowLasts = min(rowFirsts + rowsPerBand - 1, levelInfo(L).Yl);
                [slabIndex, bandIndex] = ndgrid(1:numel(outFirsts), 1:numel(rowFirsts));
                slabIndex = slabIndex(:)'; bandIndex = bandIndex(:)';
                if useBands
                    keys = arrayfun(@(s, b) sprintf('L%d_Z%d_Y%d', L - 1, outFirsts(s), rowFirsts(b)), slabIndex, bandIndex, 'UniformOutput', false);
                    labels = arrayfun(@(s, b) sprintf('level %d, Z %d-%d, Y %d-%d', L - 1, outFirsts(s), outLasts(s), ...
                        rowFirsts(b), rowLasts(b)), slabIndex, bandIndex, 'UniformOutput', false);
                else
                    keys = arrayfun(@(s) sprintf('L%d_Z%d', L - 1, outFirsts(s)), slabIndex, 'UniformOutput', false);
                    labels = arrayfun(@(s) sprintf('level %d, Z %d-%d', L - 1, outFirsts(s), outLasts(s)), slabIndex, 'UniformOutput', false);
                end
                taskGroups{end+1} = struct('key', keys, 'label', labels, ...
                    'function', @io.savers.Zarr3Saver.buildLevelBand, 'numberOfOutputs', 0, ...
                    'arguments', arrayfun(@(s, b) {filename, levelNames{sourceLevel}, levelNames{L}, ...
                        levelSizes(sourceLevel, :), levelSizes(L, :), outFirsts(s), outLasts(s), rowFirsts(b), rowLasts(b), ...
                        zFactor, levelInfo(sourceLevel).Zl, C, imgClass, options.DownsampleMethod, plan(L).relXY}, ...
                        slabIndex, bandIndex, 'UniformOutput', false)); %#ok<AGROW>
            end
            numberOfTasks = sum(cellfun(@numel, taskGroups));
            doneTasks = numEntries(finishedTasks);
            if ~isempty(staging)
                % the copy tasks count as parts too: a layer still read by a pending
                % level-0 task and not copied yet is copied in full
                pendingSlices = vertcat(taskGroups{1}(~isKey(finishedTasks, string({taskGroups{1}.key}))).slices);
                layersToCopy = false(size(staging.layers, 1), 1);
                for pendingIndex = 1:size(pendingSlices, 1)
                    layers = provider.layersOfSlices(pendingSlices(pendingIndex, 1), pendingSlices(pendingIndex, 2));
                    layersToCopy(layers(1):layers(2)) = true;
                end
                for layerIndex = find(layersToCopy)'
                    layersToCopy(layerIndex) = ~provider.isLayerStaged(layerIndex);
                end
                numberOfTasks = numberOfTasks + nnz(layersToCopy) * size(staging.rowBlocks, 1);
            end

            if isempty(pool); workerText = 'on this computer'; else; workerText = sprintf('on %d workers', pool.NumWorkers); end
            baseMessage = sprintf('Writing %s', filename);
            wb = obj.createProgressDialog('Saving Zarr...', baseMessage, true);
            if ~isempty(wb); wb.Value = doneTasks / numberOfTasks; end

            % time spent / left: level 0 (reading the source) and the coarser levels
            % (built from the written data) cost differently per task, so each stage
            % is timed on its own, see runTasks
            remainingPerGroup = cellfun(@(group) nnz(~isKey(finishedTasks, string({group.key}))), taskGroups);
            resumedTasks = doneTasks;
            runTimer = tic;
            coarseTimer = [];
            coarseDone = 0;
            % the caller's step after this store (cropToBigData: the model) follows the last stage
            lastThenText = '';
            if isfield(options, 'NextStep') && ~isempty(options.NextStep); lastThenText = char(options.NextStep); end
            thenText = lastThenText;
            if numel(taskGroups) > 1
                thenText = sprintf('lower-resolution pyramid levels %d-%d', numberOfDirectLevels, nLevels - 1);
                if numberOfDirectLevels == nLevels - 1; thenText = sprintf('lower-resolution pyramid level %d', nLevels - 1); end
            end
            for groupIndex = 1:numel(taskGroups)
                tasks = taskGroups{groupIndex};
                tasks = tasks(~isKey(finishedTasks, string({tasks.key})));
                if groupIndex == 1
                    firstStage = 'Level 0';     % the slab path writes the levels that keep the full Z with level 0
                    if numberOfDirectLevels > 1; firstStage = sprintf('Levels 0-%d', numberOfDirectLevels - 1); end
                    progress = struct('message', baseMessage, 'workers', numberOfWorkers, 'runTimer', runTimer, 'stage', firstStage, ...
                        'stageTimer', runTimer, 'stageDone', 0, 'doneSeconds', 0, 'stageTotal', remainingPerGroup(1), 'then', thenText);
                else
                    if isempty(coarseTimer); coarseTimer = tic; end
                    progress = struct('message', baseMessage, 'workers', numberOfWorkers, 'runTimer', runTimer, ...
                        'stage', sprintf('Pyramid level %d of %d', numberOfDirectLevels + groupIndex - 2, nLevels - 1), ...
                        'stageTimer', coarseTimer, 'stageDone', coarseDone, 'doneSeconds', toc(coarseTimer), ...
                        'stageTotal', sum(remainingPerGroup(2:end)), 'then', lastThenText);
                end
                if groupIndex == 1 && ~isempty(staging)
                    [finishedTasks, doneTasks, cancelled] = io.savers.Zarr3Saver.runStagedLevel0( ...
                        tasks, provider, providerArgument, staging, pool, wb, doneTasks, numberOfTasks, ...
                        finishedTasks, progressFile, progress);
                    if ~cancelled && isfolder(staging.path); rmdir(staging.path, 's'); end
                else
                    [finishedTasks, doneTasks, cancelled] = io.savers.Zarr3Saver.runTasks( ...
                        tasks, pool, wb, doneTasks, numberOfTasks, finishedTasks, progressFile, progress);
                end
                if cancelled
                    if ~isempty(wb); delete(wb); end
                    fprintf('Zarr3Saver: stopped after %s; %d of %d parts of %s are written\n', ...
                        io.savers.Zarr3Saver.durationText(toc(runTimer)), doneTasks, numberOfTasks, filename);
                    fnOut = [];
                    return;
                end
                if groupIndex > 1; coarseDone = coarseDone + numel(tasks); end
            end
            if ~isempty(wb); delete(wb); end
            runSeconds = toc(runTimer);

            maxLabel = max([0; values(finishedTasks)]);
            if trackMaxLabel && maxLabel > 0 && maxLabel <= 65535   % uint32 object indices get no names
                attrStruct.mibMaterials = struct('materialNames', ...
                    {arrayfun(@(k) sprintf('Material %d', k), (1:maxLabel)', 'UniformOutput', false)});
            end
            grp.setAttributes(attrStruct);   % replaces the attributes: drops mibIncomplete
            delete(resumeFile);
            delete(progressFile);

            fnOut = filename;
            resumedText = '';
            if resumedTasks > 0
                resumedText = sprintf(' (resumed: %d of %d parts were written before)', resumedTasks, numberOfTasks);
            end
            if ~isfield(options, 'reportDone') || options.reportDone
                fprintf('Zarr3Saver: written %s → %s in %s%s\n', workerText, filename, ...
                    io.savers.Zarr3Saver.durationText(runSeconds), resumedText);
            end
        end
    end

    methods
        function options = askExportOptions(obj, isModel, datasetInfo)
            % ASKEXPORTOPTIONS - ``optionsDialog`` that opens on the answers given earlier in this session.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       saver = io.savers.Zarr3Saver(struct('ParentFigure', parentFig, ...
            %           'mibPath', obj.mibModel.mibPath, 'mibModel', obj.mibModel));
            %       options = saver.askExportOptions(isModel, datasetInfo);
            %
            % All fields are remembered, separately for images and models (their method
            % lists differ). The level count, chunk, shard and strategy are in addition
            % kept apart for flat images (1-2 slices) and volumes, the two cases for
            % which ``optionsDialog`` has different defaults: a chunk or strategy
            % selected for a volume does not suit a slide scan and the other way round.
            % ``ShardSize`` is stored in voxels, the form ``presetDefaults`` takes.
            %
            % Input Arguments:
            %   - **isModel** - [logical] a model is exported, see ``optionsDialog``
            %   - **datasetInfo** - struct with ``Y``, ``X``, ``Z``, ``pixSize``, or ``[]``
            %
            % Output Arguments:
            %   - **options** - as returned by ``optionsDialog``, ``[]`` when cancelled
            obj.layerType = 'image';
            if isModel; obj.layerType = 'labels'; end
            presetDefaults = obj.recallDialogSettings('Zarr3', struct('Compressors', [], 'DownsampleMethod', ''));
            geometryKey = 'Zarr3Volume';
            if ~isempty(datasetInfo) && datasetInfo.Z <= 2; geometryKey = 'Zarr3Flat'; end
            geometry = obj.recallDialogSettings(geometryKey, ...
                struct('Levels', [], 'ChunkSize', [], 'ShardSize', [], 'DownsampleStrategy', ''));
            if ~isempty(geometry.ChunkSize)     % an empty ShardSize alone would mean "no sharding"
                presetDefaults.ChunkSize = geometry.ChunkSize;
                presetDefaults.ShardSize = geometry.ShardSize;
            end
            presetDefaults.Levels = geometry.Levels;
            presetDefaults.DownsampleStrategy = geometry.DownsampleStrategy;

            options = io.savers.Zarr3Saver.optionsDialog(obj.ParentFigure, obj.mibPath, isModel, datasetInfo, presetDefaults);
            if isempty(options); return; end

            geometry = struct('Levels', 0, 'DownsampleStrategy', options.DownsampleStrategy);   % 0 = auto
            if isfield(options, 'Levels'); geometry.Levels = options.Levels; end
            if isfield(options, 'ChunkSize')    % absent when the text was not three numbers
                geometry.ChunkSize = options.ChunkSize;
                geometry.ShardSize = [];
                if isfield(options, 'ShardSize'); geometry.ShardSize = options.ShardSize .* options.ChunkSize; end
            end
            obj.storeDialogSettings(geometryKey, geometry);

            codec = options.Compressors;
            if ~isstruct(codec)
                % a codec name alone means level 0 (codec default); spelled out,
                % otherwise the dialog would show its own default level next time
                codec = struct('name', codec, 'configuration', struct('level', 0));
            end
            obj.storeDialogSettings('Zarr3', struct('Compressors', codec, 'DownsampleMethod', options.DownsampleMethod));
        end
    end

    methods (Access = private)
        function [options, cancelled] = resolveExportOptions(obj, options, metadata, sizeYXZ)
            % RESOLVEEXPORTOPTIONS - show the zarr3 export-settings dialog when interactive.
            %
            % Brings the generic "Save image/model as… → OME-Zarr v3" path in line with
            % the "Export to Zarr3" ribbon action: when called from a GUI save (a valid
            % ``ParentFigure``, not ``silent``) and the caller has not already supplied
            % pyramid/chunk/compression settings, it shows ``Zarr3Saver.optionsDialog``
            % and merges the result into ``options``. Returns ``cancelled = true`` if the
            % user cancels. Headless/scripted use (no ``ParentFigure``), batch/``silent``
            % calls, and pre-configured option structs all skip the dialog.
            %
            % ``sizeYXZ`` - [Y X Z] of the data being saved; forwarded (with
            % ``metadata.pixSize``) as ``optionsDialog``'s ``datasetInfo`` so the smart
            % chunk/shard/strategy defaults (WSI / isotropic / anisotropic 3-D) match
            % what the ribbon "Export to Zarr3" / "Export model to Zarr3" actions show
            % for the same dataset - omitting it silently falls back to the isotropic
            % preset regardless of the data's actual shape or voxel size.
            cancelled = false;
            if isfield(options,'silent') && options.silent; return; end
            if isempty(obj.ParentFigure); return; end   % headless/scripted → use defaults
            % settings already provided (e.g. by the Export-ribbon optionsDialog)?
            if isfield(options,'ChunkSize') || isfield(options,'Compressors') || isfield(options,'Levels')
                return;
            end
            isModel = (isfield(options,'layerType') && strcmp(options.layerType,'labels')) || ...
                (isstruct(metadata) && isfield(metadata,'materialNames') && ~isempty(metadata.materialNames));
            datasetInfo = [];
            if nargin >= 4 && numel(sizeYXZ) == 3 && isstruct(metadata) && isfield(metadata,'pixSize')
                datasetInfo = struct('Y', sizeYXZ(1), 'X', sizeYXZ(2), 'Z', sizeYXZ(3), ...
                    'pixSize', metadata.pixSize);
            end
            dlgOptions = obj.askExportOptions(isModel, datasetInfo);
            if isempty(dlgOptions); cancelled = true; return; end
            fn = fieldnames(dlgOptions);
            for k = 1:numel(fn); options.(fn{k}) = dlgOptions.(fn{k}); end
        end
    end

    methods (Static)
        function fnOut = exportDataset(mibModel, datasetId, filename, options)
            % EXPORTDATASET - write an open dataset's image to a zarr3 pyramid.
            %
            % Convenience wrapper used by the UI entry points (the dataset-type
            % dropdown "Convert to BigData" and the Export ribbon menu). Takes
            % the dataset's full image volume from memory and writes it with
            % ``writeFromMemory``, cancelable. Voxel size is taken
            % from the image's ``pixSize``.
            %
            % A cancel removes the partly written store and returns ``[]``.
            %
            % Input Arguments:
            %   - **mibModel** - the ``models.MibModel`` instance.
            %   - **datasetId** - *(optional)* dataset index; default = active id.
            %   - **filename** - [char] output ``.zarr3`` path.
            %   - **options** - *(optional)* struct forwarded to the writer (Levels,
            %     ChunkSize, Compressors, ...), plus ``.ParentFigure`` - figure for
            %     the progress dialog; without it no dialog is shown.
            %
            % Output Arguments:
            %   - **fnOut** - [char] the written group path; ``[]`` when cancelled.
            %
            % NOTE: gathers the whole volume into memory - fine for Standard
            % datasets; out-of-core streaming for huge sources is future work.
            if nargin < 4; options = struct(); end
            if nargin < 3 || isempty(filename); error('io:Zarr3Saver:noFilename', 'Output filename is required'); end
            if nargin < 2 || isempty(datasetId); datasetId = mibModel.getActiveId(); end

            ds = mibModel.I{datasetId};
            data = ds.getData4D('image', 3, NaN);   % full [y x z c t]; returns a cell
            if iscell(data); data = data{1}; end
            meta = struct('pixSize', ds.image.pixSize, 'boundingBox', ds.image.boundingBox);
            fnOut = io.savers.Zarr3Saver.writeFromMemory(data, meta, filename, options);
        end

        function fnOut = exportModel(mibModel, datasetId, filename, options)
            % EXPORTMODEL - write an open dataset's MODEL (labels) to a zarr3 pyramid.
            %
            % Gathers the material-index label volume and writes it as an
            % OME-Zarr v3 multiscales pyramid with **nearest-neighbour**
            % downsampling (labels are categorical), then stores material names
            % and colours in a ``mibMaterials`` attribute (same convention as
            % ``core.MibBigDataLabels``).
            %
            % Input/Output mirror ``exportDataset``, including the writer
            % (``writeFromMemory``, cancelable), and a cancel removing the partly written store and
            % returning ``[]``.
            % ``DownsampleMethod`` is ``'nearest'`` unless ``'mode'`` is asked for.
            % The material names and colours go to the writer in the metadata, so a
            % store interrupted by a crash already declares them; they are written
            % again afterwards so that a model without names still gets an (empty)
            % ``mibMaterials`` attribute, as before.
            if nargin < 4; options = struct(); end
            if nargin < 3 || isempty(filename); error('io:Zarr3Saver:noFilename', 'Output filename is required'); end
            if nargin < 2 || isempty(datasetId); datasetId = mibModel.getActiveId(); end

            ds = mibModel.I{datasetId};
            if ~ds.modelExist
                error('io:Zarr3Saver:noModel', 'There is no model to export.');
            end
            data = ds.getData4D('labels', 3, NaN);   % material indices, [y x z 1 t]; returns a cell
            if iscell(data); data = data{1}; end
            if ~isfield(options, 'DownsampleMethod') || ~ismember(options.DownsampleMethod, {'nearest', 'mode'})
                options.DownsampleMethod = 'nearest';   % default for categorical data
            end
            options.layerType = 'labels';
            meta = struct('pixSize', ds.image.pixSize, 'boundingBox', ds.image.boundingBox, ...
                'materialNames', {ds.labels.materialNames}, 'materialColors', ds.labels.materialColors);

            fnOut = io.savers.Zarr3Saver.writeFromMemory(data, meta, filename, options);
            if isempty(fnOut); return; end   % cancelled

            % persist material names/colours alongside the pyramid (best-effort)
            try
                grp = io.zarr.Group(char(fnOut));
                attrs = grp.getAttributes();      % preserve multiscales
                names = ds.labels.materialNames;
                if isempty(names); names = {}; end
                mm = struct('materialNames', {names});
                if ~isempty(ds.labels.materialColors); mm.materialColors = ds.labels.materialColors; end
                attrs.mibMaterials = mm;
                grp.setAttributes(attrs);
            catch
            end
        end

        function options = optionsDialog(parentFig, mibPath, isModel, datasetInfo, presetDefaults, offerIsotropicLevel)
            % OPTIONSDIALOG - collect zarr3 export settings; returns [] if cancelled.
            %
            % Shared by the image/model export menus, the "Convert to BigData"
            % dropdown, and BigData alignment. When ``isModel`` is true, the method
            % is restricted to
            % 'nearest' or 'mode' (labels are categorical). The downsampling
            % *strategy* (XY only vs. Anisotropy-preserving) is offered for both -
            % model reads use their own per-axis ``modelScaleFactors`` (see
            % ``MibBigDataLabels.getData63``), so a model pyramid can shrink Z the
            % same way an image pyramid does. Pick the same strategy as the paired
            % image export (default filename ``Labels_<image>.zarr3``) so the two
            % pyramids' level shapes line up.
            %
            % **datasetInfo** (optional struct, fields ``Y``, ``X``, ``Z``, ``pixSize``)
            % selects the defaults for chunk size, sharding and downsampling strategy:
            %   - 2-D (``Z <= 2``): chunk 512x512x1, shard factors 4x4x1, strategy 'XY only'
            %   - otherwise, and without ``datasetInfo``: chunk 128x128x16, shard factors
            %     16x16x4, strategy 'Anisotropy-preserving + isotropic level' (built as
            %     'Anisotropy-preserving' when the Z/XY voxel ratio is 1.5 or less, see
            %     ``computeLevelPlan``; shown as 'Anisotropy-preserving' when
            %     ``offerIsotropicLevel`` is false). Until 2026-12-09 large XY sizes
            %     (``max(Y,X) >= 8000``) were treated as 2-D and the defaults depended on
            %     the voxel ratio.
            % The compression level defaults to 3.
            %
            % **Downsampling strategy:**
            %   - ``XY only`` - halves X & Y at every level, Z stays constant.
            %   - ``Anisotropy-preserving`` - halves XY until voxels are near-isotropic,
            %     then also halves Z to keep the aspect ratio ~1 at coarser levels.
            %     Recommended for 3-D datasets where vxZ >> vxXY.
            %   - ``Anisotropy-preserving + isotropic level`` - as above, and the level
            %     where the XY voxel equals the Z voxel is always present (5x5x30 nm:
            %     5, 10, 20, 30, 60 nm), see ``computeLevelPlan``. Needs a Z/XY voxel
            %     ratio above 1.5 that is a whole number; otherwise the pyramid is built
            %     as ``Anisotropy-preserving`` and a warning is printed. Not offered
            %     when ``offerIsotropicLevel`` is false (stitching, whose writer cannot
            %     build it); a preset with that strategy then shows
            %     ``Anisotropy-preserving``.
            %
            % **Pyramid levels - auto rule (when "Pyramid levels" = 0):** level 0 is
            % full resolution; levels are added while the next halving keeps
            % ``min(Y, X) >= 256 px``, capped at 8 levels. A fixed count (1..12) overrides.
            %
            % **Sharding:** a shard is a single file holding a grid of chunks (zarr v3
            % sharding codec). Shard size 0 = no sharding; otherwise each axis is rounded
            % up to a whole multiple of the chunk size.
            %
            % **Compression level:** 0 keeps the codec default of the zarr engine
            % (zstd 3, gzip 5; ``ZarrArray.getDefaultCodecConfig``), so a dialog
            % accepted unchanged writes exactly what ``Compressors = 'zstd'`` always
            % wrote. zstd takes 1..22, gzip 1..9; a gzip level above 9 is written as 9
            % (the header says so). The level is ignored for ``'none'``.
            %
            % **presetDefaults** (optional struct) pre-fills the dialog fields with an
            % existing dataset's actual settings (used by BigData alignment to seed the
            % dialog from the open dataset instead of the dimension heuristics). Any of
            % ``Levels``, ``ChunkSize`` [y x z], ``ShardSize`` [y x z] (empty/absent = off),
            % ``Compressors``, ``DownsampleMethod``, ``DownsampleStrategy`` overrides the
            % corresponding heuristic default. ``Compressors`` takes the same forms the
            % dialog returns: a codec name, or a struct whose ``configuration.level``
            % pre-fills the compression level.
            %
            % **offerIsotropicLevel** (optional logical, default ``true``) - list the
            % strategy ``Anisotropy-preserving + isotropic level``.
            %
            % Output Arguments:
            %   - **options** - struct with fields ``Levels`` (omitted when auto),
            %     ``ChunkSize`` [y x z], ``ShardSize`` [y x z] (omitted when no sharding),
            %     ``Compressors``, ``DownsampleMethod``, ``DownsampleStrategy``;
            %     ``[]`` when cancelled. ``Compressors`` is the codec name
            %     (``'zstd'``, ``'gzip'``, ``'none'``) when the level is the codec
            %     default, otherwise ``struct('name', codec, 'configuration',
            %     struct('level', level))``; both forms go straight to
            %     ``ZarrArray.create``.
            if nargin < 5; presetDefaults = []; end
            if nargin < 4; datasetInfo = []; end
            if nargin < 3; isModel = false; end
            if nargin < 2; mibPath = ''; end

            % --- smart defaults from dataset info ---
            isWSI = ~isempty(datasetInfo) && isstruct(datasetInfo) && ...
                isfield(datasetInfo, 'Z') && datasetInfo.Z <= 2;

            if isWSI
                defaultChunk    = '512, 512, 1';
                defaultShard    = '4, 4, 1';
                defaultStrategy = 'XY only';
            else
                % the isotropic level strategy is safe for any voxel ratio: it is
                % built as 'Anisotropy-preserving' when Z/XY <= 1.5 (computeLevelPlan)
                defaultChunk    = '128, 128, 16';
                defaultShard    = '16, 16, 4';
                defaultStrategy = 'Anisotropy-preserving + isotropic level';
            end

            % Conditional header + method items depending on whether this is a model export
            % (the downsampling *strategy* explanation/prompt is shared by both - see
            % the function header comment on why models are not restricted to XY-only)
            if isModel
                methodLines = { ...
                    '"nearest" (fast): picks the nearest source pixel - preserves exact'; ...
                    'label integers, recommended for most models.'; ...
                    '"mode" (slow, precise): dominant label value per block (majority vote)'; ...
                    '- best semantic accuracy for fine structures or thin boundaries.'};
                methodItems = {'nearest (fast)', 'mode (precise, very slow)'};
            else
                methodLines = { ...
                    '"median": median value per block - noise-robust, preserves edges'; ...
                    'better than bilinear; does not produce new pixel values.'; ...
                    '"mode": dominant value per block (majority vote) - for categorical'; ...
                    'labels exported as images; slower than "nearest".'};
                methodItems = {'bicubic (sharp)', 'bilinear (fast, smooth)', 'nearest (fast)', ...
                               'median (very slow, noise-robust)', 'mode (precise, very slow)'};
            end
            if nargin < 6 || isempty(offerIsotropicLevel); offerIsotropicLevel = true; end
            isotropicLines = {};
            if offerIsotropicLevel
                isotropicLines = { ...
                    '"+ isotropic level": also adds the level where the XY voxel equals the'; ...
                    'Z voxel (5x5x30 nm: 5, 10, 20, 30, 60 nm).'};
            end
            headerLines = [{ ...
                    'Pyramid levels = 0 (auto): adds levels while min(Y,X)/2 >= 256 px'; ...
                    '(up to 8); a fixed count (1-12) overrides.'; ...
                    ''}; ...
                    methodLines; ...
                    { ''; ...
                    'Strategy "XY only": halves X & Y at every level, Z constant.'; ...
                    '"Anisotropy-preserving": halves XY until voxels near-isotropic,'; ...
                    'then also halves Z - keeps aspect ratio ~1 at coarser levels. Use the'; ...
                    'same strategy as the paired image export so the level shapes match.'}; ...
                    isotropicLines; ...
                    { ''; ...
                    'Shard X-factors [Y,X,Z]: how many chunks to bundle per axis into'; ...
                    'one shard file (e.g. 4,4,1 = 16 chunks/file in XY). 0 = off.'; ...
                    ''; ...
                    'Compression level: zstd 1-22, gzip 1-9 (higher is written as 9);'; ...
                    'higher = smaller files, slower writes. 0 = default (zstd 3, gzip 5).'}];
            header = strjoin(headerLines, newline);

            prompts = {'Pyramid levels (0 = auto):'; 'Chunk size [Y, X, Z]:'; ...
                       'Shard X-factors [Y, X, Z] (0 = off):'; 'Compression:'; ...
                       'Compression level (0 = default):'; ...
                       'Downsampling method:'; 'Downsampling strategy:'};
            strategyItems   = {'XY only', 'Anisotropy-preserving'};
            if offerIsotropicLevel
                strategyItems{end+1} = 'Anisotropy-preserving + isotropic level';
            end
            compressorItems = {'zstd', 'gzip', 'none'};

            % --- override the heuristic defaults with an existing dataset's settings ---
            levelDefault      = 0;   % 0 = auto
            compressorDefault = 1;
            compressionLevelDefault = 3;   % 0 = codec default
            methodDefault     = 1;
            if ~isempty(presetDefaults) && isstruct(presetDefaults)
                if isfield(presetDefaults, 'Levels') && ~isempty(presetDefaults.Levels)
                    levelDefault = presetDefaults.Levels;
                end
                if isfield(presetDefaults, 'ChunkSize') && numel(presetDefaults.ChunkSize) == 3
                    defaultChunk = sprintf('%d, %d, %d', round(presetDefaults.ChunkSize));
                end
                if isfield(presetDefaults, 'DownsampleStrategy') && ~isempty(presetDefaults.DownsampleStrategy)
                    defaultStrategy = presetDefaults.DownsampleStrategy;
                end
                if isfield(presetDefaults, 'DownsampleMethod') && ~isempty(presetDefaults.DownsampleMethod)
                    mi = find(startsWith(methodItems, presetDefaults.DownsampleMethod), 1);
                    if ~isempty(mi); methodDefault = mi; end
                end
                if isfield(presetDefaults, 'Compressors') && ~isempty(presetDefaults.Compressors)
                    presetCodec = presetDefaults.Compressors;
                    if isstruct(presetCodec)
                        if isfield(presetCodec, 'configuration') && isfield(presetCodec.configuration, 'level')
                            compressionLevelDefault = presetCodec.configuration.level;
                        end
                        presetCodec = presetCodec.name;
                    end
                    ci = find(strcmp(compressorItems, presetCodec), 1);
                    if ~isempty(ci); compressorDefault = ci; end
                end
                % shard is entered as per-axis chunk multipliers; convert from absolute
                if isfield(presetDefaults, 'ShardSize')
                    if numel(presetDefaults.ShardSize) == 3 && numel(presetDefaults.ChunkSize) == 3
                        mult = max(1, round(presetDefaults.ShardSize(:)' ./ max(1, presetDefaults.ChunkSize(:)')));
                        defaultShard = sprintf('%d, %d, %d', mult);
                    else
                        defaultShard = '0, 0, 0';   % explicitly no sharding
                    end
                end
            end

            if ~offerIsotropicLevel && strcmp(defaultStrategy, 'Anisotropy-preserving + isotropic level')
                defaultStrategy = 'Anisotropy-preserving';
            end
            defaultStrategyIdx = find(strcmp(strategyItems, defaultStrategy), 1);
            if isempty(defaultStrategyIdx); defaultStrategyIdx = 1; end
            defAns  = {struct('Spinner', true, 'Value', levelDefault, 'Limits', [0 12], 'Step', 1, 'Round', true); ...
                       defaultChunk; ...
                       defaultShard; ...
                       [compressorItems, {compressorDefault}]; ...
                       struct('Spinner', true, 'Value', compressionLevelDefault, 'Limits', [0 22], 'Step', 1, 'Round', true); ...
                       [methodItems, {methodDefault}]; ...
                       [strategyItems, {defaultStrategyIdx}]};

            dlgOpts = struct('LabelPosition', 'left', 'WindowWidth', 560, ...
                'HeaderLines', numel(headerLines));
            if ~isempty(mibPath); dlgOpts.mibPath = mibPath; end
            answer = utils.dlgs.inputUniversalDlg(parentFig, header, ...
                prompts, defAns, 'Export to Zarr3', dlgOpts);
            if isempty(answer); options = []; return; end

            options = struct();
            if answer{1} > 0; options.Levels = answer{1}; end       % 0 -> auto
            chunk = str2num(answer{2}); %#ok<ST2NM>
            if numel(chunk) == 3; options.ChunkSize = chunk; end
            shard = str2num(answer{3}); %#ok<ST2NM>
            if numel(shard) == 3 && all(shard > 0); options.ShardSize = shard; end   % 0 = no sharding
            options.Compressors = answer{4};
            compressionLevel = answer{5};
            if strcmp(options.Compressors, 'gzip'); compressionLevel = min(compressionLevel, 9); end
            if compressionLevel > 0 && ~strcmp(options.Compressors, 'none')
                options.Compressors = struct('name', options.Compressors, ...
                    'configuration', struct('level', compressionLevel));
            end
            % strip the parenthetical note from method items (e.g. 'nearest (fast)' → 'nearest')
            options.DownsampleMethod = strtok(answer{6}, ' ');
            options.DownsampleStrategy = answer{7};
        end

        function saverOptions = optionsFromPyramid(pyramid, firstLevel)
            % OPTIONSFROMPYRAMID - Saver options that rebuild a store the way an existing pyramid was built.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       saverOptions = io.savers.Zarr3Saver.optionsFromPyramid(pyramid)
            %       saverOptions = io.savers.Zarr3Saver.optionsFromPyramid(pyramid, firstLevel)
            %
            % With ``firstLevel`` (1-based, default 1) only the levels from it down are
            % described, for a store derived from a coarser level (a tool run with a pyramid
            % level selected): that level becomes level 1 of the result.
            %
            % A store derived from a BigData dataset (aligned, cropped) keeps the
            % chunking, level count, downsampling strategy and sharding of its
            % source, so level ``sN`` of the result has the scale of level ``sN``
            % of the source. Used by ``Alignment.applyAlignmentBigData`` and
            % ``MibDataset.cropToBigData``; ``reviewOptionsDialog`` lets the user
            % change the result before writing.
            %
            % - **Chunk** - level 0 chunk of the source, ``[256 256 16]`` when the
            %   pyramid records none.
            % - **Levels** - the source level count, explicit, so the automatic
            %   ``MinLevelSize`` stop does not shorten a small crop.
            % - **Strategy** - ``'Anisotropy-preserving'`` when any source level
            %   halves Z, otherwise ``'XY only'``. ``'Anisotropy-preserving + isotropic level'``
            %   when a level before the first one that halves Z has an XY factor
            %   that is not a power of 2 (the isotropic level), so a store derived
            %   from one (crop, alignment) keeps it. The level count is explicit,
            %   which is enough for the planner to reproduce the levels, the extra
            %   ones appended after the isotropic level included.
            % - **LevelFactors** - the source level scale factors divided by those of
            %   its first level (a pyramid cut from a coarser level starts at ``[1 1 1]``),
            %   when the source has two or more levels with equal Y and X factors.
            %   ``computeLevelPlan`` then gives exactly these levels. ``reviewOptionsDialog``
            %   drops them when the user changes the strategy or the level count.
            % - **Shard** - only when the source shard spans more than one chunk,
            %   and as chunks per shard (``ShardSize`` is a multiplier everywhere in
            %   this saver; the source records it in voxels).
            % - **Method** - ``'bicubic'``, the saver default; the source does not record it.
            %
            % Input Arguments:
            %   - **pyramid** - ``MibVirtualImage.pyramid`` struct of the source;
            %     reads ``axisOrder``, ``chunkSizes``, ``shardSizes``,
            %     ``levelImageSizes``, ``levelScaleFactors`` when present
            %
            % Output Arguments:
            %   - **saverOptions** - struct with ``silent`` (true), ``ChunkSize``
            %     ``[y x z]``, ``Levels``, ``DownsampleStrategy``,
            %     ``DownsampleMethod`` and, when the source is sharded,
            %     ``ShardSize`` ``[y x z]`` in chunks

            if nargin > 1 && firstLevel > 1
                for perLevelField = {'levelImageSizes', 'levelScaleFactors'}
                    if isfield(pyramid, perLevelField{1}) && ~isempty(pyramid.(perLevelField{1}))
                        pyramid.(perLevelField{1}) = pyramid.(perLevelField{1})(firstLevel:end, :);
                    end
                end
                for perLevelField = {'chunkSizes', 'shardSizes'}
                    if isfield(pyramid, perLevelField{1}) && iscell(pyramid.(perLevelField{1})) ...
                            && numel(pyramid.(perLevelField{1})) >= firstLevel
                        pyramid.(perLevelField{1}) = pyramid.(perLevelField{1})(firstLevel:end);
                    end
                end
            end

            axisOrder = 'yxz';
            if isfield(pyramid, 'axisOrder') && ~isempty(pyramid.axisOrder)
                axisOrder = char(pyramid.axisOrder);
            end

            chunkYXZ = [256 256 16];
            if isfield(pyramid, 'chunkSizes') && ~isempty(pyramid.chunkSizes) && ~isempty(pyramid.chunkSizes{1})
                chunkYXZ = io.savers.Zarr3Saver.mapAxisVector(double(pyramid.chunkSizes{1}), axisOrder, chunkYXZ);
            end

            sourceLevels = 1;
            if isfield(pyramid, 'levelImageSizes') && ~isempty(pyramid.levelImageSizes)
                sourceLevels = size(pyramid.levelImageSizes, 1);
            end

            downsampleStrategy = 'XY only';
            if isfield(pyramid, 'levelScaleFactors') && size(pyramid.levelScaleFactors, 1) >= 2 ...
                    && any(diff(pyramid.levelScaleFactors(:, 3)) > 0)
                downsampleStrategy = 'Anisotropy-preserving';
                % an isotropic level: a level that keeps Z (factor 1) at an XY factor that is
                % not a power of 2, followed by a level that halves Z
                xyFactors = pyramid.levelScaleFactors(:, 1);
                zFactors = pyramid.levelScaleFactors(:, 3);
                isOffGrid = abs(log2(xyFactors) - round(log2(xyFactors))) > 1e-6;
                firstHalvedZ = find(zFactors > 1, 1);
                if any(isOffGrid(1:firstHalvedZ - 1) & zFactors(1:firstHalvedZ - 1) == 1)
                    downsampleStrategy = 'Anisotropy-preserving + isotropic level';
                end
            end

            saverOptions = struct();
            saverOptions.silent             = true;   % skip the dialog inside save/saveStream
            saverOptions.ChunkSize          = chunkYXZ;
            saverOptions.DownsampleStrategy = downsampleStrategy;
            saverOptions.DownsampleMethod   = 'bicubic';
            saverOptions.Levels             = sourceLevels;
            % the levels themselves, so the result has exactly the scales of the source whatever the
            % voxel ratio (the strategy alone misses some, e.g. Z / XY of 1.5 or less at a cut level)
            if isfield(pyramid, 'levelScaleFactors') && size(pyramid.levelScaleFactors, 1) >= 2 ...
                    && size(pyramid.levelScaleFactors, 1) == sourceLevels ...
                    && all(abs(pyramid.levelScaleFactors(:, 1) - pyramid.levelScaleFactors(:, 2)) ...
                    <= 1e-6 * pyramid.levelScaleFactors(:, 1))
                saverOptions.LevelFactors = double(pyramid.levelScaleFactors) ./ double(pyramid.levelScaleFactors(1, :));
            end

            if isfield(pyramid, 'shardSizes') && ~isempty(pyramid.shardSizes) && ~isempty(pyramid.shardSizes{1})
                shardYXZ = io.savers.Zarr3Saver.mapAxisVector(double(pyramid.shardSizes{1}), axisOrder, chunkYXZ);
                if any(shardYXZ > chunkYXZ)
                    saverOptions.ShardSize = max(1, round(shardYXZ ./ chunkYXZ));
                end
            end
        end

        function saverOptions = reviewOptionsDialog(saverOptions, parentFig, mibPath, datasetInfo)
            % REVIEWOPTIONSDIALOG - Show the Zarr settings dialog pre-filled with ``saverOptions`` and merge the answer.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       saverOptions = io.savers.Zarr3Saver.reviewOptionsDialog(saverOptions, parentFig, mibPath, datasetInfo)
            %
            % Opens ``optionsDialog`` with ``saverOptions`` as its preset (typically
            % from ``optionsFromPyramid``) and returns the options to write with.
            % The dialog omits ``Levels`` for auto and ``ShardSize`` for no
            % sharding, so those two are dropped from the base before the merge;
            % ``MinLevelSize`` 256 and ``MaxLevels`` 8 are set for the auto case.
            % Fields the dialog does not set (``silent``) are kept.
            %
            % Input Arguments:
            %   - **saverOptions** - struct with ``ChunkSize``, ``Levels``,
            %     ``DownsampleStrategy``, ``DownsampleMethod`` and optional
            %     ``ShardSize`` (chunks per shard) and ``Compressors``
            %   - **parentFig** - figure the dialog is placed over
            %   - **mibPath** - MIB installation path, for the dialog icons
            %   - **datasetInfo** - struct with ``Y``, ``X``, ``Z``, ``pixSize`` of
            %     the store to write, see ``optionsDialog``
            %
            % Output Arguments:
            %   - **saverOptions** - merged options, ``[]`` when the dialog was cancelled

            preset = struct('ChunkSize', saverOptions.ChunkSize, ...
                'DownsampleStrategy', saverOptions.DownsampleStrategy, ...
                'DownsampleMethod', saverOptions.DownsampleMethod);
            if isfield(saverOptions, 'Levels'); preset.Levels = saverOptions.Levels; end
            if isfield(saverOptions, 'Compressors'); preset.Compressors = saverOptions.Compressors; end
            preset.ShardSize = [];   % optionsDialog takes the shard in voxels, empty = off
            if isfield(saverOptions, 'ShardSize') && ~isempty(saverOptions.ShardSize)
                preset.ShardSize = saverOptions.ShardSize(:)' .* saverOptions.ChunkSize(:)';
            end

            dialogOptions = io.savers.Zarr3Saver.optionsDialog(parentFig, mibPath, false, datasetInfo, preset);
            if isempty(dialogOptions); saverOptions = []; return; end

            saverOptions = rmfield(saverOptions, intersect(fieldnames(saverOptions), {'Levels', 'ShardSize'}));
            saverOptions.MinLevelSize = 256;   % used only when the dialog left Levels on auto
            saverOptions.MaxLevels    = 8;
            dialogFields = fieldnames(dialogOptions);
            for fieldId = 1:numel(dialogFields)
                saverOptions.(dialogFields{fieldId}) = dialogOptions.(dialogFields{fieldId});
            end
            % the levels of the source stay only while the user kept the strategy and the level count
            if isfield(saverOptions, 'LevelFactors') && (~isfield(saverOptions, 'Levels') ...
                    || ~isfield(preset, 'Levels') || saverOptions.Levels ~= preset.Levels ...
                    || ~strcmp(saverOptions.DownsampleStrategy, preset.DownsampleStrategy))
                saverOptions = rmfield(saverOptions, 'LevelFactors');
            end
        end

        function pyramid = pyramidFromPlan(plan, chunkYXZ, axisOrder)
            % PYRAMIDFROMPLAN - Pyramid struct for ``MibBigDataLabels.createStore`` that mirrors an image level plan.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       pyramid = io.savers.Zarr3Saver.pyramidFromPlan(plan, chunkYXZ, axisOrder)
            %
            % A model store written next to an image store must have the image's
            % level sizes and scale factors, or the overlay and the level matching
            % (``ChunkingImport``, ``ChunkingExport``) disagree between the two.
            % Building both from one ``computeLevelPlan`` result guarantees it.
            %
            % Input Arguments:
            %   - **plan** - struct array from ``computeLevelPlan``
            %   - **chunkYXZ** - ``[y x z]`` chunk of the image; ``createStore``
            %     clamps it to each level's size
            %   - **axisOrder** - axis order of the store, e.g. ``'yxz'``
            %
            % Output Arguments:
            %   - **pyramid** - struct with ``levelImageSizes`` ``[nLevels x 3]``,
            %     ``levelScaleFactors`` ``[nLevels x 3]`` (``[y x z]``), ``axisOrder``
            %     and ``chunkSizes`` (one chunk per level, in ``axisOrder``)

            nLevels = numel(plan);
            levelSizes   = zeros(nLevels, 3);
            scaleFactors = zeros(nLevels, 3);
            for levelId = 1:nLevels
                levelSizes(levelId, :)   = [plan(levelId).Yl, plan(levelId).Xl, plan(levelId).Zl];
                scaleFactors(levelId, :) = [plan(levelId).cumXYFactor, plan(levelId).cumXYFactor, plan(levelId).cumZFactor];
            end

            chunkAxis = zeros(1, numel(axisOrder));
            yIndex = strfind(axisOrder, 'y');  xIndex = strfind(axisOrder, 'x');  zIndex = strfind(axisOrder, 'z');
            if ~isempty(yIndex); chunkAxis(yIndex) = chunkYXZ(1); end
            if ~isempty(xIndex); chunkAxis(xIndex) = chunkYXZ(2); end
            if ~isempty(zIndex); chunkAxis(zIndex) = chunkYXZ(3); end

            pyramid = struct();
            pyramid.levelImageSizes   = levelSizes;
            pyramid.levelScaleFactors = scaleFactors;
            pyramid.axisOrder         = axisOrder;
            pyramid.chunkSizes        = repmat({chunkAxis}, nLevels, 1);
        end

        function zarrFormat = resolveZarrFormat(filename, options)
            % RESOLVEZARRFORMAT - which zarr format to write, and is it consistent?
            %
            % The output extension chooses the format - ``.zarr2`` writes zarr
            % v2, anything else v3 - matching the rule
            % ``core.MibBigDataLabels.zarrFormatFromPath`` applies to model
            % stores. ``options.ZarrFormat`` overrides it when a caller needs to
            % be explicit.
            %
            % Sharding is rejected here rather than deep inside ``ZarrArray``,
            % so the message can name the extension that selected v2. Zarr v2
            % has no sharding codec at all; silently dropping the setting would
            % write a store with a different chunk layout than was asked for.
            %
            % Input Arguments:
            %   - **filename** - [char] output group path.
            %   - **options** - [struct] saver options; ``.ZarrFormat`` and
            %     ``.ShardSize`` are consulted.
            %
            % Output Arguments:
            %   - **zarrFormat** - [numeric] 2 or 3.

            if isstruct(options) && isfield(options, 'ZarrFormat') && ~isempty(options.ZarrFormat)
                zarrFormat = double(options.ZarrFormat);
                if ~ismember(zarrFormat, [2, 3])
                    error('io:Zarr3Saver:zarrFormat', ...
                        'options.ZarrFormat must be 2 or 3, got %g.', zarrFormat);
                end
            else
                zarrFormat = core.MibBigDataLabels.zarrFormatFromPath(filename);
            end

            if zarrFormat == 2 && isstruct(options) && isfield(options, 'ShardSize') ...
                    && ~isempty(options.ShardSize) && any(options.ShardSize > 0)
                error('io:Zarr3Saver:shardingUnsupportedV2', ...
                    ['Sharding was requested, but the output is Zarr v2, which has no sharding\n' ...
                     'codec:\n  %s\n\n' ...
                     'Either write Zarr v3 instead, or turn sharding off in the export settings.'], ...
                    filename);
            end
        end

        function shard = computeShard(chunk, shardMultiplier, arrayShape)
            % COMPUTESHARD - compute per-axis shard shape from chunk multipliers.
            %
            % ``shardMultiplier`` is a [y x z] integer vector where each value says how
            % many chunks to bundle per axis (e.g. [4 4 1] → 4 chunks in Y, 4 in X,
            % 1 in Z per shard file). Colour/time axes keep the chunk extent.
            % ``shard`` has the same length as ``chunk``.
            %
            % With ``arrayShape`` each axis is clamped to the array rounded up to
            % whole chunks: a shard larger than the array holds nothing more, but
            % zarrMex allocates it whole, and a multiplier given in voxels by
            % mistake ([512 512 16] chunks of 128 x 128 x 16 = 1 TiB) aborted
            % MATLAB with a failed allocation instead of raising an error.
            shard = chunk;
            n = min(3, numel(shardMultiplier));
            for i = 1:n
                if shardMultiplier(i) > 0
                    shard(i) = chunk(i) * max(1, round(shardMultiplier(i)));
                    if nargin > 2 && numel(arrayShape) >= i
                        shard(i) = min(shard(i), chunk(i) * ceil(arrayShape(i) / chunk(i)));
                    end
                end
            end
        end

        function strategy = resolveDownsampleStrategy(requested, pixSize)
            % RESOLVEDOWNSAMPLESTRATEGY - the strategy for a requested one that may be ``'Auto'``.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      strategy = io.savers.Zarr3Saver.resolveDownsampleStrategy(requested, pixSize)
            %
            % ``'Auto'`` (the default of the Image converter and of the DeepMIB output
            % settings, for images without a pyramid to follow) becomes
            % ``'Anisotropy-preserving'`` when the Z voxel is at least 1.5 times the XY voxel
            % and ``'XY only'`` otherwise, or when the voxel size is not known. Any other
            % ``requested`` is returned as it is.
            %
            % Input Arguments:
            %   - **requested** - [char] ``'Auto'``, ``'XY only'``, ``'Anisotropy-preserving'``
            %     or ``'Anisotropy-preserving + isotropic level'``
            %   - **pixSize** - [struct] with ``.x .y .z``, or ``[]`` when not known
            strategy = requested;
            if ~strcmp(requested, 'Auto'); return; end
            strategy = 'XY only';
            if isstruct(pixSize) && all(isfield(pixSize, {'x', 'y', 'z'})) && ...
                    pixSize.z >= 1.5 * max(pixSize.x, pixSize.y)
                strategy = 'Anisotropy-preserving';
            end
        end

        function [sourceLevels, relXY, relZ] = levelSourcesFromFactors(cumXYFactors, cumZFactors)
            % LEVELSOURCESFROMFACTORS - which level each pyramid level is built from, and by what step.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [sourceLevels, relXY, relZ] = io.savers.Zarr3Saver.levelSourcesFromFactors(cumXYFactors, cumZFactors)
            %
            % The rule of ``computeLevelPlan``, stated on the stored scale factors so a
            % writer that rebuilds levels of an existing store (``BigDataOptions``
            % overwrite) finds the same source as the one that created it: the source
            % of a level is the **coarsest finer level whose XY factor divides the
            % level's XY factor** and whose Z factor divides its Z factor. That is
            % the level above for every level of a power-of-2 pyramid, and for the
            % level after an isotropic one; the isotropic level itself has the
            % coarsest finer level that divides ``F`` (5x5x30 nm: the 10 nm level,
            % ``relXY = 3``). A level that no finer level divides takes **level 1**
            % (full resolution) and the actual, non-integer, ratio: the isotropic level
            % of a non-integer ``F`` (5x5x13 nm: ``F = 2.6``, ``relXY = 2.6``), or a
            % store this saver did not write. A caller that only handles whole steps
            % (``BigDataOptions``) must check ``relXY``.
            %
            % Input Arguments:
            %   - **cumXYFactors** - ``[1 x nLevels]`` XY factor of each level vs level 0
            %   - **cumZFactors** - ``[1 x nLevels]`` Z factor of each level vs level 0
            %
            % Output Arguments:
            %   - **sourceLevels** - ``[1 x nLevels]`` 1-based source level, ``0`` for level 1
            %   - **relXY**, **relZ** - ``[1 x nLevels]`` XY and Z steps from the source, ``1`` for level 1
            cumXYFactors = cumXYFactors(:)';
            cumZFactors = cumZFactors(:)';
            nLevels = numel(cumXYFactors);
            sourceLevels = zeros(1, nLevels);
            relXY = ones(1, nLevels);
            relZ = ones(1, nLevels);
            isInteger = @(ratio) abs(ratio - round(ratio)) < 1e-9;
            for levelId = 2:nLevels
                xyRatio = cumXYFactors(levelId) ./ cumXYFactors(1:levelId - 1);
                zRatio = cumZFactors(levelId) ./ cumZFactors(1:levelId - 1);
                candidate = find(isInteger(xyRatio) & isInteger(zRatio) & xyRatio >= 1 & zRatio >= 1, 1, 'last');
                if isempty(candidate); candidate = 1; end
                sourceLevels(levelId) = candidate;
                relXY(levelId) = xyRatio(candidate);
                relZ(levelId) = zRatio(candidate);
            end
        end

        function plan = computeLevelPlan(Y, X, Z, pixSize, options)
            % COMPUTELEVELPLAN - build per-level size/scale table for the pyramid.
            %
            % Returns a struct array ``plan`` with one entry per pyramid level.
            % Each entry has fields:
            %   - ``Yl``, ``Xl``, ``Zl``       - pixel dimensions at this level
            %   - ``cumXYFactor``, ``cumZFactor`` - cumulative scale vs level 0
            %   - ``physScaleY``, ``physScaleX``, ``physScaleZ`` - physical voxel size
            %   - ``sourceLevel`` - 1-based index of the level this one is built from
            %     (``0`` for level 0). ``L-1`` for every level but the isotropic one
            %   - ``relXY`` - XY downsampling step from ``sourceLevel`` (``1`` for
            %     level 0, ``2`` for a cascaded level, ``F / factor(sourceLevel)`` for the isotropic level)
            %
            % Options fields consumed:
            %   - ``DownsampleStrategy`` - 'XY only' (default) | 'Anisotropy-preserving' |
            %     'Anisotropy-preserving + isotropic level'
            %   - ``Levels``             - explicit level count (overrides auto when > 0)
            %   - ``MinLevelSize``       - auto stop when min(Y,X) would drop below this (default 256)
            %   - ``MaxLevels``          - hard cap on level count (default 8)
            %   - ``LevelFactors``       - optional ``[N x 3]`` cumulative scale factors
            %     ``[y x z]`` of the levels, the first row ``[1 1 1]`` and equal Y and X
            %     factors. The plan then has exactly these levels and ignores the strategy,
            %     ``MinLevelSize`` and ``MaxLevels``; a smaller ``Levels`` keeps only the finest
            %     ones, a larger one adds none: for a store that has to line up
            %     with the levels of an existing pyramid (the scores of DeepMIB of a zarr image),
            %     which a plan rebuilt from the strategy reproduces only for some voxel ratios
            %
            % **Isotropic level.** ``'Anisotropy-preserving + isotropic level'`` adds the
            % level whose voxels are equal in all three axes. With ``F = vxZ / vxXY``
            % (not a power of 2, and > 1.5; a whole number, or a ratio of small whole numbers
            % such as 13/5 = 2.6) the levels are listed below. ``F`` is taken as the fraction
            % ``p/d`` with ``d <= 20`` of the smallest ``d`` within 0.5 % of ``vxZ / vxXY``:
            % voxel sizes derived from a rounded bounding box are never exact (0.04 /
            % 0.0149977 = 2.66707 is 8/3, and before 2026-12-08 a 1e-6 tolerance refused
            % it). When no fraction is that close, the nearest one is used (at most ~2 %
            % off for ``F > 1.5``) with the warning ``Zarr3Saver:isotropicLevelApproximate``;
            % the isotropic level is then that far from equal voxels. The levels are:
            %
            % - level 0 and the usual 2x levels while ``2^j < F`` (Z unchanged);
            % - the isotropic level at XY factor ``F``, Z unchanged, built from the coarsest
            %   finer level whose factor divides ``F`` (the step from the level just below it
            %   is not an integer): 5x5x30 builds the 30 nm level from the 10 nm level
            %   (``relXY = 3``), 5x5x35 from level 0 (``relXY = 7``);
            % - then every level halves XY and Z, ``F * 2^k``, so all coarser levels stay
            %   isotropic.
            %
            % 5x5x30 nm gives XY 5, 10, 20, 30, 60, 120 nm; 5x5x35 gives 5, 10, 20, 35, 70, 140;
            % 5x5x13 gives 5, 10, 13, 26, 52 (``F = 2.6``, built from level 0 in one 2.6 step).
            % The isotropic level is mandatory: it is built even when ``Levels`` or
            % ``MaxLevels`` would stop earlier. For a whole ``F``, 2x levels are appended after
            % it until the coarsest XY factor is a multiple of every other (7 needs 28 for the 4:
            % levels 1, 2, 4, 7, 14, 28), so the BigData level-map tile stays one coarsest pixel;
            % this may exceed ``Levels`` and ``MaxLevels`` and ignores ``MinLevelSize`` down to
            % 16 px. A non-whole ``F`` needs no extension: the level map then uses a larger
            % whole tile (``core.MibBigDataLabels.tileSizeForFactors``, 52 voxels for 2.6).
            %
            % The plan silently equals ``'Anisotropy-preserving'`` when ``F`` is a power of 2.
            % It falls back to ``'Anisotropy-preserving'`` when ``F <= 1.5`` (no anisotropy;
            % no warning) and, **with a warning**, when the isotropic level or the
            % levels needed after it would be too small (``Zarr3Saver:isotropicLevelTooSmall``).
            %
            % Level sizes are ``ceil(source / step)``, what ``imresize`` produces and what the
            % tile grid of a model store needs. ``imresize`` for the isotropic level is given the
            % scale ``1 / relXY``, and the level size when that disagrees (``resizeXY``).
            if ~isfield(options, 'DownsampleStrategy'); options.DownsampleStrategy = 'XY only'; end
            if ~isfield(options, 'MinLevelSize');       options.MinLevelSize = 256; end
            if ~isfield(options, 'MaxLevels');          options.MaxLevels = 8; end

            if isfield(options, 'LevelFactors') && ~isempty(options.LevelFactors)
                % the levels are given (a store that has to line up with an existing
                % pyramid): taken as they are, whatever the strategy or voxel ratio
                givenFactors = double(options.LevelFactors);    % [N x 3] [y x z], level 1 = [1 1 1]
                if size(givenFactors, 2) ~= 3 || any(abs(givenFactors(1, :) - 1) > 1e-6) || ...
                        any(abs(givenFactors(:, 1) - givenFactors(:, 2)) > 1e-6 * givenFactors(:, 1))
                    error('Zarr3Saver:levelFactors', ...
                        'LevelFactors must be [N x 3] [y x z], start at [1 1 1] and have equal Y and X factors');
                end
                if isfield(options, 'Levels') && ~isempty(options.Levels) && options.Levels > 0
                    givenFactors = givenFactors(1:min(options.Levels, end), :);   % fewer levels: the finest ones
                end
                nGiven = size(givenFactors, 1);
                [sourceLevels, relSteps] = io.savers.Zarr3Saver.levelSourcesFromFactors(givenFactors(:, 1)', givenFactors(:, 3)');
                plan = struct('Yl', {}, 'Xl', {}, 'Zl', {}, 'cumXYFactor', {}, 'cumZFactor', {}, ...
                    'physScaleY', {}, 'physScaleX', {}, 'physScaleZ', {}, 'sourceLevel', {}, 'relXY', {});
                for levelId = 1:nGiven
                    plan(levelId) = struct('Yl', ceil(Y / givenFactors(levelId, 1) - 1e-9), ...
                        'Xl', ceil(X / givenFactors(levelId, 1) - 1e-9), ...
                        'Zl', ceil(Z / givenFactors(levelId, 3) - 1e-9), ...
                        'cumXYFactor', givenFactors(levelId, 1), 'cumZFactor', givenFactors(levelId, 3), ...
                        'physScaleY', pixSize.y * givenFactors(levelId, 1), 'physScaleX', pixSize.x * givenFactors(levelId, 1), ...
                        'physScaleZ', pixSize.z * givenFactors(levelId, 3), ...
                        'sourceLevel', sourceLevels(levelId), 'relXY', relSteps(levelId));
                end
                return
            end

            vxXY = max(pixSize.x, pixSize.y);
            if vxXY <= 0; vxXY = 1; end
            vxZ  = pixSize.z;
            if vxZ  <= 0; vxZ  = 1; end

            useExplicit = isfield(options, 'Levels') && ~isempty(options.Levels) && options.Levels > 0;

            if strcmp(options.DownsampleStrategy, 'Anisotropy-preserving + isotropic level')
                ratio = vxZ / vxXY;
                % F as a ratio of small whole numbers (5x5x13 nm: 13/5): the level map
                % needs a whole tile of voxels that holds a whole number of pixels of
                % every level, which exists for those and not for an arbitrary decimal.
                % The simplest fraction within 0.5 % (voxel sizes come from rounded
                % bounding boxes: 0.04 / 0.0149977 = 2.66707 is 8/3), else the nearest
                % one, with a warning
                numerators = round(ratio * (1:20));
                fractionErrors = abs(numerators ./ (1:20) - ratio) / ratio;
                denominator = find(fractionErrors <= 0.005, 1);
                if isempty(denominator); [~, denominator] = min(fractionErrors); end
                isoFactor = numerators(denominator) / denominator;
                integerFactor = abs(isoFactor - round(isoFactor)) < 1e-9;
                if ratio > 1.5 && fractionErrors(denominator) > 0.005
                    warning('Zarr3Saver:isotropicLevelApproximate', ...
                        ['Z voxel / XY voxel = %.4g is not close to a ratio of small whole numbers; the isotropic' ...
                         ' level uses %d/%d = %.4g, %.2g %% off.'], ratio, numerators(denominator), denominator, ...
                        isoFactor, 100 * fractionErrors(denominator));
                end
                if ratio > 1.5 && 2^round(log2(isoFactor)) ~= isoFactor
                    % level factors: 1, the 2x levels below F, F, then F*2^k
                    belowCount = ceil(log2(isoFactor)) - 1;
                    isoIndex = belowCount + 2;
                    extraCount = belowCount + 1;
                    if useExplicit; extraCount = max(extraCount, options.Levels - isoIndex); end
                    factors = [1, 2.^(1:belowCount), isoFactor * 2.^(0:extraCount)];
                    nKeep = isoIndex;
                    if useExplicit
                        nKeep = max(isoIndex, options.Levels);
                    else
                        while nKeep < numel(factors) && nKeep < options.MaxLevels && ...
                                min(floor(Y / factors(nKeep + 1)), floor(X / factors(nKeep + 1))) >= options.MinLevelSize
                            nKeep = nKeep + 1;
                        end
                    end
                    nKeep = min(nKeep, numel(factors));
                    % integer F: the coarsest factor is kept a multiple of every other one,
                    % so the level-map tile stays one coarsest pixel (a non-integer F gets a
                    % larger whole tile instead, core.MibBigDataLabels.tileSizeForFactors)
                    if integerFactor
                        while nKeep < numel(factors) && any(mod(factors(nKeep), factors(1:nKeep-1)) ~= 0)
                            nKeep = nKeep + 1;
                        end
                    end
                    factors = factors(1:nKeep);
                    isoTooSmall = ~useExplicit && min(floor(Y / isoFactor), floor(X / isoFactor)) < options.MinLevelSize;
                    tooSmall = min(floor(Y / factors(end)), floor(X / factors(end))) < 16;
                    if (integerFactor && any(mod(factors(end), factors(1:end-1)) ~= 0)) || isoTooSmall || tooSmall
                        warning('Zarr3Saver:isotropicLevelTooSmall', ...
                            ['The isotropic level (XY factor %.4g) or the levels needed after it are too small' ...
                             ' for %d x %d pixels, so none is added; the pyramid is built with "Anisotropy-preserving".'], ...
                            isoFactor, Y, X);
                    else
                        cumZFactors = [ones(1, isoIndex), 2.^(1:nKeep - isoIndex)];
                        plan = struct('Yl', {}, 'Xl', {}, 'Zl', {}, 'cumXYFactor', {}, 'cumZFactor', {}, ...
                            'physScaleY', {}, 'physScaleX', {}, 'physScaleZ', {}, 'sourceLevel', {}, 'relXY', {});
                        [sourceLevels, relSteps] = io.savers.Zarr3Saver.levelSourcesFromFactors(factors, cumZFactors);
                        for levelId = 1:nKeep
                            sourceLevel = sourceLevels(levelId);
                            relXY = relSteps(levelId);
                            plan(levelId) = struct('Yl', ceil(Y / factors(levelId)), 'Xl', ceil(X / factors(levelId)), ...
                                'Zl', ceil(Z / cumZFactors(levelId)), ...
                                'cumXYFactor', factors(levelId), 'cumZFactor', cumZFactors(levelId), ...
                                'physScaleY', pixSize.y * factors(levelId), 'physScaleX', pixSize.x * factors(levelId), ...
                                'physScaleZ', pixSize.z * cumZFactors(levelId), ...
                                'sourceLevel', sourceLevel, 'relXY', relXY);
                        end
                        return
                    end
                end
                options.DownsampleStrategy = 'Anisotropy-preserving';
            end

            curY  = Y;    curX  = X;    curZ  = Z;
            curVxXY = vxXY;  curVxZ = vxZ;
            cumXYFactor = 1;  cumZFactor = 1;

            plan = struct('Yl', Y, 'Xl', X, 'Zl', Z, ...
                'cumXYFactor', 1, 'cumZFactor', 1, ...
                'physScaleY', pixSize.y, 'physScaleX', pixSize.x, 'physScaleZ', pixSize.z, ...
                'sourceLevel', 0, 'relXY', 1);

            while true
                % stop conditions
                if useExplicit
                    if numel(plan) >= options.Levels; break; end
                else
                    if min(floor(curY/2), floor(curX/2)) < options.MinLevelSize; break; end
                    if numel(plan) >= options.MaxLevels; break; end
                end

                nextVxXY = curVxXY * 2;
                doZ = strcmp(options.DownsampleStrategy, 'Anisotropy-preserving') && ...
                    curZ > 1 && nextVxXY > curVxZ;

                cumXYFactor = cumXYFactor * 2;
                curY = max(1, round(curY / 2));
                curX = max(1, round(curX / 2));
                curVxXY = nextVxXY;

                if doZ
                    cumZFactor = cumZFactor * 2;
                    % ceil, not floor: saveStream buffers cumZFactor source slices per
                    % output slice and always flushes a trailing partial group, so the
                    % level's Zl must match that count exactly (floor would allocate one
                    % slice short of what the streamed flush writes, an out-of-bounds
                    % write when Z is not a multiple of cumZFactor).
                    curZ = max(1, ceil(Z / cumZFactor));
                    curVxZ = curVxZ * 2;
                end

                plan(end+1) = struct('Yl', curY, 'Xl', curX, 'Zl', curZ, ...  %#ok<AGROW>
                    'cumXYFactor', cumXYFactor, 'cumZFactor', cumZFactor, ...
                    'physScaleY', pixSize.y * cumXYFactor, ...
                    'physScaleX', pixSize.x * cumXYFactor, ...
                    'physScaleZ', pixSize.z * cumZFactor, ...
                    'sourceLevel', numel(plan), 'relXY', 2);
            end
        end

        function patchMetadata(zarrPath, pixSize, boundingBox)
            % PATCHMETADATA - Update bounding box and pixel sizes in a zarr v2/v3 group on disk.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      io.savers.Zarr3Saver.patchMetadata(zarrPath, pixSize, boundingBox)
            %
            % Writes to the group attributes (``zarr.json`` for v3, ``.zattrs`` for v2):
            %   - ``mibBoundingBox`` [xmin xmax ymin ymax zmin zmax] (MIB-specific round-trip)
            %   - ``translation`` coordinateTransformation per pyramid level (OME-NGFF 0.5)
            %   - Updated ``scale`` per pyramid level from new ``pixSize``
            %
            % Input Arguments:
            %   - **zarrPath** - [char] local path to the zarr v2/v3 group folder; a
            %     remote URL or a folder that is not a zarr group is skipped silently
            %   - **pixSize** - [struct] with fields ``.x``, ``.y``, ``.z``
            %   - **boundingBox** - [1x6 double] ``[xmin xmax ymin ymax zmin zmax]``
            %
            % Output Arguments:
            %   (none)
            %

            if isempty(zarrPath) || ~isfolder(zarrPath); return; end
            if startsWith(zarrPath, 'http://') || startsWith(zarrPath, 'https://'); return; end
            % a v3 group keeps its attributes in zarr.json, a v2 group in .zattrs
            % next to .zgroup; ZarrGroup reads and writes either
            if ~isfile(fullfile(zarrPath, 'zarr.json')) && ~isfile(fullfile(zarrPath, '.zgroup')); return; end

            try
                grp = ZarrGroup(zarrPath);
                attrs = grp.getAttributes();
                if ~isstruct(attrs); attrs = struct(); end

                % ---- locate multiscales -----------------------------------------
                ms = [];
                msLocation = '';  % 'direct' or 'ome'
                if isfield(attrs, 'multiscales') && ~isempty(attrs.multiscales)
                    ms = attrs.multiscales(1);
                    msLocation = 'direct';
                elseif isfield(attrs, 'ome') && isstruct(attrs.ome) && ...
                        isfield(attrs.ome, 'multiscales') && ~isempty(attrs.ome.multiscales)
                    ms = attrs.ome.multiscales(1);
                    msLocation = 'ome';
                end

                if isempty(ms) || ~isfield(ms, 'datasets')
                    warning('io:Zarr3Saver:patchMetadata:noMultiscales', ...
                        'patchMetadata: no multiscales in %s - skipped.', zarrPath);
                    return;
                end

                % ---- parse axis order ------------------------------------------
                axisLabels = {};
                if isfield(ms, 'axes') && ~isempty(ms.axes)
                    axesDef = ms.axes;
                    if isstruct(axesDef)
                        names = {axesDef.name};
                    else
                        names = cellfun(@(a) a.name, axesDef, 'UniformOutput', false);
                    end
                    axisLabels = num2cell(lower(char(strjoin(names, ''))));
                end
                if isempty(axisLabels)
                    axisLabels = {'y', 'x', 'z'};
                end
                nAxes = numel(axisLabels);
                yIdx = find(strcmp(axisLabels, 'y'), 1);
                xIdx = find(strcmp(axisLabels, 'x'), 1);
                zIdx = find(strcmp(axisLabels, 'z'), 1);

                % ---- translation vector (same for all levels) ------------------
                translationVec = zeros(1, nAxes);
                if ~isempty(yIdx); translationVec(yIdx) = boundingBox(3); end
                if ~isempty(xIdx); translationVec(xIdx) = boundingBox(1); end
                if ~isempty(zIdx); translationVec(zIdx) = boundingBox(5); end

                % ---- read level-0 scale (used to compute per-level ratios) -----
                nLevels = numel(ms.datasets);
                ct0 = ms.datasets(1).coordinateTransformations;
                level0Scales = io.savers.Zarr3Saver.extractScaleVec(ct0, nAxes);

                % ---- update each level -----------------------------------------
                for levelIdx = 1:nLevels
                    ct = ms.datasets(levelIdx).coordinateTransformations;
                    oldScale = io.savers.Zarr3Saver.extractScaleVec(ct, nAxes);

                    % scale ratio relative to level 0 (preserves pyramid structure)
                    scaleRatio = max(oldScale ./ max(level0Scales, eps(1)), eps(1));

                    newScaleVec = ones(1, nAxes);
                    if ~isempty(yIdx); newScaleVec(yIdx) = pixSize.y * scaleRatio(yIdx); end
                    if ~isempty(xIdx); newScaleVec(xIdx) = pixSize.x * scaleRatio(xIdx); end
                    if ~isempty(zIdx); newScaleVec(zIdx) = pixSize.z * scaleRatio(zIdx); end

                    scaleSt       = struct('type', 'scale',       'scale',       newScaleVec);
                    translationSt = struct('type', 'translation', 'translation', translationVec);
                    % use cell array so jsonencode produces [{...},{...}] without
                    % null fields from mixed-field struct arrays
                    ms.datasets(levelIdx).coordinateTransformations = {scaleSt, translationSt};
                end

                % ---- write back ------------------------------------------------
                if strcmp(msLocation, 'direct')
                    attrs.multiscales(1) = ms;
                else
                    attrs.ome.multiscales(1) = ms;
                end
                attrs.mibBoundingBox = reshape(double(boundingBox), 1, 6);

                grp.setAttributes(attrs);

            catch ME
                warning('io:Zarr3Saver:patchMetadata:failed', ...
                    'patchMetadata failed for %s: %s', zarrPath, ME.message);
            end
        end
    end

    methods (Static, Hidden)
        % Tasks of saveStreamResumable. Public only so that parfeval can
        % call them on a pool worker; not meant to be called directly.

        function maxLabel = writeDirectSlab(storePath, levelNames, levelSizes, providerConstant, ...
                zFirst, zLast, C, imgClass, downsampleMethod, trackMaxLabel, sourceLevels, relSteps)
            % WRITEDIRECTSLAB - Read source slices zFirst..zLast and write them to every full-Z level.
            %
            % Runs on a pool worker. Reads each slice from the provider in
            % ``providerConstant.Value``, downsamples it in XY for the coarser
            % levels (cascaded from the previous level by exactly 0.5 for the
            % interpolating methods, see ``buildLevelBand``; from the full slice
            % for ``'mode'``/``'median'``), collects the slab per level and writes
            % each level with one region write.
            %
            % Input Arguments:
            %   - **storePath** - [char] zarr group path
            %   - **levelNames** - cellstr, array names of the full-Z levels
            %   - **levelSizes** - ``[nLevels x 2]`` ``[Y X]`` of those levels
            %   - **providerConstant** - ``parallel.pool.Constant`` of the slice provider
            %   - **zFirst**, **zLast** - 1-based source slice range of the slab
            %   - **C** - number of channels
            %   - **imgClass** - [char] data class
            %   - **downsampleMethod** - [char] ``imresize`` method, ``'mode'`` or ``'median'``
            %   - **trackMaxLabel** - [logical] return the largest value of the slab
            %   - **sourceLevels** - *(optional)* ``[1 x nLevels]`` 1-based index of the
            %     level each level is cascaded from, ``0`` for level 1; default
            %     ``0:nLevels-1`` (each from the level above). The isotropic level
            %     (``computeLevelPlan``) names an earlier one
            %   - **relSteps** - *(optional)* ``[1 x nLevels]`` XY step from that level,
            %     default ``[1 2 2 ...]``
            %
            % Output Arguments:
            %   - **maxLabel** - [double] the largest value read, ``0`` unless tracked
            provider = providerConstant.Value;
            numberOfLevels = numel(levelNames);
            if nargin < 11 || isempty(sourceLevels); sourceLevels = 0:numberOfLevels - 1; end
            if nargin < 12 || isempty(relSteps); relSteps = [1, 2 * ones(1, numberOfLevels - 1)]; end
            depth = zLast - zFirst + 1;
            cascadeDownsampling = ~ismember(downsampleMethod, {'mode', 'median'});
            slabs = cell(1, numberOfLevels);
            for L = 1:numberOfLevels
                slabs{L} = zeros(levelSizes(L, 1), levelSizes(L, 2), depth, C, imgClass);
            end

            maxLabel = 0;
            % one source read for the whole slab, see writeLevel0Band
            hasReadAhead = ismethod(provider, 'readAhead');
            if hasReadAhead; provider.readAhead(zFirst, zLast, 1, provider.SliceSize(1)); end
            for z = zFirst:zLast
                slice = provider.getSlice(z, 1);   % [Y X C]
                if trackMaxLabel; maxLabel = max(maxLabel, double(max(slice, [], 'all'))); end
                levelSlices = cell(1, numberOfLevels);   % this slice at every level, a source for later ones
                xySlice = slice;
                for L = 1:numberOfLevels
                    Yl = levelSizes(L, 1); Xl = levelSizes(L, 2);
                    if L > 1
                        if cascadeDownsampling
                            % from its source level, [Yl Xl]; the level above unless it is the isotropic one
                            xySlice = io.savers.Zarr3Saver.resizeXY(levelSlices{sourceLevels(L)}, relSteps(L), [Yl Xl], downsampleMethod);
                        else
                            xySlice = io.savers.Zarr3Saver.blockReduce2D(slice, Yl, Xl, str2func(downsampleMethod));
                        end
                    end
                    levelSlices{L} = xySlice;
                    slabs{L}(:, :, z - zFirst + 1, :) = reshape(cast(xySlice, imgClass), Yl, Xl, 1, C);
                end
            end
            if hasReadAhead; provider.readAhead(); end   % the worker keeps the provider between tasks

            for L = 1:numberOfLevels
                io.savers.Zarr3Saver.writeRegion(fullfile(storePath, levelNames{L}), slabs{L}, 1, zFirst, C);
                slabs{L} = [];
            end
        end

        function maxLabel = writeLevel0Band(storePath, levelName, providerConstant, zFirst, zLast, yFirst, yLast, trackMaxLabel)
            % WRITELEVEL0BAND - Read rows yFirst..yLast of source slices zFirst..zLast and write them to level 0.
            %
            % Runs on a pool worker. Memory is one band - ``(yLast-yFirst+1) x
            % width x slab depth`` - however large the slices are; the provider
            % must read rows (``getSliceRows``, e.g. a TIFF through ``imread``
            % with ``PixelRegion``). The coarser levels are built afterwards from
            % level 0 by ``buildLevelBand``.
            %
            % Input Arguments:
            %   - **storePath** - [char] zarr group path
            %   - **levelName** - [char] array name of level 0
            %   - **providerConstant** - ``parallel.pool.Constant`` (or struct with ``.Value``) of the provider
            %   - **zFirst**, **zLast** - 1-based source slice range
            %   - **yFirst**, **yLast** - 1-based row range, whole chunks (shards) of level 0
            %   - **trackMaxLabel** - [logical] return the largest value of the band
            %
            % Output Arguments:
            %   - **maxLabel** - [double] the largest value read, ``0`` unless tracked
            provider = providerConstant.Value;
            C = provider.NumChannels;
            band = zeros(yLast - yFirst + 1, provider.SliceSize(2), zLast - zFirst + 1, C, provider.DataClass);
            maxLabel = 0;
            % one source read for the whole slab: a zarr source chunked deeper than
            % one slice is otherwise fetched again for every slice of the band
            hasReadAhead = ismethod(provider, 'readAhead');
            if hasReadAhead; provider.readAhead(zFirst, zLast, yFirst, yLast); end
            for z = zFirst:zLast
                rows = provider.getSliceRows(z, yFirst, yLast);   % [rows X C]
                if trackMaxLabel; maxLabel = max(maxLabel, double(max(rows, [], 'all'))); end
                band(:, :, z - zFirst + 1, :) = reshape(rows, size(band, 1), size(band, 2), 1, C);
            end
            if hasReadAhead; provider.readAhead(); end   % the worker keeps the provider between tasks
            io.savers.Zarr3Saver.writeRegion(fullfile(storePath, levelName), band, yFirst, zFirst, C);
        end

        function stageSourceBlock(providerConstant, layerIndex, rowFirst, rowLast)
            % STAGESOURCEBLOCK - Copy one block of rows of a source layer into the provider's local copy.
            %
            % Runs on a pool worker; see ``runStagedLevel0`` and
            % ``io.savers.FilteredSliceProvider.stageBlock``.
            providerConstant.Value.stageBlock(layerIndex, rowFirst, rowLast);
        end

        function buildLevelBand(storePath, sourceName, targetName, sourceSize, targetSize, ...
                zOutFirst, zOutLast, yOutFirst, yOutLast, zFactor, sourceDepth, C, imgClass, downsampleMethod, relXY)
            % BUILDLEVELBAND - Build rows yOutFirst..yOutLast of slices zOutFirst..zOutLast of a level from its source level.
            %
            % Runs on a pool worker. The source level is the level above, except for the
            % isotropic level (``computeLevelPlan``), whose source is an earlier one.
            % The step ``relXY`` is 2 for the levels above, so the interpolating methods
            % resize by exactly 0.5 (``imresize(..., 0.5, method)``): output row ``u`` is
            % centred on source row ``2u - 0.5``, the same mapping as the ``2^k`` scale
            % written in the metadata, and ``ceil(rows/2)`` rows come out - the level
            % size. A band reads the source rows it needs plus ``halo = 4 * relXY`` rows
            % on either side (the bicubic antialiasing kernel reaches 4 source rows at
            % 0.5, and its support grows with the step) and starts on a source row
            % ``relXY * k + 1``, so its resize equals the whole-slice resize exactly
            % (measured for ``relXY = 2``: bilinear/bicubic/nearest, odd and even sizes)
            % and bands join without seams. ``'mode'``/``'median'`` raise
            % ``Zarr3Saver:blockReducedLevel``: a level of theirs that reduces Z is
            % built from blocks of level 0 by ``buildBlockReducedLevel`` (until
            % 2026-12-10 it was built here, from the level above).
            %
            % The source block is ``zFactor``-times deeper than the output; each
            % group of ``zFactor`` resized slices is reduced in Z with
            % ``reduceZBuffer`` (a trailing group may be shorter) and the result
            % written with one region write.
            %
            % Input Arguments:
            %   - **storePath** - [char] zarr group path
            %   - **sourceName**, **targetName** - array names of the level above and of this level
            %   - **sourceSize**, **targetSize** - ``[Y X]`` of the two levels
            %   - **zOutFirst**, **zOutLast** - 1-based output slice range
            %   - **yOutFirst**, **yOutLast** - 1-based output row range, whole chunks (shards)
            %   - **zFactor** - Z downsampling factor from the source level (1 or 2)
            %   - **sourceDepth** - Z size of the source level
            %   - **C** - number of channels
            %   - **imgClass** - [char] data class
            %   - **downsampleMethod** - [char] as for ``writeDirectSlab``
            %   - **relXY** - *(optional)* XY step from the source level, an integer, default 2
            if nargin < 15 || isempty(relXY); relXY = 2; end
            if relXY ~= round(relXY)
                error('Zarr3Saver:nonIntegerStep', ...
                    'buildLevelBand: a band can only be cut along the output grid for an integer XY step, got %g.', relXY);
            end
            if ismember(downsampleMethod, {'mode', 'median'})
                error('Zarr3Saver:blockReducedLevel', ...
                    'A ''%s'' level that reduces Z is built by buildBlockReducedLevel, not from the level above.', downsampleMethod);
            end
            halo = 4 * relXY;   % a multiple of relXY, so the band starts on the output grid (rowFirst - 1 = relXY * k)
            rowFirst = max(1, relXY * (yOutFirst - 1) + 1 - halo);
            rowLast = min(sourceSize(1), relXY * yOutLast + halo);
            rowOffset = (rowFirst - 1) / relXY;   % output rows before the block's first one

            source = io.zarr.Array(fullfile(storePath, sourceName));
            zInFirst = (zOutFirst - 1) * zFactor + 1;
            zInLast = min(zOutLast * zFactor, sourceDepth);
            bbox = [rowFirst rowLast+1; 1 sourceSize(2)+1; zInFirst zInLast+1];
            if C > 1; bbox = [bbox; 1 C+1]; end
            inputRows = rowLast - rowFirst + 1;
            inputDepth = zInLast - zInFirst + 1;
            block = reshape(source.read(bbox), inputRows, sourceSize(2), inputDepth, C);

            outputRows = yOutLast - yOutFirst + 1;
            Xl = targetSize(2);
            outputDepth = zOutLast - zOutFirst + 1;
            output = zeros(outputRows, Xl, outputDepth, C, imgClass);
            for outputIndex = 1:outputDepth
                firstInput = (outputIndex - 1) * zFactor + 1;
                lastInput = min(outputIndex * zFactor, inputDepth);
                group = cell(1, lastInput - firstInput + 1);
                for inputIndex = firstInput:lastInput
                    sourceSlice = reshape(block(:, :, inputIndex, :), inputRows, sourceSize(2), C);
                    resized = io.savers.Zarr3Saver.resizeXY(sourceSlice, relXY, [ceil(inputRows / relXY), targetSize(2)], downsampleMethod);
                    group{inputIndex - firstInput + 1} = resized(yOutFirst - rowOffset : yOutLast - rowOffset, :, :);
                end
                output(:, :, outputIndex, :) = reshape(io.savers.Zarr3Saver.reduceZBuffer( ...
                    group, downsampleMethod, imgClass, outputRows, Xl, C), outputRows, Xl, 1, C);
            end
            io.savers.Zarr3Saver.writeRegion(fullfile(storePath, targetName), output, yOutFirst, zOutFirst, C);
        end

        function out = resizeXY(inputSlice, relXY, targetYX, method)
            % RESIZEXY - reduce a slice in XY by the step ``relXY`` of a pyramid level.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      out = io.savers.Zarr3Saver.resizeXY(inputSlice, relXY, targetYX, method)
            %
            % ``imresize(inputSlice, 1 / relXY, method)``: for 2 exactly the 0.5 every
            % level was built with, so a pyramid of 2x steps is unchanged, bit for bit.
            % That is not the same as asking ``imresize`` for the output size: with
            % an odd size the two sample at slightly different positions. Only when
            % the scale gives a size other than ``targetYX`` (``ceil(size / relXY)``
            % can come out one too large through floating-point noise in
            % ``size * (1 / relXY)``) the output size is requested instead.
            %
            % Input Arguments:
            %   - **inputSlice** - [numeric] ``[Y X]`` or ``[Y X C]`` slice
            %   - **relXY** - [double] XY step from the source level (2 for a cascaded level,
            %     ``F / factor`` for the isotropic one)
            %   - **targetYX** - [1x2 double] ``[Yl Xl]`` of the level being built
            %   - **method** - [char] ``imresize`` method, or ``'max'`` for max pooling: the
            %     maximum of each ``relXY x relXY`` block (a partial last block is padded
            %     with its edge pixels, so it takes the maximum of what it has). Pooling a
            %     level from the level above equals pooling from the finest level for
            %     an integer step, and a band that starts on a ``relXY`` row boundary
            %     (``buildLevelBand``) gives the same result as the whole slice
            %
            % Output Arguments:
            %   - **out** - [numeric] slice of size ``targetYX``
            if strcmp(method, 'max')
                % max pooling: the maximum of each block of relXY x relXY source pixels, the
                % last partial block of an odd size included
                if abs(relXY - round(relXY)) < 1e-9
                    relXY = round(relXY);
                    pooled = inputSlice(1:min(end, targetYX(1) * relXY), 1:min(end, targetYX(2) * relXY), :);
                    pooled = padarray(pooled, [targetYX(1) * relXY - size(pooled, 1), targetYX(2) * relXY - size(pooled, 2)], 'replicate', 'post');
                    pooled = reshape(pooled, relXY, targetYX(1), relXY, targetYX(2), size(pooled, 3));
                    out = reshape(max(max(pooled, [], 1), [], 3), targetYX(1), targetYX(2), size(pooled, 5));
                else
                    out = io.savers.Zarr3Saver.blockReduce2D(inputSlice, targetYX(1), targetYX(2), ...
                        @(block, varargin) max(block(:, :), [], 1));
                end
                return
            end
            out = imresize(inputSlice, 1 / relXY, method);
            if size(out, 1) ~= targetYX(1) || size(out, 2) ~= targetYX(2)
                out = imresize(inputSlice, targetYX, method);
            end
        end

        function out = blockReduce2D(inputSlice, Yl, Xl, reduceFcn)
            % BLOCKREDDUCE2D - downsample a 2-D (or [H W C]) slice using a per-block reduction.
            %
            % ``reduceFcn`` is a function handle compatible with ``f(matrix, dim)``,
            % e.g. ``@mode`` (majority vote, for labels) or ``@median`` (noise-robust, for images).
            % Fast vectorised reshape for integer scale factors; block-boundary loop otherwise.
            [H, W, C] = size(inputSlice, 1, 2, 3);
            fy = H / Yl;  fx = W / Xl;
            out = zeros(Yl, Xl, C, class(inputSlice));
            if abs(fy - round(fy)) < 1e-9 && abs(fx - round(fx)) < 1e-9
                % Integer factors: fast vectorised path
                fy = round(fy);  fx = round(fx);
                for c = 1:C
                    blk = reshape(inputSlice(:,:,c), fy, Yl, fx, Xl);
                    blk = permute(blk, [1 3 2 4]);          % [fy fx Yl Xl]
                    blk = reshape(blk, fy*fx, Yl*Xl);
                    out(:,:,c) = reshape(reduceFcn(blk, 1), Yl, Xl);
                end
            else
                % Non-integer factors: block-boundary loop
                yBounds = round(linspace(0, H, Yl+1));
                xBounds = round(linspace(0, W, Xl+1));
                for c = 1:C
                    plane = inputSlice(:,:,c);
                    for yi = 1:Yl
                        rows = yBounds(yi)+1 : yBounds(yi+1);
                        for xi = 1:Xl
                            cols = xBounds(xi)+1 : xBounds(xi+1);
                            block = plane(rows, cols);
                            out(yi, xi, c) = reduceFcn(block(:));
                        end
                    end
                end
            end
            if C == 1; out = reshape(out, Yl, Xl); end
        end

        function out = blockReduce3D(inputVol, Yl, Xl, Zl, reduceFcn)
            % BLOCKREDUCE3D - downsample a [H W D] volume by a 3-D per-block reduction.
            %
            % Used for the anisotropy-preserving path where Z is also halved.
            % The blocks are cut at ``round(linspace(0, size, levelSize + 1))`` on
            % every axis - equal blocks for an integer factor - and reduced by
            % ``blockReduceEdges``, which ``buildBlockReducedLevel`` (the streaming
            % writers) also uses with the same edges, so both give the same level.
            [H, W, D] = size(inputVol, 1, 2, 3);
            out = io.savers.Zarr3Saver.blockReduceEdges(inputVol, ...
                round(linspace(0, H, Yl+1)), round(linspace(0, W, Xl+1)), round(linspace(0, D, Zl+1)), reduceFcn);
        end

        function out = blockReduceEdges(inputVol, yEdges, xEdges, zEdges, reduceFcn)
            % BLOCKREDUCEEDGES - reduce each block of a [H W D] volume, with the block edges given.
            %
            % Output voxel ``(i, j, k)`` is ``reduceFcn`` of the input voxels in rows
            % ``yEdges(i)+1 : yEdges(i+1)``, columns ``xEdges(j)+1 : xEdges(j+1)`` and
            % slices ``zEdges(k)+1 : zEdges(k+1)``. The edges are 0-based and end at the
            % input size. ``reduceFcn`` must take ``f(matrix, 1)`` and ``f(vector)``,
            % e.g. ``@mode`` or ``@median``; both ignore the order of the values, so
            % the vectorised path (equal blocks on every axis) and the loop give the
            % same result for the same blocks. The output has the class of the input.
            blockHeights = diff(yEdges); blockWidths = diff(xEdges); blockDepths = diff(zEdges);
            Yl = numel(blockHeights); Xl = numel(blockWidths); Zl = numel(blockDepths);
            if all(blockHeights == blockHeights(1)) && all(blockWidths == blockWidths(1)) && all(blockDepths == blockDepths(1))
                fy = blockHeights(1); fx = blockWidths(1); fz = blockDepths(1);
                vol = reshape(inputVol, fy, Yl, fx, Xl, fz, Zl);
                vol = permute(vol, [1 3 5 2 4 6]);          % [fy fx fz Yl Xl Zl]
                vol = reshape(vol, fy*fx*fz, Yl*Xl*Zl);
                out = cast(reshape(reduceFcn(vol, 1), Yl, Xl, Zl), class(inputVol));
            else
                out = zeros(Yl, Xl, Zl, class(inputVol));
                for zi = 1:Zl
                    zIdx = zEdges(zi)+1 : zEdges(zi+1);
                    for yi = 1:Yl
                        rows = yEdges(yi)+1 : yEdges(yi+1);
                        for xi = 1:Xl
                            cols = xEdges(xi)+1 : xEdges(xi+1);
                            block = inputVol(rows, cols, zIdx);
                            out(yi, xi, zi) = reduceFcn(block(:));
                        end
                    end
                end
            end
        end

        function buildBlockReducedLevel(storePath, sourceName, targetName, sourceSize, targetSize, ...
                zOutFirst, zOutLast, C, T, timePoint, imgClass, downsampleMethod)
            % BUILDBLOCKREDUCEDLEVEL - Write slices zOutFirst..zOutLast of a Z-reduced 'mode'/'median' level from level 0.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       io.savers.Zarr3Saver.buildBlockReducedLevel(storePath, sourceName, targetName, ...
            %           sourceSize, targetSize, zOutFirst, zOutLast, C, T, timePoint, imgClass, downsampleMethod)
            %
            % The streaming writers' path for a ``'mode'`` or ``'median'`` level that
            % reduces Z (``cumZFactor > 1``). Each output voxel is the reduction of its
            % block of the **full-resolution** data, read back from level 0 of the
            % store, with the block edges of ``save`` (``round(linspace(0, size,
            % levelSize + 1))`` per axis, ``blockReduceEdges``), so the level equals
            % the one ``save`` writes from memory. Neither method can be built from
            % the level above: a mode of modes is not the mode of the block, and
            % before 2026-12-10 the pair of slices of the level above went through
            % ``mode`` - a tie whenever the two differed, which ``mode`` resolves to
            % the smaller value, so higher labels lost (thin membranes of the
            % highest label fell from 6.8 % to 1.7 % of the voxels of the first
            % Z-halved level).
            %
            % **Memory.** One output slice at a time, its full-resolution slices read
            % in bands of whole output rows of about 256 MB (at least one output
            % row), so the memory does not grow with the slice size. Each Z-reduced
            % level reads level 0 once.
            %
            % Runs on the client (``saveStream``) or on a pool worker
            % (``saveStreamResumable``); the tasks of a level are independent and may
            % run in any order, since they read level 0 only.
            %
            % Input Arguments:
            %   - **storePath** - [char] zarr group path
            %   - **sourceName**, **targetName** - array names of level 0 and of the level
            %   - **sourceSize**, **targetSize** - ``[Y X Z]`` of level 0 and of the level
            %   - **zOutFirst**, **zOutLast** - 1-based output slice range
            %   - **C**, **T** - number of channels and of time points of the store
            %     (axes ``c``/``t`` exist only when > 1)
            %   - **timePoint** - 1-based time point to build
            %   - **imgClass** - [char] data class
            %   - **downsampleMethod** - ``'mode'`` or ``'median'``
            reduceFcn = str2func(downsampleMethod);
            yEdges = round(linspace(0, sourceSize(1), targetSize(1) + 1));
            xEdges = round(linspace(0, sourceSize(2), targetSize(2) + 1));
            zEdges = round(linspace(0, sourceSize(3), targetSize(3) + 1));
            bytesPerValue = max(1, numel(typecast(cast(0, imgClass), 'uint8')));
            bandBytes = 256e6;

            source = io.zarr.Array(fullfile(storePath, sourceName));
            outputDepth = zOutLast - zOutFirst + 1;
            output = zeros(targetSize(1), targetSize(2), outputDepth, C, imgClass);
            for zOut = zOutFirst:zOutLast
                zFirst = zEdges(zOut) + 1;
                zLast = zEdges(zOut + 1);
                groupDepth = zLast - zFirst + 1;
                rowBudget = bandBytes / (sourceSize(2) * groupDepth * C * bytesPerValue);   % input rows per band
                yOut = 1;
                while yOut <= targetSize(1)
                    % the most whole output rows whose input rows fit the budget, at least one
                    yOutLast = yOut - 1 + find(yEdges(yOut+1:end) - yEdges(yOut) <= rowBudget, 1, 'last');
                    if isempty(yOutLast); yOutLast = yOut; end
                    rowFirst = yEdges(yOut) + 1;
                    rowLast = yEdges(yOutLast + 1);
                    bbox = [rowFirst rowLast+1; 1 sourceSize(2)+1; zFirst zLast+1];
                    if C > 1; bbox = [bbox; 1 C+1]; end %#ok<AGROW>
                    if T > 1; bbox = [bbox; timePoint timePoint+1]; end %#ok<AGROW>
                    block = reshape(source.read(bbox), rowLast - rowFirst + 1, sourceSize(2), groupDepth, C);
                    bandEdges = yEdges(yOut:yOutLast+1) - yEdges(yOut);
                    for c = 1:C
                        output(yOut:yOutLast, :, zOut - zOutFirst + 1, c) = io.savers.Zarr3Saver.blockReduceEdges( ...
                            block(:, :, :, c), bandEdges, xEdges, [0 groupDepth], reduceFcn);
                    end
                    yOut = yOutLast + 1;
                end
            end

            % the region is given explicitly, so the dropped trailing singletons
            % (one slice, one channel, the time point) do not matter, as in writeStreamBatch
            bbox = [1 targetSize(1)+1; 1 targetSize(2)+1; zOutFirst zOutLast+1];
            if C > 1; bbox = [bbox; 1 C+1]; end
            if T > 1; bbox = [bbox; timePoint timePoint+1]; end
            if C == 1; output = reshape(output, targetSize(1), targetSize(2), outputDepth); end
            io.zarr.Array(fullfile(storePath, targetName)).write(output, bbox);
        end
    end

    methods (Static, Access = private)
        function fnOut = writeFromMemory(data, metadata, filename, options)
            % WRITEFROMMEMORY - Write an in-memory [y x z c t] array as a pyramid, cancelable where possible.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       fnOut = io.savers.Zarr3Saver.writeFromMemory(data, metadata, filename, options)
            %
            % The writer behind ``exportDataset`` and ``exportModel``:
            % ``saveStreamResumable`` on the client (``saveStream`` for a time series,
            % which the resumable writer does not take), with a progress dialog and
            % Cancel when ``options.ParentFigure`` is set: checked per slab of the
            % write depth (chunk Z, or shard Z when sharded), per slice for a time
            % series. A cancel removes the partly written store and returns ``[]``.
            %
            % The store equals the one ``save`` writes, every level: checked for
            % bicubic images and nearest labels, and (2026-12-10) for ``'mode'`` on
            % labels and 2-channel images and ``'median'`` on images, all three
            % strategies, odd Z, and a 2-channel time series through ``saveStream``.
            % Measured on a 2048 x 2048 x 256 uint8 volume (12 cores, chunk
            % 128x128x16, shard 16x16x4, zstd 3): ``save`` 7.3 s,
            % ``saveStreamResumable`` on the client 7.5 s. A process pool was slower -
            % 2 workers 9.8 s, 4 workers 8.5 s, each plus 9-13 s to start the pool -
            % because the in-memory volume is copied to every worker and zarrMex
            % already keeps most cores busy with one writer; hence no pool. With
            % ``'mode'``/``'median'`` and a Z-reducing strategy the streaming writers
            % are faster than ``save`` (1100 x 1300 x 41 labels, mode: 2.9 s against
            % 10 s): ``save`` reduces the whole volume with the per-voxel loop of
            % ``blockReduceEdges`` when Z is not a multiple of the level depth, the
            % streaming writers reduce one output slice at a time with equal blocks.
            %
            % Until 2026-12-10 ``'mode'``/``'median'`` went through ``save`` here
            % (no Cancel), because the streaming writers built a Z-reduced level from
            % the level above and lost the higher labels to ``mode`` ties, see
            % ``buildBlockReducedLevel``.
            %
            % Input Arguments:
            %   - **data** - [y x z c t] numeric array
            %   - **metadata** - struct as for ``save``
            %   - **filename** - [char] output group path
            %   - **options** - struct as for ``save``, plus ``.ParentFigure`` - figure
            %     for the progress dialog; without it no dialog is shown
            %
            % Output Arguments:
            %   - **fnOut** - [char] the written group path; ``[]`` when cancelled
            parentFigure = [];
            if isfield(options, 'ParentFigure'); parentFigure = options.ParentFigure; end

            saverOptions = struct();
            if ~isempty(parentFigure); saverOptions.ParentFigure = parentFigure; end
            saver = io.savers.Zarr3Saver(saverOptions);
            provider = io.savers.InMemorySliceProvider(data);
            if size(data, 5) == 1
                fnOut = saver.saveStreamResumable(provider, metadata, filename, options, []);
            else
                fnOut = saver.saveStream(provider, metadata, filename, options);
            end
            if isempty(fnOut) && isfolder(filename)
                rmdir(filename, 's');   % cancelled: no partial store is left behind
            end
        end

        function outYXZ = mapAxisVector(vector, axisOrder, defaultYXZ)
            % MAPAXISVECTOR - Reorder a per-axis vector given in ``axisOrder`` (e.g. ``'tczyx'``) to ``[y x z]``.
            %
            % An axis missing from ``axisOrder`` or beyond the end of ``vector``
            % keeps its value from ``defaultYXZ``.
            outYXZ = defaultYXZ;
            yIndex = strfind(axisOrder, 'y');
            xIndex = strfind(axisOrder, 'x');
            zIndex = strfind(axisOrder, 'z');
            if ~isempty(yIndex) && yIndex <= numel(vector); outYXZ(1) = vector(yIndex); end
            if ~isempty(xIndex) && xIndex <= numel(vector); outYXZ(2) = vector(xIndex); end
            if ~isempty(zIndex) && zIndex <= numel(vector); outYXZ(3) = vector(zIndex); end
        end

        function [options, isLabelLayer, pixSize] = streamDefaults(options, metadata)
            % STREAMDEFAULTS - Fill the saveStream / saveStreamResumable option defaults.
            %
            % Also decides whether this is a label layer (``options.layerType`` is
            % ``'labels'`` or ``metadata.materialNames`` is set) and then forces a
            % categorical downsampling method (``'nearest'`` unless ``'mode'``), and
            % takes the voxel size from ``metadata.pixSize`` (default 1).
            if ~isfield(options, 'Levels');             options.Levels = []; end
            if ~isfield(options, 'MinLevelSize');       options.MinLevelSize = 256; end
            if ~isfield(options, 'MaxLevels');          options.MaxLevels = 8; end
            if ~isfield(options, 'ChunkSize');          options.ChunkSize = [256 256 16]; end
            if ~isfield(options, 'ShardSize');          options.ShardSize = []; end
            if ~isfield(options, 'Compressors');        options.Compressors = 'zstd'; end
            if ~isfield(options, 'DownsampleMethod');   options.DownsampleMethod = 'bicubic'; end
            if ~isfield(options, 'DownsampleStrategy'); options.DownsampleStrategy = 'XY only'; end

            isLabelLayer = (isfield(options,'layerType') && strcmp(options.layerType,'labels')) || ...
                (isstruct(metadata) && isfield(metadata,'materialNames') && ~isempty(metadata.materialNames));
            if isLabelLayer && ~ismember(options.DownsampleMethod, {'nearest', 'mode'})
                options.DownsampleMethod = 'nearest';
            end

            pixSize = struct('x', 1, 'y', 1, 'z', 1);
            if isstruct(metadata) && isfield(metadata, 'pixSize') && ~isempty(metadata.pixSize)
                ps = metadata.pixSize;
                if isfield(ps,'x'); pixSize.x = ps.x; end
                if isfield(ps,'y'); pixSize.y = ps.y; end
                if isfield(ps,'z'); pixSize.z = ps.z; end
            end
        end

        function [grp, levelInfo, attrStruct] = createStreamStore(filename, plan, C, T, imgClass, options, metadata, isLabelLayer, createNew)
            % CREATESTREAMSTORE - Create the zarr group and every level array of a streamed pyramid.
            %
            % Replaces an existing folder at ``filename``. Each level gets its
            % chunk (clamped to the level) and shard shape, C byte order (no
            % transpose codec). The group attributes - OME-NGFF multiscales,
            % materials of a label layer, bounding box - are written at once with
            % ``mibIncomplete = true``; the caller rewrites them with ``attrStruct``
            % (which has no flag) after the last write.
            %
            % With ``createNew = false`` (resume, default true) the existing store
            % is opened instead: nothing is deleted or written, the level arrays
            % are opened, and ``levelInfo``/``attrStruct`` are computed as for a
            % new store.
            %
            % Output Arguments:
            %   - **grp** - ``io.zarr.Group``
            %   - **levelInfo** - struct array per level: ``Yl Xl Zl arr name chunkZ
            %     rowAlign``, where ``chunkZ`` is the Z depth of one write and
            %     ``rowAlign`` the Y step of a band write (chunk Z / Y, or shard Z / Y
            %     when sharded)
            %   - **attrStruct** - the final group attributes
            nLevels = numel(plan);
            axesNames = {'y','x','z'}; axesTypes = {'space','space','space'};
            if C > 1; axesNames{end+1} = 'c'; axesTypes{end+1} = 'channel'; end
            if T > 1; axesNames{end+1} = 't'; axesTypes{end+1} = 'time'; end

            if nargin < 9; createNew = true; end
            filename = char(filename);
            if createNew
                zarrFormat = io.savers.Zarr3Saver.resolveZarrFormat(filename, options);
                if isfolder(filename); rmdir(filename, 's'); end
                grp = io.zarr.Group.create(filename, 'zarrFormat', zarrFormat);
            else
                grp = io.zarr.Group(filename);
            end

            levelInfo = repmat(struct('Yl', 1, 'Xl', 1, 'Zl', 1, 'arr', [], 'name', '', 'chunkZ', 1, 'rowAlign', 1), 1, nLevels);
            datasets  = cell(1, nLevels);
            for L = 1:nLevels
                Yl = plan(L).Yl; Xl = plan(L).Xl; Zl = plan(L).Zl;
                keepShape = [Yl, Xl, Zl];
                if C > 1; keepShape(end+1) = C; end %#ok<AGROW>
                if T > 1; keepShape(end+1) = T; end %#ok<AGROW>
                chunk = min(options.ChunkSize(1:3), keepShape(1:3));
                chunk = max(chunk, [1 1 1]);
                if numel(keepShape) > 3; chunk = [chunk, keepShape(4:end)]; end %#ok<AGROW>
                name = num2str(L - 1);
                levelInfo(L).Yl = Yl; levelInfo(L).Xl = Xl; levelInfo(L).Zl = Zl; levelInfo(L).name = name;
                levelInfo(L).chunkZ = chunk(3);     % Z depth of one write
                levelInfo(L).rowAlign = chunk(1);   % Y step of a band write
                % C byte order, no transpose codec - see "Chunk byte order" in the class help
                createArgs = {'chunkShape', chunk, 'compressors', options.Compressors, 'filters', 'none'};
                if ~isempty(options.ShardSize)
                    shard = io.savers.Zarr3Saver.computeShard(chunk, options.ShardSize, keepShape);
                    createArgs = [createArgs, {'shardShape', shard}]; %#ok<AGROW>
                    % a write must cover whole shards, or each partial write
                    % re-reads and rewrites the shard (see Memory in saveStream)
                    levelInfo(L).chunkZ = shard(3);
                    levelInfo(L).rowAlign = shard(1);
                end
                if createNew
                    levelInfo(L).arr = grp.createArray(name, keepShape, imgClass, createArgs{:});
                else
                    levelInfo(L).arr = grp.openArray(name);
                end
                scaleVec = [plan(L).physScaleY, plan(L).physScaleX, plan(L).physScaleZ];
                if C > 1; scaleVec(end+1) = 1; end %#ok<AGROW>
                if T > 1; scaleVec(end+1) = 1; end %#ok<AGROW>
                datasets{L} = struct('path', name, ...
                    'coordinateTransformations', {{struct('type', 'scale', 'scale', scaleVec)}});
            end

            % --- OME-NGFF multiscales (+ materials for labels) ---
            axesCells = cell(1, numel(axesNames));
            for a = 1:numel(axesNames); axesCells{a} = struct('name', axesNames{a}, 'type', axesTypes{a}); end
            ms = struct('version', '0.4', 'axes', {axesCells}, 'datasets', {datasets});
            attrStruct = struct('multiscales', {{ms}});
            if isLabelLayer && isstruct(metadata) && isfield(metadata,'materialNames') && ~isempty(metadata.materialNames)
                mm = struct('materialNames', {metadata.materialNames});
                if isfield(metadata,'materialColors') && ~isempty(metadata.materialColors)
                    mm.materialColors = metadata.materialColors;
                end
                attrStruct.mibMaterials = mm;
            end
            attrStruct = io.savers.Zarr3Saver.addBoundingBox(attrStruct, metadata);
            if createNew
                % declared up front and flagged, so an interrupted store is recognisable
                incompleteAttrs = attrStruct;
                incompleteAttrs.mibIncomplete = true;
                grp.setAttributes(incompleteAttrs);
            end
        end

        function [finishedTasks, doneTasks, cancelled] = runStagedLevel0(tasks, provider, providerArgument, staging, ...
                pool, wb, doneTasks, totalTasks, finishedTasks, progressFile, progress)
            % RUNSTAGEDLEVEL0 - Run the level-0 tasks of a remote source, copying it locally one chunk layer at a time.
            %
            % A remote store sends whole chunks; when a chunk layer feeds several
            % slabs (``provider.stagingPlan``), reading the source directly downloads
            % each chunk once per slab it feeds. Here the first layer is copied into
            % the provider's local copy (``stageSourceBlock`` tasks, one per block
            % of rows, on the pool when there is one) and marked staged; then for
            % each layer, in order, one ``runTasks`` call runs
            %
            %   - the level-0 tasks whose last layer it is (they read the copy),
            %     together with
            %   - the copy of the next layer, which is marked staged when the call
            %     returns,
            %
            % and every layer no pending task reads any more is deleted. A layer is
            % skipped when it is marked already (a resumed run) or no pending task
            % reads it.
            %
            % **Why the overlap.** Measured 2026-12-02 (jrc_mus-liver-7, full width,
            % 12 workers): the network gave ~77 MB/s to 12 workers reading, while one
            % process alone reads 16-25 MB/s, so 4-5 workers fill it; a local copy
            % write costs ~1.5 s per 160 MB block. Copying and writing in turn left
            % the network idle while the slabs of a layer were written, ~45 % of
            % the time (layers took ~6 min). The two kinds of tasks are spread
            % evenly through one queue, so the pool keeps downloading while it
            % writes and both finish about together.
            %
            % Every source chunk is downloaded once; the disk holds at most the
            % layers one slab reads plus the next layer: three when the slab is
            % not deeper than a chunk.
            %
            % The copy tasks (``record`` false) are not written to the progress
            % log: a layer counts as copied only when its marker exists, written
            % after all its blocks, so a layer interrupted while copying is copied
            % again in full on resume and a chunk never copied can never be read
            % (it would read as zeros). They are counted in ``totalTasks`` and in
            % the dialog: alone they are the stage shown, mixed in they are a line
            % of their own (``progress.note``). The level-0 tasks are recorded as
            % by ``runTasks``. The time left is projected over all tasks of the
            % stage, copies and level-0 tasks alike (``progress.estimate``).
            %
            % Input Arguments:
            %   - **tasks** - pending level-0 tasks (``runTasks`` struct plus ``.slices``)
            %   - **provider** - the client's ``io.savers.FilteredSliceProvider``, staging enabled
            %   - **providerArgument** - the provider as the tasks receive it
            %   - **staging** - plan from ``stagingPlan`` with ``.path``
            %   - the rest - as for ``runTasks``
            cancelled = false;
            numberOfLayers = size(staging.layers, 1);
            taskLayers = zeros(numel(tasks), 2);
            for taskIndex = 1:numel(tasks)
                taskLayers(taskIndex, :) = provider.layersOfSlices(tasks(taskIndex).slices(1), tasks(taskIndex).slices(2));
            end
            pending = true(numel(tasks), 1);
            level0Done = 0;
            numberOfBlocks = size(staging.rowBlocks, 1);
            layersToCopy = false(numberOfLayers, 1);
            for layerIndex = 1:numberOfLayers
                layersToCopy(layerIndex) = any(taskLayers(:, 1) <= layerIndex & taskLayers(:, 2) >= layerIndex) && ...
                    ~provider.isLayerStaged(layerIndex);
            end
            % the time left of the whole stage, projected from its tasks done: copy
            % blocks and level-0 tasks run mixed (below), so one average serves both
            estimate = struct('timer', tic, 'done', 0, 'total', nnz(layersToCopy) * numberOfBlocks + numel(tasks), ...
                'doneSeconds', 0, 'perTask', 1);
            tasks = tasks(:);
            [tasks.record] = deal(true);
            for layerIndex = 0:numberOfLayers
                % one call: the level-0 tasks whose last layer is this one, mixed
                % with the copy of the next layer (layer 0: only the copy of layer 1)
                copyTasks = tasks([]);
                nextLayer = layerIndex + 1;
                if nextLayer <= numberOfLayers && layersToCopy(nextLayer)
                    layer = staging.layers(nextLayer, :);
                    copyTasks = struct( ...
                        'key', arrayfun(@(block) sprintf('S_Z%d_Y%d', layer(1), staging.rowBlocks(block, 1)), ...
                            (1:numberOfBlocks)', 'UniformOutput', false), ...
                        'label', arrayfun(@(block) sprintf('copy of source slices %d-%d, Y %d-%d', layer(1), layer(2), ...
                            staging.rowBlocks(block, 1), staging.rowBlocks(block, 2)), (1:numberOfBlocks)', 'UniformOutput', false), ...
                        'function', @io.savers.Zarr3Saver.stageSourceBlock, 'numberOfOutputs', 0, ...
                        'arguments', arrayfun(@(block) {providerArgument, nextLayer, staging.rowBlocks(block, 1), ...
                            staging.rowBlocks(block, 2)}, (1:numberOfBlocks)', 'UniformOutput', false), ...
                        'slices', {[]}, 'record', false);
                    copyTasks = orderfields(copyTasks, tasks);
                    downloadText = sprintf('Download of slices %d-%d (%d of %d)', layer(1), layer(2), nextLayer, numberOfLayers);
                end
                runNow = pending & taskLayers(:, 2) == layerIndex;
                if isempty(copyTasks) && ~any(runNow); continue; end

                callProgress = progress;
                callProgress.estimate = estimate;
                if ~any(runNow)
                    % nothing to write yet: the download is the stage shown
                    callTasks = copyTasks;
                    callProgress.stage = downloadText;
                    callProgress.stageTimer = tic;
                    callProgress.stageDone = 0;
                    callProgress.doneSeconds = 0;
                    callProgress.stageTotal = numberOfBlocks;
                    callProgress.then = 'level 0 of these slices';
                else
                    % spread the level-0 tasks evenly through the copy blocks: the
                    % workers are taken in queue order, so both kinds run side by
                    % side throughout - the downloads keep the network busy while
                    % the rest write - and finish about together
                    callTasks = [tasks(runNow); copyTasks];
                    [~, queueOrder] = sort([((1:nnz(runNow)) - 0.5) / nnz(runNow), ((1:numel(copyTasks)) - 0.5) / numel(copyTasks)]);
                    callTasks = callTasks(queueOrder);
                    callProgress.stageDone = level0Done;
                    callProgress.doneSeconds = toc(progress.stageTimer);
                    if ~isempty(copyTasks); callProgress.note = downloadText; end
                end
                [finishedTasks, doneTasks, cancelled] = io.savers.Zarr3Saver.runTasks(callTasks, pool, wb, ...
                    doneTasks, totalTasks, finishedTasks, progressFile, callProgress);
                if cancelled; return; end
                estimate.done = estimate.done + numel(callTasks);
                estimate.doneSeconds = toc(estimate.timer);
                if ~isempty(copyTasks); provider.markLayerStaged(nextLayer); end
                level0Done = level0Done + nnz(runNow);
                pending(runNow) = false;

                for earlierLayer = 1:layerIndex
                    if ~any(pending & taskLayers(:, 1) <= earlierLayer & taskLayers(:, 2) >= earlierLayer)
                        provider.unstageLayer(earlierLayer);
                    end
                end
            end
        end

        function [finishedTasks, doneTasks, cancelled] = runTasks(tasks, pool, wb, doneTasks, totalTasks, finishedTasks, progressFile, progress)
            % RUNTASKS - Run saveStreamResumable's tasks, record each finished one, show progress, honour Cancel.
            %
            % ``progress`` (struct: ``message``, ``workers``, ``runTimer``,
            % ``stage``, ``stageTimer``, ``stageDone``, ``doneSeconds``,
            % ``stageTotal``, ``then``) drives the text of ``wb``, four lines:
            % ``message``; the stage, its parts done and where they run
            % (``workers``, 0 for the client); the time since the run started and
            % the time left of the stage; ``Next:`` and ``then``, when not empty.
            % The time left is the stage time projected from the parts finished
            % (``doneSeconds``, the stage time when the last one finished) minus
            % its time so far, so it counts down between parts. The projection
            % counts rounds of ``workers`` parts, not parts: a pool of 12 finishes
            % its first 12 parts at about the same time, so the time of the first
            % part times 21 parts would overstate a 21-part stage ~10x, while
            % ``doneSeconds / ceil(stageDone / workers) x ceil(stageTotal / workers)``
            % is right from the first part on; with ``workers`` 0 or 1 it is the
            % plain time per part x parts. It is shown once a part has finished:
            % before that there is nothing to project from. An optional
            % ``progress.estimate`` (``timer``, ``done``, ``total``,
            % ``doneSeconds``, ``perTask``) replaces the stage's parts in the
            % projection when its ``total`` > 0: units of a stage longer than
            % these tasks (``runStagedLevel0``: the copy blocks and level-0 tasks
            % of all layers), ``done`` growing by ``perTask`` per finished task.
            % An optional ``progress.note`` is shown as a line of its own below the
            % times. A task with ``record`` false (a copy block) is neither added
            % to ``finishedTasks`` nor logged, and in a call that also has recorded
            % tasks it is not counted as a part of the stage. The text is written after each task and, with a pool,
            % every half second while waiting for one; without a pool the client
            % computes the task itself and the text stands still meanwhile.
            % Level 0 and the coarser levels are separate stages, because their
            % parts cost differently: a level-0 part reads and processes the
            % source (36 source voxels per written one when resampling to 1/6),
            % a coarser part halves a band of level data written already, which
            % the saver sizes alike for every level. Measured 2026-11-13: the
            % coarser levels were 2-9 % of a resampling run, so a time left
            % counting all parts alike would be far off during level 0. With a
            % pool the parts finish in parallel and are counted as they are
            % collected, so the time per part is the throughput of the pool.
            % ``tasks`` is a struct array with ``key``, ``label``, ``function``,
            % ``numberOfOutputs`` and ``arguments``. With a pool all tasks are
            % submitted at once and collected in order, each future polled so
            % Cancel stays responsive; without a pool they run one by one on the
            % client, Cancel checked between them. A finished task goes into
            % ``finishedTasks`` (key -> largest value returned, 0 when the task
            % returns nothing) and is appended to ``progressFile`` as
            % ``<key> <value>`` - recorded only after it finished, so a resume
            % never skips unwritten data. On Cancel the remaining futures are
            % cancelled and ``cancelled`` is true. A failed task cancels the rest,
            % closes ``wb`` and raises ``io:Zarr3Saver:taskFailed`` with its label
            % (level, Z range).
            cancelled = false;
            if isempty(tasks); return; end
            % a call mixing recorded tasks with unrecorded ones (copy blocks) counts
            % only the recorded ones as parts of the stage shown
            anyRecorded = ~isfield(tasks, 'record') || any([tasks.record]);
            showProgress();
            futures = parallel.FevalFuture.empty;
            if ~isempty(pool)
                for taskIndex = 1:numel(tasks)
                    futures(taskIndex) = parfeval(pool, tasks(taskIndex).function, ...
                        tasks(taskIndex).numberOfOutputs, tasks(taskIndex).arguments{:});
                end
            end

            for taskIndex = 1:numel(tasks)
                task = tasks(taskIndex);
                largestValue = 0;
                if isempty(pool)
                    drawnow limitrate;
                    if ~isempty(wb) && wb.CancelRequested; cancelled = true; return; end
                    try
                        if task.numberOfOutputs > 0
                            largestValue = task.function(task.arguments{:});
                        else
                            task.function(task.arguments{:});
                        end
                    catch err
                        if ~isempty(wb); delete(wb); end
                        error('io:Zarr3Saver:taskFailed', 'Writing %s failed: %s', task.label, err.message);
                    end
                else
                    while ~wait(futures(taskIndex), 'finished', 0.5)
                        showProgress();     % the clock runs on while the workers compute
                        drawnow limitrate;
                        if ~isempty(wb) && wb.CancelRequested; break; end
                    end
                    if ~isempty(wb) && wb.CancelRequested
                        cancel(futures);
                        cancelled = true;
                        return;
                    end
                    if ~isempty(futures(taskIndex).Error)
                        cancel(futures);
                        if ~isempty(wb); delete(wb); end
                        error('io:Zarr3Saver:taskFailed', 'Writing %s failed: %s', ...
                            task.label, futures(taskIndex).Error.message);
                    end
                    if task.numberOfOutputs > 0; largestValue = fetchOutputs(futures(taskIndex)); end
                end

                isRecorded = ~isfield(task, 'record') || task.record;
                if isRecorded
                    finishedTasks(string(task.key)) = largestValue;
                    fileId = fopen(progressFile, 'a');
                    fprintf(fileId, '%s %.17g\n', task.key, largestValue);
                    fclose(fileId);
                end
                doneTasks = doneTasks + 1;
                if isRecorded || ~anyRecorded
                    progress.stageDone = progress.stageDone + 1;
                    progress.doneSeconds = toc(progress.stageTimer);
                end
                if isfield(progress, 'estimate') && progress.estimate.perTask > 0
                    progress.estimate.done = progress.estimate.done + progress.estimate.perTask;
                    progress.estimate.doneSeconds = toc(progress.estimate.timer);
                end
                if ~isempty(wb); wb.Value = doneTasks / totalTasks; end
                showProgress();
            end

            function showProgress()
                % the stage, its parts, the time spent and the time left in the dialog; nested, it reads progress and wb
                if isempty(wb); return; end
                if progress.workers == 0
                    workerText = 'on this computer';
                else
                    workerText = sprintf('on %d workers', progress.workers);
                end
                message = sprintf('%s\n%s: %d of %d parts %s\nElapsed %s', progress.message, progress.stage, ...
                    progress.stageDone, progress.stageTotal, workerText, io.savers.Zarr3Saver.durationText(toc(progress.runTimer)));
                % what the time left is projected from: the stage's parts, or the units of a
                % longer stage this run is part of (runStagedLevel0: the downloads of all layers)
                [unitsDone, unitsTotal, unitsSeconds, unitsTimer] = deal(progress.stageDone, ...
                    progress.stageTotal, progress.doneSeconds, progress.stageTimer);
                if isfield(progress, 'estimate') && progress.estimate.total > 0
                    [unitsDone, unitsTotal, unitsSeconds, unitsTimer] = deal(progress.estimate.done, ...
                        progress.estimate.total, progress.estimate.doneSeconds, progress.estimate.timer);
                end
                if unitsDone > 0
                    % the pool runs up to ``workers`` parts at once: project over rounds
                    % of parts, not parts, then subtract the time so far (counts down
                    % between parts); one worker or none gives parts x time per part
                    partsAtOnce = max(1, progress.workers);
                    secondsPerRound = unitsSeconds / ceil(unitsDone / partsAtOnce);
                    secondsLeft = max(0, secondsPerRound * ceil(unitsTotal / partsAtOnce) - toc(unitsTimer));
                    message = sprintf('%s, about %s left', message, io.savers.Zarr3Saver.durationText(secondsLeft));
                end
                if isfield(progress, 'note') && ~isempty(progress.note); message = sprintf('%s\n%s', message, progress.note); end
                if ~isempty(progress.then); message = sprintf('%s\nNext: %s', message, progress.then); end
                wb.Message = message;
            end
        end

        function text = durationText(seconds)
            % DURATIONTEXT - ``h:mm:ss`` of a number of seconds, hours past 24 counted on (``27:05:00``).
            text = char(duration(0, 0, round(seconds), 'Format', 'hh:mm:ss'));
            if startsWith(text, '0') && numel(text) > 7; text = text(2:end); end   % 0:42:10, not 00:42:10
        end

        function xySlice = reduceSliceXY(previousOutput, sourceSlice, Yl, Xl, cumZFactor, downsampleMethod, relXY)
            % REDUCESLICEXY - XY step of saveStream's level cascade: one output slice of a level's source level to the level.
            %
            % ``previousOutput`` is the output slice of the source level: the level
            % above, or an earlier one for the isotropic level (``relXY`` is the
            % step from it, default 2). The interpolating methods resize it by
            % exactly ``1 / relXY`` - for 2 the ``2^k`` scale of the
            % metadata, see ``buildLevelBand``. ``'mode'``/``'median'`` reduce
            % blocks of ``sourceSlice`` (the full-resolution slice), for a level
            % that keeps the full Z (``cumZFactor == 1``, as ``writeDirectSlab``).
            % A ``'mode'``/``'median'`` level that reduces Z is built from blocks of
            % level 0 after the slices (``buildBlockReducedLevel``) and raises
            % ``Zarr3Saver:blockReducedLevel`` here.
            if nargin < 7 || isempty(relXY); relXY = 2; end
            if ~ismember(downsampleMethod, {'mode', 'median'})
                xySlice = io.savers.Zarr3Saver.resizeXY(previousOutput, relXY, [Yl Xl], downsampleMethod);
            elseif cumZFactor == 1
                xySlice = io.savers.Zarr3Saver.blockReduce2D(sourceSlice, Yl, Xl, str2func(downsampleMethod));
            else
                error('Zarr3Saver:blockReducedLevel', ...
                    'A ''%s'' level that reduces Z is built by buildBlockReducedLevel, not from the level above.', downsampleMethod);
            end
        end

        function writeRegion(arrayPath, region, yFirst, zFirst, C)
            % WRITEREGION - Write a ``[rows X depth C]`` region at row ``yFirst``, Z ``zFirst`` with one region write.
            %
            % The region spans the full width; ``yFirst = 1`` and all rows write a
            % whole slab.
            [rows, columns, depth, ~] = size(region);
            bbox = [yFirst yFirst+rows; 1 columns+1; zFirst zFirst+depth];
            if C > 1
                bbox = [bbox; 1 C+1];
            else
                region = reshape(region, rows, columns, depth);
            end
            io.zarr.Array(arrayPath).write(region, bbox);
        end

        function attrStruct = addBoundingBox(attrStruct, metadata)
            % ADDBOUNDINGBOX - add the dataset bounding box to freshly built group attributes.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      attrStruct = io.savers.Zarr3Saver.addBoundingBox(attrStruct, metadata)
            %
            % Shared by ``save`` and ``saveStream`` so every store MIB writes keeps
            % the source bounding box, whatever the caller and zarr format.
            % ``patchMetadata`` does the same for an existing store, but reads
            % ``zarr.json`` directly and so cannot reach a v2 store.
            % Writes the same two entries as ``patchMetadata``:
            %
            %   - ``mibBoundingBox`` - ``[xmin xmax ymin ymax zmin zmax]``, the MIB
            %     round-trip value the zarr loaders apply over anything derived
            %     from the transforms
            %   - a ``translation`` transform appended to every pyramid level, with
            %     the bounding-box origin on the y/x/z axes and 0 on c/t, for
            %     other OME-Zarr readers. As in ``patchMetadata`` the translation
            %     is the same for all levels.
            %
            % Input Arguments:
            %   - **attrStruct** - struct with ``.multiscales = {ms}``, ``ms.axes``
            %     starting ``y, x, z`` and ``ms.datasets`` a cell of structs whose
            %     ``coordinateTransformations`` is a cell holding the scale
            %   - **metadata** - saver metadata; nothing is added unless
            %     ``metadata.boundingBox`` has 6 finite values
            %
            % Output Arguments:
            %   - **attrStruct** - the input with the translations and
            %     ``mibBoundingBox`` added
            if ~isstruct(metadata) || ~isfield(metadata, 'boundingBox') || ...
                    numel(metadata.boundingBox) ~= 6 || ~all(isfinite(metadata.boundingBox))
                return;
            end
            boundingBox = reshape(double(metadata.boundingBox), 1, 6);
            ms = attrStruct.multiscales{1};
            translationVec = zeros(1, numel(ms.axes));
            translationVec(1:3) = [boundingBox(3), boundingBox(1), boundingBox(5)];   % axes y, x, z (, c, t)
            translationSt = struct('type', 'translation', 'translation', translationVec);
            for levelIdx = 1:numel(ms.datasets)
                ms.datasets{levelIdx}.coordinateTransformations{end+1} = translationSt;
            end
            attrStruct.multiscales = {ms};
            attrStruct.mibBoundingBox = boundingBox;
        end

        function writeStreamBatch(arr, batchCell, zStart, tPos, C, T, Yl, Xl, imgClass)
            % WRITESTREAMBATCH - write a run of consecutive Z-slices to a zarr array in one region write.
            %
            % ``batchCell`` holds 1..chunkZ XY slices (each ``[Yl Xl]`` or ``[Yl Xl C]``),
            % starting at 1-based Z index ``zStart``. Writing them together (rather than
            % one ``arr.write`` call per slice) keeps each touched chunk to a single
            % decompress/recompress cycle instead of one per Z-slice it contains.
            nZ = numel(batchCell);
            batchData = zeros(Yl, Xl, nZ, C, imgClass);
            for i = 1:nZ
                batchData(:,:,i,:) = reshape(cast(batchCell{i}, imgClass), Yl, Xl, 1, C);
            end
            if C == 1; batchData = reshape(batchData, Yl, Xl, nZ); end
            if T > 1
                batchData = reshape(batchData, [size(batchData, 1:max(3, ndims(batchData))), 1]);
            end
            bbox = [1 Yl+1; 1 Xl+1; zStart zStart+nZ];
            if C > 1; bbox = [bbox; 1 C+1]; end
            if T > 1; bbox = [bbox; tPos tPos+1]; end
            arr.write(batchData, bbox);
        end

        function result = reduceZBuffer(bufferCell, method, imgClass, Yl, Xl, C)
            % REDUCEZBUFFER - collapse a cell array of Z-slices into one output slice.
            %
            % 'mode'   - majority vote per spatial position (for categorical labels).
            % 'median' - median per spatial position (noise-robust, for images).
            % 'max'    - maximum per spatial position (max pooling).
            % 'nearest' - one slice of the group, never a blend: slice
            %            ``ceil((n + 1) / 2)`` of ``n``, the slice ``imresize3`` with
            %            ``'nearest'`` picks along Z (the second of a pair, the only
            %            one of a trailing single slice). Label values are material
            %            indices, so averaging them invents indices: the mean of
            %            label 2018 and background 0 is label 1009, which drew a
            %            false object around every boundary in Z.
            % All other methods - arithmetic mean cast to imgClass.
            if strcmp(method, 'nearest')
                result = cast(bufferCell{ceil((numel(bufferCell) + 1) / 2)}, imgClass);
            elseif strcmp(method, 'max')
                result = bufferCell{1};
                for k = 2:numel(bufferCell)
                    result = max(result, bufferCell{k});
                end
                result = cast(result, imgClass);
            elseif ismember(method, {'mode', 'median'})
                stacked   = cat(4, bufferCell{:});          % [Yl Xl C nAccum]
                flat      = reshape(stacked, [], numel(bufferCell));
                reduceFcn = str2func(method);
                result    = cast(reshape(reduceFcn(flat, 2), Yl, Xl, C), imgClass);
            else
                accumulated = double(bufferCell{1});
                for k = 2:numel(bufferCell)
                    accumulated = accumulated + double(bufferCell{k});
                end
                result = cast(accumulated / numel(bufferCell), imgClass);
            end
        end

        function sc = extractScaleVec(ct, nAxes)
            % EXTRACTSCALEVEC - Extract scale vector from a coordinateTransformations value.
            % ct may be a struct, struct array, or cell array.
            % Returns a right-aligned [1 x nAxes] row vector; defaults to ones.
            sc = [];
            try
                if isstruct(ct) && ~isempty(ct)
                    for k = 1:numel(ct)
                        if isfield(ct(k), 'scale') && strcmp(ct(k).type, 'scale')
                            sc = ct(k).scale; break;
                        end
                    end
                elseif iscell(ct)
                    for k = 1:numel(ct)
                        entry = ct{k};
                        if isfield(entry, 'type') && strcmp(entry.type, 'scale')
                            sc = entry.scale; break;
                        end
                    end
                end
                if isempty(sc); sc = ones(1, nAxes); return; end
                if iscell(sc); sc = cell2mat(sc(:)'); else; sc = double(sc(:)'); end
                nSc = numel(sc);
                if nSc == nAxes
                    % already aligned
                elseif nSc < nAxes
                    padded = ones(1, nAxes);
                    padded(end - nSc + 1 : end) = sc;
                    sc = padded;
                else
                    sc = sc(end - nAxes + 1 : end);
                end
            catch
                sc = ones(1, nAxes);
            end
        end
    end
end
