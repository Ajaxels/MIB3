classdef Zarr3VirtualSetupLoader < io.loaders.BaseImageLoader
% ZARR3VIRTUALSETUPLOADER - Setup loader for OME-Zarr v3 datasets - handles all dataset modes.
%
% This loader runs ONCE when the user opens a .zarr3 file and handles
% all three MIB3 dataset modes:
%
% Standard : loadImages() loads the full selected pyramid level into
% memory and returns pixel data.
% Virtual : loadImages() returns the zarr root path only + pyramid
% metadata; pixels are read on demand by Zarr3VirtualLoader.
% BigData : identical to Virtual mode.
%
% The dataset mode is passed via options.datasetMode (set by LoaderFactory
% from loaderInfo.mode).
%
% **Relationship to Zarr3VirtualLoader**
%
% Zarr3VirtualSetupLoader - runs ONCE when the user opens a file.
% Phase : dataset initialisation (MibModel.loadImages)
% Job : parse OME-Zarr metadata, build pyramid struct, return path.
% Reads pixels? Yes (Standard mode) / No (Virtual/BigData mode).
% Lifetime: discarded after open; implements BaseImageLoader.
% Created by: LoaderFactory (case "OmeZarr")
%
% Zarr3VirtualLoader - runs on EVERY slice request during the session.
% Phase : on-demand pixel reading (MibVirtualImage.getDataZarr)
% Job : read sub-region via ZarrArray.read(bbox).
% Reads pixels? Yes.
% Lifetime: cached in MibVirtualImage.loaders{1} for the session.
% Created by: MibVirtualImage.getDataZarr / getOrCreateLoader
%
%
% Supported formats:
%
% - OME-Zarr v3 (zarr.json metadata) - local folders and HTTP/HTTPS URLs
% - Single-array zarr v3 (no multiscales metadata) - treated as 1 level
% - Nested containers where the image group sits below the selected root
%   (label containers, MoBIE / OpenOrganelle style trees). Local roots are
%   searched recursively; when several image groups are found the user picks
%   one, and ``options.ZarrGroupPath`` skips the dialog in batch mode.
% - NOT zarr v2 (.zattrs / .zgroup) - clear error message is shown
%
% **Example 1** - Virtual mode (typical usage via MibModel.loadImages):
%
%   .. code-block:: matlab
%
%      opts.datasetMode = 'Virtual';
%      loader = io.loaders.Zarr3VirtualSetupLoader(opts);
%      [imginfo, files] = loader.loadMetadata({'C:\data\stack.zarr3'}, opts);
%      [img, imginfo] = loader.loadImages(files, imginfo, opts);
%      % img = {'C:\data\stack.zarr3'} and imginfo{"Pyramid"} holds the struct
%
% **Example 2** - Standard mode (prompts user to select pyramid level, returns pixel data):
%
%   .. code-block:: matlab
%
%      opts.datasetMode = 'Standard';
%      opts.ParentFigure = gcf;
%      loader = io.loaders.Zarr3VirtualSetupLoader(opts);
%      [imginfo, files] = loader.loadMetadata({'C:\data\stack.zarr3'}, opts);
%      [img, imginfo] = loader.loadImages(files, imginfo, opts);
%      % img{1} is a [y,x,z,c,t] uint16 array

