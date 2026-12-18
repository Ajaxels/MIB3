function maps = makeMapsProject(folderPath)
% MAKEMAPSPROJECT - Write a synthetic Thermo Fisher Maps project into a folder.
%
% Syntax:
%   .. code-block:: matlab
%
%      maps = mibtest.helpers.makeMapsProject(folderPath)
%
% Four tile sets of 64 px tiles with 25 % nominal overlap (48 px step):
%
%   - ``Sections\S-010`` - 2 x 2, stitched
%   - ``Sections\S-009`` - 2 x 3, stitched, one seam rejected by Maps
%   - ``Other\Loose``    - 1 x 2, never stitched
%   - ``Other\Volume``   - 1 x 2 with planes 3-5, 80 nm apart
%
% The format's traps are reproduced rather than an idealised version of it:
%
%   - the sections are listed in DESCENDING order;
%   - ``pixelFormatString`` is written once and referenced (``z:Ref``) afterwards;
%   - absolute paths belong to the acquisition machine;
%   - an annotation layer sits between the tile sets;
%   - one grid cell of ``S-009`` (row 2, column 3) was never acquired;
%   - ``S-009`` was extended after its first stitch, so its ``UnalignedPosition``
%     values belong to another grid;
%   - the rejected seam has a high score and an offset that is badly wrong.
%
% The tiles of the two sections are CUT FROM ONE TEXTURED IMAGE at the offsets
% the seams state (+45 px in x with a 2 px drop per column, +44 px in y with a
% 3 px drift per row), so Maps' placement is the pixel-correct one and the nominal
% grid is 2-4 px out on each axis.
%
% Input Arguments:
%   - **folderPath** - [char] folder to write into; created when absent.
%
% Output Arguments:
%   - **maps** - struct with ``.folder``, ``.projectPath``, ``.nominalStep`` (px),
%     ``.stepPerColumn`` and ``.stepPerRow`` (true ``[y x]`` offsets, px).
%
% See also utils.stitch.readMapsProject, utils.stitch.buildLayoutMaps

arguments
    folderPath (1,:) char
end

maps.folder        = folderPath;
maps.projectPath   = fullfile(folderPath, 'MapsProject.xml');
maps.nominalStep   = 48;
maps.stepPerColumn = [2, 45];
maps.stepPerRow    = [44, 3];

setNames  = {'Sections\S-010', 'Sections\S-009', 'Other\Loose', 'Other\Volume'};
gridSizes = [2 2; 2 3; 1 2; 1 2];
planeLists = {0, 0, 0, 3:5};
isStitched = [true, true, false, false];

