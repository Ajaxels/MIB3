% This program is free software: you can redistribute it and/or modify
% it under the terms of the GNU General Public License as published by
% the Free Software Foundation, either version 3 of the License, or
% (at your option) any later version.
%
% This program is distributed in the hope that it will be useful,
% but WITHOUT ANY WARRANTY; without even the implied warranty of
% MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
% GNU General Public License for more details.
% You should have received a copy of the GNU General Public License
% along with this program.  If not, see <https://www.gnu.org/licenses/>

% Author: Ilya Belevich, University of Helsinki (ilya.belevich @ helsinki.fi)
% part of Microscopy Image Browser, http:\\mib.helsinki.fi
% Date: 25.04.2023
% Ported from MIB2 to MIB3 package structure (io.IMOD.mibExportModelToImodModel)
% Source: MIB2_RENAMED_FOR_MIB3/ImportExportTools/IMOD/mibExportModelToImodModel.m

function Model = mibExportModelToImodModel(O, Options)
% MIBEXPORTMODELTOIMODMODEL - Export a model as closed contours to an IMOD model file (.mod).
%
% Syntax:
%   .. code-block:: matlab
%
%      Model = io.IMOD.mibExportModelToImodModel(O, Options)
%
% Every material becomes one IMOD object. Each 3D connected component
% (6-connectivity) of a material is traced on every ``zScaleFactor``-th
% section: the perimeter of each 8-connected region is followed with
% ``bwtraceboundary`` and every ``xyScaleFactor``-th point (plus the last
% one) becomes a closed contour, tagged with the component number as its
% IMOD surface index. Contours shorter than ``xyScaleFactor`` points are
% skipped. Points are ``[x y z]`` in IMOD coordinates: ``x`` from 0 at the left
% edge and ``y`` from 0 at the *bottom* edge of the image, so the centre of the
% pixel in column ``c`` and row ``r`` is ``[c - 0.5, height - r + 0.5]``; ``z`` is
% 0-based with integers at the section centres. Until MIB 2026.12 ``x`` and ``y``
% were the 1-based column and row, as in MIB 2, which turned the model upside
% down over the image in 3dmod; files written then still load that way.
%
% The file is written natively (MatTomo was used until MIB 2026.12), in the
% IMOD binary model format V1.2, big endian: the ``IMOD`` header, one
% ``OBJT`` chunk per object followed by its ``CONT`` chunks and an ``IMAT``
% chunk, then ``IEOF``. The header and material values are those MatTomo
% wrote. Each
% component is traced inside its bounding box (plus one pixel), not in a
% full-volume copy, which gives the same contours.
%
% Colour and name of an object come from its material number: row
% ``materialId`` of ``colorList`` (a random colour when the list is
% shorter; black is replaced by IMOD's default colour for that object
% index, as MatTomo did) and ``ModelMaterialNames{materialId}``; models
% with more than 255 materials are named by the material number.
%
% The progress bar is cancelable; on cancel no file is written and
% ``Model`` is empty. (Until MIB 2026.12 the contour points could also be
% returned as a selection layer, ``generateSelectionSw``; MIB3 never showed
% it, so the option was removed.)
%
% Input Arguments:
%   - **O** - model array [height, width, depth]
%   - **Options** - struct with fields:
%
%     - ``.modelFilename`` - filename to save the model (use ``'mod'`` extension);
%       an existing file is replaced
%     - ``.pixSize`` - struct with voxel size fields ``.x``, ``.y``, ``.z``;
%       ``.x`` becomes the model pixel size, ``.y/.x`` and ``.z/.x`` its scales
%     - ``.xyScaleFactor`` - XY step when sampling contour points; e.g. ``5`` = every 5th point
%     - ``.zScaleFactor`` - Z step when sampling contour points; ``1`` = every section
%     - ``.colorList`` - [M×3] material RGB colours (0-1)
%     - ``.ModelMaterialNames`` - cell array with material name strings
%     - ``.showWaitbar`` - ``1`` = show the wait bar, ``0`` = hide it
%     - ``.ParentFigure`` - *(optional)* handle to the main MIB UIFigure; when provided,
%       the progress bar is shown as a ``uiprogressdlg`` attached to that window;
%       when absent or empty, a ``waitbar`` with a Cancel button is used
%
% Output Arguments:
%   - **Model** - [struct] what was written, ``[]`` when cancelled:
%
%     - ``.name`` - [char] model name
%     - ``.max`` - [1x3] ``[width height depth]``
%     - ``.pixelSize``, ``.scale`` - pixel size and ``[1 y/x z/x]`` scales
%     - ``.objects`` - struct array with ``.materialId``, ``.name``,
%       ``.color`` [1x3], ``.contours`` (cell of [3xN] point arrays) and
%       ``.surfaces`` (surface index of each contour)
%
% **Example 1** - standalone use (no GUI parent):
%
%   .. code-block:: matlab
%
%      savingOptions.modelFilename       = '/output/Labels.mod';
%      savingOptions.pixSize             = dataset.pixSize;
%      savingOptions.xyScaleFactor       = 5;
%      savingOptions.zScaleFactor        = 1;
%      savingOptions.colorList           = labels.materialColors;
%      savingOptions.ModelMaterialNames  = labels.materialNames;
%      savingOptions.showWaitbar         = false;
%      io.IMOD.mibExportModelToImodModel(modelData_hwd, savingOptions);
%
% **Example 2** - GUI use (attach progress dialog to MIB window):
%
%   .. code-block:: matlab
%
%      savingOptions.modelFilename       = '/output/Labels.mod';
%      savingOptions.pixSize             = dataset.pixSize;
%      savingOptions.xyScaleFactor       = 5;
%      savingOptions.zScaleFactor        = 1;
%      savingOptions.colorList           = labels.materialColors;
%      savingOptions.ModelMaterialNames  = labels.materialNames;
%      savingOptions.showWaitbar         = true;
%      savingOptions.ParentFigure        = obj.mibModel.mibGUI;
%      io.IMOD.mibExportModelToImodModel(modelData_hwd, savingOptions);
%