methods
    function obj = Zarr3VirtualSetupLoader(options)
        % ZARR3VIRTUALSETUPLOADER - Create a setup loader for OME-Zarr v3 datasets.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj = Zarr3VirtualSetupLoader()
        %      obj = Zarr3VirtualSetupLoader(options)
        %
        % Input Arguments:
        %   - **options** - *(optional)* [struct] options including:
        %
        %     - ``.datasetMode`` - [char] ``'Standard'``, ``'Virtual'``, or ``'BigData'``
        %       (set by LoaderFactory from loaderInfo.mode; default: ``'Virtual'``)
        %     - ``.ParentFigure`` - [handle] parent figure handle for dialogs
        %
        % Output Arguments:
        %   - **obj** - [Zarr3VirtualSetupLoader] new loader instance
        %

        obj.Options = struct();
        obj.Options.Font = struct('FontName', 'Helvetica', 'FontSize', 12);
        obj.Options.datasetMode = 'Virtual'; % safe default

        if nargin >= 1 && isstruct(options)
            obj.Options = obj.mergeOptions(obj.Options, options);
            obj.initBaseProps(options);
        end
    end

    function [imginfo, files] = loadMetadata(obj, filenames, options) 
        % LOADMETADATA - Parse OME-Zarr v3 metadata from the zarr root.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [imginfo, files] = obj.loadMetadata(filenames, options)
        %
        % Reads zarr.json via ZarrGroup / ZarrNode (works for local paths
        % and HTTP/HTTPS URLs). Extracts pyramid levels, axis order, shapes,
        % chunk/shard sizes, and pixel sizes from the OME-Zarr multiscales
        % attribute. Falls back to single-level if no multiscales found.
        %
        % Input Arguments:
        %   - **filenames** - [1x1 cell] path to the zarr root folder or URL
        %   - **options** - *(optional)* [struct] unused; present for interface compatibility
        %
        % Output Arguments:
        %   - **imginfo** - [dictionary] image metadata (Height, Width, Depth, etc.)
        %   - **files** - [struct] parsed metadata for use by loadImages
        %
        % **Example** - load metadata and print dimensions:
        %
        %   .. code-block:: matlab
        %
        %      loader = io.loaders.Zarr3VirtualSetupLoader();
        %      [info, files] = loader.loadMetadata({'C:\data\vol.zarr3'}, struct());
        %      fprintf('Height=%d Width=%d Depth=%d\n', info{"Height"}, info{"Width"}, info{"Depth"});
        %

        if nargin < 3; options = struct(); end

        imginfo = core.MibImage.initializeImgInfo();
        rootPath = filenames{1};

        % ---- zarr v2 detection (local paths only) --------------------
        if ~(startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://'))
            if ~isfile(fullfile(rootPath, 'zarr.json'))
                if isfile(fullfile(rootPath, '.zattrs')) || ...
                        isfile(fullfile(rootPath, '.zgroup'))

                    errorMessage = sprintf(['Zarr3VirtualSetupLoader: zarr v2 format detected at\n'
                        ' %s\n(.zattrs / .zgroup found, but no zarr.json)\n\n' ...
                        'Only zarr v3 is supported by the zarr-matlab library.\n' ...
                        'Please convert the dataset to zarr v3 and try again.'], rootPath);
                    if ~isempty(obj.ParentFigure)   % without a window the error below says it
                        utils.dlgs.showErrorDialog(obj.ParentFigure, errorMessage, 'io:Zarr3VirtualSetupLoader:zarr2Detected', '', '');
                    end
                end
            end
        end

        % ---- fetch zarr.json directly to get the full metadata tree -----
        % getAttributes() only returns the "attributes" sub-key, but some
        % OME-NGFF versions put multiscales at other levels. We fetch the
        % raw JSON ourselves so we can search the whole tree.
        isHttp = startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://');
        try
            if isHttp
                jsonUrl = [strtrim(rootPath), '/zarr.json'];
                rawMeta = webread(jsonUrl, weboptions('ContentType', 'json', 'Timeout', 30));
            else
                rawMeta = jsondecode(fileread(fullfile(rootPath, 'zarr.json')));
            end
        catch ME
            if ~isHttp || ~isempty(regexp(ME.message, 'xmldom|404', 'once'))
                % A remote store answering with something other than JSON is
                % almost always a v2 store: S3 returns an XML "no such key" page
                % for the missing zarr.json, and webread then complains about
                % xmldom rather than about the file being absent. Say what is
                % actually wrong instead of passing that on.
                versionHint = sprintf(['\n\nThis path may hold a zarr v2 store ' ...
                    '(.zattrs / .zgroup rather than zarr.json), which is read by ' ...
                    'io.loaders.Zarr2VirtualSetupLoader.']);
            else
                versionHint = '';
            end
            errorMessage = sprintf('Zarr3VirtualSetupLoader: cannot read zarr.json at\n %s\n%s%s', ...
                rootPath, ME.message, versionHint);
            if ~isempty(obj.ParentFigure)   % without a window the error below says it
                utils.dlgs.showErrorDialog(obj.ParentFigure, errorMessage, 'io:Zarr3VirtualSetupLoader:openFailed', '', '');
            end
            % Abort. Without this the read carries on to rawMeta below, which was
            % never assigned, and the real cause is buried under an
            % "Unrecognized function or variable 'rawMeta'" raised 15 lines later.
            error('io:Zarr3VirtualSetupLoader:openFailed', '%s', errorMessage);
        end

        % Keep ZarrGroup open for listContents() (local paths only)
        grp = [];
        if ~isHttp
            try; grp = ZarrGroup(rootPath); catch; end
        end

        % attrs = rawMeta.attributes (or empty struct if absent)
        if isfield(rawMeta, 'attributes') && isstruct(rawMeta.attributes)
            attrs = rawMeta.attributes;
        else
            attrs = struct();
        end

        % ---- extract multiscales - search the whole JSON tree ----------
        % Locations tried (in order):
        % 1. attrs.multiscales (OME-NGFF v0.4)
        % 2. attrs.ome.multiscales (OME-NGFF v0.5)
        % 3. rawMeta.multiscales (non-standard: top-level in zarr.json)
        ms = io.loaders.OmeZarrMetadataUtils.extractMultiscales(attrs);
        if isempty(ms) && isfield(rawMeta, 'multiscales') && ~isempty(rawMeta.multiscales)
            ms = rawMeta.multiscales;
        end

        % ---- parse or search one level deeper --------------------------
        if ~isempty(ms)
            [files, imginfo] = obj.parseMultiscales(rootPath, ms, imginfo, options);
        else
            % multiscales not at root - containers nest the image group one or
            % more levels down (OME-Zarr label containers, and MoBIE /
            % OpenOrganelle stores such as <name>.zarr/recon-1/em/fibsem-uint8).
            [subPath, cancelled] = obj.resolveMultiscalesGroup(rootPath, attrs, grp, isHttp, options);
            if cancelled
                % user dismissed the group picker - abort quietly, loadImages
                % treats an empty files struct as "nothing to load"
                files = struct();
                return;
            end
            if ~isempty(subPath)
                subMs = [];
                try
                    % Fetch sub-group zarr.json directly - works for both
                    % local paths and HTTP, and handles arrays vs groups
                    if isHttp
                        subRaw = webread([strtrim(subPath), '/zarr.json'], ...
                            weboptions('ContentType','json','Timeout',30));
                    else
                        subRaw = jsondecode(fileread(fullfile(subPath, 'zarr.json')));
                    end
                    subAttrs = struct();
                    if isfield(subRaw, 'attributes') && isstruct(subRaw.attributes)
                        subAttrs = subRaw.attributes;
                    end
                    subMs = io.loaders.OmeZarrMetadataUtils.extractMultiscales(subAttrs);
                    if isempty(subMs) && isfield(subRaw, 'multiscales')
                        subMs = subRaw.multiscales;
                    end
                catch
                end
                if ~isempty(subMs)
                    [files, imginfo] = obj.parseMultiscales(subPath, subMs, imginfo, options);
                else
                    [files, imginfo] = obj.parseSingleArray(subPath, imginfo);
                end
            else
                % Could not locate multiscales - display zarr.json to help diagnose
                fprintf('Zarr3VirtualSetupLoader: zarr.json content for debugging:\n%s\n', ...
                    jsonencode(rawMeta));
                [files, imginfo] = obj.parseSingleArray(rootPath, imginfo);
            end
        end

        % ---- restore MIB bounding box if previously saved -------------------
        if isfield(attrs, 'mibBoundingBox') && numel(attrs.mibBoundingBox) == 6
            imginfo{"BoundingBox"} = reshape(double(attrs.mibBoundingBox), 1, 6);
        end

        % ---- a store whose writer did not finish ----------------------------
        % MIB writers set mibIncomplete before the first slice and drop it after
        % the last (io.savers.Zarr3Saver.saveStream, controllers.ImageConverter.generateZarr)
        if isfield(attrs, 'mibIncomplete') && isequal(attrs.mibIncomplete, true)
            warningText = sprintf(['%s\n\nwas not written completely: the conversion that created it ' ...
                'was cancelled or interrupted, so part of the image is missing.'], rootPath);
            warning('io:Zarr3VirtualSetupLoader:incompleteStore', '%s', warningText);
            if ~(isfield(options, 'silentMode') && options.silentMode) && ...
                    ~isempty(obj.ParentFigure) && isvalid(obj.ParentFigure)
                uialert(obj.ParentFigure, warningText, 'Incomplete Zarr store', 'Icon', 'warning');
            end
        end

        % Every loader sets numEntries in loadMetadata (not loadImages) - it's
        % checked by core.MibDataset.loadModel right after loadMetadata returns,
        % before loadImages is ever called.
        imginfo{"numEntries"} = 1;
    end

    function [img, imginfo] = loadImages(obj, files, imginfo, options)
        % LOADIMAGES - Mode-dependent image setup - Standard loads pixels, Virtual returns path.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [img, imginfo] = obj.loadImages(files, imginfo, options)
        %
        % Standard mode: prompts the user to select a pyramid level, then
        % loads the full level into memory as a [y,x,z,c,t] array.
        % Virtual / BigData mode: returns the zarr root path and populates
        % imginfo{"Pyramid"} and imginfo{"Virtual"} for on-demand reading.
        %
        % Input Arguments:
        %   - **files** - [struct] from loadMetadata
        %   - **imginfo** - [dictionary] from loadMetadata
        %   - **options** - [struct] relevant field: ``.ParentFigure`` (for dialogs)
        %
        % Output Arguments:
        %   - **img** - Standard mode: [1x1 cell] holding [y,x,z,c,t] numeric array;
        %     Virtual/BigData mode: [1x1 cell] holding the zarr root path string
        %   - **imginfo** - [dictionary] updated; Virtual mode adds ``"Pyramid"`` and ``"Virtual"`` keys
        %
        % **Example** - Virtual mode:
        %
        %   .. code-block:: matlab
        %
        %      opts.datasetMode = 'Virtual';
        %      loader = io.loaders.Zarr3VirtualSetupLoader(opts);
        %      [info, f] = loader.loadMetadata({'C:\data\vol.zarr3'}, opts);
        %      [img, info] = loader.loadImages(f, info, opts);
        %      % img = {'C:\data\vol.zarr3'}, info{"Pyramid"}.levelNames = {'0','1',...}
        %

        if nargin < 4; options = struct(); end

        mode = obj.Options.datasetMode;

        switch lower(mode)
            case 'standard'
                [img, imginfo] = obj.loadImagesStandard(files, imginfo, options);
            case 'model'
                [img, imginfo] = obj.loadImagesModel(files, imginfo, options);
            otherwise
                % Virtual or BigData
                [img, imginfo] = obj.loadImagesVirtual(files, imginfo);
        end
    end
end

%% Private helpers
methods (Access = private)

    function [files, imginfo] = parseMultiscales(obj, rootPath, multiscales, imginfo, options)
        % PARSEMULTISCALES - Parse OME-Zarr multiscales metadata and populate files + imginfo.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [files, imginfo] = obj.parseMultiscales(rootPath, multiscales, imginfo, options)
        %
        % ``options.Region`` crops the whole pyramid to a world sub-volume; see
        % ``io.loaders.OmeZarrMetadataUtils.applyRequestedRegion``. Absent or
        % empty, nothing about the parse changes.
        %
        % Input Arguments:
        %   - **rootPath** - [char] zarr root path (local folder or HTTP/HTTPS URL)
        %   - **multiscales** - [struct] OME-Zarr multiscales struct from zarr.json
        %   - **imginfo** - [dictionary] image metadata dictionary to populate
        %   - **options** - *(optional)* [struct] loader options; ``.Region`` honoured
        %
        % Output Arguments:
        %   - **files** - [struct] per-file metadata populated from the multiscales entry
        %   - **imginfo** - [dictionary] updated with Height, Width, Depth, pixSize, etc.
        %

        if nargin < 5; options = struct(); end

        ms = multiscales(1); % use first multiscales entry

        % ---- axis order ---------------------------------------------
        axisOrder = io.loaders.OmeZarrMetadataUtils.extractAxisOrder(ms);

        % ---- find y/x/z/c/t positions in the C-order axis list ------
        axisLabels = io.loaders.OmeZarrMetadataUtils.axisOrderToLabels(axisOrder); % cell array of chars
        yIdx = find(strcmp(axisLabels, 'y'), 1);
        xIdx = find(strcmp(axisLabels, 'x'), 1);
        zIdx = find(strcmp(axisLabels, 'z'), 1);
        cIdx = find(strcmp(axisLabels, 'c'), 1);
        tIdx = find(strcmp(axisLabels, 't'), 1);

        % ---- parse levels -------------------------------------------
        nLevels = numel(ms.datasets);

        levelNames             = cell(nLevels, 1);
        levelImageSizes        = zeros(nLevels, 3); % [y, x, z]
        levelImageTranslations = zeros(nLevels, 3);
        levelScaleFactors      = zeros(nLevels, 3);
        levelVoxelSizes        = zeros(nLevels, 3);
        levelWorldBoxes        = zeros(nLevels, 6);
        chunkSizes             = cell(nLevels, 1);
        shardSizes             = cell(nLevels, 1);

        % **Coordinate transformation semantics**
        %
        % globalScales [1 x nAxes] - top-level coordinateTransformations
        % on the multiscales object (OME-NGFF v0.5 pattern).
        % Represents a common physical unit multiplier applied to ALL
        % pyramid levels before the per-level scale.
        % Axis order matches axisLabels, e.g. for 'tczyx':
        % globalScales = [t_fac, c_fac, z_fac, y_fac, x_fac]
        % In OME-NGFF v0.4 datasets (no top-level CT) this stays ones.
        %
        % levelScales [1 x nAxes] - per-dataset coordinateTransformations
        % giving the ABSOLUTE physical voxel size at this pyramid level
        % after multiplying with globalScales.
        % For a 'tczyx' dataset: [t_s, c_s, z_s, y_s, x_s] where y_s/x_s
        % double with each downsampled level, z_s is usually constant.
        % Indexed via yIdx/xIdx/zIdx so safeRatio/safeGetScale always
        % pick the correct element regardless of axis count or order.
        %
        % level0Scales - levelScales of the first (full-resolution) level.
        % Used as the reference for computing relative levelScaleFactors.
        %
        % levelScaleFactors [nLevels x 3, columns y/x/z] - ratio of each
        % level's physical voxel size to level 0. Level 0 = [1,1,1].
        % Used by getDataZarr to pick the best pyramid level for the
        % current display magnification (magFactor).

        % global scale from top-level coordinateTransformations (OME-Zarr v0.5)
        globalScales = ones(1, numel(axisLabels));
        if isfield(ms, 'coordinateTransformations')
            globalScales = io.loaders.OmeZarrMetadataUtils.extractScaleFromCT(ms.coordinateTransformations, ...
                numel(axisLabels));
        end

        level0Scales = []; % filled on first level

        for iLevel = 1:nLevels
            ds = ms.datasets(iLevel);

            % level path (e.g. '0', '1', '2' or 's0', 's1', ...)
            levelNames{iLevel} = ds.path;

            % open array and read info
            if startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://')
                levelPath = [strtrim(rootPath), '/', ds.path];
            else
                levelPath = fullfile(rootPath, ds.path);
            end

            try
                arr     = ZarrArray(levelPath);
                arrInfo = arr.info();
            catch ME
                errorMessage = sprintf('Zarr3VirtualSetupLoader: cannot open level "%s":\n %s', ds.path, ME.message);
                if ~isempty(obj.ParentFigure)   % without a window the error below says it
                    utils.dlgs.showErrorDialog(obj.ParentFigure, errorMessage, 'io:Zarr3VirtualSetupLoader:arrayOpenFailed', '', '');
                end
                % Abort: arrInfo is unset below, so continuing reports an
                % undefined-variable error instead of the real one.
                error('io:Zarr3VirtualSetupLoader:arrayOpenFailed', '%s', errorMessage);
            end

            % shape is declared in C-order (Python): index matches axisLabels
            shape = arrInfo.shape; % [nT, nC, nZ, nY, nX] for 'tczyx'

            nY = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, yIdx, 1);
            nX = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, xIdx, 1);
            nZ = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, zIdx, 1);
            nC = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, cIdx, 1);
            nT = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, tIdx, 1);

            levelImageSizes(iLevel, :) = [nY, nX, nZ];

            % levelScales: absolute physical voxel sizes at this pyramid level.
            % Axis order matches axisLabels (C-order), e.g. for 'tczyx':
            % levelScales = [t_scale, c_scale, z_scale, y_scale, x_scale]
            % For OME-NGFF v0.4: levelScales from per-dataset CT directly.
            % For OME-NGFF v0.5: per-dataset CT is a relative factor; multiply
            % by globalScales to get the absolute physical size.
            levelScales = globalScales;
            if isfield(ds, 'coordinateTransformations')
                levelScales = io.loaders.OmeZarrMetadataUtils.extractScaleFromCT(ds.coordinateTransformations, ...
                    numel(axisLabels));
                % combine per-level relative scale with global base scale
                levelScales = levelScales .* globalScales;
            end

            if iLevel == 1
                level0Scales              = levelScales;
                levelScaleFactors(1, :)   = [1, 1, 1];
            else
                % levelScaleFactors = ratio of this level's voxel size to
                % level 0 (full resolution). E.g. level 1 with 2x downsampling
                % in Y and X gives sfY=2, sfX=2, sfZ=1.
                sfY = io.loaders.OmeZarrMetadataUtils.safeRatio(levelScales, yIdx, level0Scales);
                sfX = io.loaders.OmeZarrMetadataUtils.safeRatio(levelScales, xIdx, level0Scales);
                sfZ = io.loaders.OmeZarrMetadataUtils.safeRatio(levelScales, zIdx, level0Scales);
                levelScaleFactors(iLevel, :) = [sfY, sfX, sfZ];
            end

            % effective voxel size at this pyramid level
            vY = io.loaders.OmeZarrMetadataUtils.safeGetScale(levelScales, yIdx, 1);
            vX = io.loaders.OmeZarrMetadataUtils.safeGetScale(levelScales, xIdx, 1);
            vZ = io.loaders.OmeZarrMetadataUtils.safeGetScale(levelScales, zIdx, 1);
            levelVoxelSizes(iLevel, :) = [vY, vX, vZ];

            % Where this level sits in the container's coordinate space. Needed
            % per level rather than only for level 0, because a region crop
            % intersects each level on its own grid.
            levelBox = io.loaders.OmeZarrMetadataUtils.worldBoundingBox(ms, iLevel, shape);
            if ~isempty(levelBox); levelWorldBoxes(iLevel, :) = levelBox; end

            % chunk / shard sizes (in C-order, as stored)
            chunkSizes{iLevel} = arrInfo.chunkShape;
            shardSizes{iLevel} = arrInfo.shardShape;
        end

        % ---- pixel size from level 0 physical scale -----------------
        pixSize         = utils.defaults.initializePixSize();
        pixSize.y       = io.loaders.OmeZarrMetadataUtils.safeGetScale(level0Scales, yIdx, 1);
        pixSize.x       = io.loaders.OmeZarrMetadataUtils.safeGetScale(level0Scales, xIdx, 1);
        pixSize.z       = io.loaders.OmeZarrMetadataUtils.safeGetScale(level0Scales, zIdx, 1);
        pixSize.units   = io.loaders.OmeZarrMetadataUtils.extractAxisUnit(ms, yIdx);

        % ---- optional crop to a requested world region ---------------
        % A literal no-op when no region was asked for.
        requestedRegion = io.loaders.OmeZarrMetadataUtils.resolveRegionOption(options, obj.Options);
        [levelImageSizes, levelRegionOrigins, levelWorldBoxes, regionReport] = ...
            io.loaders.OmeZarrMetadataUtils.applyRequestedRegion(requestedRegion, ...
                levelImageSizes, levelVoxelSizes, levelWorldBoxes, pixSize.units);

        % ---- world bounding box from the OME translation ------------
        % See io.loaders.Zarr2VirtualSetupLoader.parseMultiscalesV2 for the
        % reasoning; identical here, and loadMetadata still applies MIB's own
        % mibBoundingBox afterwards so a store MIB wrote keeps winning.
        worldBoundingBox = levelWorldBoxes(1, :);
        imginfo{"BoundingBox"} = worldBoundingBox;

        % ---- populate imginfo from level 0 --------------------------
        imginfo{"Height"}    = levelImageSizes(1, 1);
        imginfo{"Width"}     = levelImageSizes(1, 2);
        imginfo{"Depth"}     = levelImageSizes(1, 3);
        imginfo{"Colors"}    = nC;
        imginfo{"Time"}      = nT;
        imginfo{"imgClass"}  = obj.zarrTypeToMatlabClass(arrInfo.dataType);
        imginfo{"MaxInt"}    = io.loaders.OmeZarrMetadataUtils.classMaxInt(imginfo{"imgClass"});
        imginfo{"ColorType"} = io.loaders.OmeZarrMetadataUtils.colorType(nC);
        imginfo{"Filename"}  = rootPath;
        imginfo{"pixSize"}   = pixSize;
        imginfo{"viewPort"}  = io.loaders.OmeZarrMetadataUtils.buildViewPort(nC, imginfo{"MaxInt"});

        % ---- build files struct -------------------------------------
        files.filename              = rootPath;
        files.height                = levelImageSizes(1, 1);
        files.width                 = levelImageSizes(1, 2);
        files.noLayers              = levelImageSizes(1, 3);
        files.color                 = nC;
        files.time                  = nT;
        files.imgClass              = imginfo{"imgClass"};
        files.axisOrder             = axisOrder;
        files.nLevels               = nLevels;
        files.levelNames            = levelNames;
        files.levelImageSizes       = levelImageSizes;
        files.levelScaleFactors     = levelScaleFactors;
        files.levelVoxelSizes       = levelVoxelSizes;
        files.levelImageTranslations = levelImageTranslations;
        files.chunkSizes            = chunkSizes;
        files.shardSizes            = shardSizes;
        files.pixSize               = pixSize;
        files.worldBoundingBox      = worldBoundingBox;
        files.levelWorldBoxes       = levelWorldBoxes;
        files.levelRegionOrigins    = levelRegionOrigins;
        files.regionReport          = regionReport;
        files.multiscale            = ms;
    end

    function [groupPath, cancelled] = resolveMultiscalesGroup(obj, rootPath, attrs, grp, isHttp, options)
        % RESOLVEMULTISCALESGROUP - Decide which nested group of a v3 container to open.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [groupPath, cancelled] = obj.resolveMultiscalesGroup(rootPath, attrs, grp, isHttp, options)
        %
        % Called only when the root group itself carries no multiscales.
        % Resolution order:
        %
        %   1. An explicit ``options.ZarrGroupPath`` (relative to the root, or
        %      absolute) - lets batch mode open a nested group without a dialog.
        %   2. Local path: recursive search for every group with multiscales;
        %      one hit opens silently, several hits raise a picker.
        %   3. HTTP, or a local search that found nothing: the original
        %      single-level heuristic (``findMultiscalesSubPath``), which also
        %      covers sub-groups that are plain arrays without multiscales.
        %
        % Input Arguments:
        %   - **rootPath** - [char] container root path or URL
        %   - **attrs** - [struct] already-read root attributes
        %   - **grp** - [ZarrGroup] open root group, or ``[]``
        %   - **isHttp** - [logical] true when rootPath is a URL
        %   - **options** - [struct] loader options; ``.ZarrGroupPath`` honoured
        %
        % Output Arguments:
        %   - **groupPath** - [char] group to parse; ``''`` when none was found
        %   - **cancelled** - [logical] true when the user dismissed the picker

        cancelled = false;

        % ---- 1. explicit override (batch mode) --------------------------
        requestedGroup = '';
        if isstruct(options) && isfield(options, 'ZarrGroupPath')
            requestedGroup = char(options.ZarrGroupPath);
        elseif isfield(obj.Options, 'ZarrGroupPath')
            requestedGroup = char(obj.Options.ZarrGroupPath);
        end
        if ~isempty(requestedGroup)
            if isHttp
                % join() takes a relative group path as well as an absolute URL,
                % so a batch protocol can carry the short readable form rather
                % than repeating the whole URL.
                groupPath = io.RemoteStore.join(rootPath, requestedGroup);
            elseif isfolder(requestedGroup)
                groupPath = requestedGroup;
            else
                groupPath = fullfile(rootPath, requestedGroup);
            end
            return;
        end

        % ---- 2. containers: recursive search ----------------------------
        % Runs for local roots and for remote roots on a listable (S3) host;
        % the remote walk stops at the shallowest level that matches.
        candidates = io.loaders.OmeZarrMetadataUtils.findMultiscalesGroups(rootPath, 3);
        if ~isempty(candidates)
            groupPath = io.loaders.OmeZarrMetadataUtils.selectMultiscalesGroup(...
                rootPath, candidates, obj.ParentFigure, ...
                'Zarr3: select image group');
            cancelled = isempty(groupPath);
            return;
        end

        % ---- 3. fallback: original single-level heuristic ---------------
        % Still the only option for an HTTP host with no directory listing.
        groupPath = obj.findMultiscalesSubPath(rootPath, attrs, grp);
    end

    function subPath = findMultiscalesSubPath(~, rootPath, attrs, grp)
        % FINDMULTISCALESSUBPATH - Find the sub-group path most likely to contain multiscales.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      subPath = obj.findMultiscalesSubPath(rootPath, attrs, grp)
        %
        % Strategy (in order):
        %
        %   1. OME-Zarr label container: attrs.labels lists sub-group names.
        %   2. Local path: use listContents() to find the first sub-group.
        %   3. HTTP path fallback: try the sub-path ``'0'`` (common convention).
        %
        % Returns ``''`` if nothing useful is found.

        subPath = '';
        isHttp  = startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://');

        % Local helper: join zarr path components (HTTP or filesystem)
        if isHttp
            if endsWith(rootPath, '/')
                joinFn = @(base, name) [base, name];
            else
                joinFn = @(base, name) [base, '/', name];
            end
        else
            joinFn = @(base, name) fullfile(base, name);
        end

        % 1. OME-Zarr label container format: attrs.labels = {"name", ...}
        if isfield(attrs, 'labels') && ~isempty(attrs.labels)
            labels = attrs.labels;
            if iscell(labels) && ~isempty(labels)
                firstName = char(labels{1});
            elseif ischar(labels) || isstring(labels)
                firstName = char(labels);
            else
                firstName = '';
            end
            if ~isempty(firstName)
                subPath = joinFn(rootPath, firstName);
                return;
            end
        end

        % 2. Local path: list sub-groups via listContents()
        if ~isHttp && ~isempty(grp)
            try
                [subGroups, ~] = grp.listContents();
                if ~isempty(subGroups)
                    subPath = joinFn(rootPath, subGroups{1});
                    return;
                end
            catch
            end
        end

        % 3. HTTP fallback: probe common sub-path names by fetching zarr.json
        % directly (ZarrGroup() is not used here since it fails for arrays).
        if isHttp
            for candidateName = {'0', '1', 's0', 's1', 'cells', 'nuclei'}
                candidate = joinFn(rootPath, candidateName{1});
                try
                    meta = webread([candidate, '/zarr.json'], ...
                        weboptions('ContentType','json','Timeout',15));
                    if isfield(meta, 'node_type') && strcmp(meta.node_type, 'group')
                        subPath = candidate;
                        return;
                    end
                catch
                end
            end
        end
    end

    function [files, imginfo] = parseSingleArray(obj, rootPath, imginfo)
        % PARSESINGLEARRAY - Fallback: open root as a single ZarrArray (no multiscales metadata).
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [files, imginfo] = obj.parseSingleArray(rootPath, imginfo)
        %

        try
            arr     = ZarrArray(rootPath);
            arrInfo = arr.info();
        catch ME
            hint = '';
            if contains(ME.message, 'group')
                hint = ['\n\nHint: the path points to a zarr group, not an array. ' ...
                    'If this is an OME-Zarr label container, select the specific ' ...
                    'label sub-folder (e.g. append "/0") instead of the root.'];
            end

            errorMessage = sprintf('Zarr3VirtualSetupLoader: no multiscales metadata found and cannot open as ZarrArray at\n %s\n%s%s', rootPath, ME.message, hint);
            if ~isempty(obj.ParentFigure)   % without a window the error below says it
                utils.dlgs.showErrorDialog(obj.ParentFigure, errorMessage, 'io:Zarr3VirtualSetupLoader:arrayOpenFailed', '', '');
            end
            % Abort: arrInfo is unset below, so continuing reports an
            % undefined-variable error instead of the real one.
            error('io:Zarr3VirtualSetupLoader:arrayOpenFailed', '%s', errorMessage);
        end

        shape = arrInfo.shape;
        nDims = numel(shape);

        % infer axis order from number of dimensions (last N chars of 'tczyx')
        fullAxes  = 'tczyx';
        axisOrder = fullAxes(max(1, end-nDims+1) : end);

        axisLabels = num2cell(axisOrder);
        yIdx = find(strcmp(axisLabels, 'y'), 1);
        xIdx = find(strcmp(axisLabels, 'x'), 1);
        zIdx = find(strcmp(axisLabels, 'z'), 1);
        cIdx = find(strcmp(axisLabels, 'c'), 1);
        tIdx = find(strcmp(axisLabels, 't'), 1);

        nY = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, yIdx, 1);
        nX = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, xIdx, 1);
        nZ = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, zIdx, 1);
        nC = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, cIdx, 1);
        nT = io.loaders.OmeZarrMetadataUtils.safeGetDim(shape, tIdx, 1);

        imgClass = obj.zarrTypeToMatlabClass(arrInfo.dataType);
        pixSize  = utils.defaults.initializePixSize();

        imginfo{"Height"}    = nY;
        imginfo{"Width"}     = nX;
        imginfo{"Depth"}     = nZ;
        imginfo{"Colors"}    = nC;
        imginfo{"Time"}      = nT;
        imginfo{"imgClass"}  = imgClass;
        imginfo{"MaxInt"}    = io.loaders.OmeZarrMetadataUtils.classMaxInt(imgClass);
        imginfo{"ColorType"} = io.loaders.OmeZarrMetadataUtils.colorType(nC);
        imginfo{"Filename"}  = rootPath;
        imginfo{"pixSize"}   = pixSize;
        imginfo{"viewPort"}  = io.loaders.OmeZarrMetadataUtils.buildViewPort(nC, imginfo{"MaxInt"});

        files.filename               = rootPath;
        files.height                 = nY;
        files.width                  = nX;
        files.noLayers               = nZ;
        files.color                  = nC;
        files.time                   = nT;
        files.imgClass               = imgClass;
        files.axisOrder              = axisOrder;
        files.nLevels                = 1;
        files.levelNames             = {''}; % empty = read from root
        files.levelImageSizes        = [nY, nX, nZ];
        files.levelScaleFactors      = [1, 1, 1];
        files.levelVoxelSizes        = [1, 1, 1];
        files.levelImageTranslations = [0, 0, 0];
        files.chunkSizes             = {arrInfo.chunkShape};
        files.shardSizes             = {arrInfo.shardShape};
        files.pixSize                = pixSize;
        % A bare array carries no multiscales, hence no coordinateTransformations
        % and no place to sit other than the origin - and, with no world
        % coordinates, nothing a region could be expressed against either. The
        % fields exist so callers never have to test which parse produced the
        % struct.
        files.worldBoundingBox       = [];
        files.levelWorldBoxes        = zeros(1, 6);
        files.levelRegionOrigins     = [1, 1, 1];
        files.regionReport           = struct('requested', false, 'isExact', true, ...
                                              'residual', zeros(3, 2), 'message', '');
        files.multiscale             = [];
    end

    function [img, imginfo] = loadImagesStandard(obj, files, imginfo, options)
        % LOADIMAGESSTANDARD - Standard-mode loadImages: prompt level selection, load pixels.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [img, imginfo] = obj.loadImagesStandard(files, imginfo, options)
        %

        nLevels = files.nLevels;

        % ---- level selection dialog ---------------------------------
        % An explicit options.ZarrLevel skips it; see
        % io.loaders.Zarr2VirtualSetupLoader.loadImagesStandardV2 for why that
        % matters beyond batch convenience.
        selectedLevel = 1;
        requestedLevel = io.loaders.OmeZarrMetadataUtils.resolveLevelOption( ...
            options, obj.Options, nLevels);
        if ~isempty(requestedLevel)
            selectedLevel = requestedLevel;
        elseif nLevels > 1
            labels = cell(nLevels, 1);
            for k = 1:nLevels
                sz = files.levelImageSizes(k, :);
                sf = files.levelScaleFactors(k, :);
                if k == 1
                    labels{k} = sprintf('Level %d: %d x %d x %d px [full resolution]', ...
                        k-1, sz(2), sz(1), sz(3));
                else
                    labels{k} = sprintf('Level %d: %d x %d x %d px [downscale x%.4g]', ...
                        k-1, sz(2), sz(1), sz(3), sf(1));
                end
            end

            dlgOpts = struct();
            dlgOpts.WindowWidth  = 460;
            dlgOpts.WindowHeight = 180;
            dlgOpts.LabelPosition = 'top';
            if isfield(options, 'mibPath'); dlgOpts.mibPath = options.mibPath; end
            [answer, selIndices] = utils.dlgs.inputUniversalDlg(options.ParentFigure, '',...
                {'Select pyramid level to load into memory:'}, ...
                {labels(:)', {1}}, ...
                'Zarr3: select resolution level', ...
                dlgOpts);
            if isempty(answer); img = {}; return; end
            selectedLevel = selIndices(1);
        end

        % ---- load selected level ------------------------------------
        rootPath  = files.filename;
        levelPath = files.levelNames{selectedLevel};
        sz        = files.levelImageSizes(selectedLevel, :);

        if isempty(levelPath)
            fullPath = rootPath;
        else
            if startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://')
                fullPath = [strtrim(rootPath), '/', levelPath];
            else
                fullPath = fullfile(rootPath, levelPath);
            end
        end

        raw = obj.readLevelRegionV3(fullPath, files, selectedLevel);

        % permute from native MATLAB order to MIB3 [y,x,z,c,t]
        perm = io.loaders.OmeZarrMetadataUtils.computePermutation(files.axisOrder);
        data = permute(raw, perm);

        % MibImage only supports integer data types (intmax fails for
        % non-integer classes like single, double, logical).
        % Check the ACTUAL class of the permuted array (not just files.imgClass)
        % so we catch cases where zarrMex returns a different type.
        actualClass = class(data);
        intClasses  = {'uint8','uint16','uint32','uint64','int8','int16','int32','int64'};
        targetClass = files.imgClass;

        if ismember(actualClass, intClasses)
            % Integer data - cast to declared class, skip if already correct
            if ~strcmp(actualClass, targetClass)
                data = cast(data, targetClass);
            end
        else
            % Non-integer (float32/float64 -> single/double, or logical).
            % Normalise to uint16 range based on actual data min/max.

            dlgTitle = 'Zarr3VirtualSetupLoader:nonIntToUint16';
            message  = sprintf(['Zarr data class is ''%s'' (non-integer); MIB standard mode requires integer data.\n' ...
                'Normalising to uint16 using actual data range [%g, %g]'], ...
                actualClass, double(min(data(:))), double(max(data(:))));
            options.MsgBoxOnly    = true;
            options.WindowHeight  = 150;
            options.Icon          = 'puffin_warning';
            [answer, selIndex, dontShow] = utils.dlgs.inputUniversalDlg(options.ParentFigure, '', {message}, {message}, dlgTitle, options);

            dMin = double(min(data(:)));
            dMax = double(max(data(:)));
            if dMax > dMin
                data = uint16((double(data) - dMin) ./ (dMax - dMin) .* 65535);
            else
                data = zeros(size(data), 'uint16');
            end
            targetClass          = 'uint16';
            imginfo{"imgClass"}  = targetClass;
            imginfo{"MaxInt"}    = 65535;
        end

        % update imginfo for the selected level (may differ from level 0)
        imginfo{"Height"}   = sz(1);
        imginfo{"Width"}    = sz(2);
        imginfo{"Depth"}    = sz(3);
        imginfo{"viewPort"} = io.loaders.OmeZarrMetadataUtils.buildViewPort(files.color, imginfo{"MaxInt"});
        % The voxel size and world box follow the level actually read; a no-op
        % at level 1, which is the only level this used to reach.
        imginfo = io.loaders.OmeZarrMetadataUtils.applySelectedLevelGeometry( ...
            imginfo, files, selectedLevel);

        img = data; % bare numeric array; MibImage.initialize wraps it as obj.data
    end

    function [img, imginfo] = loadImagesModel(obj, files, imginfo, options) %#ok<INUSD>
        % LOADIMAGESMODEL - Model-mode loadImages: load the full labels array + material metadata.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [img, imginfo] = obj.loadImagesModel(files, imginfo, options)
        %
        % Always reads level 0 (the finest/only level) fully into memory -
        % models are always loaded whole, regardless of dataset mode, mirroring
        % every other core.MibDataset.loadModel loader (and
        % io.loaders.Zarr2VirtualSetupLoader's own Model mode). Material
        % names/colors are resolved from the store's metadata: MIB's own
        % ``mibMaterials`` attribute first (the same one Zarr3Saver.exportModel /
        % MibBigDataLabels.writeMaterialMetadata write), then the OME-NGFF
        % ``image-label`` convention, else left empty so
        % core.MibDataset.loadModel auto-generates numbered names / a palette.

        rootPath  = files.filename;
        levelPath = files.levelNames{1};

        if isempty(levelPath)
            fullPath = rootPath;
        else
            if startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://')
                fullPath = [strtrim(rootPath), '/', levelPath];
            else
                fullPath = fullfile(rootPath, levelPath);
            end
        end

        raw = obj.readLevelRegionV3(fullPath, files, 1);

        perm = io.loaders.OmeZarrMetadataUtils.computePermutation(files.axisOrder);
        img  = permute(raw, perm);

        [names, colors] = obj.readMaterialMetadataV3(rootPath, levelPath);
        if ~isempty(names);  imginfo{"modelMaterialNames"}  = names;  end
        if ~isempty(colors); imginfo{"modelMaterialColors"} = colors; end
    end

    function raw = readLevelRegionV3(~, fullPath, files, levelIndex)
        % READLEVELREGIONV3 - Read one whole pyramid level, honouring a region crop.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      raw = obj.readLevelRegionV3(fullPath, files, levelIndex)
        %
        % v3 counterpart of ``Zarr2VirtualSetupLoader.readLevelRegionV2``; see
        % there for why the uncropped case stays the identical ``read()`` call it
        % always was rather than a full-extent bbox meaning the same thing.
        %
        % Input Arguments:
        %   - **fullPath** - [char] path or URL of the level array
        %   - **files** - [struct] from loadMetadata
        %   - **levelIndex** - [numeric] 1-based pyramid level to read
        %
        % Output Arguments:
        %   - **raw** - numeric array in the store's own layout

        arr = ZarrArray(fullPath);

        if ~isfield(files, 'regionReport') || ~files.regionReport.requested
            raw = arr.read();   % read full array
            return;
        end

        bbox = io.loaders.OmeZarrMetadataUtils.levelRegionBbox(files.axisOrder, ...
            files.levelRegionOrigins(levelIndex, :), files.levelImageSizes(levelIndex, :), ...
            files.color, files.time);
        raw = arr.read(bbox);
    end

    function [img, imginfo] = loadImagesVirtual(~, files, imginfo)
        % LOADIMAGESVIRTUAL - Virtual/BigData-mode loadImages: return path + pyramid metadata.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [img, imginfo] = obj.loadImagesVirtual(files, imginfo)
        %

        rootPath = files.filename;
        img      = {rootPath}; % path only; no pixel data loaded

        % ---- populate imginfo{"Pyramid"} ----------------------------
        Pyramid.levelNames             = files.levelNames;
        Pyramid.levelImageSizes        = files.levelImageSizes;
        Pyramid.levelImageTranslations = files.levelImageTranslations;
        Pyramid.levelScaleFactors      = files.levelScaleFactors;
        Pyramid.levelVoxelSizes        = files.levelVoxelSizes;
        % 1-based first voxel of the crop within each level's own array; all ones
        % when nothing was cropped, which readRegion treats as no offset.
        Pyramid.levelRegionOrigins     = files.levelRegionOrigins;
        Pyramid.chunkSizes             = files.chunkSizes;
        Pyramid.shardSizes             = files.shardSizes;
        Pyramid.axisOrder              = files.axisOrder;
        imginfo{"Pyramid"} = Pyramid;

        % ---- populate imginfo{"Virtual"} ----------------------------
        % Required by MibVirtualImage.initialize() to wire up obj.Virtual.
        % objectType='zarr3' enables getOrCreateLoader to create Zarr3VirtualLoader.
        nZ                     = files.noLayers;
        Virtual.objectType     = {'zarr3'};
        Virtual.seriesName     = {''}; % unused for zarr3
        Virtual.slicesPerFile  = nZ;
        Virtual.filenames      = {rootPath};
        Virtual.readerId       = (1:nZ)'; % all slices map to file index 1
        Virtual.transMatrix    = {[]}; % unused for zarr3
        imginfo{"Virtual"} = Virtual;
    end

    % ---- Model-mode metadata helpers ---------------------------------

    function attrs = readZarrJsonAttrsV3(~, groupPath, isHttp)
        % READZARRJSONATTRSV3 - Read the custom "attributes" of a v3 zarr.json (local or HTTP).
        attrs = struct();
        try
            if isHttp
                rawMeta = webread([strtrim(groupPath), '/zarr.json'], weboptions('ContentType', 'json', 'Timeout', 30));
            else
                zarrJsonFile = fullfile(groupPath, 'zarr.json');
                if ~isfile(zarrJsonFile); return; end
                rawMeta = jsondecode(fileread(zarrJsonFile));
            end
            if isfield(rawMeta, 'attributes') && isstruct(rawMeta.attributes)
                attrs = rawMeta.attributes;
            end
        catch
            % missing/unreadable zarr.json -> treat as no attributes
        end
    end

    function [names, colors] = readMaterialMetadataV3(obj, rootPath, levelPath)
        % READMATERIALMETADATAV3 - Resolve model material names/colors from store metadata.
        %
        % Fetches zarr.json's custom "attributes" (root group and, if present,
        % the array level - level-array attributes take precedence on key
        % collisions) and delegates the actual name/color extraction to the
        % version-agnostic io.loaders.OmeZarrMetadataUtils.resolveMaterialMetadata
        % (shared with Zarr2VirtualSetupLoader and core.MibBigDataLabelsZarr2).
        % Returns empty when neither convention is present; the caller
        % (core.MibDataset.loadModel) already auto-generates numbered names /
        % a color palette in that case.
        isHttp = startsWith(rootPath, 'http://') || startsWith(rootPath, 'https://');
        attrs  = obj.readZarrJsonAttrsV3(rootPath, isHttp);

        if ~isempty(levelPath)
            if isHttp
                levelRoot = [strtrim(rootPath), '/', levelPath];
            else
                levelRoot = fullfile(rootPath, levelPath);
            end
            levelAttrs = obj.readZarrJsonAttrsV3(levelRoot, isHttp);
            fn = fieldnames(levelAttrs);
            for k = 1:numel(fn)
                attrs.(fn{k}) = levelAttrs.(fn{k});
            end
        end

        [names, colors] = io.loaders.OmeZarrMetadataUtils.resolveMaterialMetadata(attrs);
    end

end

%% Static utility helpers (also used by parseSingleArray which has no obj)
methods (Static, Access = private)

    function matlabClass = zarrTypeToMatlabClass(zarrType)
        % ZARRTYPETOMATLABCLASS - Convert zarr v3 data type string to MATLAB class string.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      matlabClass = obj.zarrTypeToMatlabClass(zarrType)
        %

        switch lower(char(zarrType))
            case {'float32'}
                matlabClass = 'single';
            case {'float64'}
                matlabClass = 'double';
            case {'bool'}
                matlabClass = 'uint8';
            otherwise
                % uint8, uint16, uint32, uint64, int8, int16, int32, int64
                matlabClass = lower(char(zarrType));
        end
    end

end

end
