function project = readMapsProject(projectPath)
% READMAPSPROJECT - List the tile sets of a Thermo Fisher Maps project.
%
% Syntax:
%   .. code-block:: matlab
%
%      project = utils.stitch.readMapsProject(projectPath)
%
% A Maps project (``MapsProject.xml``) keeps everything acquired in a session as
% a tree of layers. This function returns the TILE SETS of that tree - the only
% layers that can be stitched - with their grid, scale and image files.
% Annotations, measurement lines, autofocus areas and single snapshots are left
% out. No image is opened, so the result reflects what the project file says;
% :func:`utils.stitch.buildLayoutMaps` is what checks it against the disk.
%
% **Everything is resolved from the folder holding the project file.** The
% absolute paths inside the XML belong to the acquisition machine.
%
% .. note::
%    The file is .NET DataContract XML: an object that occurs twice is written
%    once with ``z:Id`` and then only as an empty element with ``z:Ref``. Pixel
%    formats are nearly always stored that way. Every value read here goes through
%    one helper that follows the reference.
%
% .. note::
%    The XML is indexed straight from its text instead of through ``xmlread``. A
%    project lists every image of a session (6 500 - 11 400 in the files this was
%    written against), and visiting that many nodes through the Java document took
%    25 - 37 s. The index is three vectors with one entry per tag - where it
%    starts, where it ends and how deep it sits - and every lookup is a search in
%    a short range of them.
%
% Input Arguments:
%   - **projectPath** - [char] full path to ``MapsProject.xml``.
%
% Output Arguments:
%   - **project** - struct with fields:
%
%     - ``.file`` / ``.folder`` - [char] the project file and its folder
%     - ``.name`` - [char] project name
%     - ``.tileSets`` - [1 x N struct] one entry per tile set, in file order
%       (which is NOT the order of the sections in a series):
%
%       - ``.path`` - [char] unique name of the tile set inside the project,
%         ``<group>\...\<name>``; the key
%         :func:`utils.stitch.buildLayoutMaps` selects by
%       - ``.name`` - [char] last part of ``.path``
%       - ``.groups`` - [1 x G cell] the parts of ``.path`` above ``.name``
%       - ``.folder`` - [char] folder holding the images
%       - ``.stitchingPath`` - [char] Maps' own stitch
%         (``StitchingData.xml``), ``''`` when there is none
%       - ``.rows`` / ``.cols`` - [double] size of the grid
%       - ``.tileHeight`` / ``.tileWidth`` - [double] tile size in pixels
%       - ``.overlapX`` / ``.overlapY`` - [double] nominal overlap, percent
%       - ``.pixelSizeUm`` - [double] in-plane pixel size, micrometres
%       - ``.planeSpacingUm`` - [double] distance between planes, micrometres;
%         ``0`` for a single plane
%       - ``.pixelFormat`` - [char] as Maps writes it, e.g. ``'Gray8'``
%       - ``.planes`` - [1 x P double] plane numbers present in the tile set
%       - ``.numChannels`` / ``.numTimeFrames`` - [double]
%       - ``.tiles`` - [1 x T struct] the tiles that have images, row by row:
%         ``.row`` / ``.col`` (1-based) and ``.files``, a ``1 x P`` cell of image
%         file NAMES, one per entry of ``.planes`` (``''`` where a plane is
%         missing)
%
% Errors (identifiers ``utils:stitch:readMapsProject:<id>``):
%   - ``notAMapsProject`` - the file is missing or is not a Maps project
%   - ``damagedFile`` - the file is cut short
%
% **Example** - list the tile sets of a project:
%
%   .. code-block:: matlab
%
%      project = utils.stitch.readMapsProject('D:\session\MapsProject.xml');
%      fprintf('%s\n', project.tileSets.path);
%
% See also utils.stitch.buildLayoutMaps, utils.stitch.findMapsProject

arguments
    projectPath (1,:) char
end

