classdef ImodLoader < io.loaders.BaseImageLoader
% IMODLOADER - Loader for MRC files (.mrc, .rec, .st, .ali, .preali), Standard and Virtual mode.
%
% io.loaders.BaseImageLoader base class
%
% Reads MRC2014 / IMOD files with the native :class:`io.MrcFile` reader:
%
% - all MRC modes MIB can show: unsigned/signed bytes (0), int16 (1), float32 (2),
%   uint16 (6), float16 (12), RGB (16) and 4-bit (101); complex modes are refused;
% - signed and floating point data are converted to unsigned integers with one
%   mapping per file (:meth:`io.MrcFile.defaultConversion`);
% - Standard mode reads only the custom section (``zMin..zMax``, ``yMin..yMax``,
%   ``xMin..xMax``, ``xyStep``) and converts slab by slab, so the peak memory is
%   the output plus one slab;
% - Virtual mode (``options.datasetMode = 'Virtual'``, set by
%   :meth:`io.LoaderFactory.create`) reads no pixels: it returns the file paths
%   and a ``Virtual`` struct, and :class:`io.loaders.MrcVirtualLoader` reads
%   regions on demand.

    methods
        function obj = ImodLoader(options)
            % IMODLOADER - Constructor for ImodLoader class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.ImodLoader(options)
            %
            % Input Arguments:
            %   - **options** - *(optional)* struct with fields:
            %
            %     - ``waitbar`` - [logical] show or not the waitbar; default: ``false``
            %     - ``mibPath`` - [char] path to MIB directory
            %     - ``customSections`` - [logical] load custom sections only; default: ``false``
            %     - ``customSectionsSettings`` - [struct] custom section parameters
            %     - ``silentMode`` - [logical] do not ask user questions; default: ``false``
            %     - ``datasetMode`` - [char] ``'Standard'`` (default), ``'Virtual'`` or ``'Model'``
            %     - ``Font`` - [struct] font settings for dialogs
            %     - ``ParentFigure`` - handle of the main MIB window (parent for uiprogressdlg)
            %
            % Output Arguments:
            %   - **obj** - instance of the ImodLoader class
            %
            % **Example 1** - create loader with options:
            %
            %   .. code-block:: matlab
            %
            %      options.waitbar = true;
            %      loader = io.loaders.ImodLoader(options);
            %

            % default Options settings
            obj.Options = struct();
            obj.Options.Font = struct('FontName', 'Helvetica', 'FontSize', 12);

            if nargin < 1; options = struct(); end
            obj.Options = obj.mergeOptions(obj.Options, options);
            obj.initBaseProps(options);
        end

        function [imginfo, files] = loadMetadata(obj, filenames, options)
            % LOADMETADATA - Read the headers of MRC files.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [imginfo, files] = obj.loadMetadata(filenames, options)
            %
            % Opens each file with :class:`io.MrcFile` (header only, 1 KB), and
            % fixes the intensity conversion of each file from its header.
            %
            % - Pixel size is ``CELLA / MX`` (Angstrom -> um); a file with no
            %   usable cell keeps MIB's default pixel size.
            % - The header fields (MatTomo names, see :class:`io.MrcFile`) are
            %   copied into ``imginfo``; the labels go into ``ImageDescription``
            %   after the ``BoundingBox``.
            %
            % Input Arguments:
            %   - **filenames** - cell array with filenames of MRC files
            %   - **options** - *(optional)* struct with fields:
            %
            %     - ``waitbar`` - [logical] show or not the waitbar; default: ``false``
            %     - ``customSections`` - [logical] load part of the dataset; default: ``false``
            %     - ``Font`` - [struct] font settings for dialogs
            %
            % Output Arguments:
            %   - **imginfo** - dictionary with image metadata (``Height``, ``Width``,
            %     ``Colors``, ``Depth``, ``Time``, ``imgClass``, ``ColorType``,
            %     ``ImageDescription``, ``pixSize`` and the header fields)
            %   - **files** - structure array with file information; ``.mrcConversion``
            %     holds the intensity conversion of each file
            %
            % **Example 1** - load metadata from an MRC file:
            %
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.ImodLoader();
            %      [imginfo, files] = loader.loadMetadata({'dataset.mrc'}, struct());
            %

            % Merge constructor options with runtime options
            if nargin < 3; options = obj.Options; end
            options = obj.mergeOptions(obj.Options, options);

            % init imginfo dictionary with the default set of keys
            imginfo = core.MibImage.initializeImgInfo();
            pixSize = imginfo{"pixSize"}; % get default pixel size

            % Initialize default options
            if ~isfield(options, 'waitbar'); options.waitbar = false; end
            if ~isfield(options, 'customSections'); options.customSections = false; end
            if ~isfield(options, 'ParentFigure'); options.ParentFigure = obj.ParentFigure; end

            noFiles = numel(filenames);

            % Initialize waitbar if requested
            pwb = [];
            if options.waitbar && ~isempty(obj.ParentFigure)
                pwb = core.PoolWaitbar(noFiles, ...
                    sprintf('Loading MRC metadata\n(press Cancel when metadata is the same for all files)'), ...
                    obj.ParentFigure, 'Metadata import', true);
            end

            % Pre-allocate files structure
            files(noFiles) = struct('filename', [], 'objecttype', [], 'extension', [], ...
                'height', [], 'width', [], 'color', [], 'time', [], 'noLayers', [], 'imgClass', [], ...
                'mrcConversion', []);

            % Process each file
            for fnIndex = 1:noFiles
                % Check if file exists
                if exist(filenames{fnIndex}, 'file') == 0
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    utils.dlgs.showErrorDialog(options.ParentFigure, ...
                        sprintf('Error in io.loaders.ImodLoader!\n\nThe required file:\n%s\nnot found!', filenames{fnIndex}), ...
                        'File does not exists', 'Error in io.loaders.ImodLoader');
                    imginfo = dictionary();
                    return;
                end

                % Check for cancel button
                if ~isempty(pwb) && pwb.getCancelState()
                    % Use metadata from first file for all remaining files
                    files(fnIndex:noFiles) = files(1);
                    [files.filename] = filenames{:};
                    [~, ~, ext] = fileparts(filenames(fnIndex:noFiles));
                    [files(fnIndex:noFiles).extension] = ext{:};
                    break;
                end

                [~, ~, ext] = fileparts(filenames{fnIndex});
                files(fnIndex).extension = lower(ext);
                files(fnIndex).filename = filenames{fnIndex};
                files(fnIndex).objecttype = 'mrc_image';

                try
                    mrcFile = io.MrcFile(files(fnIndex).filename);
                    header = mrcFile.Header;
                    conversion = mrcFile.defaultConversion();

                    files(fnIndex).width = header.nX;
                    files(fnIndex).height = header.nY;
                    files(fnIndex).noLayers = header.nZ;
                    files(fnIndex).color = mrcFile.Colors;
                    files(fnIndex).time = 1;
                    files(fnIndex).mrcConversion = conversion;
                    files(fnIndex).imgClass = conversion.outputClass;
                    delete(mrcFile);
                catch err
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    utils.dlgs.showErrorDialog(options.ParentFigure, ...
                        sprintf('Error reading MRC file:\n%s', err.message), 'MRC Error', 'Error in io.loaders.ImodLoader');
                    imginfo = dictionary();
                    return;
                end

                % Metadata from the first file
                if fnIndex == 1
                    % pixel spacing = cell length / sampling intervals (MRC2014), Angstrom -> um
                    cellSize = [header.cellDimensionX header.cellDimensionY header.cellDimensionZ];
                    sampling = [header.mX header.mY header.mZ];
                    dimensions = [header.nX header.nY header.nZ];
                    sampling(sampling <= 0) = dimensions(sampling <= 0);
                    spacing = cellSize ./ sampling / 10000;
                    if all(isfinite(spacing)) && all(spacing > 0)
                        pixSize.x = spacing(1);
                        pixSize.y = spacing(2);
                        pixSize.z = spacing(3);
                        pixSize.units = 'um';
                    end
                    % origin = coordinate of the first voxel, as UCSF Chimera and IMOD 4.11+
                    % (imodFlags bit 2) store it; older IMOD headers hold the opposite sign
                    xyzZero = [header.xOrigin header.yOrigin header.zOrigin] / 10000;
                    if header.imodStamp == io.MrcFile.IMOD_STAMP && ~bitand(header.imodFlags, 4)
                        xyzZero = -xyzZero;
                    end
                    extent = ([header.nX header.nY header.nZ] - 1) .* [pixSize.x pixSize.y pixSize.z];
                    labelOut = sprintf('BoundingBox %.6f %.6f %.6f %.6f %.6f %.6f \t', ...
                        xyzZero(1), xyzZero(1) + extent(1), ...
                        xyzZero(2), xyzZero(2) + extent(2), ...
                        xyzZero(3), xyzZero(3) + extent(3));
                    for labelId = 1:numel(header.labels)
                        if ~isempty(strtrim(header.labels{labelId}))
                            labelOut = sprintf('%s|%s', labelOut, regexprep(header.labels{labelId}, '\s+', ' '));
                        end
                    end

                    headerFields = sort(setdiff(fieldnames(header), {'labels'}));
                    for fieldIndex = 1:numel(headerFields)
                        imginfo{headerFields{fieldIndex}} = header.(headerFields{fieldIndex});
                    end
                    imginfo{'ImageDescription'} = labelOut;
                    imginfo{'imgClass'} = files(fnIndex).imgClass;
                    if files(fnIndex).color == 3
                        imginfo{'ColorType'} = 'truecolor';
                    else
                        imginfo{'ColorType'} = 'grayscale';
                    end
                end

                if ~isempty(pwb); pwb.increment(); end
            end

            % update pixSize
            imginfo{"pixSize"} = pixSize;

            % Handle custom sections
            if options.customSections
                [files, imginfo, cancelled] = obj.handleCustomSections(files, imginfo, options);
                if cancelled
                    imginfo = dictionary();
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    return;
                end
            end

            % Set number of entries (required by MibDataset.loadModel)
            imginfo{"numEntries"} = noFiles;

            % Generate slice names
            imginfo = obj.generateSliceNames(files, imginfo);
            imginfo = obj.generateSliceSizes(files, imginfo);

            % Finalize image info
            imginfo = obj.finalizeImgInfo(imginfo, files, filenames{1});

            if ~isempty(pwb); pwb.deletePoolWaitbar(); end
        end

        function [img, imginfo] = loadImages(obj, files, imginfo, options)
            % LOADIMAGES - Read MRC data (Standard) or set up a Virtual dataset.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [img, imginfo] = obj.loadImages(files, imginfo, options)
            %
            % **Standard / Model mode** reads each file with :meth:`io.MrcFile.read`:
            % only the custom section when one is set in ``files`` (``xMin``,
            % ``xMax``, ``yMin``, ``yMax``, ``zMin``, ``zMax``, ``xyStep``), slab
            % by slab, converted with ``files(i).mrcConversion``. A float file
            % without usable header statistics is scanned once over the requested
            % sections first. Files whose conversion gives a narrower class are
            % cast into the widest class of the series. The waitbar counts
            % sections and Cancel returns ``img = []``.
            %
            % **Virtual mode** (``datasetMode = 'Virtual'``) reads no pixels and
            % returns the file paths; see the Output Arguments.
            %
            % Input Arguments:
            %   - **files** - structure array from loadMetadata
            %   - **imginfo** - dictionary from loadMetadata
            %   - **options** - *(optional)* struct with fields:
            %
            %     - ``waitbar`` - [logical] show the waitbar; default: ``true``
            %     - ``silentMode`` - [logical] do not ask before converting signed data; default: ``false``
            %     - ``datasetMode`` - [char] ``'Virtual'`` for the Virtual setup
            %
            % Output Arguments:
            %   - **img** - Standard: ``[H W Z C 1]`` array; Virtual: ``[nFiles x 1]``
            %     cell of file paths; ``[]`` when cancelled or failed
            %   - **imginfo** - updated dictionary; in Virtual mode ``imginfo{"Virtual"}``
            %     holds ``.objectType`` (``'mrc'``), ``.seriesName`` (the resolved
            %     conversion struct of each file), ``.slicesPerFile``, ``.filenames``,
            %     ``.transMatrix`` and ``.readerId``
            %
            % **Example 1** - load an MRC stack:
            %
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.ImodLoader();
            %      [imginfo, files] = loader.loadMetadata({'dataset.mrc'}, struct());
            %      [img, imginfo] = loader.loadImages(files, imginfo, struct('waitbar', false));
            %

            % Merge constructor options with runtime options
            if nargin < 4; options = obj.Options; end
            options = obj.mergeOptions(obj.Options, options);

            % Initialize default options
            if ~isfield(options, 'waitbar'); options.waitbar = true; end
            if ~isfield(options, 'silentMode'); options.silentMode = false; end
            if ~isfield(options, 'ParentFigure'); options.ParentFigure = obj.ParentFigure; end

            isVirtual = isfield(options, 'datasetMode') && strcmp(options.datasetMode, 'Virtual');

            % floating point files: one conversion for the whole series, chosen
            % in the "Conversion to integer format" dialog before any pixel is read
            [files, displayRange, cancelled] = obj.chooseFloatConversion(files, options, isVirtual);
            if cancelled
                img = [];
                return;
            end

            % output class: the widest class of the series
            classOrder = {'uint8', 'uint16', 'uint32'};
            [~, classIndex] = ismember({files.imgClass}, classOrder);
            imgClass = classOrder{max(classIndex)};

            if isVirtual
                [img, imginfo] = obj.setupVirtual(files, imginfo, imgClass, displayRange);
                return;
            end

            % Calculate dimensions
            height = max([files.height]);
            width = max([files.width]);
            color = max([files.color]);
            time = max([files.time]);

            if isfield(files, 'zMin')
                maxZ = sum([files.zMax] - [files.zMin] + 1);
            else
                maxZ = sum([files.noLayers]);
            end
            if maxZ == 0
                img = [];
                return;
            end

            % signed densities are shifted to unsigned integers (floats were
            % already confirmed in the conversion dialog)
            isShifted = arrayfun(@(file) strcmp(file.mrcConversion.method, 'offset') && ...
                file.mrcConversion.offset < 0, files);
            if any(isShifted) && ~options.silentMode && ~isempty(options.ParentFigure)
                selection = uiconfirm(options.ParentFigure, ...
                    'The dataset will be converted to unsigned integer class.', ...
                    'Convert image', ...
                    'Options', {'OK', 'Cancel'}, 'Icon', 'warning', 'DefaultOption', 1, 'CancelOption', 2);
                if strcmp(selection, 'Cancel')
                    img = [];
                    return;
                end
            end

            % Pre-allocate image array: [Y, X, Z, C, T]; a single file is
            % returned as read, without a second full-size array and a copy
            if isscalar(files)
                img = [];
            else
                img = zeros(height, width, maxZ, color, time, imgClass);
            end

            pwb = [];
            if options.waitbar && ~isempty(obj.ParentFigure)
                pwb = core.PoolWaitbar(maxZ, 'Please wait...', obj.ParentFigure, 'Loading MRC images...', true);
            end
            cancelFcn = [];
            if ~isempty(pwb); cancelFcn = @() pwb.getCancelState(); end

            layerId = 1;
            for fnIndex = 1:numel(files)
                file = files(fnIndex);
                if ~isempty(pwb) && pwb.getCancelState()
                    pwb.deletePoolWaitbar();
                    img = [];
                    return;
                end

                if isfield(file, 'zMin') && ~isempty(file.zMin)
                    zRange = [file.zMin file.zMax];
                    yRange = [file.yMin file.yMax];
                    xRange = [file.xMin file.xMax];
                    xyStep = file.xyStep;
                else
                    zRange = [NaN NaN];
                    yRange = [NaN NaN];
                    xRange = [NaN NaN];
                    xyStep = 1;
                end

                progressFcn = [];
                if ~isempty(pwb)
                    firstLayer = layerId;
                    progressFcn = @(sectionsDone, ~) pwb.setCurrentIteration(firstLayer - 1 + sectionsDone);
                end

                try
                    mrcFile = io.MrcFile(file.filename);
                    mrcImage = mrcFile.read(ZRange=zRange, YRange=yRange, XRange=xRange, XYStep=xyStep, ...
                        Conversion=file.mrcConversion, CancelFcn=cancelFcn, ProgressFcn=progressFcn);
                    delete(mrcFile);
                catch err
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    utils.dlgs.showErrorDialog(options.ParentFigure, ...
                        sprintf('Error loading MRC file:\n%s', err.message), 'MRC Error', 'Error in io.loaders.ImodLoader');
                    img = [];
                    return;
                end
                if isempty(mrcImage)    % cancelled inside the read
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    img = [];
                    return;
                end

                [fileHeight, fileWidth, fileDepth, fileColors] = size(mrcImage);
                if isscalar(files)
                    img = cast(mrcImage, imgClass);
                else
                    img(1:fileHeight, 1:fileWidth, layerId:layerId + fileDepth - 1, 1:fileColors, 1) = mrcImage;
                end
                layerId = layerId + fileDepth;
            end

            if ~isempty(pwb); pwb.deletePoolWaitbar(); end

            imginfo{'Height'} = height;
            imginfo{'Width'} = width;
            imginfo{'Depth'} = maxZ;
            imginfo{'Time'} = time;
            imginfo{'imgClass'} = imgClass;
            if strcmp(imgClass, 'uint32')
                % counts above 65535 kept as they are: display range from the
                % data, and no second "Conversion to 16bit format" dialog
                imginfo = obj.finalizeIntegerConversion(imginfo, 'uint32', displayRange);
                options.imgStretch = false;
            end

            [img, imginfo] = obj.finalizeImageLoading(img, imginfo, options);
        end
    end

    methods (Access = private)
        function [files, displayRange, cancelled] = chooseFloatConversion(obj, files, options, sampleSections)
            % CHOOSEFLOATCONVERSION - One float -> integer conversion for all float files of the series.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [files, displayRange, cancelled] = obj.chooseFloatConversion(files, options, sampleSections)
            %
            % Float files (modes 2 and 12) are those whose ``mrcConversion``
            % from :meth:`loadMetadata` is ``'drop'`` or ``'stretch'``. Their
            % density ranges are combined: from the header, or, for a file
            % without usable statistics, measured with
            % :meth:`io.MrcFile.scanRange` over the requested sections
            % (Standard) or up to 16 evenly spaced sections
            % (``sampleSections = true``, Virtual - values outside the sampled
            % range saturate). The combined range goes to
            % :meth:`io.loaders.BaseImageLoader.askFloatConversion`, which
            % shows the same dialog as for other floating point formats; it is
            % skipped without a parent window, with ``options.silentMode`` or
            % with ``options.imgStretch = false``, and the default rule applies.
            % The chosen conversion replaces ``.mrcConversion`` and ``.imgClass``
            % of every float file, so the files of a series match.
            %
            % Input Arguments:
            %   - **files** - structure array from :meth:`loadMetadata`
            %   - **options** - [struct] loading options (``silentMode``, ``imgStretch``)
            %   - **sampleSections** - [logical] scan a sample of sections only
            %
            % Output Arguments:
            %   - **files** - updated ``.mrcConversion`` and ``.imgClass``
            %   - **displayRange** - [1x2 double] ``[min max]`` display range when
            %     the counts are kept in ``uint32``, otherwise ``[]``
            %   - **cancelled** - [logical] the user cancelled the dialog
            %
            cancelled = false;
            displayRange = [];
            isFloat = arrayfun(@(file) ismember(file.mrcConversion.method, {'drop', 'stretch'}), files);
            if ~any(isFloat); return; end

            minValue = Inf;
            maxValue = -Inf;
            floatClass = 'single';
            for fileIndex = reshape(find(isFloat), 1, [])
                file = files(fileIndex);
                mrcFile = io.MrcFile(file.filename);
                [fileMin, fileMax, isValid] = mrcFile.headerRange();
                if ~isValid
                    numSections = mrcFile.Header.nZ;
                    if sampleSections
                        sections = unique(round(linspace(1, numSections, min(numSections, 16))));
                    elseif isfield(file, 'zMin') && ~isempty(file.zMin)
                        sections = file.zMin:file.zMax;
                    else
                        sections = 1:numSections;
                    end
                    [fileMin, fileMax] = mrcFile.scanRange(sections);
                end
                if mrcFile.Header.mode == 12; floatClass = 'half'; end
                delete(mrcFile);
                minValue = min(minValue, fileMin);
                maxValue = max(maxValue, fileMax);
            end
            if ~isfinite(minValue) || ~isfinite(maxValue)
                minValue = 0;
                maxValue = 1;
            end

            askOptions = options;
            if isempty(obj.ParentFigure); askOptions.silentMode = true; end
            [modeIndex, stretchMin, stretchMax] = obj.askFloatConversion(floatClass, minValue, maxValue, askOptions);
            if isempty(modeIndex)
                cancelled = true;
                return;
            end

            if modeIndex == 1
                conversion = io.MrcFile.floatConversion(minValue, maxValue, 'drop');
                if strcmp(conversion.outputClass, 'uint32')
                    displayRange = [fix(max(0, minValue)), fix(maxValue)];
                end
            else
                conversion = io.MrcFile.floatConversion(stretchMin, stretchMax, 'stretch');
            end
            [files(isFloat).mrcConversion] = deal(conversion);
            [files(isFloat).imgClass] = deal(conversion.outputClass);
        end

        function [img, imginfo] = setupVirtual(obj, files, imginfo, imgClass, displayRange)
            % SETUPVIRTUAL - Virtual mode: return paths and the Virtual struct, read no pixels.
            %
            % The float conversion is already resolved by :meth:`chooseFloatConversion`;
            % a conversion still flagged ``needsScan`` is resolved here on up to 16
            % evenly spaced sections, so that opening a large stack stays fast.
            % ``imgClass`` is the widest class of the series; for ``uint32`` the
            % display range is set to ``displayRange``.
            nFiles = numel(files);
            img = cell([nFiles 1]);

            Virtual.objectType    = repmat({'mrc'}, [nFiles 1]);
            Virtual.seriesName    = cell([nFiles 1]);
            Virtual.slicesPerFile = zeros([nFiles 1]);
            Virtual.filenames     = cell([nFiles 1]);
            Virtual.transMatrix   = cell([nFiles 1]);

            for fileIndex = 1:nFiles
                conversion = files(fileIndex).mrcConversion;
                if conversion.needsScan
                    mrcFile = io.MrcFile(files(fileIndex).filename);
                    numSections = mrcFile.Header.nZ;
                    sampleSections = unique(round(linspace(1, numSections, min(numSections, 16))));
                    conversion = mrcFile.resolveConversion(conversion, sampleSections);
                    delete(mrcFile);
                end
                img{fileIndex}                   = files(fileIndex).filename;
                Virtual.filenames{fileIndex}     = files(fileIndex).filename;
                Virtual.seriesName{fileIndex}    = conversion;
                Virtual.slicesPerFile(fileIndex) = files(fileIndex).noLayers;
            end

            % maps each global section index to its source file index, [totalZ x 1]
            Virtual.readerId = reshape(repelem(1:nFiles, Virtual.slicesPerFile), [], 1);

            imginfo{"Height"} = max([files.height]);
            imginfo{"Width"}  = max([files.width]);
            imginfo{"Depth"}  = sum([files.noLayers]);
            imginfo{"Colors"} = max([files.color]);
            imginfo{"Time"}   = 1;
            imginfo{"imgClass"} = imgClass;
            if strcmp(imgClass, 'uint32')
                imginfo = obj.finalizeIntegerConversion(imginfo, 'uint32', displayRange);
            end
            imginfo{"Virtual"} = Virtual;
        end
    end

    methods (Access = protected)
        function tf = readsSliceRanges(~, file, ~)
            % READSSLICERANGES - See :meth:`io.loaders.BaseImageLoader.readsSliceRanges`.
            % The conversion comes from the header, the same for every part, unless a
            % float file has no density range there and the voxels have to be scanned.
            tf = ~file.mrcConversion.needsScan;
        end
    end
end
