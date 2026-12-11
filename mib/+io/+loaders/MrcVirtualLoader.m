classdef MrcVirtualLoader < handle
% MRCVIRTUALLOADER - On-demand region reader for MRC files opened in Virtual mode.
%
% Keeps one :class:`io.MrcFile` open for the session and serves
% ``readRegion`` requests from :meth:`core.MibVirtualImage.getDataVirt`, reading
% only the requested sections and, within them, only the requested rows. A
% zoomed-in view of a large stack therefore reads a small part of each section.
%
% The intensity conversion is fixed when the dataset is opened
% (:meth:`io.loaders.ImodLoader.loadImages` stores it in
% ``Virtual.seriesName{fileIdx}``, a field that MRC files do not otherwise need)
% so every slice, and every region of it, is mapped with the same offset and
% scale.
%
% **Relationship to ImodLoader**
%
% ImodLoader (Virtual mode) - runs ONCE when the file is opened: parses the
% header, fixes the conversion, builds the Virtual struct; reads no pixels
% (except a 16-section sample when a float file has no usable header range).
%
% MrcVirtualLoader - runs on EVERY slice request; cached in
% ``MibVirtualImage.loaders{}`` and created lazily by
% :meth:`core.MibVirtualImage.getOrCreateLoader`.
%
% Usage example:
%
%   .. code-block:: matlab
%
%      mrc = io.MrcFile('stack.mrc');
%      loader = io.loaders.MrcVirtualLoader('stack.mrc', mrc.defaultConversion());
%      block = loader.readRegion([1 512], [1 512], 10, 2, 1, [1 1], 'uint16');
%      % block is [512 512 2] in [y x z c] order
%      loader.close();

properties (SetAccess = private)
    filename
    % [char] full path to the MRC file
    conversion
    % [struct] intensity conversion, see io.MrcFile
    mrcFile = []
    % [io.MrcFile] open reader; [] until the first readRegion call
end

methods
    function obj = MrcVirtualLoader(filename, conversion)
        % MRCVIRTUALLOADER - Create an on-demand MRC region reader.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj = io.loaders.MrcVirtualLoader(filename, conversion)
        %
        % Input Arguments:
        %   - **filename** - [char] full path to the MRC file
        %   - **conversion** - [struct] intensity conversion from
        %     :meth:`io.MrcFile.defaultConversion` (resolved, i.e. with
        %     ``needsScan = false``); empty uses the file's default
        %
        % Output Arguments:
        %   - **obj** - [MrcVirtualLoader] new loader instance
        %

        obj.filename = filename;
        if nargin < 2; conversion = []; end
        obj.conversion = conversion;
    end

    function block = readRegion(obj, Ylim, Xlim, z1In, zCount, nColors, Tlim, dataClass) %#ok<INUSD>
        % READREGION - Read a contiguous block of sections in MIB order.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      block = obj.readRegion(Ylim, Xlim, z1In, zCount, nColors, Tlim, dataClass)
        %
        % Same signature as :meth:`io.loaders.HDF5VirtualLoader.readRegion`, so
        % ``getDataVirt`` serves both through one code path.
        %
        % Input Arguments:
        %   - **Ylim** - [1x2 numeric] row range ``[ymin ymax]`` (1-based, MIB rows from the top)
        %   - **Xlim** - [1x2 numeric] column range ``[xmin xmax]``
        %   - **z1In** - [numeric] first section within this file (1-based)
        %   - **zCount** - [numeric] number of sections
        %   - **nColors** - [numeric] unused, all channels of the file are returned (1, or 3 for RGB)
        %   - **Tlim** - [1x2 numeric] unused, MRC files have one time point
        %   - **dataClass** - [char] class of the dataset; the block is cast to it
        %     when the file's conversion gives a narrower class
        %
        % Output Arguments:
        %   - **block** - ``[nY nX zCount nC]`` array of ``dataClass``
        %

        if isempty(obj.mrcFile) || ~isvalid(obj.mrcFile)
            obj.mrcFile = io.MrcFile(obj.filename);
            if isempty(obj.conversion)
                obj.conversion = obj.mrcFile.defaultConversion();
            end
        end
        block = obj.mrcFile.read(ZRange=[z1In, z1In + zCount - 1], YRange=Ylim, XRange=Xlim, ...
            Conversion=obj.conversion);
        if ~isa(block, dataClass)
            block = cast(block, dataClass);
        end
    end

    function close(obj)
        % CLOSE - Release the file handle; a later readRegion reopens it.
        %
        % Syntax:
        %   .. code-block:: matlab
        %
        %      obj.close()
        %
        if ~isempty(obj.mrcFile) && isvalid(obj.mrcFile)
            obj.mrcFile.close();
        end
    end

    function delete(obj)
        % DELETE - Destructor, closes the file.
        obj.close();
    end
end
end
