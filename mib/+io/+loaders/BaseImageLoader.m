classdef (Abstract) BaseImageLoader < handle
% BASEIMAGELOADER - Abstract base class for image format loaders.
%
% Base class providing common functionality shared across all image format loaders
% in MIB. Defines the interface that all loaders must implement and provides utility
% methods for handling custom sections, bounding box calculations, and slice name
% generation. Child classes (BioFormatsStdLoader, HDF5HeaderLoader, etc.) extend
% this class to implement format-specific metadata and image loading logic.
    
    properties
        Options struct  % Options structure passed during construction
        mibPath  (1,:) char = ''
        % Path to MIB installation directory.
        % Used for resource lookup and dialog icons.
        % Set from options.mibPath at construction time; empty in standalone use.
        ParentFigure = []
        % Handle to the main MIB application window.
        % Required as parent for uiprogressdlg progress bars.
        % Set from options.ParentFigure at construction time; empty in standalone use.
    end
    
    methods (Abstract)
        [imginfo, files] = loadMetadata(obj, filenames, options)
        % LOADMETADATA - Load metadata for image files (abstract method).
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [imginfo, files] = obj.loadMetadata(filenames, options)
        %
        % This abstract method must be implemented by child classes to extract
        % format-specific metadata from image files.
        %
        % Input Arguments:
        %   - **filenames** - [cell] cell array with filenames of images to load
        %   - **options** - *(optional)* [struct] options for metadata loading
        %
        % Output Arguments:
        %   - **imginfo** - [dictionary] image metadata, including ``pixSize`` structure
        %   - **files** - [struct array] file information and dimensions

        [img, imginfo] = loadImages(obj, files, imginfo, options)
        % LOADIMAGES - Load image data from files (abstract method).
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      [img, imginfo] = obj.loadImages(files, imginfo, options)
        %
        % This abstract method must be implemented by child classes to load
        % actual image data using format-specific readers.
        %
        % Input Arguments:
        %   - **files** - [struct array] from ``loadMetadata`` with file information
        %   - **imginfo** - [dictionary] from ``loadMetadata`` with image metadata
        %   - **options** - *(optional)* [struct] options for image loading
        %
        % Output Arguments:
        %   - **img** - [matrix] loaded image dataset ``[height, width, colors, depth]``
        %   - **imginfo** - [dictionary] updated with final metadata
    end

    methods
        function source = openSliceRange(obj, filename, options)
            % OPENSLICERANGE - Examine a volume file that is to be read a few slices at a time.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      source = loader.openSliceRange(filename, options)
            %
            % Reads only the metadata, once: ``source`` holds all that
            % :meth:`readSliceRange` needs, so it can be sent to parallel workers and a
            % loader that asks the user something (the dataset of an HDF5 file) asks
            % one time per file.
            %
            % A file qualifies when its format can be read by slice range without
            % decoding the rest (:meth:`readsSliceRanges` of the loader) *and* every
            % part gets the intensities of a whole read. Floating point and uint32
            % images are scaled to 16 bit by the range of the loaded part, so they do
            % not qualify, except for MRC files with the range in their header and
            % uint32 images with ``options.intensityRange`` or ``options.imgStretch = false``.
            %
            % Input Arguments:
            %   - **filename** - [char] path of the file
            %   - **options** - [struct] as for :meth:`loadMetadata`, and the
            %     ``intensityRange`` and ``imgStretch`` later given to :meth:`readSliceRange`
            %
            % Output Arguments:
            %   - **source** - [struct] for :meth:`readSliceRange`; ``.depth`` is the
            %     number of slices. ``[]`` - the file is a single image or has to be
            %     read whole
            %
            % **Example** - the first 16 slices of a volume:
            %
            %   .. code-block:: matlab
            %
            %      source = loader.openSliceRange('stack.mrc', struct('waitbar', false));
            %      block = loader.readSliceRange(source, 1, 16, struct('silentMode', true));
            source = [];
            [imginfo, files] = obj.loadMetadata({filename}, options);
            if ~isa(imginfo, 'dictionary') || ~isConfigured(imginfo) || ~isKey(imginfo, 'Height'); return; end
            if ~isscalar(files) || files.noLayers < 2 || ~obj.readsSliceRanges(files, options); return; end
            source = struct('file', files, 'imginfo', imginfo, 'depth', files.noLayers);
        end

        function block = readSliceRange(obj, source, first, last, options)
            % READSLICERANGE - Read slices first..last of a file examined by :meth:`openSliceRange`.
            %
            % Uses the custom section fields of :meth:`loadImages` (``zMin``, ``zMax``,
            % full width and height), so the pixels are those of a whole read.
            %
            % Input Arguments:
            %   - **source** - [struct] from :meth:`openSliceRange`
            %   - **first**, **last** - [double] 1-based slices of the file
            %   - **options** - [struct] as for :meth:`loadImages`
            %
            % Output Arguments:
            %   - **block** - ``[height width last-first+1 colors time]``
            file = source.file;
            file.xMin = 1; file.xMax = file.width;
            file.yMin = 1; file.yMax = file.height;
            file.zMin = first; file.zMax = last;
            file.xyStep = 1;
            file.noLayers = last - first + 1;
            options.waitbar = false;
            block = obj.loadImages(file, source.imginfo, options);
            if isempty(block)
                error('io:BaseImageLoader:cannotReadSlices', 'Slices %d-%d cannot be read from the file:\n%s', ...
                    first, last, file.filename);
            end
        end

        function range = askIntensityRange(obj, parentFigure, range, limits, header)
            % ASKINTENSITYRANGE - Ask for the uint32 intensities that become 0 and 65535.
            %
            % Input Arguments:
            %   - **parentFigure** - parent window of the dialog or ``[]``
            %   - **range** - [1x2 double] suggested minimum and maximum
            %   - **limits** - [1x2 double] lowest and highest value that can be entered
            %   - **header** - [char] text above the fields, ``''`` for none
            %
            % Output Arguments:
            %   - **range** - [1x2 double] minimum and maximum, ``[]`` when cancelled
            prompt = {sprintf('Enter minimal intensity value\n(this value will be set to 0)'); ...
                      sprintf('Enter maximal intensity value\n(this value will be set to 65535)')};
            defAns = {struct('Spinner', true, 'Value', range(1), 'Limits', [limits(1) limits(2)-1], 'Step', 1, 'Round', true); ...
                      struct('Spinner', true, 'Value', range(2), 'Limits', [limits(1)+1 limits(2)], 'Step', 1, 'Round', true)};

            mibInputMultiDlgOpt.WindowWidth = 400;
            mibInputMultiDlgOpt.WindowHeight = 180;
            if ~isempty(header)
                mibInputMultiDlgOpt.WindowWidth = 480;
                mibInputMultiDlgOpt.WindowHeight = 250;
                mibInputMultiDlgOpt.HeaderLines = 3;
            end
            mibInputMultiDlgOpt.SectionsColumnWidths = {'fit', 100};
            mibInputMultiDlgOpt.mibPath = obj.mibPath;
            answer = utils.dlgs.inputUniversalDlg(parentFigure, ...
                header, prompt, defAns, 'Conversion to 16bit format', mibInputMultiDlgOpt);
            range = [];
            if isempty(answer); return; end
            range = [answer{1}, max(answer{2}, answer{1} + 1)];
        end
    end
    
    methods (Access = protected)
        function tf = readsSliceRanges(~, ~, ~)
            % READSSLICERANGES - True when :meth:`loadImages` reads only ``zMin..zMax`` of this file.
            %
            % Overridden by the loaders that can; ``false`` here. The answer must also
            % be ``false`` when a part would get other intensities than the whole
            % volume, see :meth:`keepsIntensities`.
            %
            % Input Arguments:
            %   - **file** - [struct] element of ``files`` from :meth:`loadMetadata`
            %   - **options** - [struct] from :meth:`openSliceRange`
            %
            % Output Arguments:
            %   - **tf** - [logical]
            tf = false;
        end

        function tf = keepsIntensities(~, file, options)
            % KEEPSINTENSITIES - True when a part of the file is loaded with the intensities of a whole read.
            %
            % Float and uint32 images are converted to 16 bit with the minimum and
            % maximum of the loaded part (:meth:`convertFloatImage`,
            % :meth:`stretch32bitImage`), so their parts would not match, unless
            % a uint32 image is scaled with a given range or not at all.
            tf = ~ismember(file.imgClass, {'uint32', 'single', 'double'});
            if strcmp(file.imgClass, 'uint32')
                tf = (isfield(options, 'intensityRange') && ~isempty(options.intensityRange)) || ...
                    (isfield(options, 'imgStretch') && ~options.imgStretch);
            end
        end

        function initBaseProps(obj, options)
            % INITBASEPROPS - Extract mibPath and ParentFigure from options struct into properties.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.initBaseProps(options)
            %
            % Call this at the end of every concrete loader constructor after
            % ``obj.Options`` has been set.
            %
            % Input Arguments:
            %   - **options** - *(optional)* struct with recognized fields:
            %
            %     - ``.mibPath`` - [char] path to MIB installation directory
            %     - ``.ParentFigure`` - handle to main MIB window for ``uiprogressdlg``
            %
            %     Both fields are optional; absent or empty values are silently ignored.
            %
            % Output Arguments:
            %   (none)
            %
            if nargin < 2 || isempty(options); return; end
            if isfield(options, 'mibPath') && ~isempty(options.mibPath)
                obj.mibPath = options.mibPath;
            end
            if isfield(options, 'ParentFigure') && ~isempty(options.ParentFigure)
                obj.ParentFigure = options.ParentFigure;
            end
        end

        function wb = createProgressDialog(obj, title, message, cancelable, indeterminate)
            % CREATEPROGRESSDIALOG - Create a uiprogressdlg attached to obj.ParentFigure, or return [].
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      wb = obj.createProgressDialog(title, message, cancelable, indeterminate)
            %
            % When no valid parent is available (standalone or headless use),
            % an empty array is returned.
            %
            % Input Arguments:
            %   - **title** - [char] dialog title bar text
            %   - **message** - [char] dialog body message
            %   - **cancelable** - *(optional)* [logical] show Cancel button; default: ``false``
            %   - **indeterminate** - *(optional)* [logical] indeterminate spinner mode; default: ``false``
            %
            % Output Arguments:
            %   - **wb** - ``matlab.ui.dialog.ProgressDialog`` handle, or ``[]`` when no
            %     parent figure is available. Callers must guard all ``wb`` access
            %     with ``if ~isempty(wb) ... end``
            %
            if nargin < 4; cancelable    = false; end
            if nargin < 5; indeterminate = false; end

            wb = [];
            if isempty(obj.ParentFigure); return; end
            try
                if ~isvalid(obj.ParentFigure); return; end
            catch; return; end

            try
                args = {'Title', title, 'Message', message};
                if indeterminate; args = [args, {'Indeterminate', 'on'}]; end
                if cancelable;    args = [args, {'Cancelable', 'on'}];    end
                wb = uiprogressdlg(obj.ParentFigure, args{:});
            catch
                wb = [];
            end
        end

        function [files, imginfo, cancelled] = handleCustomSections(obj, files, imginfo, options)
            % HANDLECUSTOMSECTIONS - Handle custom section loading dialog and adjustments.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [files, imginfo, cancelled] = obj.handleCustomSections(files, imginfo, options)
            %
            % This method displays a dialog for selecting a custom region to load
            % and adjusts the files structure, pixel size, and metadata accordingly.
            % It supports XY binning, Z range selection, and file subsampling.
            %
            % Input Arguments:
            %   - **files** - structure array with file information:
            %
            %     - ``.filename`` - [char] full filename
            %     - ``.width`` - [numeric] image width
            %     - ``.height`` - [numeric] image height
            %     - ``.noLayers`` - [numeric] number of image frames
            %
            %   - **imginfo** - dictionary with image metadata; key ``'pixSize'``
            %     holds a structure with voxel dimensions:
            %
            %     - ``.x`` - [numeric] pixel width in physical units
            %     - ``.y`` - [numeric] pixel height in physical units
            %     - ``.z`` - [numeric] slice thickness in physical units
            %     - ``.units`` - [char] physical units label
            %
            %   - **options** - struct with settings:
            %
            %     - ``.customSections`` - [logical] load custom region
            %     - ``.customSectionsSettings`` - *(optional)* [struct] saved region bounds
            %     - ``.xMin`` - [numeric] min X coordinate
            %     - ``.xMax`` - [numeric] max X coordinate
            %     - ``.yMin`` - [numeric] min Y coordinate
            %     - ``.yMax`` - [numeric] max Y coordinate
            %     - ``.zMin`` - [numeric] min Z coordinate
            %     - ``.zMax`` - [numeric] max Z coordinate
            %     - ``.xyStep`` - [numeric] XY binning step
            %     - ``.mibPath`` - [char] path to MIB directory
            %     - ``.ParentFigure`` - handle to the parent window
            %     - ``.waitbar`` - [logical] show or hide the waitbar
            %
            % Output Arguments:
            %   - **files** - updated structure array with custom section parameters
            %     (``.xMin``, ``.xMax``, ``.yMin``, ``.yMax``, ``.zMin``, ``.zMax``, ``.xyStep``
            %     added/updated; dimensions `` `.width` ``, `` `.height` ``, `` `.noLayers` `` adjusted)
            %   - **imginfo** - updated dictionary with adjusted ``'pixSize'`` structure
            %   - **cancelled** - [logical] ``true`` if user cancelled the dialog
            %
            % **Example 1** - load custom section with user dialog:
            %
            %   .. code-block:: matlab
            %
            %      [files, imginfo, cancelled] = obj.handleCustomSections(files, imginfo, options);
            %      if cancelled; return; end
            %
            
            cancelled = false;
            
            if ~options.customSections
                return;
            end
            
            % Calculate maximum dimensions across all files
            maxWidthSeries = max([files.width]);
            maxHeightSeries = max([files.height]);
            maxDepthSeries = max([files.noLayers]);
            
            % Define dialog prompts
            prompts = {sprintf('X min'); sprintf('X max (%d px)', maxWidthSeries); ...
                sprintf('Y min'); sprintf('Y max (%d px)', maxHeightSeries); ...
                sprintf('Z min'); sprintf('Z max (%d px)', maxDepthSeries); ...
                'XY step (not for BioFormats)'; 'Load each Nth file'};
            
            % Set default values from settings or use max dimensions
            if isfield(options, 'customSectionsSettings')
                defAns = {
                    struct('Spinner', true, 'Value', options.customSectionsSettings.xMin, 'Limits', [1 maxWidthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', options.customSectionsSettings.xMax, 'Limits', [1 maxWidthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', options.customSectionsSettings.yMin, 'Limits', [1 maxHeightSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', options.customSectionsSettings.yMax, 'Limits', [1 maxHeightSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', options.customSectionsSettings.zMin, 'Limits', [1 maxDepthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', options.customSectionsSettings.zMax, 'Limits', [1 maxDepthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', options.customSectionsSettings.xyStep, 'Limits', [1 Inf], 'Round', true), ...
                    struct('Spinner', true, 'Value', 1, 'Limits', [1 Inf], 'Round', true)};
            else
                defAns = {
                    struct('Spinner', true, 'Value', 1, 'Limits', [1 maxWidthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', maxWidthSeries, 'Limits', [1 maxWidthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', 1, 'Limits', [1 maxHeightSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', maxHeightSeries, 'Limits', [1 maxHeightSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', 1, 'Limits', [1 maxDepthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', maxDepthSeries, 'Limits', [1 maxDepthSeries], 'Round', true), ...
                    struct('Spinner', true, 'Value', 1, 'Limits', [1 Inf], 'Round', true), ...
                    struct('Spinner', true, 'Value', 1, 'Limits', [1 Inf], 'Round', true)};
            end
            
            % Show dialog
            dlgTitle = 'Define region to load';
            header = 'Provide image range to load';
            dlgOptions.Columns = 2;
            dlgOptions.WindowWidth = 640;
            dlgOptions.WindowHeight = 260;
            dlgOptions.mibPath = obj.mibPath;

            parentFig = obj.ParentFigure;
            if isempty(parentFig) && isfield(options, 'ParentFigure')
                parentFig = options.ParentFigure;
            end
            answer = utils.dlgs.inputUniversalDlg(parentFig, header, prompts, defAns, dlgTitle, dlgOptions);
            
            if isempty(answer)
                if options.waitbar; delete(options.waitbar); end
                cancelled = true;
                return;
            end
            
            pixSize = imginfo("pixSize");

            % Extract user selections
            xMin = answer{1};
            xMax = answer{2};
            yMin = answer{3};
            yMax = answer{4};
            zMin = answer{5};
            zMax = answer{6};
            xyStep = answer{7};
            fileLoadStep = answer{8};
            
            % Adjust files if loading every Nth file
            if fileLoadStep > 1
                files = files(1:fileLoadStep:numel(files));
            end
            
            % Correct pixel size for XY binning
            if xyStep > 1
                pixSize.x = pixSize.x * xyStep;
                pixSize.y = pixSize.y * xyStep;
            end
            
            % Update files structure with custom section parameters
            for i = 1:numel(files)
                files(i).xMin = max(xMin, 1);
                files(i).xMax = min(xMax, maxWidthSeries);
                files(i).yMin = max(yMin, 1);
                files(i).yMax = min(yMax, maxHeightSeries);
                files(i).zMin = max(zMin, 1);
                files(i).zMax = min(zMax, maxDepthSeries);
                files(i).xyStep = xyStep;
                files(i).height = ceil((files(i).yMax - files(i).yMin + 1) / xyStep);
                files(i).width = ceil((files(i).xMax - files(i).xMin + 1) / xyStep);
                files(i).noLayers = files(i).zMax - files(i).zMin + 1;
            end
            % update pixSize in imginfo dictionary
            imginfo("pixSize") = pixSize;
        end
        
        function imginfo = handleDimensionMismatches(~, files, imginfo)
            % HANDLEDIMENSIONMISMATCHES - Handle dimension mismatches and recalculate bounding box.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      imginfo = obj.handleDimensionMismatches(files, imginfo)
            %
            % This method updates the ``ImageDescription`` field with correct bounding
            % box coordinates when files have different dimensions or when custom
            % sections are loaded. It ensures spatial consistency across the dataset.
            %
            % Input Arguments:
            %   - **files** - structure array with file information:
            %
            %     - ``.width`` - [numeric] image width
            %     - ``.height`` - [numeric] image height
            %     - ``.noLayers`` - [numeric] number of layers
            %     - ``.xMin``, ``.xMax``, ``.yMin``, ``.yMax`` - *(optional)* [numeric] region coordinates
            %     - ``.zMin``, ``.zMax`` - *(optional)* [numeric] slice range
            %
            %   - **imginfo** - dictionary with image metadata:
            %
            %     - ``'ImageDescription'`` - [char] description with ``BoundingBox`` info
            %     - ``'pixSize'`` - structure with voxel dimensions (``.x``, ``.y``, ``.z``)
            %
            % Output Arguments:
            %   - **imginfo** - updated dictionary with recalculated ``BoundingBox`` in ``'ImageDescription'``
            %
            % **Example 1** - recalculate bounding box for mismatched dimensions:
            %
            %   .. code-block:: matlab
            %
            %      imginfo = obj.handleDimensionMismatches(files, imginfo);
            %
            
            % get pixSize
            pixSize = imginfo{"pixSize"};

            % Check if dimension mismatch exists
            if numel(unique([files.width])) > 1 || numel(unique([files.height])) > 1
                if isfield(files, 'xMin')  % custom sections - recalculate bounding box
                    bbStart = strfind(imginfo{"ImageDescription"}, 'BoundingBox');
                    if ~isempty(bbStart)
                        brakePnt = strfind(imginfo{"ImageDescription"}, '|');
                        if isempty(brakePnt)
                            brakePnt = numel(imginfo{"ImageDescription"}) + 1;
                        end
                        try
                            brakePnt = brakePnt(1);
                            bbString = imginfo{"ImageDescription"};
                            bb = str2num(bbString(bbStart+11:brakePnt-1)); %#ok<ST2NM>
                        catch err
                            bb = [0 0 0 0 0 0];
                        end
                    else
                        bb = [0 0 0 0 0 0];
                    end
                    
                    if isfield(files, 'xMin')  % custom sections
                        bb(1) = bb(1) + (files(1).xMin - 1) * pixSize.x;  % xMin
                        bb(2) = bb(1) + (files(1).xMax - files(1).xMin) * pixSize.x;  % xMax
                        bb(3) = bb(3) + (files(1).yMin - 1) * pixSize.y;  % yMin
                        bb(4) = bb(3) + (files(1).yMax - files(1).yMin) * pixSize.y;  % yMax
                        bb(5) = bb(5) + (files(1).zMin - 1) * pixSize.z;  % zMin
                        bb(6) = bb(5) + (files(1).zMax - files(1).zMin) * pixSize.z;  % zMax
                    else
                        bb(2) = max([files.width]) * pixSize.x - bb(1);
                        bb(4) = max([files.height]) * pixSize.y - bb(3);
                        bb(6) = sum([files.noLayers]) * pixSize.z - bb(5);
                    end
                    
                    str2 = sprintf('BoundingBox %.5f %.5f %.5f %.5f %.5f %.5f ', bb(1), bb(2), bb(3), bb(4), bb(5), bb(6));
                    currtext = imginfo{"ImageDescription"};
                    bbinfoexist = strfind(currtext, 'BoundingBox');
                    
                    if bbinfoexist == 1
                        spaces = strfind(currtext, ' ');
                        if ~isempty(spaces)
                            imginfo{"ImageDescription"} = [str2 currtext(spaces(7):end)];
                        else
                            imginfo{"ImageDescription"} = str2;
                        end
                    else
                        imginfo{"ImageDescription"} = [str2 ' ' currtext];
                    end
                end
            elseif isfield(files, 'xMin')  % custom sections without dimension mismatch
                bb = [0 0 0 0 0 0];
                bb(1) = bb(1) + (files(1).xMin - 1) * pixSize.x;
                bb(2) = bb(1) + (files(1).xMax - files(1).xMin) * pixSize.x;
                bb(3) = bb(3) + (files(1).yMin - 1) * pixSize.y;
                bb(4) = bb(3) + (files(1).yMax - files(1).yMin) * pixSize.y;
                bb(5) = bb(5) + (files(1).zMin - 1) * pixSize.z;
                bb(6) = bb(5) + (files(1).zMax - files(1).zMin) * pixSize.z;
                
                bbString = sprintf('BoundingBox %.5f %.5f %.5f %.5f %.5f %.5f ', bb(1), bb(2), bb(3), bb(4), bb(5), bb(6));
                imginfo{"ImageDescription"} = bbString;
            end
        end
        
        function imginfo = generateSliceNames(~, files, imginfo)
            % GENERATESLICENAMES - Generate slice names from filenames.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      imginfo = obj.generateSliceNames(files, imginfo)
            %
            % This method creates a cell array of slice names based on the source
            % filenames. Each slice is named after the file it originated from,
            % which helps track data provenance in multi-file datasets.
            %
            % Input Arguments:
            %   - **files** - structure array with file information:
            %
            %     - ``.filename`` - [char] full filename
            %     - ``.noLayers`` - [numeric] number of layers per file
            %
            %   - **imginfo** - dictionary with image metadata
            %
            % Output Arguments:
            %   - **imginfo** - updated dictionary with ``'SliceName'`` field (cell array of slice names for each layer)
            %
            % **Example 1** - generate slice names and display the first one:
            %
            %   .. code-block:: matlab
            %
            %      imginfo = obj.generateSliceNames(files, imginfo);
            %      disp(imginfo{"SliceName"}{1});
            %
            
            if numel(files) > 1
                totalLayers = sum([files.noLayers]);
                SliceName = cell(totalLayers, 1);
                index = 1;
                for fileId = 1:numel(files)
                    [~, fnShort, ext] = fileparts(files(fileId).filename);
                    fullName = [fnShort, ext];
                    endIdx = index + files(fileId).noLayers - 1;
                    SliceName(index:endIdx) = {fullName};
                    index = endIdx + 1;
                end
                imginfo{"SliceName"} = SliceName;
            else
                [~, fnShort, ext] = fileparts(files.filename);
                imginfo{"SliceName"} = {[fnShort, ext]};
            end
        end

        function imginfo = generateSliceSizes(~, files, imginfo)
            % GENERATESLICESIZES - Generate per-slice original dimensions when sizes differ.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      imginfo = obj.generateSliceSizes(files, imginfo)
            %
            % This method creates a cell array of [height, width] vectors per slice
            % when the loaded files have different spatial dimensions. When all files
            % share the same height and width, the method does nothing (SliceSize
            % stays at its default empty value), avoiding unnecessary overhead.
            %
            % Input Arguments:
            %   - **files** - structure array with file information:
            %
            %     - ``.height`` - [numeric] image height for this file
            %     - ``.width`` - [numeric] image width for this file
            %     - ``.noLayers`` - [numeric] number of layers per file
            %
            %   - **imginfo** - dictionary with image metadata
            %
            % Output Arguments:
            %   - **imginfo** - updated dictionary with ``'SliceSize'`` field
            %     (``[N×2]`` double matrix, each row ``[height, width]``) when dimensions differ;
            %     unchanged otherwise
            %
            % **Example 1** - generate slice sizes and display the first one:
            %
            %   .. code-block:: matlab
            %
            %      imginfo = obj.generateSliceSizes(files, imginfo);
            %      disp(imginfo{"SliceSize"}(1,:));  % e.g. [512, 256]
            %

            heights = [files.height];
            widths  = [files.width];
            if numel(unique(heights)) > 1 || numel(unique(widths)) > 1
                totalLayers = sum([files.noLayers]);
                SliceSize = zeros(totalLayers, 2);
                index = 1;
                for fileId = 1:numel(files)
                    endIdx = index + files(fileId).noLayers - 1;
                    SliceSize(index:endIdx, :) = repmat([files(fileId).height, files(fileId).width], [files(fileId).noLayers, 1]);
                    index = endIdx + 1;
                end
                imginfo{"SliceSize"} = SliceSize;
            end
        end

        function imginfo = finalizeImgInfo(~, imginfo, files, filename)
            % FINALIZEIMGINFO - Finalize imginfo dictionary with missing values.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      imginfo = obj.finalizeImgInfo(imginfo, files, filename)
            %
            % Input Arguments:
            %   - **imginfo** - dictionary with image metadata; used/updated keys:
            %
            %     - ``'MaxInt'`` - [numeric] max value available for the data class
            %     - ``'Colors'`` - [numeric] number of color channels
            %     - ``'imgClass'`` - [char] image class (``'uint8'``, ``'uint16'``, etc.)
            %     - ``'Depth'`` - [numeric] total number of sections
            %     - ``'Height'`` - [numeric] image height
            %     - ``'Width'`` - [numeric] image width
            %     - ``'Time'`` - [numeric] number of time points
            %     - ``'Filename'`` - [char] final filename for the combined dataset
            %
            %   - **files** - structure array with file information:
            %
            %     - ``.width`` - [numeric] image width
            %     - ``.height`` - [numeric] image height
            %     - ``.noLayers`` - [numeric] number of layers
            %     - ``.color`` - [numeric] number of color channels
            %     - ``.time`` - [numeric] number of time points
            %     - ``.imgClass`` - [char] image class
            %     - ``.xMin``, ``.xMax``, ``.yMin``, ``.yMax`` - *(optional)* [numeric] region coordinates
            %     - ``.zMin``, ``.zMax`` - *(optional)* [numeric] slice range
            %
            %   - **filename** - [char] final filename to store in ``imginfo``
            %
            % Output Arguments:
            %   - **imginfo** - updated dictionary with computed/filled-in values
            %
            
            % update Max value depending on the class
            switch files(1).imgClass
                case {'single', 'double'}
                    imginfo{"MaxInt"} = realmax(files(1).imgClass);
                otherwise
                    imginfo{"MaxInt"} = double(intmax(files(1).imgClass));
            end

            % sync viewPort.max to MaxInt so 16-bit images aren't displayed
            % with a uint8 ceiling (255) when no loader has set it explicitly
            viewPort = imginfo{"viewPort"};
            viewPort.max = imginfo{"MaxInt"};
            imginfo{"viewPort"} = viewPort;

            % update the lutColors
            if isKey(imginfo, 'lutColors')
                currColors = imginfo{'lutColors'};
                numColors = size(currColors, 1); % current number of colors in LUT
                numNeeded = max([files.color]);        % required number of colors in LUT
                
                if numNeeded > numColors
                    % Use modular indexing to repeat the pattern
                    lutColors = currColors(mod(0:numNeeded-1, numColors) + 1, :);
                    imginfo{'lutColors'} = lutColors;
                end
            end

            % update other fields
            imginfo{"Colors"} = files(1).color;
            imginfo{"imgClass"} = files(1).imgClass;
            imginfo{"Depth"} = sum([files.noLayers]);
            imginfo{"Filename"} = filename;

            % Dimensions of the combined dataset, derived from files() with the
            % same formulas every loader's loadImages uses, so metadata read on
            % its own already describes what a later load will return.
            %
            % These used to be guarded by isempty() and therefore never ran:
            % core.MibImage.initializeImgInfo seeds Height/Width with 512 and
            % Time with 1, and none of those is empty, so every loader reported
            % a 512x512 dataset until loadImages overwrote it. The Depth and
            % Colors guards were dead twice over - both keys are assigned
            % unconditionally a few lines above - and are gone.
            imginfo{"Height"} = max([files.height]);
            imginfo{"Width"}  = max([files.width]);
            imginfo{"Time"}   = max([files.time]);
        end

        function merged = mergeOptions(~, opts1, opts2)
            % MERGEOPTIONS - Merge two options structures, with opts2 taking precedence.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      merged = obj.mergeOptions(opts1, opts2)
            %
            % This utility method combines two options structures, where fields
            % in ``opts2`` override those in ``opts1``. This allows runtime options to
            % override constructor options.
            %
            % Input Arguments:
            %   - **opts1** - *(optional)* struct, first options structure (lower priority)
            %   - **opts2** - *(optional)* struct, second options structure (higher priority)
            %
            % Output Arguments:
            %   - **merged** - struct, merged options structure with ``opts2`` fields overriding ``opts1``
            %
            % **Example 1** - merge options with higher-priority override:
            %
            %   .. code-block:: matlab
            %
            %      opts1.waitbar = false;
            %      opts2.waitbar = true;
            %      merged = obj.mergeOptions(opts1, opts2);
            %      % merged.waitbar will be true
            %
            
            merged = opts1;
            if isempty(opts2); return; end
            
            fields = fieldnames(opts2);
            for i = 1:numel(fields)
                merged.(fields{i}) = opts2.(fields{i});
            end
        end

        function [img, imginfo] = finalizeImageLoading(obj, img, imginfo, options)
            % FINALIZEIMAGELOADING - Finalize image loading by stretching uint32 and setting color type.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [img, imginfo] = obj.finalizeImageLoading(img, imginfo, options)
            %
            % This method handles uint32-to-uint16 conversion (when ``options.imgStretch`` is ``true``),
            % float-to-uint16 conversion (see ``convertFloatImage``, always applied) and
            % ensures ``ColorType`` and ``Colormap`` are properly set in imginfo.
            %
            % Input Arguments:
            %   - **img** - [matrix] image data
            %   - **imginfo** - [dictionary] image information; updated keys:
            %
            %     - ``'ColorType'`` - [char] color space: ``'grayscale'`` | ``'multichannel'`` | ``'indexed'``
            %     - ``'Colormap'`` - *(optional)* [numeric] colormap for indexed images
            %     - ``'ColorTable'`` - *(optional)* [numeric] color lookup table (copied to Colormap if set)
            %     - ``'ImageDescription'`` - *(optional)* [char] image description (created if missing)
            %
            %   - **options** - [struct] settings:
            %
            %     - ``.imgStretch`` - [logical] apply uint32-to-uint16 conversion; default: ``false``
            %     - ``.intensityRange`` - *(optional)* see ``stretch32bitImage``
            %     - ``.ParentFigure`` - [handle] parent window for dialogs
            %
            % Output Arguments:
            %   - **img** - [matrix] processed image (may be uint16 after stretching, or ``[]`` if cancelled)
            %   - **imginfo** - [dictionary] updated with finalized color type and mapping

            % Handle uint32 to uint16 conversion
            if isa(img, 'uint32') && options.imgStretch
                [img, imginfo] = obj.stretch32bitImage(img, imginfo, options);
                if isempty(img); return; end
            elseif isfloat(img)
                % MIB operates with integer images, so floating point data is
                % always converted; options.imgStretch and options.silentMode
                % only decide whether the conversion mode is asked from the user
                [img, imginfo] = obj.convertFloatImage(img, imginfo, options);
                if isempty(img); return; end
            end

            % Set color type
            if ~isKey(imginfo, "ColorType")
                if size(img, 4) == 1
                    imginfo{"ColorType"} = 'grayscale';
                else
                    imginfo{"ColorType"} = 'multichannel';
                end
            else
                if strcmp(imginfo{"ColorType"}, 'indexed')
                    if ~isKey(imginfo, "Colormap")
                        % Copy ColorTable to Colormap for indexed images
                        imginfo{"Colormap"} = imginfo{"ColorTable"};
                    end
                else
                    if size(img, 4) == 1
                        imginfo{"ColorType"} = 'grayscale';
                    else
                        imginfo{"ColorType"} = 'multichannel';
                    end
                end
            end

            % Ensure ImageDescription exists
            if ~isKey(imginfo, "ImageDescription")
                imginfo{"ImageDescription"} = '';
            end
        end

        function [img, imginfo] = stretch32bitImage(obj, img, imginfo, options)
            % STRETCH32BITIMAGE - Stretch uint32 image into uint16 container.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [img, imginfo] = obj.stretch32bitImage(img, imginfo, options)
            %
            % Prompts the user to specify min/max intensity values for the stretch operation,
            % then rescales the uint32 image to the 0-65535 range of uint16. Used when loading
            % uint32 images that need to be converted to uint16 for compatibility.
            %
            % With ``options.intensityRange`` nothing is asked. Tools that read many files,
            % also on parallel workers, where nobody can answer, ask beforehand with
            % :meth:`askIntensityRange` and give the same range to every read.
            %
            % Input Arguments:
            %   - **img** - [matrix] uint32 image data to be converted
            %   - **imginfo** - [dictionary] image metadata; updated keys:
            %
            %     - ``'MaxInt'`` - [numeric] max possible value (set to ``65535`` for uint16)
            %     - ``'imgClass'`` - [char] image class name (set to ``'uint16'``)
            %
            %   - **options** - [struct] ``.intensityRange``, *(optional)* [1x2 double] the
            %     intensities that become 0 and 65535. Absent: ask. Empty: the caller did
            %     not expect a uint32 image and cannot ask, an error
            %     (``io:BaseImageLoader:noIntensityRange``)
            %
            % Output Arguments:
            %   - **img** - [matrix] uint16 image data (rescaled), or ``[]`` if user cancels
            %   - **imginfo** - [dictionary] updated with finalized ``MaxInt`` and ``imgClass``
            %
            if isfield(options, 'intensityRange')
                range = options.intensityRange;
                if isempty(range)
                    error('io:BaseImageLoader:noIntensityRange', ...
                        'The file has 32-bit intensities, unlike the first file, so their range was not asked for.');
                end
            else
                range = [double(min(img(:))), double(max(img(:)))];
                range(2) = max(range(2), range(1) + 1);     % guard against a flat image
                range = obj.askIntensityRange(obj.ParentFigure, range, range, '');
                if isempty(range); img = []; return; end
            end
            minVal = range(1);
            maxVal = range(2);

            % Convert to uint16; the rescaling has to be done in a floating point
            % class, because a division of an integer array rounds the result to
            % integers and would collapse the image to a 0/65535 bitmap.
            % The conversion is done slice-by-slice to keep the peak memory low,
            % the values outside [minVal maxVal] are clipped by the uint16 cast
            scaleFactor = 65535 / (maxVal - minVal);
            imgOut = zeros(size(img), 'uint16');
            for sliceIndex = 1:size(img, 3)
                imgOut(:,:,sliceIndex,:,:) = uint16((double(img(:,:,sliceIndex,:,:)) - minVal) * scaleFactor);
            end
            img = imgOut;
            clear imgOut;

            imginfo = obj.finalizeIntegerConversion(imginfo, 'uint16');
        end

        function [img, imginfo] = convertFloatImage(obj, img, imginfo, options)
            % CONVERTFLOATIMAGE - Convert a floating point image to an integer class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [img, imginfo] = obj.convertFloatImage(img, imginfo, options)
            %
            % MIB operates with integer images, so ``single``/``double`` data has to be
            % converted during loading. Two conversion modes are available:
            %
            % - **Drop the fractional part** - the values are truncated towards zero and
            %   cast to the narrowest integer class that holds them: ``uint16`` when
            %   ``maxVal <= 65535``, otherwise ``uint32``, i.e. the intensities are kept as
            %   they are. This is the mode for detectors that store integer counts in a
            %   floating point container (TEM cameras, deconvolved stacks): stretching such
            %   data would silently change the intensities.
            % - **Stretch intensities to 0-65535** - the ``[minVal maxVal]`` range is
            %   rescaled to the full uint16 range. Required for normalized (0-1) data,
            %   for negative values and for ranges wider than uint32.
            %
            % The default mode is picked from the intensity range of the dataset: dropping
            % the fractional part is offered when the values fit into uint16 without
            % clipping (``minVal >= 0``, ``maxVal <= 65535``) and the dynamic range is at
            % least 256 grey levels wide, so that truncation cannot collapse a narrow
            % range into a handful of intensities. Everything else - including counts that
            % need the uint32 container - defaults to stretching, i.e. the wider container
            % is only used when the user asks for it in the dialog. A manually chosen drop
            % mode clips negative values to 0 and values above the uint32 ceiling.
            %
            % Input Arguments:
            %   - **img** - [matrix] ``single`` or ``double`` image data to be converted
            %   - **imginfo** - [dictionary] image metadata; updated keys:
            %
            %     - ``'MaxInt'`` - [numeric] max possible value of the resulting class
            %     - ``'imgClass'`` - [char] image class name, ``'uint16'`` or ``'uint32'``
            %     - ``'viewPort'`` - *(optional)* [struct] display range, synced to the new class
            %
            %   - **options** - [struct] settings:
            %
            %     - ``.imgStretch`` - [logical] when ``false`` the dialog is skipped and the
            %       suggested mode is applied; default: ``true``
            %     - ``.silentMode`` - [logical] when ``true`` the dialog is skipped and the
            %       suggested mode is applied; default: ``false``
            %
            % Output Arguments:
            %   - **img** - [matrix] uint16 or uint32 image data, or ``[]`` if the user cancels
            %   - **imginfo** - [dictionary] updated with finalized ``MaxInt`` and ``imgClass``

            minVal = double(min(img(:)));
            maxVal = double(max(img(:)));
            [modeIndex, minVal, maxVal, dropClass] = obj.askFloatConversion(class(img), minVal, maxVal, options);
            if isempty(modeIndex); img = []; return; end

            % The conversion is done slice-by-slice to keep the peak memory low,
            % the values outside the range of the target class are clipped by the cast
            if modeIndex == 1
                imgOut = zeros(size(img), dropClass);
                castFunction = str2func(dropClass);
                for sliceIndex = 1:size(img, 3)
                    imgOut(:,:,sliceIndex,:,:) = castFunction(fix(img(:,:,sliceIndex,:,:)));
                end
                % the display range of a uint32 image is taken from the data, as in
                % core.MibImage.getDefaultViewPort - the class ceiling is four orders
                % of magnitude above the counts and would show the image as black
                if strcmp(dropClass, 'uint32')
                    % the range is truncated as the pixels are, otherwise the display
                    % min lands one grey level above the darkest pixel of the image
                    imginfo = obj.finalizeIntegerConversion(imginfo, dropClass, ...
                        [fix(max(0, minVal)), fix(maxVal)]);
                else
                    imginfo = obj.finalizeIntegerConversion(imginfo, dropClass);
                end
            else
                % the rescaling has to be done in a floating point class of at least
                % double precision, otherwise single precision rounding shows up as
                % banding in the converted image
                imgOut = zeros(size(img), 'uint16');
                scaleFactor = 65535 / (maxVal - minVal);
                for sliceIndex = 1:size(img, 3)
                    imgOut(:,:,sliceIndex,:,:) = uint16((double(img(:,:,sliceIndex,:,:)) - minVal) * scaleFactor);
                end
                imginfo = obj.finalizeIntegerConversion(imginfo, 'uint16');
            end
            img = imgOut;
            clear imgOut;
        end

        function [modeIndex, minVal, maxVal, dropClass] = askFloatConversion(obj, floatClass, minVal, maxVal, options)
            % ASKFLOATCONVERSION - Choose how floating point intensities become integers.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [modeIndex, minVal, maxVal, dropClass] = obj.askFloatConversion(floatClass, minVal, maxVal, options)
            %
            % Picks the default conversion mode from the intensity range and,
            % unless ``options.silentMode`` is set or ``options.imgStretch`` is
            % ``false``, shows the *Conversion to integer format* dialog where
            % the user can change the mode and, for stretching, the range.
            % The modes and the default rule are described in
            % :meth:`convertFloatImage`. The method only decides: the caller
            % converts the pixels, so a loader that converts while reading
            % (:class:`io.loaders.ImodLoader`) asks before any pixel is read.
            %
            % Input Arguments:
            %   - **floatClass** - [char] class name shown in the dialog header,
            %     e.g. ``'single'``, ``'double'``, ``'half'``
            %   - **minVal**, **maxVal** - [double] intensity range of the data; a
            %     flat range is widened to ``[minVal, minVal + 1]``
            %   - **options** - [struct] settings:
            %
            %     - ``.silentMode`` - [logical] skip the dialog; default: ``false``
            %     - ``.imgStretch`` - [logical] ``false`` skips the dialog; default: ``true``
            %
            % Output Arguments:
            %   - **modeIndex** - [numeric] ``1`` - drop the fractional part,
            %     ``2`` - stretch to 0-65535; ``[]`` when the user cancelled
            %   - **minVal**, **maxVal** - [double] range for stretching, as
            %     edited in the dialog
            %   - **dropClass** - [char] class for dropping the fractional part:
            %     ``'uint16'``, or ``'uint32'`` when the data maximum (before the
            %     dialog) is above 65535
            %
            if ~isfield(options, 'silentMode'); options.silentMode = false; end
            if ~isfield(options, 'imgStretch'); options.imgStretch = true; end

            if maxVal <= minVal; maxVal = minVal + 1; end     % guard against a flat image

            % the truncated values are kept as they are, so the container has to be
            % wide enough for them; uint32 is the widest image class MIB supports
            if maxVal > double(intmax('uint16'))
                dropClass = 'uint32';
            else
                dropClass = 'uint16';
            end

            modes = {sprintf('Drop the fractional part (%s)', dropClass), 'Stretch intensities to 0-65535'};
            if minVal >= 0 && maxVal <= double(intmax('uint16')) && maxVal - minVal >= 256
                modeIndex = 1;
            else
                modeIndex = 2;
            end

            if options.silentMode || ~options.imgStretch; return; end

            header = sprintf('The dataset is %s precision floating point with intensities %g - %g', ...
                floatClass, minVal, maxVal);
            prompt = {'Conversion mode'; ...
                      sprintf('\n[Stretch only] minimal intensity\n(this value will be set to 0)'); ...
                      sprintf('[Stretch only] maximal intensity\n(this value will be set to 65535)')};
            % the intensities are shown as spinners, a plain numeric field
            % would display them in the %.3g format (3976.51 -> 3.98e+03)
            intensityStep = (maxVal - minVal) / 100;
            defAns = {[modes, {modeIndex}]; ...
                      struct('Spinner', true, 'Value', minVal, 'Limits', [minVal maxVal], 'Step', intensityStep, 'Round', false, 'ValueDisplayFormat', '%g'); ...
                      struct('Spinner', true, 'Value', maxVal, 'Limits', [minVal maxVal], 'Step', intensityStep, 'Round', false, 'ValueDisplayFormat', '%g')};

            mibInputMultiDlgOpt.WindowWidth = 480;
            mibInputMultiDlgOpt.WindowHeight = 300;
            mibInputMultiDlgOpt.HeaderLines = 2;
            mibInputMultiDlgOpt.SectionsColumnWidths = {'fit', 140};
            mibInputMultiDlgOpt.mibPath = obj.mibPath;
            [answer, selectedIndices] = utils.dlgs.inputUniversalDlg(obj.ParentFigure, ...
                header, prompt, defAns, 'Conversion to integer format', mibInputMultiDlgOpt);
            if isempty(answer); modeIndex = []; return; end

            modeIndex = selectedIndices(1);
            minVal = answer{2};
            maxVal = answer{3};
            if maxVal <= minVal; maxVal = minVal + 1; end
        end

        function imginfo = finalizeIntegerConversion(~, imginfo, imgClass, displayRange)
            % FINALIZEINTEGERCONVERSION - Sync imginfo with an image converted to an integer class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      imginfo = obj.finalizeIntegerConversion(imginfo, imgClass, displayRange)
            %
            % Shared tail of ``stretch32bitImage`` and ``convertFloatImage``.
            %
            % Input Arguments:
            %   - **imginfo** - [dictionary] image metadata; updated keys:
            %
            %     - ``'MaxInt'`` - [numeric] set to the ceiling of ``imgClass``
            %     - ``'imgClass'`` - [char] set to ``imgClass``
            %     - ``'viewPort'`` - *(optional)* [struct] ``.min`` and ``.max`` set to ``displayRange``
            %
            %   - **imgClass** - *(optional)* [char] class of the converted image,
            %     ``'uint16'`` (default) or ``'uint32'``
            %   - **displayRange** - *(optional)* [1x2 numeric] ``[min max]`` for the
            %     viewPort; default: ``[0 intmax(imgClass)]``. A uint32 image needs the
            %     actual data range here, the class ceiling would display it as black.
            %
            % Output Arguments:
            %   - **imginfo** - [dictionary] updated metadata

            if nargin < 3; imgClass = 'uint16'; end
            if nargin < 4; displayRange = [0, double(intmax(imgClass))]; end

            imginfo{'MaxInt'} = double(intmax(imgClass));
            imginfo{'imgClass'} = imgClass;

            % sync the viewPort with the new class, otherwise the display max stays
            % at the ceiling that was defined during the metadata loading
            if isKey(imginfo, 'viewPort') && ~isempty(imginfo{'viewPort'})
                viewPort = imginfo{'viewPort'};
                viewPort.min = zeros(size(viewPort.min)) + displayRange(1);
                viewPort.max = zeros(size(viewPort.max)) + displayRange(2);
                imginfo{'viewPort'} = viewPort;
            end
        end
    end
end
