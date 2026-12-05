classdef FilteredSliceProvider < io.savers.SliceProvider
% FILTEREDSLICEPROVIDER - SliceProvider that streams a processed pyramid level of a BigData image.
%
% Reads a band of rows of one pyramid level of an image, widened by a halo,
% passes it to a block function (a filter, an arithmetic expression...), and
% returns the band with the halo cropped. Fed to
% ``io.savers.Zarr3Saver.saveStreamResumable`` with ``BandHeight``, it writes
% the processed level as a new pyramid while holding only one band of rows in
% memory, so a whole-slide image is processed at full resolution.
%
% **The halo.** A neighbourhood filter computed on a band differs from the
% same filter on the whole slice near the band's top and bottom edges, because
% it pads there instead of seeing the next rows. Reading ``HaloYX`` extra rows
% on each side and dropping them makes the band equal the whole-slice result
% when the halo covers the filter support (``ceil(3*sigma)`` for a Gaussian,
% the strel radius for a morphological operation). Rows are read across the
% full width of the level, so no halo is needed in X. At the image border the
% band is not widened and the filter pads as it would on the whole slice.
% ``HaloZ`` does the same for 3D block functions: slice ``z`` is computed from
% slices ``z-HaloZ .. z+HaloZ`` (clamped to the stack) and only slice ``z`` is
% kept, so every slice is read ``2*HaloZ+1`` times.
%
% **Block function contract.** ``out = BlockFunction(block)``:
%
%   - ``HaloZ == 0`` (2D): ``block`` is ``[rows width colors]``, ``out`` must
%     be ``[rows width outColors]``
%   - ``HaloZ > 0`` (3D): ``block`` is ``[rows width depth colors]``, ``out``
%     must be ``[rows width depth outColors]``
%
% A block function with exactly **two** inputs is called as
% ``out = BlockFunction(block, z)``, with ``z`` the level slice the band belongs
% to (the centre slice for a 3D function). Tools whose parameters differ per
% slice use it, e.g. a threshold or a normalization computed for each slice by
% ``utils.bigdata.sampleStripes``. A block function with exactly **three** inputs
% is called as ``out = BlockFunction(block, z, firstRow)``, with ``firstRow``
% the level row of the first row of ``block`` (its halo included), for tools
% whose result depends on the position: a map computed on a coarser level and
% interpolated to the band, a pyramid aligned to the whole slice, a random field
% generated per row. Any other number of inputs gets ``block`` only, so pass a
% function of more inputs through an anonymous wrapper.
%
% ``out`` may change the class and the number of colour channels; both are
% found by running the function once on the first rows of slice 1 in the
% constructor, so it must accept a block of any height. Whole slices are never
% read by the constructor (``io.savers.MibImageSliceProvider`` probes a whole
% slice, which at level 1 of a whole-slide image does not fit in memory).
%
% **Coordinates.** ``getData`` takes ``options.y/x/z`` in full-resolution
% coordinates and maps them to level ``L`` with ``ceil(v / scale)``. Level rows
% ``a..b`` are therefore requested as full-resolution ``(a-1)*scale+1 ..
% b*scale``, which maps back to exactly ``a..b`` for any scale >= 1, integer or
% not.
%
% **Region.** ``Region = [yFirst yLast xFirst xLast]`` (level pixels) makes
% the provider stream that box only: ``SliceSize`` is the box, and rows and
% slices are counted from its top. The halo is then read in X as well, up to
% ``HaloYX`` columns on either side of the box (clamped to the level), and
% dropped with the Y halo, so a neighbourhood filter gives inside the box what
% it gives on the whole level. A block function of three inputs depends on
% the position and gets the full width of the level (``firstRow`` stays a
% level row), and the box columns are cut from its result. ``RegionMask``,
% a logical ``[boxHeight boxWidth]``, keeps the source values where it is
% false (a non-rectangular ROI): the result must then have the class and the
% channels of the source read, or the constructor errors
% (``io:FilteredSliceProvider:regionMaskResult``).
%
% **Slice range.** ``SliceRange = [first last]`` (level slices) streams those
% slices only: ``NumSlices`` is the range, and slice ``z`` of ``getSlice`` /
% ``getSliceRows`` is level slice ``first + z - 1``. The ``z`` given to a block
% function of two or three inputs is the level slice, as without a range. The
% Z halo of a 3D function is read beyond the range, clamped to the level, as
% the Y/X halo is beyond the ``Region``. ``core.MibDataset.cropToBigData``
% uses ``Region`` and ``SliceRange`` with an identity function to stream a crop.
%
% **Time point.** One time point is streamed, ``TimePoint`` (default 1); the
% reads ask for it explicitly, since ``getData`` without ``t`` returns every
% time point of the store.
%
% **Parallel writing.** The provider can be sent to the workers of a process
% pool (``saveStreamResumable`` with a pool, ``parallel.pool.Constant``). The
% image handle with its open readers is ``Transient`` and is not serialised:
% the provider keeps the store path, and its first read on a worker opens the
% store again with the loader of its format (``io.loaders.Zarr2VirtualSetupLoader``
% for a zarr v2 store such as a remote OpenOrganelle image, otherwise
% ``io.loaders.Zarr3VirtualSetupLoader``), so every worker
% reads with its own readers and chunk cache. The block function is
% serialised with what it captured; it must not capture a handle that cannot
% be (a controller, a figure). A provider captured by a block function (a
% coarser level read for a guide) is reopened the same way. The constructor's
% probe is not repeated on the worker.
%
% See also: io.savers.SliceProvider, io.savers.MibImageSliceProvider,
% io.savers.Zarr3Saver.saveStreamResumable, utils.bigdata.processImageToStore
%
% **Example** - Gaussian of level 1 of a BigData image, written in bands:
%
%   .. code-block:: matlab
%
%      img = mibModel.I{mibModel.getActiveId()}.image;   % core.MibBigDataImage
%      gaussian = @(block) imgaussfilt(block, 2);
%      provider = io.savers.FilteredSliceProvider(img, 1, [], gaussian, HaloYX = 6);
%      rows = provider.getSliceRows(1, 1, 512);           % first 512 rows of slice 1

    properties
        SupportsRowReads = true   % getSliceRows returns rows identical to getSlice
    end

    properties (SetAccess = private)
        Level        (1,1) double = 1     % 1-based pyramid level that is read
        HaloYX       (1,1) double = 0     % rows read above and below each band
        HaloZ        (1,1) double = 0     % slices read before and after each slice (3D)
    end

    properties (Access = private, Transient)
        Source                            % core.MibVirtualImage subclass with a pyramid; [] on a pool worker until the first read
        ReadAheadBlock = []               % source block read by readAhead, [y x z c]
        ReadAheadBox = []                 % its [rowFirst rowLast columnFirst columnLast zFirst zLast], level pixels
        StagingArray = []                 % io.zarr.Array of the staged copy, opened on first use
    end

    properties (SetAccess = private)
        StagingPath  char = ''            % local copy of a remote source being read, '' = read the source (see stagingPlan)
    end

    properties (Access = private)
        SourcePath   char = ''            % store of Source, opened again on a pool worker
        ColChannel = []                   % colour channels to read, [] = all
        BlockFunction                     % function handle, see the class help
        BlockInputs (1,1) double = 1          % 1: BlockFunction(block), 2: (block, z), 3: (block, z, firstRow)
        ScaleYXZ     (1,3) double = [1 1 1]   % full-resolution pixels per level pixel
        FullWidth    (1,1) double = 1     % width of level 1, the x range of a full-width read
        LevelSize    (1,2) double = [1 1] % [height width] of the level
        Region       (1,4) double = [1 1 1 1]   % [yFirst yLast xFirst xLast] of the streamed box, level pixels
        RegionMask   = []                 % logical box mask, [] = the whole box; false keeps the source
        SliceRange   (1,2) double = [1 1] % [first last] level slices that are streamed
        LevelDepth   (1,1) double = 1     % slices of the level, the clamp of the Z halo
        TimePoint    (1,1) double = 1     % time point that is read
        SourceChunkYXZ  (1,3) double = [0 0 0]   % chunk of the read level, level voxels; 0 = unknown
        SourceOriginYXZ (1,3) double = [1 1 1]   % first voxel of the dataset in the level array (a store opened as a region)
        SourceDataClass char = 'uint8'    % class of the source reads
        SourceChannels  (1,1) double = 1  % channels of the source reads
        StagingLayers double = zeros(0, 2)   % [first last] level slices of each source chunk layer to copy
        StagingRows    (1,2) double = [1 1]  % level rows of the copy, halo included, aligned to source chunks
        StagingColumns (1,2) double = [1 1]  % level columns of the copy
        StagingChunkZ  (1,1) double = 1      % chunk depth of the copy, divides the source chunk depth
    end

    methods
        function obj = FilteredSliceProvider(source, level, colChannel, blockFunction, options)
            % FILTEREDSLICEPROVIDER - Build a processed reader for one pyramid level.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       provider = io.savers.FilteredSliceProvider(source, level, colChannel, blockFunction)
            %       provider = io.savers.FilteredSliceProvider(..., HaloYX = 6, HaloZ = 0)
            %
            % Input Arguments:
            %   - **source** - image with a ``pyramid`` (``core.MibBigDataImage``,
            %     ``core.MibVirtualImage`` of a zarr store); read with
            %     ``getData('image', 3, colChannel, options)``
            %   - **level** - [double] 1-based pyramid level (1 = full resolution)
            %   - **colChannel** - colour channels to read, ``[]`` = all
            %   - **blockFunction** - function handle ``out = f(block)``, see the class help
            %   - **options.HaloYX** - [double] rows of halo above and below each band, default 0
            %   - **options.HaloZ** - [double] slices of halo for a 3D function, default 0 (2D)
            %   - **options.Region** - ``[yFirst yLast xFirst xLast]`` box of the level to
            %     stream, default ``[]`` (the whole level); see the class help
            %   - **options.RegionMask** - logical ``[boxHeight boxWidth]``, default ``[]``
            %     (the whole box); false pixels keep the source values
            %   - **options.SliceRange** - ``[first last]`` level slices to stream,
            %     default ``[]`` (all slices); see the class help
            %   - **options.TimePoint** - [double] time point to read, default 1
            arguments
                source
                level (1,1) double {mustBeInteger, mustBePositive}
                colChannel
                blockFunction (1,1) function_handle
                options.HaloYX (1,1) double {mustBeInteger, mustBeNonnegative} = 0
                options.HaloZ (1,1) double {mustBeInteger, mustBeNonnegative} = 0
                options.Region double = []
                options.RegionMask = []
                options.SliceRange double = []
                options.TimePoint (1,1) double {mustBeInteger, mustBePositive} = 1
            end
            levelSizes = source.pyramid.levelImageSizes;   % [N x 3] Y X Z
            if level > size(levelSizes, 1)
                error('io:FilteredSliceProvider:wrongLevel', ...
                    'Level %d requested, the image has %d pyramid levels.', level, size(levelSizes, 1));
            end
            obj.Source        = source;
            obj.SourcePath    = char(source.filename);
            obj.Level         = level;
            obj.ColChannel    = colChannel;
            obj.BlockFunction = blockFunction;
            obj.BlockInputs = 1;
            if any(nargin(blockFunction) == [2 3]); obj.BlockInputs = nargin(blockFunction); end
            obj.HaloYX        = options.HaloYX;
            obj.HaloZ         = options.HaloZ;
            obj.ScaleYXZ      = source.pyramid.levelScaleFactors(level, :);
            obj.FullWidth     = levelSizes(1, 2);

            obj.LevelSize = levelSizes(level, 1:2);
            region = options.Region;
            if isempty(region); region = [1 obj.LevelSize(1) 1 obj.LevelSize(2)]; end
            if numel(region) ~= 4 || any(region ~= round(region)) || region(1) < 1 || region(3) < 1 || ...
                    region(2) > obj.LevelSize(1) || region(4) > obj.LevelSize(2) || region(2) < region(1) || region(4) < region(3)
                error('io:FilteredSliceProvider:wrongRegion', ...
                    'The region [%s] is not a box inside level %d of %d x %d px (Y x X).', ...
                    num2str(region(:)'), level, obj.LevelSize(1), obj.LevelSize(2));
            end
            obj.Region = region(:)';
            height = region(2) - region(1) + 1;
            width  = region(4) - region(3) + 1;
            obj.LevelDepth = levelSizes(level, 3);
            sliceRange = options.SliceRange;
            if isempty(sliceRange); sliceRange = [1 obj.LevelDepth]; end
            if numel(sliceRange) ~= 2 || any(sliceRange ~= round(sliceRange)) || sliceRange(1) < 1 || ...
                    sliceRange(2) > obj.LevelDepth || sliceRange(2) < sliceRange(1)
                error('io:FilteredSliceProvider:wrongSliceRange', ...
                    'The slice range [%s] is not inside the %d slices of level %d.', ...
                    num2str(sliceRange(:)'), obj.LevelDepth, level);
            end
            obj.SliceRange = sliceRange(:)';
            if options.TimePoint > source.time
                error('io:FilteredSliceProvider:wrongTimePoint', ...
                    'Time point %d requested, the image has %d.', options.TimePoint, source.time);
            end
            obj.TimePoint = options.TimePoint;
            depth  = sliceRange(2) - sliceRange(1) + 1;

            % the chunk grid of the read level, which stagingPlan aligns to
            obj.SourceDataClass = source.dataClass;
            obj.SourceChannels = numel(colChannel);
            if isempty(colChannel); obj.SourceChannels = source.colors; end
            pyramid = source.pyramid;
            if isfield(pyramid, 'chunkSizes') && isfield(pyramid, 'axisOrder') && ~isempty(pyramid.axisOrder)
                levelChunk = [];
                if iscell(pyramid.chunkSizes) && numel(pyramid.chunkSizes) >= level
                    levelChunk = double(pyramid.chunkSizes{level});
                elseif isnumeric(pyramid.chunkSizes) && size(pyramid.chunkSizes, 1) >= level
                    levelChunk = double(pyramid.chunkSizes(level, :));
                end
                axisOrder = pyramid.axisOrder;
                if iscell(axisOrder); axisOrder = axisOrder{min(level, numel(axisOrder))}; end
                axisOrder = lower(char(axisOrder));
                if numel(levelChunk) == numel(axisOrder) && all(ismember('yxz', axisOrder))
                    obj.SourceChunkYXZ = levelChunk([find(axisOrder == 'y', 1), find(axisOrder == 'x', 1), ...
                        find(axisOrder == 'z', 1)]);
                end
            end
            if isfield(pyramid, 'levelRegionOrigins') && size(pyramid.levelRegionOrigins, 1) >= level
                obj.SourceOriginYXZ = double(pyramid.levelRegionOrigins(level, :));
            end
            if ~isempty(options.RegionMask) && ~isequal(size(options.RegionMask), [height width])
                error('io:FilteredSliceProvider:wrongRegion', 'The region mask is %d x %d, the region %d x %d.', ...
                    size(options.RegionMask, 1), size(options.RegionMask, 2), height, width);
            end
            if ~isempty(options.RegionMask) && ~all(options.RegionMask(:))
                obj.RegionMask = logical(options.RegionMask);
            end
            obj.SliceSize = [height width];
            obj.NumSlices = depth;
            obj.NumFrames = 1;

            % the class and channels of the result: run the function on a few rows
            if ~isempty(obj.RegionMask)
                mask = obj.RegionMask;
                obj.RegionMask = [];      % the probe returns the result unblended
                probe = obj.processRows(1, 1, min(height, 8));
                obj.RegionMask = mask;
                sourceChannels = numel(colChannel);
                if isempty(colChannel); sourceChannels = source.colors; end
                if size(probe, 3) ~= sourceChannels || ~strcmp(class(probe), source.dataClass)
                    error('io:FilteredSliceProvider:regionMaskResult', ...
                        ['The result has %d channel(s) of %s, the image %d of %s; a ROI that is not a rectangle ' ...
                         'needs the channels and class of the image, as its pixels outside the ROI keep the image.'], ...
                        size(probe, 3), class(probe), sourceChannels, source.dataClass);
                end
            else
                probe = obj.processRows(1, 1, min(height, 8));
            end
            obj.DataClass   = class(probe);
            obj.NumChannels = size(probe, 3);
            obj.OutputSize  = [height, width, depth, obj.NumChannels, 1];
        end

        function slice = getSlice(obj, z, ~)
            % GETSLICE - Return processed slice z ``[height width colors]``.
            slice = obj.getSliceRows(z, 1, obj.SliceSize(1));
        end

        function rows = getSliceRows(obj, z, rowFirst, rowLast)
            % GETSLICEROWS - Return processed rows rowFirst..rowLast of slice z ``[rows width colors]``.
            rows = obj.processRows(z, rowFirst, rowLast);
            if ~isa(rows, obj.DataClass)
                error('io:FilteredSliceProvider:classChanged', ...
                    'The block function returned %s for slice %d, rows %d-%d, but %s for the first rows.', ...
                    class(rows), z, rowFirst, rowLast, obj.DataClass);
            end
        end

        function readAhead(obj, zFirst, zLast, rowFirst, rowLast)
            % READAHEAD - Read the source of slices zFirst..zLast, rows rowFirst..rowLast in one request.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       provider.readAhead(zFirst, zLast, rowFirst, rowLast)
            %       provider.readAhead()     % release the block
            %
            % ``getSliceRows`` reads one slice per request, and a request costs
            % whole chunks: a store chunked 128 deep (OpenOrganelle EM) sends 128
            % slices to deliver one, and when the band is larger than the chunk
            % cache (``io.zarr.ChunkCache``) the next slice downloads the same
            % chunks again. A writer that is about to ask for consecutive slices of
            % one band (``Zarr3Saver.writeLevel0Band``, ``writeDirectSlab``) calls
            % this first; the slices it then asks for, with the same rows, are cut
            % from the block, so the chunks of the slab are fetched once instead of
            % once per slice. Measured on ``jrc_mus-liver-7`` over S3: a 3-slice
            % crop of the full 9650 x 9700 plane downloaded ~22 GB slice by slice.
            %
            % The block holds the halo too (rows, columns and slices as
            % ``getSliceRows`` reads them), so the processed result is identical to
            % reading slice by slice; a request it does not cover is read as
            % before. Memory is one source block of the band, ``(rows + 2 *
            % HaloYX) x width x (slices + 2 * HaloZ) x colors``. The block is
            % ``Transient``: it is never sent to a pool worker with the provider.
            %
            % Input Arguments:
            %   - **zFirst**, **zLast** - slices, counted from the first of ``SliceRange``
            %   - **rowFirst**, **rowLast** - rows, counted from the top of ``Region``
            %   - no arguments - drop the block
            obj.ReadAheadBlock = [];
            obj.ReadAheadBox = [];
            if nargin < 2; return; end
            [readFirst, readLast, columnFirst, columnLast] = obj.readWindow(rowFirst, rowLast);
            sliceFirst = max(1, obj.SliceRange(1) + zFirst - 1 - obj.HaloZ);
            sliceLast  = min(obj.LevelDepth, obj.SliceRange(1) + zLast - 1 + obj.HaloZ);
            obj.ReadAheadBlock = obj.readSource(readFirst, readLast, columnFirst, columnLast, sliceFirst, sliceLast);
            obj.ReadAheadBox = [readFirst readLast columnFirst columnLast sliceFirst sliceLast];
        end

        function plan = stagingPlan(obj, slabDepth, numberOfWorkers)
            % STAGINGPLAN - How a remote source would be copied locally, layer by layer; [] when it is not worth it.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       plan = provider.stagingPlan(slabDepth)
            %       plan = provider.stagingPlan(slabDepth, numberOfWorkers)
            %
            % A remote store sends whole chunks, and the writer asks for
            % ``slabDepth`` slices at a time (one output slab, see ``readAhead``).
            % A source chunk that feeds several slabs is downloaded once per slab:
            % 8 times for OpenOrganelle EM (chunked 128 deep) written in 16-deep
            % slabs, and twice when the slabs are as deep as the chunks but off
            % their grid in Z (a crop from slice 1416 of a store whose layers start
            % at 1409, 1537, ...: every 128-slice slab straddles two layers), or
            % when a Z halo reaches across a layer boundary.
            % ``io.savers.Zarr3Saver.saveStreamResumable`` instead copies each
            % *chunk layer* of the source (the slices one row of chunks spans in Z)
            % once into a local zarr array, writes the slabs of that layer from the
            % copy, and deletes it: every chunk is downloaded exactly once, memory
            % stays one band, the disk holds at most the layers one slab reads.
            % When every layer feeds at most one slab - slabs a multiple of the
            % chunk depth and on its grid, or a single slab - the direct read
            % (``readAhead``) already downloads each chunk once and no plan is made.
            %
            % Only the voxels the provider reads are copied: the slices of
            % ``SliceRange`` with the Z halo, the rows and columns of ``Region``
            % with the halo, each widened to whole source chunks so no chunk is
            % fetched twice. A store opened as a region (``levelRegionOrigins``)
            % keeps its chunk grid; the copy is indexed like the source array.
            %
            % Input Arguments:
            %   - **slabDepth** - [double] slices the writer reads at a time
            %   - **numberOfWorkers** - *(optional)* [double] workers that copy a
            %     layer at once, default 1: a layer is split into at least this many
            %     blocks (whole chunk rows permitting), else a crop narrower than
            %     256 MB per layer would be one block, downloaded by one worker
            %     while the rest wait
            %
            % Output Arguments:
            %   - **plan** - ``[]`` for a local source, an unknown chunk grid or
            %     when no source layer feeds more than one slab; otherwise a struct:
            %
            %     - ``.layers`` - ``[n x 2]`` first and last level slice of each layer
            %     - ``.rowBlocks`` - ``[m x 2]`` level rows of the copy tasks of a
            %       layer, whole source chunk rows, ~256 MB of source each
            %     - ``.columns`` - ``[first last]`` level columns of the copy
            if nargin < 3; numberOfWorkers = 1; end
            numberOfWorkers = max(1, numberOfWorkers);
            plan = [];
            chunk = obj.SourceChunkYXZ;
            if ~io.RemoteStore.isRemote(obj.SourcePath) || any(chunk <= 0); return; end
            origin = obj.SourceOriginYXZ;

            % dataset slice d is array slice d + origin - 1; chunk layer L (0-based)
            % holds array slices L*c+1 .. (L+1)*c, i.e. dataset L*c-origin+2 .. (L+1)*c-origin+1
            layerOfSlice = @(slice) floor((slice + origin(3) - 2) / chunk(3));
            neededFirst = max(1, obj.SliceRange(1) - obj.HaloZ);
            neededLast  = min(obj.LevelDepth, obj.SliceRange(2) + obj.HaloZ);
            layerIds = (layerOfSlice(neededFirst):layerOfSlice(neededLast))';

            % worth it only when some layer feeds more than one slab: chunks deeper
            % than a slab, slabs off the chunk grid in Z, or a Z halo across a boundary
            slabFirsts = obj.SliceRange(1):slabDepth:obj.SliceRange(2);
            slabLasts = min(slabFirsts + slabDepth - 1, obj.SliceRange(2));
            slabsPerLayer = zeros(numel(layerIds), 1);
            for slabIndex = 1:numel(slabFirsts)
                slabLayers = layerOfSlice(max(1, slabFirsts(slabIndex) - obj.HaloZ)): ...
                    layerOfSlice(min(obj.LevelDepth, slabLasts(slabIndex) + obj.HaloZ));
                slabsPerLayer(slabLayers - layerIds(1) + 1) = slabsPerLayer(slabLayers - layerIds(1) + 1) + 1;
            end
            if max(slabsPerLayer) <= 1; return; end

            plan.layers = [max(neededFirst, layerIds * chunk(3) - origin(3) + 2), ...
                min(neededLast, (layerIds + 1) * chunk(3) - origin(3) + 1)];

            [rowFirst, rowLast, columnFirst, columnLast] = obj.readWindow(1, obj.SliceSize(1));
            rows = alignToChunks([rowFirst rowLast], chunk(1), origin(1), obj.LevelSize(1));
            columns = alignToChunks([columnFirst columnLast], chunk(2), origin(2), obj.LevelSize(2));
            bytesPerVoxel = numel(typecast(zeros(1, obj.SourceDataClass), 'uint8'));
            bytesPerRow = chunk(3) * (columns(2) - columns(1) + 1) * obj.SourceChannels * bytesPerVoxel;
            rowsPerBlock = max(1, floor(256 * 2^20 / bytesPerRow / chunk(1))) * chunk(1);
            % at least one block per worker, so a small crop is downloaded by all of them
            numberOfChunkRows = ceil((rows(2) - rows(1) + 1) / chunk(1));
            rowsPerBlock = min(rowsPerBlock, ceil(numberOfChunkRows / numberOfWorkers) * chunk(1));
            % the first block starts on a chunk row, so every block does
            blockFirsts = (rows(1):rowsPerBlock:rows(2))';
            plan.rowBlocks = [blockFirsts, min(blockFirsts + rowsPerBlock - 1, rows(2))];
            plan.columns = columns;
        end

        function enableStaging(obj, stagingPath, plan, slabDepth)
            % ENABLESTAGING - Read from a local copy at stagingPath from now on, creating its array.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %       provider.enableStaging(stagingPath, plan, slabDepth)
            %
            % Called by the writer before the provider is sent to the workers. The
            % copy is a zarr v3 array ``[z y x c]`` indexed like the source level
            % array (dataset voxel + ``levelRegionOrigins`` - 1), chunked like the
            % source in Y and X and ``slabDepth`` deep - or the source depth when
            % ``slabDepth`` does not divide it - so no chunk of the copy spans two
            % layers and ``unstageLayer`` can delete a layer by its chunk folders.
            % An existing copy (a resumed run) is kept with its staged layers.
            % From here on every read comes from the copy and is refused for a
            % layer not marked staged (``io:FilteredSliceProvider:notStaged``):
            % a missing chunk would read as zeros.
            %
            % Input Arguments:
            %   - **stagingPath** - [char] folder of the copy
            %   - **plan** - struct from ``stagingPlan``
            %   - **slabDepth** - [double] slices the writer reads at a time
            obj.StagingPath = char(stagingPath);
            obj.StagingLayers = plan.layers;
            [rowFirst, rowLast] = deal(plan.rowBlocks(1, 1), plan.rowBlocks(end, 2));
            obj.StagingRows = [rowFirst rowLast];
            obj.StagingColumns = plan.columns;
            chunk = obj.SourceChunkYXZ;
            obj.StagingChunkZ = slabDepth;
            if mod(chunk(3), slabDepth) ~= 0; obj.StagingChunkZ = chunk(3); end
            obj.StagingArray = [];
            if ~isfile(fullfile(obj.StagingPath, 'zarr.json'))
                origin = obj.SourceOriginYXZ;
                shape = [obj.LevelDepth + origin(3) - 1, obj.LevelSize(1) + origin(1) - 1, ...
                    obj.LevelSize(2) + origin(2) - 1, obj.SourceChannels];
                ZarrArray.create(obj.StagingPath, shape, obj.SourceDataClass, ...
                    'chunkShape', [obj.StagingChunkZ, chunk(1), chunk(2), obj.SourceChannels]);
            end
        end

        function disableStaging(obj)
            % DISABLESTAGING - Read the source again; the copy on disk is left as it is.
            obj.StagingPath = '';
            obj.StagingArray = [];
        end

        function layers = layersOfSlices(obj, zFirst, zLast)
            % LAYERSOFSLICES - ``[first last]`` staged layers that slices zFirst..zLast (and their Z halo) read.
            %
            % ``zFirst``, ``zLast`` count from the first slice of ``SliceRange``.
            layers = obj.layersOfLevelSlices( ...
                max(1, obj.SliceRange(1) + zFirst - 1 - obj.HaloZ), ...
                min(obj.LevelDepth, obj.SliceRange(1) + zLast - 1 + obj.HaloZ));
            layers = layers([1 end]);
        end

        function stageBlock(obj, layerIndex, rowFirst, rowLast)
            % STAGEBLOCK - Copy rows rowFirst..rowLast of a layer from the source into the local copy.
            %
            % Runs on a pool worker (``Zarr3Saver.stageSourceBlock``). The rows are
            % whole source chunk rows (``stagingPlan``), and the read covers whole
            % chunks in Z, so each source chunk is downloaded by exactly one call.
            layer = obj.StagingLayers(layerIndex, :);
            block = obj.readSourceStore(rowFirst, rowLast, obj.StagingColumns(1), obj.StagingColumns(2), layer(1), layer(2));
            origin = obj.SourceOriginYXZ;
            box = [layer(1) + origin(3) - 1, layer(2) + origin(3); ...
                rowFirst + origin(1) - 1, rowLast + origin(1); ...
                obj.StagingColumns(1) + origin(2) - 1, obj.StagingColumns(2) + origin(2); ...
                1, obj.SourceChannels + 1];
            obj.stagingArray().write(permute(block, [3 1 2 4]), box);
        end

        function tf = isLayerStaged(obj, layerIndex)
            % ISLAYERSTAGED - True when every block of the layer was copied (markLayerStaged).
            tf = isfile(obj.layerMarker(layerIndex));
        end

        function markLayerStaged(obj, layerIndex)
            % MARKLAYERSTAGED - Record that every block of the layer is in the copy.
            fileId = fopen(obj.layerMarker(layerIndex), 'w');
            fclose(fileId);
        end

        function unstageLayer(obj, layerIndex)
            % UNSTAGELAYER - Delete the copy of a layer (its chunk folders), marker first. No error when absent.
            if isempty(obj.StagingPath); return; end
            marker = obj.layerMarker(layerIndex);
            if isfile(marker); delete(marker); end
            layer = obj.StagingLayers(layerIndex, :) + obj.SourceOriginYXZ(3) - 1;   % array slices
            for chunkIndex = floor((layer(1) - 1) / obj.StagingChunkZ):floor((layer(2) - 1) / obj.StagingChunkZ)
                chunkFolder = fullfile(obj.StagingPath, 'c', num2str(chunkIndex));
                if isfolder(chunkFolder); rmdir(chunkFolder, 's'); end
            end
        end
    end

    methods (Access = private)
        function layers = layersOfLevelSlices(obj, sliceFirst, sliceLast)
            % LAYERSOFLEVELSLICES - Indices of the staged layers overlapping level slices sliceFirst..sliceLast.
            layers = find(obj.StagingLayers(:, 2) >= sliceFirst & obj.StagingLayers(:, 1) <= sliceLast)';
            if isempty(layers)
                error('io:FilteredSliceProvider:notStaged', ...
                    'Level slices %d-%d are outside the copied source slices.', sliceFirst, sliceLast);
            end
        end

        function marker = layerMarker(obj, layerIndex)
            % LAYERMARKER - File recording that a layer is completely copied.
            marker = fullfile(obj.StagingPath, sprintf('.staged_%d', obj.StagingLayers(layerIndex, 1)));
        end

        function array = stagingArray(obj)
            % STAGINGARRAY - The local copy, opened once per process.
            if isempty(obj.StagingArray); obj.StagingArray = io.zarr.Array(obj.StagingPath); end
            array = obj.StagingArray;
        end

        function [readFirst, readLast, columnFirst, columnLast] = readWindow(obj, rowFirst, rowLast)
            % READWINDOW - Level rows and columns read for rows rowFirst..rowLast of the region, halo included.
            levelFirst = obj.Region(1) + rowFirst - 1;
            levelLast = obj.Region(1) + rowLast - 1;
            readFirst = max(1, levelFirst - obj.HaloYX);
            readLast  = min(obj.LevelSize(1), levelLast + obj.HaloYX);
            if obj.BlockInputs == 3 || isequal(obj.Region([3 4]), [1 obj.LevelSize(2)])
                % full width: a position-dependent function, or no column box
                columnFirst = 1;
                columnLast = obj.LevelSize(2);
            else
                columnFirst = max(1, obj.Region(3) - obj.HaloYX);
                columnLast = min(obj.LevelSize(2), obj.Region(4) + obj.HaloYX);
            end
        end

        function rows = processRows(obj, z, rowFirst, rowLast)
            % PROCESSROWS - Read the band with its halo, apply the function, crop the halo.
            %
            % ``rowFirst``, ``rowLast`` count from the top of the region and ``z``
            % from the first slice of the range; the reads are in level rows,
            % columns and slices. The source comes from the ``readAhead`` block
            % when it covers the read, otherwise from the store.
            z = obj.SliceRange(1) + z - 1;          % the level slice
            levelFirst = obj.Region(1) + rowFirst - 1;
            levelLast = obj.Region(1) + rowLast - 1;
            [readFirst, readLast, columnFirst, columnLast] = obj.readWindow(rowFirst, rowLast);
            zFirst = max(1, z - obj.HaloZ);
            zLast  = min(obj.LevelDepth, z + obj.HaloZ);

            box = obj.ReadAheadBox;
            if ~isempty(box) && isequal(box(1:4), [readFirst readLast columnFirst columnLast]) && ...
                    zFirst >= box(5) && zLast <= box(6)
                block = obj.ReadAheadBlock(:, :, (zFirst - box(5) + 1):(zLast - box(5) + 1), :);
            else
                block = obj.readSource(readFirst, readLast, columnFirst, columnLast, zFirst, zLast);
            end

            keepRows = (levelFirst - readFirst + 1):(levelLast - readFirst + 1);
            keepColumns = (obj.Region(3) - columnFirst + 1):(obj.Region(4) - columnFirst + 1);
            readWidth = size(block, 2);
            if obj.HaloZ == 0
                % 2D: [rows width colors]
                block = reshape(block, size(block, 1), size(block, 2), size(block, 4));
                processed = obj.applyBlockFunction(block, z, readFirst);
                if size(processed, 2) == readWidth; rows = processed(keepRows, keepColumns, :); end
                sourceRows = block(keepRows, keepColumns, :);
            else
                processed = obj.applyBlockFunction(block, z, readFirst);
                if size(processed, 2) == readWidth
                    rows = processed(keepRows, keepColumns, z - zFirst + 1, :);
                    rows = reshape(rows, numel(keepRows), size(rows, 2), size(rows, 4));
                end
                sourceRows = block(keepRows, keepColumns, z - zFirst + 1, :);
                sourceRows = reshape(sourceRows, numel(keepRows), size(sourceRows, 2), size(sourceRows, 4));
            end
            if size(processed, 2) ~= readWidth
                error('io:FilteredSliceProvider:wrongSize', ...
                    'The block function changed the width of the block from %d to %d.', ...
                    readWidth, size(processed, 2));
            end
            if ~isempty(obj.RegionMask)
                % outside a non-rectangular ROI the source stays
                outside = repmat(~obj.RegionMask(rowFirst:rowLast, :), 1, 1, size(rows, 3));
                rows(outside) = sourceRows(outside);
            end
        end

        function block = readSource(obj, readFirst, readLast, columnFirst, columnLast, zFirst, zLast)
            % READSOURCE - Read level rows, columns and slices, ``[y x z c]``: from the local copy when staging, else the source.
            if isempty(obj.StagingPath)
                block = obj.readSourceStore(readFirst, readLast, columnFirst, columnLast, zFirst, zLast);
                return;
            end
            % a chunk that was never copied reads as zeros: refuse a slice of a layer not marked staged
            for layerIndex = obj.layersOfLevelSlices(zFirst, zLast)
                if ~obj.isLayerStaged(layerIndex)
                    error('io:FilteredSliceProvider:notStaged', ...
                        'Slices %d-%d of the source are not copied yet (%s).', ...
                        obj.StagingLayers(layerIndex, 1), obj.StagingLayers(layerIndex, 2), obj.StagingPath);
                end
            end
            origin = obj.SourceOriginYXZ;
            box = [zFirst + origin(3) - 1, zLast + origin(3); ...
                readFirst + origin(1) - 1, readLast + origin(1); ...
                columnFirst + origin(2) - 1, columnLast + origin(2); ...
                1, obj.SourceChannels + 1];
            block = permute(obj.stagingArray().read(box), [2 3 1 4]);   % [z y x c] -> [y x z c]
            block = reshape(block, readLast - readFirst + 1, columnLast - columnFirst + 1, zLast - zFirst + 1, obj.SourceChannels);
        end

        function block = readSourceStore(obj, readFirst, readLast, columnFirst, columnLast, zFirst, zLast)
            % READSOURCESTORE - Read level rows, columns and slices of the source store, ``[y x z c]``.
            if isempty(obj.Source)
                % deserialised on a pool worker: the image handle is Transient, open the store again
                % with the loader of its format - a remote OME-Zarr source (OpenOrganelle) is v2
                loaderOptions = struct('datasetMode', 'BigData');
                if strcmp(io.ExtensionRegistryLoad.detectZarrFormatExtension(obj.SourcePath), 'zarr2')
                    loader = io.loaders.Zarr2VirtualSetupLoader(loaderOptions);
                else
                    loader = io.loaders.Zarr3VirtualSetupLoader(loaderOptions);
                end
                [imageInfo, files] = loader.loadMetadata({obj.SourcePath}, loaderOptions);
                [imageData, imageInfo] = loader.loadImages(files, imageInfo, loaderOptions);
                obj.Source = core.MibBigDataImage(imageData, imageInfo);
            end
            readOptions.pyramidLevel = obj.Level;
            readOptions.y = [(readFirst - 1) * obj.ScaleYXZ(1) + 1, readLast * obj.ScaleYXZ(1)];
            if columnFirst == 1 && columnLast == obj.LevelSize(2)
                readOptions.x = [1, obj.FullWidth];
            else
                readOptions.x = [(columnFirst - 1) * obj.ScaleYXZ(2) + 1, columnLast * obj.ScaleYXZ(2)];
            end
            readOptions.z = [(zFirst - 1) * obj.ScaleYXZ(3) + 1, zLast * obj.ScaleYXZ(3)];
            readOptions.t = [obj.TimePoint, obj.TimePoint];
            block = obj.Source.getData('image', 3, obj.ColChannel, readOptions);   % [y x z c]
            % getData drops trailing singleton dimensions; keep [y x z c] for the cut in processRows
            block = reshape(block, size(block, 1), size(block, 2), zLast - zFirst + 1, size(block, 4));
        end

        function processed = applyBlockFunction(obj, block, z, firstRow)
            % APPLYBLOCKFUNCTION - Call the block function with as many of (block, z, firstRow) as it takes.
            switch obj.BlockInputs
                case 3
                    processed = obj.BlockFunction(block, z, firstRow);
                case 2
                    processed = obj.BlockFunction(block, z);
                otherwise
                    processed = obj.BlockFunction(block);
            end
        end
    end
end

function range = alignToChunks(range, chunkLength, origin, levelLength)
% ALIGNTOCHUNKS - Widen a [first last] range of dataset voxels to whole chunks of the level array.
%
% Dataset voxel d is array voxel d + origin - 1; the result is clamped to the dataset.
arrayFirst = floor((range(1) + origin - 2) / chunkLength) * chunkLength + 1;
arrayLast = ceil((range(2) + origin - 1) / chunkLength) * chunkLength;
range = [max(1, arrayFirst - origin + 1), min(levelLength, arrayLast - origin + 1)];
end
