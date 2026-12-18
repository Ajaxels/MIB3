classdef ImodContourLoader < io.loaders.BaseImageLoader
% IMODCONTOURLOADER - Loader for IMOD contour models (``*.mod``), Model mode.
%
% Reads the IMOD binary model format (V1.2, big endian, see
% https://bio3d.colorado.edu/imod/doc/binspec.html) natively and draws the
% contours into a label array. Every IMOD object becomes one material with
% the name and colour of the object; objects without contours keep their
% (empty) material, so the material index is always the IMOD object number.
% With several files the objects of the second file follow those of the first.
%
% **Only the part under the open image is drawn.** IMOD models are often made
% on volumes far larger than memory, so the loader takes the open image as
% ``options.targetDataset`` and returns an array of exactly that size. Without
% ``targetDataset`` the whole volume of the model header is allocated.
%
% **What is drawn**
%
%   - closed contour - filled. A contour lying completely inside another
%     contour of the same object and section is a hole, one inside the hole is
%     filled again. A contour covering more than 98% of the one around it is
%     taken for the same outline drawn twice and is not a hole. Contours that
%     only overlap are merged. Contours with fewer than 3 points are skipped
%   - contour flagged open inside a closed object - filled when the gap between
%     its ends is below 10% of its length (an outline switched to open by
%     accident in 3dmod), otherwise a line
%   - contour of an open object - a line, 1 voxel wide, also through Z
%   - scattered points - annotations named after the object, with the object
%     number as value; points that have a sphere size are also drawn as spheres
%   - meshes - ignored; a warning names the objects that have only a mesh
%
% A voxel holds one material. Objects are drawn from the largest filled volume
% to the smallest, so a nucleus stays visible inside its cell whatever the
% order of the objects; lines and spheres are drawn last.
%
% **Gaps.** Structures are often traced on every n-th section only. 3dmod hides
% that, because its mesh connects the contours across the empty sections, but
% the contours themselves are missing in the file. The loader can add them, up
% to ``options.maxGap`` missing sections (the user is asked when the open image
% has gaps, see ``fillGaps``). Two contours are connected when they overlap in
% XY, belong to the same object, are both outlines or both holes, and neither
% has a closer overlapping neighbour on the side of the other. Each structure of
% an object is thus followed on its own. The outline between them is
% interpolated linearly point by point, as ``utils.interpolateShapes`` does for
% a single shape of the selection. Where a structure branches, each branch is
% connected to the common contour. A structure that moved by more than its own
% size within a gap is not connected. Lines and points are not interpolated.
%
% **Placement.** IMOD stores pixel coordinates relative to the volume the model
% was last displayed on: x from 0 at the left edge, y from 0 at the *bottom*
% edge, z with integers at the section centres. The ``MINX`` chunk gives the
% voxel size and origin of that volume.
%
%   - image of the same size as the model volume - placed by pixel indices; the
%     voxel sizes are not compared
%   - any other image - placed by coordinates: the ``MINX`` scale and origin
%     against the voxel size and bounding box of the image, so crops and binned
%     copies work. A file without a usable scale, or an image with the default
%     voxel size of MIB (1 x 1 um, i.e. unknown), is placed pixel on pixel
%
% When no contour lies on the image, the user can shift the model to the part
% of the image that is shown, see ``shiftToView``.
%
% In Y the origin of a crop is ambiguous, because IMOD counts rows from the
% bottom and the bounding box of MIB from the top. See ``yReference`` in this
% file for how it is resolved; the user is asked only when the image is a crop
% that does not come from an MRC file.
%
% When the sections of the model are thicker than the image slices, a contour
% is repeated on every slice its section covers; when they are thinner, all
% contours falling on a slice are merged.
%
% Not supported: contour times (all time points are drawn together) and
% rotation between the model and the image (``crot`` of ``MINX`` is ignored,
% which is right when the image has the same tilt angles as the model volume).

    properties (Constant, Access = private)
        OBJECT_OPEN = 4
        % object flag, bit 3: contours are not closed (1-based for bitget)
        OBJECT_SCATTERED = 10
        % object flag, bit 9: contours hold scattered points
        CONTOUR_OPEN = 4
        % contour flag, bit 3: end points are not connected
        MODEL_FLIPPED_YZ = 17
        % model flag, bit 16: saved while Y and Z were swapped in 3dmod
    end

    methods
        function obj = ImodContourLoader(options)
            % IMODCONTOURLOADER - Constructor for ImodContourLoader class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      loader = io.loaders.ImodContourLoader(options)
            %
            % Input Arguments:
            %   - **options** - *(optional)* struct with fields:
            %
            %     - ``.targetDataset`` - ``core.MibDataset`` the contours are drawn onto.
            %       Read are ``image`` (size, ``pixSize``, ``boundingBox``, ``filename``) and
            %       the current view: ``orientation``, ``axesX``, ``axesY``, ``slices``
            %     - ``.maxGap`` - [numeric, ``{0}``] largest gap to interpolate, in missing
            %       sections of the model; ``0`` = none. Used without a dialog (batch
            %       mode or no ``ParentFigure``), otherwise the user is asked
            %     - ``.batchModeSwitch`` - [logical, ``{false}``] do not ask questions
            %     - ``.showWaitbar`` - [logical, ``{true}``] show the progress bar; needs ``ParentFigure``
            %     - ``.ParentFigure`` - handle to the parent figure for dialogs
            %     - ``.mibPath`` - [char] path to MIB directory
            %
            % Output Arguments:
            %   - **obj** - instance of ImodContourLoader
            %

            obj.Options = struct('targetDataset', [], 'maxGap', 0, 'batchModeSwitch', false, 'showWaitbar', true);
            if nargin < 1; options = struct(); end
            obj.Options = obj.mergeOptions(obj.Options, options);
            obj.initBaseProps(options);
        end

        function [imginfo, files] = loadMetadata(obj, filenames, options)
            % LOADMETADATA - Read the model files and place them on the target image.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [imginfo, files] = obj.loadMetadata(filenames, options)
            %
            % The contours are read here and kept in ``files(i).model``;
            % ``loadImages`` only draws them. A file that cannot be read is reported
            % in a dialog and gives an unconfigured ``imginfo``; so do files without a
            % single contour on the target image, unless the user shifts them.
            %
            % Input Arguments:
            %   - **filenames** - cell array with full paths
            %   - **options** - *(optional)* struct, same fields as in the constructor
            %
            % Output Arguments:
            %   - **imginfo** - dictionary; unconfigured on error or cancel. Besides the
            %     standard keys:
            %
            %     - ``modelMaterialNames`` - ``{N x 1}`` object names (``{'1'; '2'}`` above 255 objects)
            %     - ``modelMaterialColors`` - ``[N x 3]`` object colours
            %     - ``modelType`` - ``63``, ``255`` or ``65535``, the smallest that holds all objects
            %     - ``modelObjects3D``, ``modelObjectClasses`` - above 255 objects only: the
            %       object names, as one object class per object
            %     - ``labelText``, ``labelPosition``, ``labelValue`` - scattered points as
            %       annotations, position as ``[z x y t]``
            %
            %   - **files** - struct array with the standard size fields and ``.model``
            %     (see ``readModel``), ``.scale`` and ``.offset`` ([1x3] each): model
            %     points times ``scale`` plus ``offset`` are ``[column row slice]``.
            %     The objects have two more fields: ``.contourType`` (per contour,
            %     ``"fill"``, ``"line"`` or ``"skip"``) and ``.isHole``; the contours
            %     interpolated in gaps are appended to ``.contours``
            %
            % **Example 1** - draw a model onto the open image:
            %
            %   .. code-block:: matlab
            %
            %      options.targetDataset = obj.mibModel.I{id};
            %      loader = io.loaders.ImodContourLoader(options);
            %      [imginfo, files] = loader.loadMetadata({'c:\data\cells.mod'});
            %      labels = loader.loadImages(files, imginfo);
            %

            if nargin < 3; options = struct(); end
            options = obj.mergeOptions(obj.Options, options);

            models = cell(numel(filenames), 1);
            for fileIndex = 1:numel(filenames)
                try
                    models{fileIndex} = io.loaders.ImodContourLoader.readModel(filenames{fileIndex});
                catch err
                    utils.dlgs.showErrorDialog(obj.ParentFigure, ...
                        sprintf('Cannot read the IMOD model:\n%s\n\n%s', filenames{fileIndex}, err.message), 'IMOD model');
                    imginfo = dictionary();
                    files = [];
                    return;
                end
            end

            if ~isempty(options.targetDataset)
                target = options.targetDataset.image;
            else
                target = struct('height', models{1}.max(2), 'width', models{1}.max(1), 'depth', models{1}.max(3), ...
                    'pixSize', [], 'boundingBox', [], 'filename', '');
            end
            gridSize = [target.width target.height target.depth];

            files = struct('filename', filenames(:), 'height', target.height, 'width', target.width, ...
                'noLayers', target.depth, 'color', 1, 'time', 1, 'imgClass', '', ...
                'model', models, 'scale', [], 'offset', []);
            for fileIndex = 1:numel(files)
                [files(fileIndex).scale, files(fileIndex).offset, cancelled] = ...
                    obj.placeModel(files(fileIndex).model, target, options);
                if cancelled; imginfo = dictionary(); return; end
            end

            contourBoxes = boxesOnImage(files);
            isOnImage = @(boxes) all(boxes(:, 4:6) >= 0.5 & boxes(:, 1:3) <= gridSize + 0.5, 2);
            if ~any(isOnImage(contourBoxes))
                shift = [0 0 0];
                if ~isempty(contourBoxes) && ~isempty(options.targetDataset) && ~options.batchModeSwitch && ~isempty(obj.ParentFigure)
                    [shift, cancelled] = obj.shiftToView(contourBoxes, options.targetDataset, gridSize);
                    if cancelled; imginfo = dictionary(); return; end
                end
                if ~any(isOnImage(contourBoxes + [shift shift]))
                    utils.dlgs.showErrorDialog(obj.ParentFigure, obj.describeMismatch(models{1}, target), 'IMOD model');
                    imginfo = dictionary();
                    return;
                end
                for fileIndex = 1:numel(files); files(fileIndex).offset = files(fileIndex).offset + shift; end
            end

            annotationText = {};
            annotationPosition = zeros(0, 4);
            annotationValue = zeros(0, 1);
            objectNumber = 0;
            for fileIndex = 1:numel(files)
                model = files(fileIndex).model;
                for objectIndex = 1:numel(model.objects)
                    object = model.objects(objectIndex);
                    objectNumber = objectNumber + 1;
                    if ~bitget(object.flags, obj.OBJECT_SCATTERED); continue; end
                    points = vertcat(zeros(0, 3), object.contours{:}) .* files(fileIndex).scale + files(fileIndex).offset;
                    points = points(all(points >= 0.5 & points <= gridSize + 0.5, 2), :);
                    numPoints = size(points, 1);
                    annotationText = [annotationText; repmat({object.name}, [numPoints 1])]; %#ok<AGROW>
                    annotationPosition = [annotationPosition; points(:, [3 1 2]), ones(numPoints, 1)]; %#ok<AGROW>
                    annotationValue = [annotationValue; repmat(objectNumber, [numPoints 1])]; %#ok<AGROW>
                end
            end

            [files, cancelled] = obj.fillGaps(files, gridSize, options);
            if cancelled; imginfo = dictionary(); return; end

            objects = arrayfun(@(file) file.model.objects(:), files, 'UniformOutput', false);
            objects = vertcat(objects{:});
            onlyMesh = [objects.hasMesh] & cellfun(@isempty, {objects.contours});
            if any(onlyMesh)
                warning('io:ImodContourLoader:onlyMesh', ...
                    'These IMOD objects have a mesh but no contours, their materials are empty: %s', ...
                    strjoin({objects(onlyMesh).name}, ', '));
            end

            numObjects = numel(objects);
            imginfo = core.MibImage.initializeImgInfo();
            imginfo{"modelMaterialNames"} = {objects.name}';
            imginfo{"modelMaterialColors"} = vertcat(objects.color);
            imgClass = 'uint8';
            if numObjects <= 63
                imginfo{"modelType"} = 63;
            elseif numObjects <= 255
                imginfo{"modelType"} = 255;
            else
                imgClass = 'uint16';
                imginfo{"modelType"} = 65535;
                imginfo{"modelMaterialNames"} = {'1'; '2'};
                imginfo{"modelObjects3D"} = true;
                % one class per name: objects of the same name share it
                [classNames, ~, classIds] = unique({objects.name}', 'stable');
                imginfo{"modelObjectClasses"} = struct('names', {classNames}, ...
                    'ranges', [(1:numObjects)', (1:numObjects)', classIds]);
            end
            [files.imgClass] = deal(imgClass);
            if ~isempty(annotationText)
                imginfo{"labelText"} = annotationText;
                imginfo{"labelPosition"} = annotationPosition;
                imginfo{"labelValue"} = annotationValue;
            end
            imginfo{"labelsVariable"} = 'mibModel';
            imginfo{"Height"} = target.height;
            imginfo{"Width"} = target.width;
            imginfo{"Depth"} = target.depth;
            imginfo{"Time"} = 1;
            imginfo{"Colors"} = 1;
            imginfo{"imgClass"} = imgClass;
            imginfo{"Filename"} = filenames{1};
            imginfo{"numEntries"} = numel(files);
        end

        function [img, imginfo] = loadImages(obj, files, imginfo, options)
            % LOADIMAGES - Draw the contours into a label array.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [img, imginfo] = obj.loadImages(files, imginfo, options)
            %
            % Input Arguments:
            %   - **files** - struct array from ``loadMetadata``
            %   - **imginfo** - dictionary from ``loadMetadata``
            %   - **options** - *(optional)* struct, same fields as in the constructor
            %
            % Output Arguments:
            %   - **img** - ``[height width depth]`` uint8 or uint16 array of object
            %     numbers, ``[]`` when cancelled or when it does not fit into memory
            %   - **imginfo** - unchanged dictionary
            %

            if nargin < 4; options = struct(); end
            options = obj.mergeOptions(obj.Options, options);

            gridSize = [files(1).width files(1).height files(1).noLayers];
            try
                img = zeros(gridSize([2 1 3]), files(1).imgClass);
            catch err
                utils.dlgs.showErrorDialog(obj.ParentFigure, err, 'IMOD model', 'Not enough memory for the model');
                img = [];
                return;
            end

            pwb = [];
            if options.showWaitbar && ~isempty(obj.ParentFigure)
                pwb = core.PoolWaitbar(numel(files), sprintf('Drawing contours\nPlease wait...'), ...
                    obj.ParentFigure, 'IMOD model', true);
                cleanup = onCleanup(@() pwb.deletePoolWaitbar());
            end

            firstObject = 0;
            for fileIndex = 1:numel(files)
                [img, cancelled] = obj.drawModel(img, files(fileIndex), firstObject, gridSize, pwb);
                if cancelled; img = []; return; end
                firstObject = firstObject + numel(files(fileIndex).model.objects);
            end
        end
    end

    methods (Access = private)
        function [scale, offset, cancelled] = placeModel(obj, model, target, options)
            % PLACEMODEL - Scale and offset from model points to [column row slice] of the image.
            %
            % Works in Angstrom, the unit of ``MINX`` and of MRC headers. The
            % bounding box of the image is first turned into pixels with the voxel
            % size of the image, so its unit does not matter.
            cancelled = false;
            gridSize = [target.width target.height target.depth];
            if isequal(gridSize, model.max)
                scale = [1 -1 1];
                offset = [0.5, target.height + 0.5, 1];
                return;
            end

            unitInAngstrom = dictionary(["m" "cm" "mm" "um" "nm" "pm"], [1e10 1e8 1e7 1e4 10 0.01]);
            voxelSize = [target.pixSize.x target.pixSize.y target.pixSize.z];
            units = string(target.pixSize.units);
            if isKey(unitInAngstrom, units); voxelSizeA = voxelSize * unitInAngstrom(units); else; voxelSizeA = voxelSize; end
            imageOrigin = target.boundingBox([1 3 5]) ./ voxelSize .* voxelSizeA;

            modelScale = model.voxelSize;
            modelOrigin = model.origin;
            if isempty(modelScale)      % no physical scale in the file: both in voxels of the image
                modelScale = voxelSizeA;
                modelOrigin = modelOrigin .* voxelSizeA;
            elseif isequal(voxelSize(1:2), [1 1]) && units == "um"
                % utils.defaults.initializePixSize: the voxel size of the image is unknown
                voxelSizeA = modelScale;
                imageOrigin = target.boundingBox([1 3 5]) ./ voxelSize .* voxelSizeA;
            end

            [yOrigin, yTop, cancelled] = obj.yReference(model, modelScale, modelOrigin, target, ...
                voxelSizeA, imageOrigin, options);
            scale = modelScale ./ voxelSizeA .* [1 -1 1];
            offset = [(modelOrigin(1) - imageOrigin(1)) / voxelSizeA(1) + 0.5, ...
                (yTop - modelOrigin(2) - (imageOrigin(2) - yOrigin)) / voxelSizeA(2) + 0.5, ...
                (modelOrigin(3) + modelScale(3) / 2 - imageOrigin(3)) / voxelSizeA(3) + 0.5];
        end

        function [yOrigin, yTop, cancelled] = yReference(obj, model, modelScale, modelOrigin, target, ...
                voxelSizeA, imageOrigin, options)
            % YREFERENCE - Bottom and top edge (Angstrom) of the volume the image rows are counted in.
            %
            % Row 1 of an image is its highest y in IMOD, while the Y start of the
            % bounding box in MIB is a plain offset: cropping rows in MIB moves it
            % by the number of rows removed from the *top*, cropping in IMOD by those
            % removed from the *bottom*. The two agree for a whole volume only. An
            % image is therefore placed as rows ``(start - yOrigin)`` below ``yTop``
            % of a reference volume, which is
            %
            %   1. the MRC file of the image, when it exists and IMOD or another
            %      program wrote it; also right after the image was cropped in MIB
            %   2. the image itself, when it covers the height of the model volume
            %   3. the model volume, when the MRC file was written by MIB
            %   4. otherwise the answer of the user: cropped in IMOD - the image
            %      itself, cropped in MIB - the model volume. Without a dialog
            %      (batch mode, no parent) cropped in IMOD is assumed
            cancelled = false;
            imageHeight = target.height * voxelSizeA(2);
            modelHeight = model.max(2) * modelScale(2);
            yOrigin = imageOrigin(2);
            yTop = yOrigin + imageHeight;

            croppedInMib = false;
            [~, ~, extension] = fileparts(char(target.filename));
            isMrcFile = ismember(lower(extension), {'.mrc', '.rec', '.st', '.ali', '.preali'}) && isfile(target.filename);
            if isMrcFile
                header = io.MrcFile(target.filename).Header;
                croppedInMib = any(contains(string(header.labels), 'Microscopy Image Browser'));
                if ~croppedInMib && header.mY > 0 && header.cellDimensionY > 0
                    % origin sign as in io.loaders.ImodLoader
                    yOrigin = double(header.yOrigin);
                    if header.imodStamp == io.MrcFile.IMOD_STAMP && ~bitand(header.imodFlags, 4); yOrigin = -yOrigin; end
                    yTop = yOrigin + double(header.nY) * double(header.cellDimensionY) / double(header.mY);
                    return;
                end
            end
            if abs(imageHeight - modelHeight) <= max(modelScale(2), voxelSizeA(2)); return; end

            if ~isMrcFile && ~options.batchModeSwitch && ~isempty(obj.ParentFigure)
                dialogOptions = struct('Icon', 'puffin_question', 'WindowWidth', 460, 'WindowHeight', 190, 'mibPath', obj.mibPath);
                answer = utils.dlgs.inputQuestDlg(obj.ParentFigure, ...
                    sprintf(['The image is only a part of the volume used for the IMOD model.\n\n' ...
                    'In which program was the image cropped?']), ...
                    'IMOD model', 'IMOD', 'MIB', 'Cancel', 'IMOD', dialogOptions);
                cancelled = isempty(answer) || strcmp(answer, 'Cancel');
                croppedInMib = strcmp(answer, 'MIB');
            end
            if croppedInMib
                yOrigin = modelOrigin(2);
                yTop = yOrigin + modelHeight;
            end
        end

        function [shift, cancelled] = shiftToView(obj, contourBoxes, dataset, gridSize)
            % SHIFTTOVIEW - Ask for a shift [columns rows slices] of a model that misses the image.
            %
            % The suggested shift puts the middle of the model into the middle of the
            % shown area, and its first section on the shown slice (XY view). It is
            % reduced so that a model smaller than the image stays inside completely.
            % On an axis where the model is bigger than the image, the contour closest
            % to the middle of the model goes to the middle of the view instead, since
            % the middle itself can be empty. The user can edit the numbers.
            view = (gridSize + 1) / 2;
            switch dataset.orientation
                case 3; axesOnScreen = [1 2];   % horizontal and vertical axis: X, Y
                case 1; axesOnScreen = [1 3];   % X, Z
                otherwise; axesOnScreen = [3 2];   % Z, Y
            end
            limits = {dataset.axesX, dataset.axesY};
            for index = 1:2
                axisIndex = axesOnScreen(index);
                shown = [max(limits{index}(1), 1), min(limits{index}(end), gridSize(axisIndex))];
                if shown(1) <= shown(2); view(axisIndex) = mean(shown); end     % false for NaN: not shown yet
            end
            hiddenAxis = setdiff(1:3, axesOnScreen);
            sliceDimension = [2 1 3];       % slices{1} are rows, slices{2} are columns
            view(hiddenAxis) = dataset.slices{sliceDimension(hiddenAxis)}(1);

            boxMin = min(contourBoxes(:, 1:3), [], 1);
            boxMax = max(contourBoxes(:, 4:6), [], 1);
            centers = (contourBoxes(:, 1:3) + contourBoxes(:, 4:6)) / 2;
            anchor = (boxMin + boxMax) / 2;
            [~, closest] = min(sum((centers - anchor) .^ 2, 2));
            fits = boxMax - boxMin <= gridSize - 1;
            if dataset.orientation == 3; anchor(3) = boxMin(3); end
            anchor(~fits) = centers(closest, ~fits);
            shift = view - anchor;
            shift(fits) = min(max(shift(fits), 1 - boxMin(fits)), gridSize(fits) - boxMax(fits));
            shift = round(shift);

            header = sprintf(['The contours are outside of the open image.\n' ...
                'Shift them to the current view?\n\n' ...
                'The shift below puts them into the shown area. Press Cancel if the image shows another part of the sample.']);
            dialogOptions = struct('Icon', 'puffin_question', 'HeaderLines', 6, 'WindowWidth', 480, ...
                'OkBtnText', 'Shift', 'mibPath', obj.mibPath);
            spinner = @(value) struct('Spinner', true, 'Value', value, 'Limits', [-1e7 1e7], 'Step', 1, 'Round', true);
            answer = utils.dlgs.inputUniversalDlg(obj.ParentFigure, header, ...
                {'X shift, columns:', 'Y shift, rows:', 'Z shift, slices:'}, ...
                {spinner(shift(1)), spinner(shift(2)), spinner(shift(3))}, 'IMOD model', dialogOptions);
            cancelled = isempty(answer);
            if ~cancelled; shift = [answer{1:3}]; end
        end

        function [files, cancelled] = fillGaps(obj, files, gridSize, options)
            % FILLGAPS - Classify the contours and add interpolated ones where sections are missing.
            %
            % The gaps are searched in the whole model, not only in the open image,
            % so that a gap crossing the first or last slice is filled too; the
            % question is asked only for gaps that touch the image.
            cancelled = false;
            links = cell(1, numel(files));      % per file and object: [contour1 contour2 missingSections]
            visibleGaps = [];
            pwb = [];
            if options.showWaitbar && ~isempty(obj.ParentFigure)
                numObjects = sum(arrayfun(@(file) numel(file.model.objects), files));
                pwb = core.PoolWaitbar(numObjects, sprintf('Checking contours\nPlease wait...'), obj.ParentFigure, 'IMOD model', true);
                cleanup = onCleanup(@() pwb.deletePoolWaitbar());
            end
            for fileIndex = 1:numel(files)
                model = files(fileIndex).model;
                planeAxis = 3 - model.isFlippedYZ;
                [model.objects.contourType] = deal(strings(1, 0));
                [model.objects.isHole] = deal(false(1, 0));
                links{fileIndex} = cell(1, numel(model.objects));
                for objectIndex = 1:numel(model.objects)
                    if ~isempty(pwb)
                        if pwb.getCancelState(); cancelled = true; return; end
                        pwb.increment();
                    end
                    object = obj.classifyContours(model.objects(objectIndex), planeAxis);
                    model.objects(objectIndex) = object;
                    objectLinks = findGaps(object, planeAxis);
                    links{fileIndex}{objectIndex} = objectLinks;
                    for linkIndex = 1:size(objectLinks, 1)
                        points = vertcat(object.contours{objectLinks(linkIndex, 1:2)}) .* files(fileIndex).scale + files(fileIndex).offset;
                        if all(max(points, [], 1) >= 0.5 & min(points, [], 1) <= gridSize + 0.5)
                            visibleGaps(end + 1) = objectLinks(linkIndex, 3); %#ok<AGROW>
                        end
                    end
                end
                files(fileIndex).model = model;
            end
            clear cleanup   % closes the progress bar, which would cover the question
            if isempty(visibleGaps); return; end

            maxGap = options.maxGap;
            if ~options.batchModeSwitch && ~isempty(obj.ParentFigure)
                sortedGaps = sort(visibleGaps);
                header = sprintf(['Some structures have sections without contours.\n' ...
                    'Fill these gaps by interpolation?\n\n' ...
                    'Gaps in the open image: %d, the longest is %d sections, 90%% are not longer than %d.'], ...
                    numel(sortedGaps), sortedGaps(end), sortedGaps(ceil(0.9 * end)));
                dialogOptions = struct('Icon', 'puffin_question', 'HeaderLines', 5, 'WindowWidth', 480, 'mibPath', obj.mibPath);
                answer = utils.dlgs.inputUniversalDlg(obj.ParentFigure, header, ...
                    {'Longest gap to fill, sections (0 - leave all):'}, ...
                    {struct('Spinner', true, 'Value', min(10, sortedGaps(end)), 'Limits', [0 sortedGaps(end)], 'Step', 1, 'Round', true)}, ...
                    'IMOD model', dialogOptions);
                cancelled = isempty(answer);
                if cancelled; return; end
                maxGap = answer{1};
            end

            for fileIndex = 1:numel(files)
                planeAxis = 3 - files(fileIndex).model.isFlippedYZ;
                for objectIndex = 1:numel(links{fileIndex})
                    object = files(fileIndex).model.objects(objectIndex);
                    for link = links{fileIndex}{objectIndex}'
                        if link(3) > maxGap; continue; end
                        newContours = interpolateContours(object.contours{link(1)}, object.contours{link(2)}, planeAxis, link(3));
                        object.contours = [object.contours, newContours];
                        object.contourType = [object.contourType, repmat("fill", [1 link(3)])];
                        object.isHole = [object.isHole, repmat(object.isHole(link(1)), [1 link(3)])];
                    end
                    files(fileIndex).model.objects(objectIndex) = object;
                end
            end
        end

        function object = classifyContours(obj, object, planeAxis)
            % CLASSIFYCONTOURS - Decide per contour: filled, line or skipped, and which filled ones are holes.
            numContours = numel(object.contours);
            object.contourType = repmat("skip", [1 numContours]);
            object.isHole = false(1, numContours);
            if bitget(object.flags, obj.OBJECT_SCATTERED); return; end
            if bitget(object.flags, obj.OBJECT_OPEN)
                object.contourType(~cellfun(@isempty, object.contours)) = "line";
                return;
            end
            for contourIndex = 1:numContours
                points = object.contours{contourIndex};
                if isempty(points); continue; end
                if bitget(object.contourFlags(contourIndex), obj.CONTOUR_OPEN) && ~endsMeet(points)
                    object.contourType(contourIndex) = "line";
                elseif size(points, 1) > 2
                    object.contourType(contourIndex) = "fill";
                end
            end

            filled = find(object.contourType == "fill");
            section = sectionNumber(object.contours(filled), planeAxis);
            for currentSection = unique(section)
                ofSection = filled(section == currentSection);
                if numel(ofSection) > 1
                    object.isHole(ofSection) = findHoles(object.contours(ofSection), [1 5 - planeAxis]);
                end
            end
        end

        function [img, cancelled] = drawModel(obj, img, file, firstObject, gridSize, pwb)
            % DRAWMODEL - Draw one model file; object k gets the value firstObject + k.
            %
            % Filled contours are collected first and drawn plane by plane: XY
            % slices, or XZ planes for a model saved with Y and Z swapped, whose
            % contours were drawn in XZ. Lines and spheres follow.
            cancelled = false;
            objects = file.model.objects;
            planeAxis = 3;
            if file.model.isFlippedYZ; planeAxis = 2; end
            inPlane = [1 5 - planeAxis];                    % column and the other in-plane axis
            halfThickness = abs(file.scale(planeAxis)) / 2; % of a model section, in image planes

            polygons = {};
            polygonObject = [];
            polygonSection = [];    % section of the model: a hole counts within its section only
            polygonPlanes = [];     % first and last image plane
            polygonArea = [];
            polygonIsHole = [];
            lines = {};
            lineObject = [];
            for objectIndex = 1:numel(objects)
                object = objects(objectIndex);
                for contourIndex = find(object.contourType ~= "skip")
                    points = object.contours{contourIndex} .* file.scale + file.offset;
                    if any(max(points, [], 1) < 0.5 | min(points, [], 1) > gridSize + 0.5); continue; end
                    if object.contourType(contourIndex) == "line"
                        lines{end + 1} = points; %#ok<AGROW>
                        lineObject(end + 1) = objectIndex; %#ok<AGROW>
                        continue;
                    end
                    % median: a "wild" contour has a few stray points on other sections
                    plane = median(points(:, planeAxis));
                    if halfThickness <= 0.5
                        planes = [round(plane) round(plane)];
                    else
                        planes = [ceil(plane - halfThickness), ceil(plane + halfThickness) - 1];
                    end
                    polygons{end + 1} = points(:, inPlane); %#ok<AGROW>
                    polygonObject(end + 1) = objectIndex; %#ok<AGROW>
                    polygonSection(end + 1) = round(median(object.contours{contourIndex}(:, planeAxis)), 2); %#ok<AGROW>
                    polygonPlanes(end + 1, :) = planes; %#ok<AGROW>
                    polygonArea(end + 1) = polyarea(points(:, 1), points(:, inPlane(2))); %#ok<AGROW>
                    polygonIsHole(end + 1) = object.isHole(contourIndex); %#ok<AGROW>
                end
            end

            % from the largest volume to the smallest, over the whole model and not
            % only over the visible part, so that crops of one volume agree
            objectVolume = zeros(1, numel(objects));
            for objectIndex = 1:numel(objects)
                objectVolume(objectIndex) = sum(cellfun(@(points) polyareaOf(points, inPlane), objects(objectIndex).contours));
            end
            [~, drawOrder] = sort(objectVolume, 'descend');

            numPlanes = gridSize(planeAxis);
            if ~isempty(pwb); pwb.updateMaxNumberOfIterations(numPlanes); end
            for plane = 1:numPlanes
                if ~isempty(pwb)
                    if pwb.getCancelState(); cancelled = true; return; end
                    if mod(plane, 10) == 0; pwb.setCurrentIteration(plane); end
                end
                if isempty(polygons); break; end
                onPlane = find(polygonPlanes(:, 1) <= plane & polygonPlanes(:, 2) >= plane)';
                if isempty(onPlane); continue; end

                if planeAxis == 3; planeLabels = img(:, :, plane); else; planeLabels = permute(img(plane, :, :), [3 2 1]); end
                for objectIndex = drawOrder(ismember(drawOrder, polygonObject(onPlane)))
                    ofObject = onPlane(polygonObject(onPlane) == objectIndex);
                    objectMask = false(size(planeLabels));
                    for section = unique(polygonSection(ofObject))
                        ofSection = ofObject(polygonSection(ofObject) == section);
                        objectMask = objectMask | fillSection(polygons(ofSection), polygonArea(ofSection), ...
                            polygonIsHole(ofSection), size(planeLabels));
                    end
                    planeLabels(objectMask) = firstObject + objectIndex;
                end
                if planeAxis == 3; img(:, :, plane) = planeLabels; else; img(plane, :, :) = permute(planeLabels, [3 2 1]); end
            end

            for lineIndex = 1:numel(lines)
                voxels = lineVoxels(lines{lineIndex}, planeAxis, halfThickness);
                img = paintVoxels(img, voxels, gridSize, firstObject + lineObject(lineIndex));
            end

            % sphere radii are in X pixels of the model, round in physical units
            aspect = [1 1 1];
            if ~isempty(file.model.voxelSize); aspect = file.model.voxelSize(1) ./ file.model.voxelSize; end
            for objectIndex = find(bitget([objects.flags], obj.OBJECT_SCATTERED))
                object = objects(objectIndex);
                for contourIndex = 1:numel(object.contours)
                    points = object.contours{contourIndex} .* file.scale + file.offset;
                    sizes = object.pointSizes{contourIndex};
                    if isempty(sizes); sizes = -ones(size(points, 1), 1); end
                    sizes(sizes < 0) = object.sphereSize;   % negative = size of the object
                    for pointIndex = find(sizes(:)' > 0)
                        radius = sizes(pointIndex) * abs(file.scale) .* aspect;
                        center = points(pointIndex, :);
                        [column, row, slice] = ndgrid(ceil(center(1) - radius(1)):floor(center(1) + radius(1)), ...
                            ceil(center(2) - radius(2)):floor(center(2) + radius(2)), ...
                            ceil(center(3) - radius(3)):floor(center(3) + radius(3)));
                        voxels = [column(:) row(:) slice(:)];
                        voxels = voxels(sum(((voxels - center) ./ radius) .^ 2, 2) <= 1, :);
                        img = paintVoxels(img, voxels, gridSize, firstObject + objectIndex);
                    end
                end
            end
        end
    end

    methods (Static, Access = private)
        function message = describeMismatch(model, target)
            % DESCRIBEMISMATCH - Text of the error shown when no contour falls on the image.
            message = sprintf(['No contours of the model lie inside the open image.\n\n' ...
                'Model volume: %d x %d x %d pixels\nOpen image: %d x %d x %d pixels\n\n' ...
                'Open the image that was used for the model, or check the voxel size and the bounding box ' ...
                'of the image.'], model.max, target.width, target.height, target.depth);
        end
    end

    methods (Static)
        function model = readModel(filename)
            % READMODEL - Read an IMOD binary model file into a struct.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      model = io.loaders.ImodContourLoader.readModel(filename)
            %
            % Reads the header and the ``OBJT``, ``CONT``, ``SIZE`` and ``MINX``
            % chunks; ``MESH`` and all other chunks are skipped by their size. A
            % missing ``IEOF`` at the end is accepted, a chunk cut in the middle is
            % an error. For a model saved with Y and Z swapped (model flag bit 16)
            % the points and ``max`` are swapped back to the axes of the image file.
            %
            % Input Arguments:
            %   - **filename** - [char] full path of the ``.mod`` file
            %
            % Output Arguments:
            %   - **model** - struct with fields:
            %
            %     - ``.name`` - [char] model name
            %     - ``.max`` - [1x3] ``[width height depth]`` of the model volume
            %     - ``.voxelSize`` - [1x3] voxel size in Angstrom, from ``MINX`` or, without
            %       it, from the pixel size of the header; ``[]`` when the file has none
            %     - ``.origin`` - [1x3] coordinate of the model zero point: Angstrom, or
            %       pixels when ``voxelSize`` is empty
            %     - ``.isFlippedYZ`` - [logical] the contours were drawn in XZ planes
            %     - ``.objects`` - struct array: ``.name``, ``.color`` [1x3], ``.flags`` (uint32),
            %       ``.sphereSize`` (radius, pixels), ``.contours`` (cell of [Nx3] double
            %       points), ``.contourFlags`` (uint32), ``.pointSizes`` (cell, ``[]`` when the
            %       contour has none), ``.hasMesh``
            %
            % Errors: ``io:ImodContourLoader:openFailed``, ``:notImodModel``, ``:truncated``
            %
            % **Example 1** - list the objects of a model:
            %
            %   .. code-block:: matlab
            %
            %      model = io.loaders.ImodContourLoader.readModel('c:\data\cells.mod');
            %      disp({model.objects.name}');
            %

            fileId = fopen(filename, 'r', 'ieee-be');
            if fileId < 0; error('io:ImodContourLoader:openFailed', 'The file cannot be opened.'); end
            cleanup = onCleanup(@() fclose(fileId));

            if ~strcmp(char(fread(fileId, 4, 'uint8')'), 'IMOD')
                error('io:ImodContourLoader:notImodModel', 'The file is not an IMOD binary model.');
            end
            fseek(fileId, 4, 'cof');    % version, V1.2
            model = struct('name', readName(fileId, 128), 'max', [], 'voxelSize', [], 'origin', [0 0 0], ...
                'isFlippedYZ', false, 'objects', []);
            model.max = readValues(fileId, 3, 'int32');
            numObjects = readValues(fileId, 1, 'int32');
            modelFlags = readValues(fileId, 1, 'uint32');
            fseek(fileId, 16 + 12, 'cof');          % display settings, offsets (superseded by MINX)
            axisScale = readValues(fileId, 3, 'float32');
            fseek(fileId, 20, 'cof');               % current object/contour/point, resolution, threshold
            pixelSize = readValues(fileId, 1, 'float32');
            units = readValues(fileId, 1, 'int32');
            fseek(fileId, 16, 'cof');               % checksum, angles

            emptyObject = struct('name', '', 'color', [0 0 0], 'flags', uint32(0), 'sphereSize', 0, ...
                'contours', {{}}, 'contourFlags', uint32([]), 'pointSizes', {{}}, 'hasMesh', false);
            objects = repmat(emptyObject, [max(numObjects, 0) 1]);
            objectIndex = 0;
            contourIndex = 0;
            minx = [];
            while true
                chunkId = char(fread(fileId, 4, 'uint8')');
                if numel(chunkId) < 4 || strcmp(chunkId, 'IEOF'); break; end
                switch chunkId
                    case 'OBJT'
                        objectIndex = objectIndex + 1;
                        contourIndex = 0;
                        object = emptyObject;
                        object.name = readName(fileId, 64);
                        if isempty(object.name); object.name = sprintf('object%d', objectIndex); end
                        fseek(fileId, 64, 'cof');
                        numContours = max(readValues(fileId, 1, 'int32'), 0);
                        object.flags = uint32(readValues(fileId, 1, 'uint32'));
                        fseek(fileId, 8, 'cof');
                        object.color = min(max(readValues(fileId, 3, 'float32'), 0), 1);
                        object.sphereSize = readValues(fileId, 1, 'int32');
                        fseek(fileId, 16, 'cof');
                        object.contours = repmat({zeros(0, 3)}, [1 numContours]);
                        object.contourFlags = zeros(1, numContours, 'uint32');
                        object.pointSizes = cell(1, numContours);
                        objects(objectIndex, 1) = object;
                    case 'CONT'
                        contourIndex = contourIndex + 1;
                        numPoints = readValues(fileId, 1, 'int32');
                        objects(objectIndex).contourFlags(contourIndex) = readValues(fileId, 1, 'uint32');
                        fseek(fileId, 8, 'cof');    % time, surface
                        points = reshape(readValues(fileId, 3 * numPoints, 'float32'), 3, [])';
                        objects(objectIndex).contours{contourIndex} = points;
                        objects(objectIndex).pointSizes{contourIndex} = [];
                    case 'MESH'
                        meshSize = readValues(fileId, 2, 'int32');
                        fseek(fileId, 8 + 12 * meshSize(1) + 4 * meshSize(2), 'cof');
                        objects(objectIndex).hasMesh = true;
                    otherwise
                        chunkSize = readValues(fileId, 1, 'int32');
                        if strcmp(chunkId, 'SIZE') && contourIndex > 0
                            objects(objectIndex).pointSizes{contourIndex} = readValues(fileId, chunkSize / 4, 'float32');
                        elseif strcmp(chunkId, 'MINX')
                            minx = readValues(fileId, 18, 'float32');
                            fseek(fileId, chunkSize - 72, 'cof');
                        elseif chunkSize < 0 || fseek(fileId, chunkSize, 'cof') ~= 0
                            error('io:ImodContourLoader:truncated', 'The file is damaged or incomplete.');
                        end
                end
            end
            model.objects = objects(1:objectIndex);

            unitInAngstrom = dictionary([3 1 -2 -3 -6 -9 -10 -12], [1e13 1e10 1e8 1e7 1e4 10 1 0.01]);
            if ~isempty(minx)
                model.origin = -minx(13:15);        % ctrans holds the negated origin
                if any(minx(10:12) ~= 1) && all(minx(10:12) > 0); model.voxelSize = minx(10:12); end
            elseif isKey(unitInAngstrom, units) && pixelSize > 0 && all(axisScale > 0)
                model.voxelSize = pixelSize * unitInAngstrom(units) * axisScale / axisScale(1);
            end

            if bitget(modelFlags, io.loaders.ImodContourLoader.MODEL_FLIPPED_YZ)
                % y counts from the edge of a pixel, z from its centre
                model.isFlippedYZ = true;
                model.max = model.max([1 3 2]);
                for objectIndex = 1:numel(model.objects)
                    model.objects(objectIndex).contours = cellfun(@(points) points(:, [1 3 2]) + [0 0.5 -0.5], ...
                        model.objects(objectIndex).contours, 'UniformOutput', false);
                end
            end
        end
    end
end

% =========================================================================
function name = readName(fileId, fieldLength)
% READNAME - Null-terminated text of a fixed-length field.
name = char(fread(fileId, fieldLength, 'uint8')');
name = strtrim(extractBefore([name char(0)], char(0)));
end

% =========================================================================
function values = readValues(fileId, count, precision)
% READVALUES - fread into a [1 x count] double that errors when the file ends early.
if count < 0; count = NaN; end
values = [];
if count > 0; values = fread(fileId, count, precision)'; end
if numel(values) ~= count
    error('io:ImodContourLoader:truncated', 'The file is damaged or incomplete.');
end
end

% =========================================================================
function result = endsMeet(points)
% ENDSMEET - True when the gap between the ends is below 10% of the contour length.
contourLength = sum(sqrt(sum(diff(points, 1, 1) .^ 2, 2)));
result = size(points, 1) > 2 && norm(points(end, :) - points(1, :)) < 0.1 * contourLength;
end

% =========================================================================
function area = polyareaOf(points, axes)
% POLYAREAOF - Area of a contour projected on two axes; 0 below 3 points.
area = 0;
if size(points, 1) > 2; area = polyarea(points(:, axes(1)), points(:, axes(2))); end
end

% =========================================================================
function boxes = boxesOnImage(files)
% BOXESONIMAGE - [min max] of every contour in [column row slice], one row per contour.
%
% Contours with one or two points are often stray clicks and would stretch the
% model; they are used only when there is nothing else (scattered points).
boxes = zeros(0, 6);
numPoints = zeros(0, 1);
for fileIndex = 1:numel(files)
    contours = [files(fileIndex).model.objects.contours];
    contours = contours(~cellfun(@isempty, contours));
    fileBoxes = zeros(numel(contours), 6);
    for contourIndex = 1:numel(contours)
        points = contours{contourIndex} .* files(fileIndex).scale + files(fileIndex).offset;
        fileBoxes(contourIndex, :) = [min(points, [], 1), max(points, [], 1)];
    end
    boxes = [boxes; fileBoxes]; %#ok<AGROW>
    numPoints = [numPoints; cellfun('size', contours(:), 1)]; %#ok<AGROW>
end
if any(numPoints > 2); boxes = boxes(numPoints > 2, :); end
end

% =========================================================================
function section = sectionNumber(contours, planeAxis)
% SECTIONNUMBER - Section of the model each contour lies on.
%
% Contours in XZ planes (planeAxis 2) lie half a pixel above the integer, see readModel.
section = cellfun(@(points) round(median(points(:, planeAxis)) - 0.5 * (planeAxis == 2)), contours);
end

% =========================================================================
function isHole = findHoles(contours, inPlane)
% FINDHOLES - Contours of one section with an odd number of contours around them.
%
% A contour covering more than 98% of the one around it is the same outline
% drawn twice, not a hole.
areas = cellfun(@(points) polyareaOf(points, inPlane), contours);
isHole = false(1, numel(contours));
for index = 1:numel(contours)
    polygon = contours{index}(:, inPlane);
    for outerIndex = find(0.98 * areas > areas(index))
        outer = contours{outerIndex}(:, inPlane);
        if any(min(polygon) < min(outer) | max(polygon) > max(outer)); continue; end
        if all(inpolygon(polygon(:, 1), polygon(:, 2), outer(:, 1), outer(:, 2))); isHole(index) = ~isHole(index); end
    end
end
end

% =========================================================================
function links = findGaps(object, planeAxis)
% FINDGAPS - Pairs of contours with missing sections between them, [contour1 contour2 missingSections].
%
% contour2 lies on the nearest later section that has a contour overlapping
% contour1, and no contour between the two sections overlaps contour2.
links = zeros(0, 3);
index = find(object.contourType == "fill");
if numel(index) < 2; return; end
polygons = cellfun(@(points) points(:, [1 5 - planeAxis]), object.contours(index), 'UniformOutput', false);
section = sectionNumber(object.contours(index), planeAxis);
isHole = object.isHole(index);
boxMin = cell2mat(cellfun(@(polygon) min(polygon, [], 1), polygons', 'UniformOutput', false));
boxMax = cell2mat(cellfun(@(polygon) max(polygon, [], 1), polygons', 'UniformOutput', false));
boxesMeet = @(k) all(boxMin <= boxMax(k, :) & boxMax >= boxMin(k, :), 2)' & isHole == isHole(k);

for first = 1:numel(index)
    candidates = find(section > section(first) & boxesMeet(first));
    [~, order] = sort(section(candidates));
    nextSection = Inf;
    matches = [];
    for candidate = candidates(order)
        if section(candidate) > nextSection; break; end
        if polygonsOverlap(polygons{first}, polygons{candidate})
            nextSection = section(candidate);
            if nextSection == section(first) + 1; break; end
            matches(end + 1) = candidate; %#ok<AGROW>
        end
    end
    for second = matches
        between = find(section > section(first) & section < section(second) & boxesMeet(second));
        if any(arrayfun(@(k) polygonsOverlap(polygons{second}, polygons{k}), between)); continue; end
        links(end + 1, :) = [index(first), index(second), section(second) - section(first) - 1]; %#ok<AGROW>
    end
end
end

% =========================================================================
function result = polygonsOverlap(polygon1, polygon2)
% POLYGONSOVERLAP - True when a vertex of one polygon lies inside the other.
%
% A few vertices are tried first: they settle it for almost every pair of
% neighbouring sections, and inpolygon costs points times edges.
sample = polygon1(1:ceil(end / 10):end, :);
result = any(inpolygon(sample(:, 1), sample(:, 2), polygon2(:, 1), polygon2(:, 2))) || ...
    any(inpolygon(polygon1(:, 1), polygon1(:, 2), polygon2(:, 1), polygon2(:, 2))) || ...
    any(inpolygon(polygon2(:, 1), polygon2(:, 2), polygon1(:, 1), polygon1(:, 2)));
end

% =========================================================================
function contours = interpolateContours(points1, points2, planeAxis, numSections)
% INTERPOLATECONTOURS - Outlines on the numSections sections between two closed contours.
%
% Both outlines are resampled to the same number of points at equal distances
% and the same direction; the start point of the second one is the rotation with the
% smallest sum of squared distances to the first (found by circular
% cross-correlation of the points as complex numbers).
inPlane = [1 5 - planeAxis];
numPoints = min(max([size(points1, 1), size(points2, 1), 20]), 500);
outline1 = resampleOutline(points1(:, inPlane), numPoints);
outline2 = resampleOutline(points2(:, inPlane), numPoints);
[~, start] = max(real(ifft(conj(fft(outline1)) .* fft(outline2))));
outline2 = circshift(outline2, 1 - start);
position1 = median(points1(:, planeAxis));
position2 = median(points2(:, planeAxis));

contours = cell(1, numSections);
for sectionIndex = 1:numSections
    fraction = sectionIndex / (numSections + 1);
    outline = (1 - fraction) * outline1 + fraction * outline2;
    points = zeros(numPoints, 3);
    points(:, inPlane) = [real(outline), imag(outline)];
    points(:, planeAxis) = (1 - fraction) * position1 + fraction * position2;
    contours{sectionIndex} = points;
end
end

% =========================================================================
function outline = resampleOutline(polygon, numPoints)
% RESAMPLEOUTLINE - Closed outline as complex x + iy at equal distances, counter-clockwise.
outline = complex(polygon([1:end 1], 1), polygon([1:end 1], 2));
if sum(imag(conj(outline(1:end - 1)) .* outline(2:end))) < 0; outline = flipud(outline); end
[distance, keep] = unique([0; cumsum(abs(diff(outline)))]);
if isscalar(distance); outline = repmat(outline(1), [numPoints 1]); return; end
position = linspace(0, distance(end), numPoints + 1)';
outline = interp1(distance, outline(keep), position(1:end - 1));
end

% =========================================================================
function mask = fillSection(polygons, areas, isHole, planeSize)
% FILLSECTION - Fill the contours one object has on one section.
%
% Drawn from the largest to the smallest: outlines are set, holes are cleared.
mask = false(planeSize);
[~, order] = sort(areas, 'descend');
for index = order
    polygon = polygons{index};
    first = max(floor(min(polygon)), 1);
    last = min(ceil(max(polygon)), planeSize([2 1]));
    if any(first > last); continue; end
    polygonMask = poly2mask(polygon(:, 1) - first(1) + 1, polygon(:, 2) - first(2) + 1, ...
        last(2) - first(2) + 1, last(1) - first(1) + 1);
    if ~any(polygonMask, 'all') && all(max(polygon) - min(polygon) < 2)
        % smaller than a pixel of a binned image: keep one pixel
        center = min(max(round(mean(polygon, 1)), first), last) - first + 1;
        polygonMask(center(2), center(1)) = true;
    end
    region = mask(first(2):last(2), first(1):last(1));
    region(polygonMask) = ~isHole(index);
    mask(first(2):last(2), first(1):last(1)) = region;
end
end

% =========================================================================
function voxels = lineVoxels(points, planeAxis, halfThickness)
% LINEVOXELS - Voxels along a polyline, sampled every half voxel.
%
% A line lying in one model section is repeated on all planes of that section.
isPlanar = max(points(:, planeAxis)) - min(points(:, planeAxis)) < 0.01;
position = [0; cumsum(max(abs(diff(points, 1, 1)), [], 2))];
[position, keep] = unique(position);
points = points(keep, :);
if isscalar(position)
    voxels = round(points);
else
    voxels = round(interp1(position, points, [0:0.5:position(end), position(end)]'));
end
if isPlanar && halfThickness > 0.5
    planes = ceil(points(1, planeAxis) - halfThickness):ceil(points(1, planeAxis) + halfThickness) - 1;
    numVoxels = size(voxels, 1);
    voxels = repmat(voxels, [numel(planes) 1]);
    voxels(:, planeAxis) = repelem(planes(:), numVoxels);
end
end

% =========================================================================
function img = paintVoxels(img, voxels, gridSize, value)
% PAINTVOXELS - Set [column row slice] voxels to value, ignoring those outside the image.
voxels = voxels(all(voxels >= 1 & voxels <= gridSize, 2), :);
img(sub2ind(gridSize([2 1 3]), voxels(:, 2), voxels(:, 1), voxels(:, 3))) = value;
end