% Updates
% 11.04.2016, IB, added showWaitbar option
% 10.12.2026, native writer instead of MatTomo; colour/name by material id;
%             tracing in the component bounding box; cancelable; the
%             selection-layer output (generateSelectionSw) removed
% 17.12.2026, y counted from the bottom edge, as IMOD does

if ~isfield(Options, 'showWaitbar'); Options.showWaitbar = 1; end
modelFilename = Options.modelFilename;

O = permute(O, [2 1 3]);    % [x y z]: bwtraceboundary rows are x
volumeSize = [size(O, 1), size(O, 2), size(O, 3)];

Model.name = 'ImodModel';
Model.max = volumeSize;
Model.pixelSize = Options.pixSize.x;
Model.scale = [1, Options.pixSize.y / Options.pixSize.x, Options.pixSize.z / Options.pixSize.x];

materialIds = unique(O);
materialIds(materialIds == 0) = [];
numObjects = numel(materialIds);
Model.objects = repmat(struct('materialId', 0, 'name', '', 'color', [0 0 0], ...
    'contours', {{}}, 'surfaces', []), [numObjects 1]);

[wb, isCancelled, setProgress] = createProgress(Options, modelFilename);
cleanup = onCleanup(@() delete(wb));

numColors = size(Options.colorList, 1);
manyMaterials = double(intmax(class(materialIds))) > 255;
sectionsToTrace = 1:Options.zScaleFactor:volumeSize(3);
for objectIndex = 1:numObjects
    if isCancelled(); Model = []; return; end
    materialId = double(materialIds(objectIndex));

    if materialId > numColors
        color = rand([1 3]);
    else
        color = Options.colorList(materialId, :);
    end
    if all(color == 0); color = defaultImodColor(objectIndex); end
    if manyMaterials || materialId > numel(Options.ModelMaterialNames)
        name = num2str(materialId);
    else
        name = Options.ModelMaterialNames{materialId};
    end

    contours = {};
    surfaces = [];
    components = bwconncomp(O == materialIds(objectIndex), 6);
    for componentIndex = 1:components.NumObjects
        if isCancelled(); Model = []; return; end
        % the component inside its bounding box plus one pixel: bwperim and
        % bwtraceboundary give the same result as in the full volume
        [xIndex, yIndex, zIndex] = ind2sub(volumeSize, components.PixelIdxList{componentIndex});
        boxStart = max([min(xIndex) min(yIndex) min(zIndex)] - 1, 1);
        boxEnd = min([max(xIndex) max(yIndex) max(zIndex)] + 1, volumeSize);
        boxSize = boxEnd - boxStart + 1;
        componentMask = false(boxSize);
        componentMask(sub2ind(boxSize, xIndex - boxStart(1) + 1, yIndex - boxStart(2) + 1, ...
            zIndex - boxStart(3) + 1)) = true;

        for z = sectionsToTrace(sectionsToTrace >= boxStart(3) & sectionsToTrace <= boxEnd(3))
            sectionMask = componentMask(:, :, z - boxStart(3) + 1);
            if ~any(sectionMask, 'all'); continue; end
            perimeter = bwperim(sectionMask);
            regions = bwconncomp(perimeter, 8);
            for regionIndex = 1:regions.NumObjects
                [startX, startY] = ind2sub(boxSize(1:2), regions.PixelIdxList{regionIndex}(1));
                contour = bwtraceboundary(perimeter, [startX startY], 'NE');
                if size(contour, 1) < Options.xyScaleFactor; continue; end
                contour = contour([1:Options.xyScaleFactor:end end], :);
                contour = contour + boxStart(1:2) - 1;      % [column row]
                contour = [contour(:, 1) - 0.5, volumeSize(2) - contour(:, 2) + 0.5];
                contours{end + 1} = [contour, repmat(z - 1, [size(contour, 1) 1])]'; %#ok<AGROW>
                surfaces(end + 1) = componentIndex; %#ok<AGROW>
            end
        end
    end
    Model.objects(objectIndex) = struct('materialId', materialId, 'name', name(1:min(end, 127)), ...
        'color', color, 'contours', {contours}, 'surfaces', surfaces);
    setProgress(objectIndex / numObjects);
