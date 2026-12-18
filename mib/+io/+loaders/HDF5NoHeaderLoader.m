classdef HDF5NoHeaderLoader < io.loaders.BaseImageLoader
% HDF5NOHEADERLOADER - Loader for HDF5 files without XML headers, based on.
%
% io.loaders.BaseImageLoader base class

    % This loader handles standard HDF5 files directly.
    % It supports:
    %   - Standard HDF5 files (.h5, .hdf5)
    %   - Ilastik projects with HDF5 backing
    %   - HDF5 files with 'axistags' attributes
    %   - Custom region loading

    properties (Access = private)
        DatasetSelection = []
        % The last answer of the dataset dialog: ``.seriesName``, ``.transMatrix``,
        % ``.numberOfDimensions``. Used with the option ``reuseDataset``. Not
        % Transient: a loader sent to a parallel worker has to bring it along.
    end

    methods
        function obj = HDF5NoHeaderLoader(options)
            % HDF5NOHEADERLOADER - Constructor for HDF5NoHeaderLoader class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.HDF5NoHeaderLoader(options)
            %
            % Input Arguments:
            %   - **options** - *(optional)* struct with fields:
            %
            %     - ``waitbar`` - [logical] show or not the waitbar; default: ``false``
            %     - ``mibPath`` - [char] path to MIB directory
            %     - ``customSections`` - [logical] load custom sections only; default: ``false``
            %     - ``customSectionsSettings`` - [struct] custom section parameters
            %     - ``imgStretch`` - [logical] stretch uint32 images to uint16; default: ``false``
            %     - ``silentMode`` - [logical] do not ask user questions; default: ``false``
            %     - ``verbose`` - [logical] show timing information; default: ``false``
            %     - ``Font`` - [struct] font settings for dialogs
            %     - ``ParentFigure`` - handle of the main MIB window (parent for uiprogressdlg)
            %     - ``reuseDataset`` - [logical] see ``loadMetadata``; default: ``false``
            %
            % Output Arguments:
            %   - **obj** - instance of the HDF5NoHeaderLoader class
            %
            % **Example 1** - create loader with options:
            %
            %   .. code-block:: matlab
            %
            %      options.waitbar = true;
            %      loader = io.loaders.HDF5NoHeaderLoader(options);

            % default Options settings
            obj.Options = struct();
            obj.Options.Font = struct('FontName', 'Helvetica', 'FontSize', 12);
            obj.Options.ParentFigure = [];
            obj.Options.reuseDataset = false;

            if nargin < 1; options = struct(); end
            obj.Options = obj.mergeOptions(obj.Options, options);
            obj.initBaseProps(options);

        end

        function [imginfo, files] = loadMetadata(obj, filenames, options)
            % LOADMETADATA - Load metadata for HDF5 files.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [imginfo, files] = obj.loadMetadata(filenames, options)
            %
            % This method inspects HDF5 files to extract dataset metadata.
            % It prompts the user to select the dataset if multiple are present,
            % reads attributes like ``axistags`` for Ilastik compatibility,
            % and determines dimensions and data types.
            %
            % Input Arguments:
            %   - **filenames** - cell array with filenames of HDF5 files
            %   - **options** - *(optional)* struct with fields:
            %
            %     - ``waitbar`` - [logical] show or not the waitbar; default: ``false``
            %     - ``customSections`` - [logical] load part of the dataset; default: ``false``
            %     - ``Font`` - [struct] font settings for dialogs
            %     - ``reuseDataset`` - [logical] ask for the dataset once per loader object
            %       and take the dataset of that name, with the same axis order, from every
            %       later file. For tools that read many files, also on parallel workers,
            %       where nobody can answer the dialog: ask on the client first, the answer
            %       travels with the loader. A file without such a dataset, or with another
            %       number of dimensions, raises ``io:HDF5NoHeaderLoader:datasetMismatch``.
            %       Default: ``false``, every file is asked for
            %
            % Output Arguments:
            %   - **imginfo** - dictionary with image metadata containing fields:
            %
            %     - ``Height`` - image height in pixels
            %     - ``Width`` - image width in pixels
            %     - ``Colors`` - number of color channels
            %     - ``Depth`` - number of z-slices
            %     - ``Time`` - number of time points
            %     - ``imgClass`` - image class (``uint8``, ``uint16``, etc.)
            %     - ``ColorType`` - ``'grayscale'``, ``'truecolor'``, or ``'indexed'``
            %     - ``ImageDescription`` - description with BoundingBox info
            %     - ``Format`` - HDF5 format type (``'matlab.hdf5'`` or ``'bdv.hdf5'``)
            %     - ``Levels`` - number of pyramid levels (for BDV only)
            %     - ``ReturnedLevel`` - selected pyramid level (for BDV only)
            %     - ``pixSize`` - struct with pixel sizes: ``.x``, ``.y``, ``.z``, ``.t``,
            %       ``.units``, ``.tunits``
            %     - other format-specific metadata fields
            %
            %   - **files** - structure array with file information
            %
            % **Example 1** - load metadata from HDF5 file:
            %
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.HDF5NoHeaderLoader();
            %      filenames = {'dataset.h5'};
            %      [imginfo, files] = loader.loadMetadata(filenames, options);

            % Merge constructor options with runtime options
            if nargin < 3; options = obj.Options; end
            options = obj.mergeOptions(obj.Options, options);

            % init imginfo dictionary with the default set of keys
            imginfo = core.MibImage.initializeImgInfo();
            pixSize = imginfo{"pixSize"}; % get default pixel size

            % Initialize default options
            if ~isfield(options, 'waitbar'); options.waitbar = false; end
            if ~isfield(options, 'customSections'); options.customSections = false; end

            noFiles = numel(filenames);

            % Initialize waitbar if requested
            pwb = [];
            if options.waitbar && ~isempty(obj.ParentFigure)
                pwb = core.PoolWaitbar(noFiles, ...
                    sprintf('Loading HDF5 metadata\n(press Cancel when metadata is the same for all files)'), ...
                    obj.ParentFigure, 'Metadata import', true);
            end

            % Pre-allocate files structure
            files(noFiles) = struct('filename', [], 'objecttype', [], 'extension', [], ...
                'height', [], 'width', [], 'color', [], 'time', [], 'noLayers', [], 'imgClass', [], ...
                'dim_xyczt', [], 'seriesName', [], 'transMatrix', []);

            metadatasw = true; % switch to read metadata
            dimyxzct = [];
            transMatrix = NaN;

            % Process each file
            for fnIndex = 1:noFiles
                % Check if file exists
                if exist(filenames{fnIndex}, 'file') == 0
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    utils.dlgs.showErrorDialog(options.ParentFigure, ...
                        sprintf('Error in io.loaders.HDF5NoHeaderLoader!\n\nThe required file:\n%s\nnot found!', filenames{fnIndex}), ...
                        'File does not exists', 'Error in io.loaders.HDF5NoHeaderLoader');
                    imginfo = dictionary();
                    return;
                end

                % Check for cancel button
                if ~isempty(pwb) && pwb.getCancelState()
                    % Use metadata from first file for all remaining files
                    files(fnIndex:noFiles) = files(1);
                    [files.filename] = filenames{:};
                    fnIndex = noFiles;
                    continue;
                end

                % Extract file parts
                [~, ~, ext] = fileparts(filenames{fnIndex});
                ext = lower(ext);
                files(fnIndex).extension = ext;
                files(fnIndex).filename = cell2mat(filenames(fnIndex));
                files(fnIndex).objecttype = 'hdf5image';

                % Select HDF5 Dataset/Series
                % We need a helper method to select the dataset inside the HDF5 file
                % This corresponds to selectHDFSeries in original code
                
                if options.reuseDataset && ~isempty(obj.DatasetSelection)
                    files(fnIndex).seriesName = obj.DatasetSelection.seriesName;
                    transMatrix = obj.DatasetSelection.transMatrix;
                    try
                        datasetSize = h5info(files(fnIndex).filename, files(fnIndex).seriesName).Dataspace.Size;
                    catch
                        datasetSize = [];
                    end
                    if numel(datasetSize) ~= obj.DatasetSelection.numberOfDimensions
                        if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                        error('io:HDF5NoHeaderLoader:datasetMismatch', ...
                            'The file has no dataset "%s" with %d dimensions, as selected for the first file:\n%s', ...
                            files(fnIndex).seriesName, obj.DatasetSelection.numberOfDimensions, files(fnIndex).filename);
                    end
                    dim_yxzct = zeros(1, 5);
                    dim_yxzct(1:numel(datasetSize)) = datasetSize;
                else
                    controller = utils.dlgs.SelectHDFSeries(cellstr(files(fnIndex).filename), options.ParentFigure, obj.Options.Font);
                    [files(fnIndex).seriesName, metadatasw, dim_yxzct, transMatrix] = controller.run();
                    if strcmp(files(fnIndex).seriesName, 'Cancel')
                        imginfo = dictionary();
                        if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                        return;
                    end
                    pause(0.1);
                    obj.DatasetSelection = struct('seriesName', files(fnIndex).seriesName, ...
                        'transMatrix', transMatrix, 'numberOfDimensions', nnz(dim_yxzct));
                end

                if ~isnan(transMatrix(1))
                    % dataset should be transposed
                    dim_yxzct = dim_yxzct(transMatrix);
                end

                % Get info about the dataset
                info = struct();
                info.DatasetName = files(fnIndex).seriesName;
                info.Filename = files(fnIndex).filename;

                try
                   infoHDF5 = h5info(files(fnIndex).filename, files(fnIndex).seriesName);
                catch err
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    utils.dlgs.showErrorDialog(options.ParentFigure, ...
                        sprintf('Error getting HDF5 info:\n%s', err.message), 'HDF5 Error', 'Error in io.loaders.HDF5NoHeaderLoader');
                    imginfo = dictionary();
                    return;
                end

                % Check for 'axistags' attribute (Ilastik)
                if ~isempty(infoHDF5.Attributes)
                    attrIndex = find(ismember({infoHDF5.Attributes.Name}, 'axistags')==1);
                    if ~isempty(attrIndex)
                        % axistags are present
                         if iscell(infoHDF5.Attributes(attrIndex).Value)
                            axistags = infoHDF5.Attributes(attrIndex).Value{1};
                        else
                            axistags = infoHDF5.Attributes(attrIndex).Value;
                        end

                        try
                            jsonStruct = jsondecode(axistags);
                            imginfo{"ImageDescription"} = jsonStruct.axes(1).description;
                        catch err
                            try
                                % fix, the following case:
                                %
                                % "description": "BoundingBox 22.85280 64.00440 70.62840 104.57640 0.00000 2.40120    |<?xml version="1.0" encodi...
                                % },
                                descriptionId = strfind(axistags, 'description');
                                braketId = strfind(axistags, '}');
                                if ~isempty(descriptionId)
                                    braketId2 = braketId(find(braketId>descriptionId(1)));
                                    descriptionText = axistags(descriptionId(1)+14:braketId2(1)-4);
                                end
                                imginfo{"ImageDescription"} = descriptionText;
                            catch
                                % Ignore if parsing fails
                            end
                        end
                    end
                end

                % % Read metadata if requested (metadatasw)
                % if metadatasw
                %      if ~isempty(infoHDF5.Attributes)
                %         for i=1:numel(infoHDF5.Attributes)
                %             attrName = infoHDF5.Attributes(i).Name;
                %             attrValue = infoHDF5.Attributes(i).Value;
                % 
                %             if isnumeric(attrValue)
                %                 if size(attrValue, 1) > 1
                %                      info.(attrName) = num2str(attrValue(:)'); % Flatten
                %                 else
                %                      info.(attrName) = num2str(attrValue);
                %                 end
                %             else
                %                 info.(attrName) = attrValue;
                %             end
                % 
                %             % Add to imginfo if needed, maybe with prefix
                %             % imginfo{attrName} = info.(attrName); 
                %         end
                %      end
                % end

                % Read a single point to determine class
                % read a single point to determine the class of the dataset
                I = h5read(files(fnIndex).filename, files(fnIndex).seriesName, ones(1,sum(dim_yxzct>0)), ones(1,sum(dim_yxzct>0)));
                files(fnIndex).imgClass = class(I);
                
                if fnIndex == 1
                     imginfo{"imgClass"} = files(fnIndex).imgClass;

                     % Copy attributes from info to imginfo
                     fNames = fieldnames(info);
                     for ind = 1:numel(fNames)
                         imginfo{fNames{ind}} = info.(fNames{ind});
                     end
                 end

                 % Determine dimensions mapping based on dimyxzct (which might be permuted)
                 % Original code assumption:
                 % files(fnIndex).noLayers = max([1 dimyxzct(3)]);
                 % files(fnIndex).height = max([1 dimyxzct(1)]);
                 % files(fnIndex).width = max([1 dimyxzct(2)]);
                 % files(fnIndex).color = max([1 dimyxzct(4)]);
                 % files(fnIndex).time = max([dimyxzct(5) 1]);

                 % NOTE: We need to ensure dimyxzct has enough elements
                 dims = [dim_yxzct(:)', 1, 1, 1, 1, 1]; % Pad with 1s

                 % dim_yxzct was already optionally transposed
                 files(fnIndex).height = max([1 dim_yxzct(1)]);
                 files(fnIndex).width = max([1 dim_yxzct(2)]);
                 files(fnIndex).noLayers = max([1 dim_yxzct(3)]);
                 files(fnIndex).color = max([1 dim_yxzct(4)]);
                 files(fnIndex).time = max([1 dim_yxzct(5)]);
                 files(fnIndex).dim_xyzct = dim_yxzct; % XYZCT order for MIB

                 % Check ColorType
                 if files(fnIndex).color > 1
                     currentColorType = 'multichannel';
                 else
                     currentColorType = 'grayscale';
                 end

                 if fnIndex == 1
                     imginfo{"ColorType"} = currentColorType;
                 elseif ~strcmp(imginfo{"ColorType"}, currentColorType)
                      if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                      utils.dlgs.showErrorDialog(options.ParentFigure, ...
                          'Files have dissimilar ColorType', 'Mixed colors', 'Error in io.loaders.HDF5NoHeaderLoader');
                      imginfo = dictionary();
                      return;
                 end

                 if ~isnan(transMatrix(1))
                     files(fnIndex).transMatrix = transMatrix;
                 end

                 % Update waitbar
                if ~isempty(pwb); pwb.increment(); end
            end

            % Handle custom sections
            if options.customSections
                [files, imginfo, cancelled] = obj.handleCustomSections(files, imginfo, options);
                if cancelled
                    imginfo = dictionary();
                    if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                    return;
                end
            end

            % ---- derive pixSize from BoundingBox in ImageDescription --------
            % image2hdf5 / MIB embeds a 'BoundingBox xmin xmax ymin ymax zmin zmax'
            % string inside the axistags description attribute.  Decode it here so
            % that MibDataset.pixSize reflects the true physical voxel dimensions.
            if isKey(imginfo, 'ImageDescription') && ~isempty(imginfo{"ImageDescription"})
                [imgDescParsed, ~] = core.MibImage.splitImageDescription(imginfo{"ImageDescription"});
                bbCoords = sscanf(imgDescParsed, 'BoundingBox %f %f %f %f %f %f');
                if numel(bbCoords) == 6
                    nX  = max([files.width]);
                    nY  = max([files.height]);
                    nZ  = sum([files.noLayers]);
                    pixSz = imginfo{"pixSize"};
                    if nX > 1; pixSz.x = (bbCoords(2) - bbCoords(1)) / (nX - 1); end
                    if nY > 1; pixSz.y = (bbCoords(4) - bbCoords(3)) / (nY - 1); end
                    if nZ > 1; pixSz.z = (bbCoords(6) - bbCoords(5)) / (nZ - 1); end
                    imginfo{"pixSize"} = pixSz;
                end
            end
            % -----------------------------------------------------------------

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
            % LOADIMAGES - Load image data from HDF5 files.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [img, imginfo] = obj.loadImages(files, imginfo, options)
            %
            % This method loads actual image data using h5read.
            % It handles single/double conversion to integers and dimension
            % permutation via transMatrix.
            %
            % Input Arguments:
            %   - **files** - structure array from loadMetadata
            %   - **imginfo** - dictionary from loadMetadata
            %   - **options** - *(optional)* struct for image loading
            %
            % Output Arguments:
            %   - **img** - loaded image dataset
            %   - **imginfo** - updated dictionary
            %
            % **Example 1** - load images from HDF5 file:
            %
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.HDF5NoHeaderLoader();
            %      [imginfo, files] = loader.loadMetadata({'dataset.h5'}, options);
            %      [img, imginfo] = loader.loadImages(files, imginfo, options);

            % Merge constructor options with runtime options
            if nargin < 4; options = obj.Options; end
            options = obj.mergeOptions(obj.Options, options);

             % Initialize default options
            if ~isfield(options, 'waitbar'); options.waitbar = true; end
            if ~isfield(options, 'imgStretch'); options.imgStretch = true; end
            if ~isfield(options, 'silentMode'); options.silentMode = false; end

            % Calculate dimensions
            height = max([files.height]);
            width = max([files.width]);
            color = max([files.color]);
            time = max([files.time]);

            % Calculate total number of slices
            if isfield(files, 'zMin')
                maxZ = sum([files.zMax] - [files.zMin] + 1);
            else
                maxZ = sum([files.noLayers]);
            end

            if maxZ == 0; return; end

            % Prepare image class
            imgClass = files(1).imgClass;
            if strcmp(imgClass, 'int16'); imgClass = 'uint16'; end

            % Pre-allocate image array
            img = zeros(height, width, maxZ, color, time, imgClass);

            % Calculate waitbar update frequency
            pixPerSlice = size(img, 1) * size(img, 2);
            waitbarUpdateFrequency = max(1, round(4096^2 / pixPerSlice));

            % Initialize layer counter
            layerId = 1;
            noFiles = numel(files);

             % Initialize waitbar
            pwb = [];
            if options.waitbar && ~isempty(obj.ParentFigure)
                pwb = core.PoolWaitbar(maxZ, 'Please wait...', obj.ParentFigure, 'Loading HDF5 images...', true);
                if ~isempty(pwb); pwb.setIncrement(waitbarUpdateFrequency); end
            end

            for fnIndex = 1:noFiles
                % Check for cancel button
                if ~isempty(pwb) && pwb.getCancelState()
                    pwb.deletePoolWaitbar();
                    img = [];
                    return;
                end

                % Calculate dimensions for this file
                maxY = min(height, files(fnIndex).height);
                maxX = min(width, files(fnIndex).width);
                maxC = min(color, files(fnIndex).color);
                maxT = min(time, files(fnIndex).time);

                % Read HDF5
                try
                     if isfield(files, 'zMin') && ~isempty(files(fnIndex).zMin)
                         axisPosition = 1:5;     % dimension of the dataset that holds y, x, z, c, t
                         if ~isempty(files(fnIndex).transMatrix) && ~isnan(files(fnIndex).transMatrix(1))
                             axisPosition = files(fnIndex).transMatrix;
                         end
                         hdf5image = io.HDF5.readSection(files(fnIndex).filename, files(fnIndex).seriesName, ...
                             axisPosition(1:3), files(fnIndex));
                     else
                         hdf5image = h5read(files(fnIndex).filename, files(fnIndex).seriesName);
                     end
                catch err
                     if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                     utils.dlgs.showErrorDialog(options.ParentFigure, ...
                         sprintf('Error loading HDF5 file:\n%s', err.message), 'HDF5 Error', 'Error in io.loaders.HDF5NoHeaderLoader');
                     img = [];
                     return;
                end

                % Check numerical
                if iscell(hdf5image)
                     if ~isempty(pwb); pwb.deletePoolWaitbar(); end
                     assignin('base', 'hdf5image', hdf5image);
                     utils.dlgs.showErrorDialog(options.ParentFigure, ...
                         'Cannot read this dataset! Exported to MATLAB workspace as "hdf5image".', 'Error', 'Error in io.loaders.HDF5NoHeaderLoader');
                     img = [];
                     return;
                end

                % Convert single/double
                if isa(hdf5image, 'single') || isa(hdf5image, 'double')
                    maxVal = max(hdf5image(:));
                    if maxVal <= 1
                        hdf5image = uint8(hdf5image * 255);
                    elseif maxVal <= 255
                        hdf5image = uint8(hdf5image);
                    elseif maxVal <= 65535
                        hdf5image = uint16(hdf5image);
                    else
                        hdf5image = uint32(hdf5image);
                    end

                    if ~options.silentMode && layerId == 1
                        % notify about the data conversion
                        uialert(options.ParentFigure, ...
                            sprintf('The dataset was converted to %s format!', class(hdf5image)), ...
                            'io.loaders.HDF5NoHeaderLoader', 'Icon', 'info');
                    end

                    % Update imgClass if changed
                    if layerId == 1
                        img = cast(img, class(hdf5image));
                        imginfo{"imgClass"} = class(hdf5image);
                        imginfo{"MaxInt"} = double(intmax(class(hdf5image)));
                    end
                end

                 % Permute if needed
                 if ~isempty(files(fnIndex).transMatrix) && ~isnan(files(fnIndex).transMatrix(1)) 
                     hdf5image = permute(hdf5image, files(fnIndex).transMatrix);
                 end

                 % Assign data
                img(1:maxY, 1:maxX, layerId:layerId+files(fnIndex).noLayers-1, 1:maxC, 1:maxT) = hdf5image;
                clear hdf5image;

                 % Update waitbar
                if ~isempty(pwb) && mod(layerId, waitbarUpdateFrequency) == 0
                    pwb.increment();
                end

                layerId = layerId + files(fnIndex).noLayers;
            end

             if ~isempty(pwb); pwb.deletePoolWaitbar(); end

             % Finalize
             imginfo{'Height'} = height;
             imginfo{'Width'} = width;
             imginfo{'Depth'} = maxZ;
             imginfo{'Time'} = maxT;

             [img, imginfo] = obj.finalizeImageLoading(img, imginfo, options);
        end
    end

    methods (Access = protected)
        function tf = readsSliceRanges(obj, file, options)
            % READSSLICERANGES - See :meth:`io.loaders.BaseImageLoader.readsSliceRanges`.
            tf = obj.keepsIntensities(file, options);
        end
    end
end