if isempty(utils.stitch.findMapsProject(projectPath))
    error('utils:stitch:readMapsProject:notAMapsProject', ...
        'Not a Thermo Fisher Maps project: %s', projectPath);
end

% ---- Index the tags ----
% Maps escapes both brackets inside text and attributes, so every '<' opens a tag
% and every '>' closes one.
xmlText  = fileread(projectPath, 'Encoding', 'UTF-8');
tagStart = strfind(xmlText, '<');
tagEnd   = strfind(xmlText, '>');
if numel(tagStart) ~= numel(tagEnd)
    error('utils:stitch:readMapsProject:damagedFile', ...
        'The project file is damaged or incomplete: %s', projectPath);
end
isClosing = xmlText(tagStart + 1) == '/';
isEmpty   = xmlText(tagEnd - 1) == '/' | ismember(xmlText(tagStart + 1), '?!');
isOpening = ~isClosing & ~isEmpty;
% Number of ancestors of every tag; a closing tag has the depth of its opening one.
tagDepth = cumsum(isOpening - isClosing) - isOpening;
references = dictionary(string.empty, string.empty);     % z:Id -> value, as met

project = struct();
project.file   = projectPath;
project.folder = fileparts(projectPath);
project.name   = '';
project.tileSets = emptyTileSets();

rootTag = find(isOpening, 1);
project.name = valueOf(childrenByName(elementAt(rootTag)), 'displayName', '');

% Tile sets sit at any depth of the layer tree. Their full name is part of the
% layer itself, so the tree does not have to be walked to place them in it.
for layerStart = strfind(xmlText, 'i:type="TileLayer"')
    layerTag = find(tagStart < layerStart, 1, 'last');
    if ~isOpening(layerTag); continue; end
    tileSet = readTileSet(childrenByName(elementAt(layerTag)));
    if ~isempty(tileSet); project.tileSets(end + 1) = tileSet; end