end
if isCancelled(); Model = []; return; end

writeImodModel(modelFilename, Model);
end

function [wb, isCancelled, setProgress] = createProgress(Options, modelFilename)
% CREATEPROGRESS - Cancelable progress bar: uiprogressdlg with a parent, waitbar without.
wb = [];
isCancelled = @() false;
setProgress = @(~) [];
if ~Options.showWaitbar; return; end
message = sprintf('%s\nPlease wait...', modelFilename);
if isfield(Options, 'ParentFigure') && ~isempty(Options.ParentFigure)
    wb = uiprogressdlg(Options.ParentFigure, 'Title', 'Saving contours to IMOD model...', ...
        'Message', message, 'Cancelable', 'on', 'Interpreter', 'none');
    isCancelled = @() wb.CancelRequested;
    setProgress = @(value) set(wb, 'Value', value);
else
    wb = waitbar(0, message, 'Name', 'Saving contours to IMOD model...', ...
        'CreateCancelBtn', @(src, ~) setappdata(ancestor(src, 'figure'), 'canceling', true));
    set(findall(wb, 'type', 'text'), 'Interpreter', 'none');
    setappdata(wb, 'canceling', false);
    isCancelled = @() getappdata(wb, 'canceling');
    setProgress = @(value) waitbar(value, wb);
end
end

function writeImodModel(filename, Model)
% WRITEIMODMODEL - Write the Model struct as an IMOD binary model (V1.2, big endian).
%
% Chunk layout and the fixed header / object / material values follow
% MatTomo's ImodModel, ImodObject and ImodContour writers (PEET):
% model header 232 bytes; per object OBJT (176 bytes), its CONT chunks
% (20 bytes + 12 per point) and an all-zero IMAT chunk; IEOF last.
fileId = fopen(filename, 'w', 'ieee-be');
if fileId < 0
    error('io:IMOD:openFailed', 'Cannot open %s for writing.', filename);
