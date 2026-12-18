function data = readSection(filename, datasetName, axisPosition, section)
% READSECTION - Read a Y/X/Z section of an HDF5 dataset without reading the rest.
%
% Syntax:
%   .. code-block:: matlab
%
%      data = io.HDF5.readSection(filename, datasetName, axisPosition, section)
%
% Reads the requested hyperslab with ``h5read``; only the HDF5 chunks that
% hold it are read and decompressed. The dimensions that are neither Y, X nor Z
% (colors, time) are read whole, and the order of the dimensions is that of the
% dataset, so the result can be reordered exactly as a whole read.
%
% Input Arguments:
%   - **filename** - [char] path of the HDF5 file
%   - **datasetName** - [char] path of the dataset inside the file
%   - **axisPosition** - [1x3 numeric] dimension of the dataset that holds the
%     rows, the columns and the slices; a position beyond the number of
%     dimensions means an axis of size one
%   - **section** - [struct] ``zMin``, ``zMax`` and, optionally, ``yMin``,
%     ``yMax``, ``xMin``, ``xMax``, ``xyStep`` as set by
%     :meth:`io.loaders.BaseImageLoader.handleCustomSections`
%
% Output Arguments:
%   - **data** - the section, in the class and dimension order of the dataset
%
% **Example** - slices 10-20 of a ``[height width depth]`` dataset:
%
%   .. code-block:: matlab
%
%      data = io.HDF5.readSection('stack.h5', '/data', [1 2 3], struct('zMin', 10, 'zMax', 20));

info = h5info(filename, datasetName);
count = info.Dataspace.Size;
start = ones(size(count));
stride = ones(size(count));

ranges = [NaN NaN 1; NaN NaN 1; section.zMin section.zMax 1];
if isfield(section, 'yMin')
    ranges(1:2, :) = [section.yMin section.yMax section.xyStep; section.xMin section.xMax section.xyStep];
end
for axisIndex = 1:3
    dimension = axisPosition(axisIndex);
    if dimension > numel(count) || isnan(ranges(axisIndex, 1)); continue; end
    start(dimension) = ranges(axisIndex, 1);
    stride(dimension) = ranges(axisIndex, 3);
    count(dimension) = floor((ranges(axisIndex, 2) - ranges(axisIndex, 1)) / ranges(axisIndex, 3)) + 1;
end
data = h5read(filename, datasetName, start, count, stride);
end