end

    % =====================================================================
    function tileSet = readTileSet(layerParts)
        % READTILESET - One TileLayer element; [] when it holds no image.
        tileSet = [];
        if ~isfield(layerParts, 'tilesForSerialization'); return; end

        % displayName is the layer's folder below the project folder and starts
        % with the constant 'LayersData', which says nothing to a user.
        layerFolder = valueOf(layerParts, 'displayName', '');
        pathParts = strsplit(strrep(layerFolder, '/', '\'), '\');
        if numel(pathParts) > 1 && strcmpi(pathParts{1}, 'LayersData')
            pathParts(1) = [];
        end

        tiles = readTiles(layerParts.tilesForSerialization);
        planes = unique([tiles.planes]);
        if isempty(planes); return; end
        numChannels = max([1, [tiles.channels] + 1]);
        numTimeFrames = max([1, [tiles.timeFrames] + 1]);
        tiles(cellfun(@isempty, {tiles.planes})) = [];      % never acquired

        for tileIdx = 1:numel(tiles)
            files = repmat({''}, 1, numel(planes));
            [~, planeSlot] = ismember(tiles(tileIdx).planes, planes);
            files(planeSlot) = tiles(tileIdx).files;
            tiles(tileIdx).files = files;
        end
        tiles = rmfield(tiles, {'planes', 'channels', 'timeFrames'});
        [~, gridOrder] = sortrows([[tiles.row]', [tiles.col]']);

        scanParts = struct();
        if isfield(layerParts, 'scanResolution')
            scanParts = childrenByName(layerParts.scanResolution);
        end

        tileSet = emptyTileSets();
        tileSet(1).path       = strjoin(pathParts, '\');
        tileSet.name          = pathParts{end};
        tileSet.groups        = pathParts(1:end - 1);
        tileSet.folder        = localPath(layerFolder);
        tileSet.stitchingPath = fullfile( ...
            localPath(valueOf(layerParts, 'metaDataLocation', '')), 'StitchingData.xml');
        if ~isfile(tileSet.stitchingPath); tileSet.stitchingPath = ''; end
        tileSet.rows           = numberOf(layerParts, 'rows', max([tiles.row]));
        tileSet.cols           = numberOf(layerParts, 'columns', max([tiles.col]));
        tileSet.tileHeight     = numberOf(scanParts, 'height', NaN);
        tileSet.tileWidth      = numberOf(scanParts, 'width', NaN);
        tileSet.overlapX       = numberOf(layerParts, 'overlapHorizontal', 0);
        tileSet.overlapY       = numberOf(layerParts, 'overlapVertical', 0);
        tileSet.pixelSizeUm    = 1e6 * numberOf(layerParts, 'pixelSize', NaN);     % metres
        tileSet.planeSpacingUm = 1e6 * numberOf(layerParts, 'planeSpacing', 0);
        tileSet.pixelFormat    = valueOf(layerParts, 'pixelFormatString', '');
        tileSet.planes         = planes;
        tileSet.numChannels    = numChannels;
        tileSet.numTimeFrames  = numTimeFrames;
        tileSet.tiles          = tiles(gridOrder);
    end

    % =====================================================================
    function tiles = readTiles(listElement)
        % READTILES - The tiles with their image records as Maps lists them.
        tiles = struct('row', {}, 'col', {}, 'files', {}, 'planes', {}, ...
            'channels', {}, 'timeFrames', {});
        tileElements = childrenOf(listElement);
        for tileIdx = 1:size(tileElements, 1)
            tileParts = childrenByName(tileElements(tileIdx, :));
            recordElements = zeros(0, 2);
            if isfield(tileParts, 'tileImageRecordsList')
                recordElements = childrenOf(tileParts.tileImageRecordsList);
            end
            numRecords = size(recordElements, 1);
            files = cell(1, numRecords);
            [planes, channels, timeFrames] = deal(zeros(1, numRecords));
            for recordIdx = 1:numRecords
                recordParts = childrenByName(recordElements(recordIdx, :));
                files{recordIdx}      = valueOf(recordParts, 'filename', '');
                planes(recordIdx)     = numberOf(recordParts, 'plane', 0);
                channels(recordIdx)   = numberOf(recordParts, 'channel', 0);
                timeFrames(recordIdx) = numberOf(recordParts, 'timeFrame', 0);
            end
            hasFile = ~cellfun(@isempty, files);
            tiles(tileIdx).row        = numberOf(tileParts, 'row', 0) + 1;
            tiles(tileIdx).col        = numberOf(tileParts, 'column', 0) + 1;
            tiles(tileIdx).files      = files(hasFile);
            tiles(tileIdx).planes     = planes(hasFile);
            tiles(tileIdx).channels   = channels(hasFile);
            tiles(tileIdx).timeFrames = timeFrames(hasFile);
        end
    end

    % =====================================================================
    function element = elementAt(tagIdx)
        % ELEMENTAT - [first last] tag of the element opened at tagIdx.
        closingTag = tagIdx + find(isClosing(tagIdx + 1:end) & ...
            tagDepth(tagIdx + 1:end) == tagDepth(tagIdx), 1);
        element = [tagIdx, closingTag];
    end

    % =====================================================================
    function elements = childrenOf(element)
        % CHILDRENOF - [first last] tag of every direct child, one row each.
        innerTags = element(1) + 1:element(2) - 1;
        children = innerTags(tagDepth(innerTags) == tagDepth(element(1)) + 1 & ...
            ~isClosing(innerTags));
        if isempty(children); elements = zeros(0, 2); return; end
        elements = [children', [children(2:end) - 1, innerTags(end)]'];
    end

    % =====================================================================
    function parts = childrenByName(element)
        % CHILDRENBYNAME - Direct children as a struct of [first last] tags, first
        % occurrence of each name, namespace prefix dropped.
        parts = struct();
        elements = childrenOf(element);
        for childIdx = 1:size(elements, 1)
            childTag = elements(childIdx, 1);
            childName = xmlText(tagStart(childTag) + 1:tagEnd(childTag) - 1);
            nameEnd = find(childName == ' ' | childName == '/', 1);
            if ~isempty(nameEnd); childName = childName(1:nameEnd - 1); end
            prefixEnd = find(childName == ':', 1);
            if ~isempty(prefixEnd); childName = childName(prefixEnd + 1:end); end
            if isvarname(childName) && ~isfield(parts, childName)
                parts.(childName) = elements(childIdx, :);
            end
        end
    end

    % =====================================================================
    function fullPath = localPath(recordedPath)
        % LOCALPATH - A path recorded relative to the project folder.
        fullPath = fullfile(project.folder, strrep(recordedPath, '\', filesep));
    end

    % =====================================================================
    function text = valueOf(parts, fieldName, defaultText)
        % VALUEOF - Text of a child element, following a z:Ref back-reference.
        text = defaultText;
        if ~isfield(parts, fieldName); return; end
        tagIdx = parts.(fieldName)(1);

        referenceId = attributeOf(tagIdx, 'z:Ref');
        if isempty(referenceId)
            value = simpleValue(tagIdx);
        elseif isKey(references, referenceId)
            value = char(references(referenceId));
        else
            value = '';
            idPosition = strfind(xmlText, ['z:Id="', referenceId, '"']);
            if ~isempty(idPosition)
                value = simpleValue(find(tagStart < idPosition(1), 1, 'last'));
            end
            references(referenceId) = value;
        end
        if ~isempty(value); text = value; end
    end

    % =====================================================================
    function value = simpleValue(tagIdx)
        % SIMPLEVALUE - The value of one element. Maps writes it as the element's
        % text, as a Value attribute (lengths, angles) or inside a single
        % <_value> child (percentages).
        value = attributeOf(tagIdx, 'Value');
        if ~isempty(value) || isEmpty(tagIdx); return; end
        if endsWith(xmlText(tagStart(tagIdx + 1):tagEnd(tagIdx + 1)), '_value>')
            if isOpening(tagIdx + 1); tagIdx = tagIdx + 1; end
        end
        value = strtrim(xmlText(tagEnd(tagIdx) + 1:tagStart(tagIdx + 1) - 1));
        if contains(value, '&')
            value = replace(value, {'&lt;', '&gt;', '&quot;', '&apos;'}, {'<', '>', '"', ''''});
            value = strrep(value, '&amp;', '&');      % last, or '&amp;lt;' turns into '<'
        end
    end

    % =====================================================================
    function value = attributeOf(tagIdx, attributeName)
        % ATTRIBUTEOF - Value of an attribute, '' when the tag does not have it.
        value = '';
        tagText = xmlText(tagStart(tagIdx):tagEnd(tagIdx));
        valueStart = strfind(tagText, [' ', attributeName, '="']);
        if isempty(valueStart); return; end
        tagText = tagText(valueStart(1) + numel(attributeName) + 3:end);
        value = tagText(1:find(tagText == '"', 1) - 1);
    end

    % =====================================================================
    function value = numberOf(parts, fieldName, defaultValue)
        % NUMBEROF - Numeric value of a child element.
        value = str2double(valueOf(parts, fieldName, ''));
        if isnan(value); value = defaultValue; end
    end

end

% =========================================================================
function tileSets = emptyTileSets()
% EMPTYTILESETS - 1x0 struct array carrying every field of a tile set.
tileSets = struct('path', {}, 'name', {}, 'groups', {}, 'folder', {}, ...
    'stitchingPath', {}, 'rows', {}, 'cols', {}, 'tileHeight', {}, 'tileWidth', {}, ...
    'overlapX', {}, 'overlapY', {}, 'pixelSizeUm', {}, 'planeSpacingUm', {}, ...
    'pixelFormat', {}, 'planes', {}, 'numChannels', {}, 'numTimeFrames', {}, 'tiles', {});
tileSets = reshape(tileSets, 1, 0);
end