end
try
    writeValues(fileId, 'IMODV1.2', 'uchar');
    writeValues(fileId, paddedName(Model.name), 'uchar');
    writeValues(fileId, [Model.max numel(Model.objects)], 'int32');
    writeValues(fileId, 0, 'uint32');                       % flags
    writeValues(fileId, [1 0 0 255], 'int32');              % drawMode mouseMode blackLevel whiteLevel
    writeValues(fileId, [0 0 0 Model.scale], 'float32');    % offsets, scales
    writeValues(fileId, [0 0 0 3 0], 'int32');              % object contour point res thresh
    writeValues(fileId, Model.pixelSize, 'float32');
    writeValues(fileId, [0 0 0 0 0], 'int32');              % units csum alpha beta gamma

    for objectIndex = 1:numel(Model.objects)
        object = Model.objects(objectIndex);
        writeValues(fileId, 'OBJT', 'uchar');
        writeValues(fileId, paddedName(object.name), 'uchar');
        writeValues(fileId, [numel(object.contours) 0 0 1], 'int32');   % nContours flags(closed) axis drawMode
        writeValues(fileId, object.color, 'float32');
        writeValues(fileId, 0, 'int32');                                % pdrawsize
        writeValues(fileId, [1 3 1 1 0 0 0 0], 'uchar');                % symbol ... transparency
        writeValues(fileId, [0 0], 'int32');                            % nMeshes nSurfaces
        for contourIndex = 1:numel(object.contours)
            points = object.contours{contourIndex};
            writeValues(fileId, 'CONT', 'uchar');
            writeValues(fileId, [size(points, 2) 0 0 object.surfaces(contourIndex)], 'int32');
            writeValues(fileId, points, 'float32');
        end
        writeValues(fileId, 'IMAT', 'uchar');
        writeValues(fileId, 16, 'int32');
        writeValues(fileId, zeros(1, 8), 'uchar');
        writeValues(fileId, 0, 'int32');
        writeValues(fileId, zeros(1, 4), 'uchar');
    end
    writeValues(fileId, 'IEOF', 'uchar');
catch err
    fclose(fileId);
    delete(filename);
    rethrow(err);
end
fclose(fileId);
end

function name = paddedName(name)
% PADDEDNAME - Name as the 128-character field of the model and object headers.
name = [name zeros(1, 128 - numel(name))];
end

function writeValues(fileId, values, precision)
% WRITEVALUES - fwrite that errors when not every value was written (disk full).
count = fwrite(fileId, values, precision);
if count ~= numel(values)
    error('io:IMOD:writeFailed', 'Only %d of %d values were written; is the disk full?', count, numel(values));
end
end

function color = defaultImodColor(objectIndex)
% DEFAULTIMODCOLOR - Colour MatTomo gave a black object: IMOD's default object colour list.
colors = [0 1 0; 0 1 1; 1 0 1; 1 1 0; 0 0 1; 1 0 0; 0 1 0.5; 0.2 0.2 0.8; 0.8 0.2 0.2; ...
    0.9 0.6 0.4; 0.6 0.4 0.9; 0.1 0.6 0.4; 0.6 0.1 0.4; 0.2 0.6 0.8; 1 0.5 0; 0.4 0.6 0.1; ...
    0.1 0.1 0.6; 0.9 0.9 0.4; 0.9 0.4 0.6; 0.4 0.9 0.9; 0.6 0.2 0.2; 0.2 0.8 0.6; 0.4 0.6 0.9; ...
    0.1 0.6 0.1; 0.8 0.5 0.2; 1 0 0.5; 0 0.5 1; 0.6 0.2 0.8; 0.5 1 0; 0.1 0.4 0.6; 0.6 0.4 0.1; ...
    0.8 0.2 0.6; 0.4 0.1 0.6; 0.2 0.8 0.2; 0.9 0.4 0.9];
color = colors(rem(objectIndex - 1, size(colors, 1)) + 1, :);
end