xmlParts = cell(1, numel(setNames));
for setIdx = 1:numel(setNames)
    tileFolder = fullfile(folderPath, 'LayersData', strrep(setNames{setIdx}, '\', filesep));
    metaFolder = fullfile(folderPath, 'MetaData', sprintf('guid-%d', setIdx));
    mkdir(tileFolder);
    mkdir(metaFolder);

    [cols, rows] = meshgrid(1:gridSizes(setIdx, 2), 1:gridSizes(setIdx, 1));
    cells = sortrows([rows(:), cols(:)]);
    isAcquired = ~(strcmp(setNames{setIdx}, 'Sections\S-009') & cells(:, 1) == 2 & cells(:, 2) == 3);
    origins = (cells(:, 1) - 1) * maps.stepPerRow + (cells(:, 2) - 1) * maps.stepPerColumn;   % 0-based [y x]
    planes = planeLists{setIdx};

    tileXml = cell(1, size(cells, 1));
    for tileIdx = 1:size(cells, 1)
        records = '';
        for planeIdx = 1:numel(planes) * isAcquired(tileIdx)
            filename = sprintf('Tile_%03d-%03d-%06d_0-000.s0001_e01.tif', cells(tileIdx, :), planes(planeIdx));
            specimen = mibtest.helpers.stitchTextureImage(180, 220, 100 * setIdx + planeIdx);
            imwrite(specimen(origins(tileIdx, 1) + (1:64), origins(tileIdx, 2) + (1:64)), ...
                fullfile(tileFolder, filename));
            records = [records, sprintf(['<TileImageRecord><filename z:Id="9%d%d%d">%s</filename>' ...
                '<channel>0</channel><plane>%d</plane><timeFrame>0</timeFrame></TileImageRecord>'], ...
                setIdx, tileIdx, planeIdx, filename, planes(planeIdx))]; %#ok<AGROW>
        end
        tileXml{tileIdx} = sprintf(['<TileData><column>%d</column><row>%d</row>' ...
            '<tileImageRecordsList>%s</tileImageRecordsList></TileData>'], ...
            cells(tileIdx, 2) - 1, cells(tileIdx, 1) - 1, records);
    end

    pixelFormat = '<pixelFormatString z:Id="50">Gray8</pixelFormatString>';
    if setIdx > 1; pixelFormat = '<pixelFormatString z:Ref="50" i:nil="true"/>'; end
    planeSpacing = 8e-8 * (numel(planes) > 1);
    xmlParts{setIdx} = sprintf([ ...
        '<a:anyType z:Id="6%d" i:type="TileLayer"><displayName z:Id="7%d">LayersData\\%s</displayName>' ...
        '<metaDataLocation z:Id="8%d">MetaData\\guid-%d</metaDataLocation><columns>%d</columns>' ...
        '<overlapHorizontal xmlns:b="t"><b:_value>25</b:_value></overlapHorizontal>' ...
        '<overlapVertical xmlns:b="t"><b:_value>25</b:_value></overlapVertical>' ...
        '<pixelSize z:Id="4%d" Value="5E-09"/><rows>%d</rows>' ...
        '<scanResolution><b:height>64</b:height><b:width>64</b:width></scanResolution>' ...
        '<tilesForSerialization>%s</tilesForSerialization>%s<planeSpacing Value="%g"/></a:anyType>'], ...
        setIdx, setIdx, setNames{setIdx}, setIdx, setIdx, gridSizes(setIdx, 2), ...
        setIdx, gridSizes(setIdx, 1), [tileXml{:}], pixelFormat, planeSpacing);

    if isStitched(setIdx)
        writeText(fullfile(metaFolder, 'StitchingData.xml'), ...
            stitchingXml(cells(isAcquired, :), origins(isAcquired, :), gridSizes(setIdx, 2) == 3));
    end
end

annotation = ['<a:anyType i:type="AnnotationLayer"><displayName>LayersData\Sections\Note &amp; more' ...
    '</displayName></a:anyType>'];
writeText(maps.projectPath, [ ...
    '<PerseusProject z:Id="1" xmlns:i="i" xmlns:z="z"><LayerGroups><LayerGroup>' ...
    '<Layers xmlns:a="a"><a:anyType i:type="LayerGroup"><Layers>', xmlParts{1}, annotation, xmlParts{2}, ...
    '</Layers></a:anyType><a:anyType i:type="LayerGroup"><Layers>', xmlParts{3:4}, ...
    '</Layers></a:anyType></Layers></LayerGroup></LayerGroups>' ...
    '<displayName z:Id="2">Test &amp; project</displayName>' ...
    '<fileSystemLocation z:Id="3">I:\MAPS\elsewhere</fileSystemLocation></PerseusProject>']);

end

% =========================================================================
function xmlText = stitchingXml(cells, origins, wasExtended)
% STITCHINGXML - StitchingData.xml of one tile set. wasExtended adds the stale
% unaligned grid and a rejected seam.
seamXml = '';
for tileA = 1:size(cells, 1)
    for tileB = tileA + 1:size(cells, 1)
        if sum(abs(cells(tileB, :) - cells(tileA, :))) ~= 1; continue; end
        offset = origins(tileB, :) - origins(tileA, :);
        isValid = ~(wasExtended && isequal(cells([tileA, tileB], :), [1 2; 2 2]));
        if ~isValid; offset = offset + [15, -20]; end
        seamXml = [seamXml, sprintf(['<a:TileRegistration z:Id="1%d%d"><a:IsValid>%s</a:IsValid>' ...
            '<a:ReferenceTile><a:Column>%d</a:Column><a:Row>%d</a:Row></a:ReferenceTile>' ...
            '<a:RegistrationMethod>Algorithm</a:RegistrationMethod>' ...
            '<a:RelativePosition xmlns:b="d"><b:x>%d</b:x><b:y>%d</b:y></a:RelativePosition>' ...
            '<a:Score>0.95</a:Score><a:Tile><a:Column>%d</a:Column><a:Row>%d</a:Row></a:Tile>' ...
            '</a:TileRegistration>'], tileA, tileB, string(isValid), ...
            cells(tileA, [2 1]) - 1, offset([2 1]), cells(tileB, [2 1]) - 1)]; %#ok<AGROW>
    end
end

tileXml = '';
for tileIdx = 1:size(cells, 1)
    unaligned = (cells(tileIdx, :) - 1 - [0, wasExtended]) * 48;      % old grid: one column fewer
    tileXml = [tileXml, sprintf(['<b:KeyValue><b:Key><a:Column>%d</a:Column><a:Row>%d</a:Row></b:Key>' ...
        '<b:Value z:Id="2%d"><a:PositioningDetails z:Id="3%d">' ...
        '<a:CalculatedPosition xmlns:c="d"><c:x>%d</c:x><c:y>%d</c:y></a:CalculatedPosition>' ...
        '<a:IsValidPosition>true</a:IsValidPosition>' ...
        '<a:ManualPosition xmlns:c="d"><c:x>0</c:x><c:y>0</c:y></a:ManualPosition>' ...
        '<a:PositioningMethod>Calculated</a:PositioningMethod>' ...
        '<a:UnalignedPosition xmlns:c="d"><c:x>%d</c:x><c:y>%d</c:y></a:UnalignedPosition>' ...
        '</a:PositioningDetails></b:Value></b:KeyValue>'], cells(tileIdx, [2 1]) - 1, tileIdx, tileIdx, ...
        origins(tileIdx, [2 1]), unaligned([2 1]))]; %#ok<AGROW>
end
xmlText = ['<StitchingDataStore z:Id="1" xmlns:z="z"><registrations>', seamXml, '</registrations>' ...
    '<tileSet><a:TileImageFolder>C:\ProgramData\FEI\Maps</a:TileImageFolder>', tileXml, ...
    '</tileSet></StitchingDataStore>'];
end

% =========================================================================
function writeText(filePath, text)
fileId = fopen(filePath, 'w');
fwrite(fileId, text, 'char');
fclose(fileId);
end
