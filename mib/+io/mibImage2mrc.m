function result = mibImage2mrc(O, Options)
% MIBIMAGE2MRC - Export volume data in MRC format.
%
% Syntax:
%
%   .. code-block:: matlab
%
%      result = io.mibImage2mrc(O, Options)
%
% Exports a grayscale volume to an MRC file for IMOD with the native
% :meth:`io.MrcFile.write` (MatTomo was used until MIB 2026.12). The MRC
% mode follows the class of ``O``: uint8 - mode 0, int16 - 1, uint16 - 6,
% single/double - 2; larger integer classes (e.g. uint32 models) get the
% narrowest mode that holds their values. The voxel size goes into the
% header cell and the bounding-box minimum into the header origin, both in
% Angstrom, so the bounding box is restored when the file is opened in MIB.
%
% Input Arguments:
%   - **O** - [H, W, D] or [H, W, 1, D] numeric array, volumetric dataset.
%     Grayscale format required (MRC does not support multichannel images).
%   - **Options** - struct with configuration:
%
%     - ``.volumeFilename`` - [char] output filename; use ``'.mrc'`` extension
%     - ``.pixSize`` - struct with voxel size information:
%
%       - ``.x`` - [numeric] physical width of voxels
%       - ``.y`` - [numeric] physical height of voxels
%       - ``.z`` - [numeric] physical thickness of voxels
%       - ``.units`` - [char] physical units (``'m'``, ``'cm'``, ``'mm'``, ``'um'``, ``'nm'``);
%         other units, or a non-positive size, write 1 Angstrom per voxel
%
%     - ``.boundingBox`` - *(optional)* [1x6 double] ``[xmin xmax ymin ymax zmin zmax]``
%       in ``pixSize.units``; ``[xmin ymin zmin]`` becomes the header origin
%       (coordinate of the first voxel). Ignored, origin 0, when the voxel size
%       falls back to 1 Angstrom
%
%     - ``.showWaitbar`` - *(optional)* [logical] default: ``true``
%       show a cancelable progress bar during save
%     - ``.ParentFigure`` - *(optional)* [handle] main MIB window for ``uiprogressdlg``
%       attachment (recommended for GUI use). When absent, falls back to a ``waitbar``
%       with a Cancel button.
%
% Output Arguments:
%   - **result** - [logical] ``1`` on success, ``0`` on failure or when the
%     user cancelled (no file is left behind)
%
% **Example 1** - standalone scripted use (no GUI parent):
%
%   .. code-block:: matlab
%
%      mrcOpts.volumeFilename = '/output/volume.mrc';
%      mrcOpts.pixSize = struct('x',0.065,'y',0.065,'z',0.2,'units','um');
%      mrcOpts.showWaitbar = false;
%      io.mibImage2mrc(imageData_hwd, mrcOpts);
%
% **Example 2** - GUI use with progress dialog attached to MIB window:
%
%   .. code-block:: matlab
%
%      mrcOpts.volumeFilename = '/output/volume.mrc';
%      mrcOpts.pixSize = struct('x',0.065,'y',0.065,'z',0.2,'units','um');
%      mrcOpts.showWaitbar = true;
%      mrcOpts.ParentFigure = obj.mibModel.mibGUI;
%      io.mibImage2mrc(imageData_hwd, mrcOpts);
%

result = 0;
if ~isfield(Options, 'showWaitbar'); Options.showWaitbar = 1; end

if ndims(O) > 3
    if size(O, 3) > 1
        errordlg(sprintf('MRC format requires grayscale images!\nPlease convert dataset to the grayscale mode: Menu->Image->Mode->Grayscale'),'Wrong input data');
        return;
    end
    O = reshape(O, size(O, 1), size(O, 2), []);   % [H W 1 D] -> [H W D]
end

% voxel size and bounding-box minimum in Angstrom
angstromPerUnit = dictionary(["m" "cm" "mm" "um" "nm"], [1e10 1e8 1e7 1e4 10]);
pixelSizeA = [1 1 1];
originA = [0 0 0];
if isfield(Options, 'pixSize') && isKey(angstromPerUnit, string(Options.pixSize.units))
    unitFactor = angstromPerUnit(string(Options.pixSize.units));
    voxelSize = [Options.pixSize.x Options.pixSize.y Options.pixSize.z] * unitFactor;
    if all(isfinite(voxelSize)) && all(voxelSize > 0)
        pixelSizeA = voxelSize;
        if isfield(Options, 'boundingBox') && numel(Options.boundingBox) == 6 && ...
                all(isfinite(Options.boundingBox))
            originA = Options.boundingBox([1 3 5]) * unitFactor;
        end
    end
end

wb = [];
cancelFcn = [];
progressFcn = [];
if Options.showWaitbar
    message = sprintf('Saving:\n%s\nPlease wait...', Options.volumeFilename);
    if isfield(Options, 'ParentFigure') && ~isempty(Options.ParentFigure)
        wb = uiprogressdlg(Options.ParentFigure, 'Title', 'Saving to MRC', ...
            'Message', message, 'Cancelable', 'on', 'Interpreter', 'none');
        cancelFcn = @() wb.CancelRequested;
        progressFcn = @(done, total) set(wb, 'Value', done / total);
    else
        wb = waitbar(0, message, 'Name', 'Saving to MRC', ...
            'CreateCancelBtn', @(src, ~) setappdata(ancestor(src, 'figure'), 'canceling', true));
        set(findall(wb, 'type', 'text'), 'Interpreter', 'none');
        setappdata(wb, 'canceling', false);
        cancelFcn = @() getappdata(wb, 'canceling');
        progressFcn = @(done, total) waitbar(done / total, wb);
    end
end
cleanup = onCleanup(@() delete(wb));

completed = io.MrcFile.write(Options.volumeFilename, O, PixelSizeA=pixelSizeA, OriginA=originA, ...
    CancelFcn=cancelFcn, ProgressFcn=progressFcn);
result = double(completed);
end
