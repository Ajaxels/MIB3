classdef MrcFile < handle
    % MRCFILE - Native reader and writer for MRC2014 / IMOD image files (.mrc, .rec, .st, .ali, .preali).
    %
    % Writing is the static :meth:`write`; everything else on this page is reading.
    %
    % Parses the 1024-byte MRC header and reads any sub-volume of the data
    % straight from the file with ``fread``, slab by slab, converting each slab
    % to the output class and turning it into MIB orientation before the next
    % one is read. Only the requested sections and rows are read, so a single
    % slice of a 200 GB stack costs one slice of disk traffic, and the peak
    % memory is the output array plus one slab.
    %
    % **Orientation.** MRC stores ``x`` fastest and its rows run BOTTOM-UP; MIB
    % wants ``[row col]`` with row 1 at the top. A MIB row ``r`` is MRC row
    % ``j = nY - r + 1``, so a MIB row range maps to the mirrored MRC range,
    % which is read as one contiguous block and flipped in memory. Sections are
    % not reordered: MIB slice ``z`` is MRC section ``z``.
    %
    % **Supported modes**
    %
    % ======  =========================  ==========================================
    % MODE    stored as                  returned (before conversion)
    % ======  =========================  ==========================================
    % 0       int8 (MRC2014) or uint8    ``uint8``; signed bytes are shifted by 128
    %         (IMOD before 4.2)          (``bitxor 128``), which keeps their order
    % 1       int16                      ``int16``
    % 2       float32                    ``single``
    % 6       uint16                     ``uint16``
    % 12      float16 (IEEE 754 half)    ``single``, decoded in MATLAB
    % 16      RGB, 3 x uint8 (IMOD)      ``uint8``, 3 colour channels
    % 101     4-bit, 2 per byte          ``uint8`` 0-15; low nibble = first pixel,
    %                                    each row padded to a whole byte
    % 3, 4    complex (FFT)              refused
    % ======  =========================  ==========================================
    %
    % Signedness of mode 0 follows MatTomo/IMOD: an IMOD-stamped header decides
    % by ``imodFlags`` bit 0, otherwise the header density range is used, and
    % the ``READ_MODE0_SIGNED`` environment variable overrides both.
    %
    % **Byte order** comes from the machine stamp (``0x44 0x41`` / ``0x44 0x44``
    % little endian, ``0x11 0x11`` big endian). Files without a valid stamp are
    % checked the MatTomo way: the dimensions are read as little endian and, if
    % they are not plausible, as big endian.
    %
    % **Intensity conversion.** MIB works with unsigned integers only, so every
    % read goes through a conversion struct (see :meth:`defaultConversion`):
    %
    %   - ``.outputClass`` - [char] class of the returned array
    %   - ``.method`` - [char] ``'none'`` (cast), ``'offset'`` (integer shift
    %     ``value - offset``, lossless), ``'drop'`` (float, fractional part
    %     dropped), ``'stretch'`` (``(value - offset) * scale``) or ``'raw'``
    %     (no conversion at all, the decoded class is returned)
    %   - ``.offset``, ``.scale`` - [double] parameters of the mapping
    %   - ``.needsScan`` - [logical] the header carries no usable density range
    %     and the float mapping must be measured from the data first, see
    %     :meth:`resolveConversion`
    %
    % Values outside the target range saturate (clip) in the final cast. The
    % mapping is fixed per file and never derived from a single slab, so all
    % slices share one intensity scale.
    %
    % Header field names follow MatTomo's ``getHeader`` so that the metadata MIB
    % stores for a dataset keeps its keys; MRC2014 additions are ``extType`` and
    % ``nVersion``.
    %
    % Usage example:
    %
    %   .. code-block:: matlab
    %
    %      mrc = io.MrcFile('tomogram.rec');
    %      header = mrc.Header;                      % nX, nY, nZ, mode, ...
    %      slices = mrc.read(ZRange=[100 110]);      % [nY nX 11] in MIB orientation
    %      tile = mrc.read(ZRange=[5 5], YRange=[1 512], XRange=[1 512]);
    %      clear mrc                                  % closes the file

    properties (Constant)
        IMOD_STAMP = 1146047817
        % [double] value of ``imodStamp`` in headers written by IMOD (``'IMOD'``)
    end

    properties (SetAccess = private)
        Filename
        % [char] full path to the MRC file
        Header
        % [struct] parsed header, MatTomo-compatible field names
        DataOffset
        % [double] byte offset of the first voxel: 1024 + NSYMBT
        Endianness
        % [char] ``'ieee-le'`` or ``'ieee-be'``
        IsSignedByte
        % [logical] mode-0 data stored as signed bytes
        Colors
        % [double] number of colour channels: 3 for mode 16, 1 otherwise
    end

    properties (Access = private)
        FileId = -1
        % [double] MATLAB file identifier; -1 while closed
        RawPrecision
        % [char] fread precision of one stored sample, e.g. ``'int16=>int16'``
        RowBytes
        % [double] bytes in one stored image row
        SliceBytes
        % [double] bytes in one stored section
        SamplesPerRow
        % [double] fread samples in one stored row
    end

    methods
        function obj = MrcFile(filename)
            % MRCFILE - Open an MRC file and parse its header.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      mrc = io.MrcFile(filename)
            %
            % The file stays open until :meth:`close` is called or the object is
            % deleted; :meth:`read` reopens it when it was closed.
            %
            % Input Arguments:
            %   - **filename** - [char | string] path to the MRC file
            %
            % Output Arguments:
            %   - **obj** - [io.MrcFile] reader with a parsed ``Header``
            %
            % Errors (identifiers):
            %   - ``io:MrcFile:openFailed`` - the file cannot be opened
            %   - ``io:MrcFile:unsupportedMode`` - complex or unknown MODE
            %   - ``io:MrcFile:axisOrder`` - MAPC/MAPR/MAPS other than 1 2 3
            %   - ``io:MrcFile:truncated`` - the file is shorter than its header says
            %

            obj.Filename = char(filename);
            [fileId, message] = fopen(obj.Filename, 'r', 'ieee-le');
            if fileId < 0
                error('io:MrcFile:openFailed', 'Cannot open %s\n%s', obj.Filename, message);
            end
            headerBytes = fread(fileId, 1024, 'uint8=>uint8');
            fclose(fileId);
            if numel(headerBytes) < 1024
                error('io:MrcFile:truncated', '%s is shorter than an MRC header (1024 bytes).', obj.Filename);
            end

            obj.Endianness = io.MrcFile.detectEndianness(headerBytes);
            obj.Header = io.MrcFile.parseHeader(headerBytes, obj.Endianness);
            obj.DataOffset = 1024 + max(0, obj.Header.nBytesExtended);
            obj.IsSignedByte = obj.Header.mode == 0 && io.MrcFile.isMode0Signed(obj.Header);

            header = obj.Header;
            if ~isequal([header.mapColumns header.mapRows header.mapSections], [1 2 3]) && ...
                    ~isequal([header.mapColumns header.mapRows header.mapSections], [0 0 0])
                error('io:MrcFile:axisOrder', ...
                    ['%s stores its axes in the order MAPC/MAPR/MAPS = %d %d %d.\n' ...
                     'Only the electron microscopy order 1 2 3 is supported.'], ...
                    obj.Filename, header.mapColumns, header.mapRows, header.mapSections);
            end

            obj.Colors = 1;
            switch header.mode
                case 0;   obj.RawPrecision = 'uint8=>uint8';   obj.SamplesPerRow = header.nX;     obj.RowBytes = header.nX;
                case 1;   obj.RawPrecision = 'int16=>int16';   obj.SamplesPerRow = header.nX;     obj.RowBytes = 2 * header.nX;
                case 2;   obj.RawPrecision = 'single=>single'; obj.SamplesPerRow = header.nX;     obj.RowBytes = 4 * header.nX;
                case 6;   obj.RawPrecision = 'uint16=>uint16'; obj.SamplesPerRow = header.nX;     obj.RowBytes = 2 * header.nX;
                case 12;  obj.RawPrecision = 'uint16=>uint16'; obj.SamplesPerRow = header.nX;     obj.RowBytes = 2 * header.nX;
                case 16;  obj.RawPrecision = 'uint8=>uint8';   obj.SamplesPerRow = 3 * header.nX; obj.RowBytes = 3 * header.nX;
                    obj.Colors = 3;
                case 101; obj.RawPrecision = 'uint8=>uint8';   obj.SamplesPerRow = ceil(header.nX / 2); obj.RowBytes = ceil(header.nX / 2);
                case {3, 4}
                    error('io:MrcFile:unsupportedMode', ...
                        '%s holds complex (Fourier transform) data, MRC mode %d, which MIB cannot display.', ...
                        obj.Filename, header.mode);
                otherwise
                    error('io:MrcFile:unsupportedMode', '%s uses an unknown MRC mode %d.', obj.Filename, header.mode);
            end
            obj.SliceBytes = obj.RowBytes * header.nY;

            fileInfo = dir(obj.Filename);
            requiredBytes = obj.DataOffset + obj.SliceBytes * header.nZ;
            if fileInfo.bytes < requiredBytes
                error('io:MrcFile:truncated', ...
                    '%s is truncated: the header describes %d bytes of data, the file has %d.', ...
                    obj.Filename, requiredBytes, fileInfo.bytes);
            end
        end

        function delete(obj)
            % DELETE - Destructor, closes the file.
            obj.close();
        end

        function close(obj)
            % CLOSE - Close the file handle; safe to call repeatedly.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      mrc.close()
            %
            % A later :meth:`read` reopens the file, so a reader shared between
            % two owners keeps working after one of them closes it.
            if obj.FileId >= 0
                try
                    fclose(obj.FileId);
                catch
                    % already closed outside of this object
                end
                obj.FileId = -1;
            end
        end

        function [minDensity, maxDensity, isValid] = headerRange(obj)
            % HEADERRANGE - Density range stored in the header and whether it can be trusted.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [minDensity, maxDensity, isValid] = mrc.headerRange()
            %
            % MRC2014 marks undetermined statistics with ``DMAX < DMIN``; many
            % writers also leave ``0 0``. Such ranges, and non-finite values,
            % are reported as not valid. The RMS (often ``-1``) is not needed and
            % not checked.
            %
            % Output Arguments:
            %   - **minDensity**, **maxDensity** - [double] DMIN and DMAX
            %   - **isValid** - [logical] ``true`` when ``DMIN < DMAX`` and both are finite
            %
            minDensity = double(obj.Header.minDensity);
            maxDensity = double(obj.Header.maxDensity);
            isValid = isfinite(minDensity) && isfinite(maxDensity) && maxDensity > minDensity;
        end

        function conversion = defaultConversion(obj)
            % DEFAULTCONVERSION - Intensity conversion MIB applies to this file.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      conversion = mrc.defaultConversion()
            %
            % - unsigned modes (0, 6, 16, 101) pass through as ``uint8`` / ``uint16``;
            % - int16 (mode 1) is shifted by the header minimum when it is negative,
            %   into the narrowest class that keeps the header range (``uint8``
            %   when it spans at most 256 values, else ``uint16``) - lossless.
            %   Without usable header statistics the shift is 32768 into
            %   ``uint16``, which is lossless for any int16 value and needs no
            %   pass over the data;
            %   a non-negative range keeps its values (offset 0);
            % - float (modes 2 and 12) follows the default of
            %   :meth:`io.loaders.BaseImageLoader.convertFloatImage`: values that
            %   are already counts (``0 <= DMIN``, ``DMAX <= 65535``, at least 256
            %   levels wide) keep their integer part in ``uint16``; everything
            %   else - normalised data, negative values, ranges above 65535 - is
            %   stretched from ``[DMIN DMAX]`` to 0-65535. Without usable header
            %   statistics ``needsScan`` is set and :meth:`resolveConversion`
            %   must measure the range first.
            %
            % Output Arguments:
            %   - **conversion** - [struct] see the class description
            %
            conversion = io.MrcFile.makeConversion('uint8', 'none', 0, 1);
            [minDensity, maxDensity, isValid] = obj.headerRange();
            switch obj.Header.mode
                case {0, 16, 101}
                    % uint8 pass-through
                case 6
                    conversion.outputClass = 'uint16';
                case 1
                    if isValid
                        offset = min(floor(minDensity), 0);
                        if maxDensity - offset <= 255
                            outputClass = 'uint8';
                        else
                            outputClass = 'uint16';
                        end
                        conversion = io.MrcFile.makeConversion(outputClass, 'offset', offset, 1);
                    else
                        conversion = io.MrcFile.makeConversion('uint16', 'offset', -32768, 1);
                    end
                case {2, 12}
                    if isValid
                        conversion = io.MrcFile.floatConversion(minDensity, maxDensity);
                    else
                        conversion = io.MrcFile.makeConversion('uint16', 'stretch', NaN, NaN);
                        conversion.needsScan = true;
                    end
            end
        end

        function conversion = resolveConversion(obj, conversion, sectionIndices)
            % RESOLVECONVERSION - Measure the density range when the header has none.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      conversion = mrc.resolveConversion(conversion, sectionIndices)
            %
            % Returns ``conversion`` unchanged unless ``needsScan`` is set; then
            % the minimum and maximum of the given sections are measured
            % (:meth:`scanRange`) and the float rule of :meth:`defaultConversion`
            % is applied to them. Passing a sample of sections (Virtual mode)
            % gives an approximate range; values outside it saturate.
            %
            % Input Arguments:
            %   - **conversion** - [struct] from :meth:`defaultConversion`
            %   - **sectionIndices** - [numeric] 1-based sections to scan
            %
            % Output Arguments:
            %   - **conversion** - [struct] with ``needsScan = false``
            %
            if ~conversion.needsScan; return; end
            [minValue, maxValue] = obj.scanRange(sectionIndices);
            if ~isfinite(minValue) || ~isfinite(maxValue)
                minValue = 0;
                maxValue = 1;
            end
            conversion = io.MrcFile.floatConversion(minValue, maxValue);
        end

        function [minValue, maxValue] = scanRange(obj, sectionIndices)
            % SCANRANGE - Minimum and maximum of the given sections, NaN ignored.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [minValue, maxValue] = mrc.scanRange(sectionIndices)
            %
            % Reads each section whole and decodes it (signed bytes, float16,
            % 4-bit) before taking the range, so the values are the ones a
            % ``'raw'`` read returns.
            %
            % Input Arguments:
            %   - **sectionIndices** - [numeric] 1-based section indices
            %
            % Output Arguments:
            %   - **minValue**, **maxValue** - [double]
            %
            minValue = Inf;
            maxValue = -Inf;
            obj.ensureOpen();
            for sectionIndex = reshape(sectionIndices, 1, [])
                rawSlab = obj.readRawSlab(sectionIndex, 1, 1, obj.Header.nY);
                pixels = obj.decodeSlab(rawSlab, 1:obj.Header.nX);
                minValue = min(minValue, double(min(pixels(:), [], 'omitnan')));
                maxValue = max(maxValue, double(max(pixels(:), [], 'omitnan')));
            end
        end

        function img = read(obj, options)
            % READ - Read a sub-volume in MIB orientation, converted slab by slab.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      img = mrc.read()
            %      img = mrc.read(Name=Value)
            %
            % Input Arguments (name-value):
            %   - **ZRange** - [1x2] first and last section, 1-based; default all
            %   - **YRange** - [1x2] first and last MIB row (row 1 = top of the
            %     image); default all
            %   - **XRange** - [1x2] first and last column; default all
            %   - **XYStep** - [double] take every N-th row and column of the
            %     ranges (binning by decimation); default 1
            %   - **Conversion** - [struct] see the class description; default
            %     :meth:`defaultConversion`. A conversion with ``needsScan`` set is
            %     resolved over ``ZRange`` first (one extra pass)
            %   - **SlabBytes** - [double] approximate bytes read per ``fread``
            %     call; at least one section row block is always read; default 128 MB
            %   - **CancelFcn** - [function_handle] called before every slab, a
            %     ``true`` result stops the read and ``img = []`` is returned
            %   - **ProgressFcn** - [function_handle] ``ProgressFcn(sectionsDone, sectionsTotal)``
            %     called after every slab
            %
            % Output Arguments:
            %   - **img** - ``[rows cols sections colors]`` array of
            %     ``Conversion.outputClass`` (the decoded class for ``'raw'``),
            %     or ``[]`` when cancelled
            %
            % **Example** - the middle slice of a stack, MIB orientation:
            %
            %   .. code-block:: matlab
            %
            %      mrc = io.MrcFile('stack.st');
            %      zMid = round(mrc.Header.nZ / 2);
            %      slice = mrc.read(ZRange=[zMid zMid]);
            %
            arguments
                obj
                options.ZRange (1,2) double = [NaN NaN]
                options.YRange (1,2) double = [NaN NaN]
                options.XRange (1,2) double = [NaN NaN]
                options.XYStep (1,1) double {mustBePositive, mustBeInteger} = 1
                options.Conversion struct = struct([])
                options.SlabBytes (1,1) double {mustBePositive} = 128e6
                options.CancelFcn = []
                options.ProgressFcn = []
            end

            header = obj.Header;
            zRange = io.MrcFile.validRange(options.ZRange, header.nZ, 'ZRange');
            yRange = io.MrcFile.validRange(options.YRange, header.nY, 'YRange');
            xRange = io.MrcFile.validRange(options.XRange, header.nX, 'XRange');
            xyStep = options.XYStep;

            conversion = options.Conversion;
            if isempty(conversion); conversion = obj.defaultConversion(); end
            if conversion.needsScan
                conversion = obj.resolveConversion(conversion, zRange(1):zRange(2));
            end

            columnIndices = xRange(1):xyStep:xRange(2);
            numRowsOut = numel(yRange(1):xyStep:yRange(2));
            numSections = zRange(2) - zRange(1) + 1;
            % MIB rows [r1 r2] are the mirrored MRC rows [nY-r2+1 nY-r1+1]
            firstMrcRow = header.nY - yRange(2) + 1;
            numRowsRead = yRange(2) - yRange(1) + 1;

            if strcmp(conversion.method, 'raw')
                outputClass = obj.decodedClass();
            else
                outputClass = conversion.outputClass;
            end
            sectionsPerSlab = max(1, floor(options.SlabBytes / (numRowsRead * obj.RowBytes)));
            % a request that fits one slab is returned as the slab itself, without
            % a preallocated output and a copy into it
            if sectionsPerSlab >= numSections
                img = [];
            else
                img = zeros(numRowsOut, numel(columnIndices), numSections, obj.Colors, outputClass);
            end
            obj.ensureOpen();
            sectionsDone = 0;
            while sectionsDone < numSections
                if ~isempty(options.CancelFcn) && options.CancelFcn()
                    img = [];
                    return;
                end
                numInSlab = min(sectionsPerSlab, numSections - sectionsDone);
                firstSection = zRange(1) + sectionsDone;

                rawSlab = obj.readRawSlab(firstSection, numInSlab, firstMrcRow, numRowsRead);
                pixels = obj.decodeSlab(rawSlab, columnIndices);         % [cols rows sections colors], MRC orientation
                pixels = io.MrcFile.applyConversion(pixels, conversion);
                pixels = flip(pagetranspose(pixels), 1);                 % -> [rows cols ...], row 1 at the top
                if xyStep > 1
                    pixels = pixels(1:xyStep:end, :, :, :);
                end
                if numInSlab == numSections
                    img = pixels;
                else
                    img(:, :, sectionsDone + 1:sectionsDone + numInSlab, :) = pixels;
                end

                sectionsDone = sectionsDone + numInSlab;
                if ~isempty(options.ProgressFcn)
                    options.ProgressFcn(sectionsDone, numSections);
                end
            end
        end
    end

    methods (Access = private)
        function ensureOpen(obj)
            % ENSUREOPEN - (Re)open the file for reading with the detected byte order.
            if obj.FileId >= 0; return; end
            [fileId, message] = fopen(obj.Filename, 'r', obj.Endianness);
            if fileId < 0
                error('io:MrcFile:openFailed', 'Cannot open %s\n%s', obj.Filename, message);
            end
            obj.FileId = fileId;
        end

        function rawSlab = readRawSlab(obj, firstSection, numSections, firstMrcRow, numRows)
            % READRAWSLAB - Stored samples of a row block of consecutive sections.
            %
            % Returns ``[SamplesPerRow numRows numSections]`` in the stored class.
            % Whole sections are contiguous on disk and come in one ``fread``;
            % a row block is read section by section, one seek each.
            obj.ensureOpen();
            samplesPerSection = obj.SamplesPerRow * numRows;
            if numRows == obj.Header.nY
                obj.seekTo(obj.DataOffset + (firstSection - 1) * obj.SliceBytes);
                rawSlab = fread(obj.FileId, samplesPerSection * numSections, obj.RawPrecision);
                obj.checkCount(numel(rawSlab), samplesPerSection * numSections, firstSection);
                rawSlab = reshape(rawSlab, obj.SamplesPerRow, numRows, numSections);
            else
                rawSlab = [];
                for sectionOffset = 0:numSections - 1
                    sectionIndex = firstSection + sectionOffset;
                    obj.seekTo(obj.DataOffset + (sectionIndex - 1) * obj.SliceBytes + (firstMrcRow - 1) * obj.RowBytes);
                    sectionData = fread(obj.FileId, samplesPerSection, obj.RawPrecision);
                    obj.checkCount(numel(sectionData), samplesPerSection, sectionIndex);
                    if isempty(rawSlab)
                        rawSlab = zeros(obj.SamplesPerRow, numRows, numSections, 'like', sectionData);
                    end
                    rawSlab(:, :, sectionOffset + 1) = reshape(sectionData, obj.SamplesPerRow, numRows);
                end
            end
        end

        function seekTo(obj, byteOffset)
            % SEEKTO - fseek from the beginning of the file, with an error on failure.
            if fseek(obj.FileId, byteOffset, 'bof') ~= 0
                error('io:MrcFile:readFailed', 'Cannot seek to byte %d of %s\n%s', ...
                    byteOffset, obj.Filename, ferror(obj.FileId));
            end
        end

        function checkCount(obj, actualCount, expectedCount, sectionIndex)
            % CHECKCOUNT - Error when fread returned fewer samples than requested.
            if actualCount ~= expectedCount
                error('io:MrcFile:readFailed', 'Section %d of %s: read %d of %d values.', ...
                    sectionIndex, obj.Filename, actualCount, expectedCount);
            end
        end

        function pixels = decodeSlab(obj, rawSlab, columnIndices)
            % DECODESLAB - Stored samples -> pixel values ``[cols rows sections colors]``.
            %
            % Unpacks RGB and 4-bit data, shifts signed bytes, crops the
            % columns, then decodes float16 (after the crop, so only the
            % kept pixels are decoded). A request for every column skips the
            % crop, which would otherwise copy the whole slab.
            allColumns = numel(columnIndices) == obj.Header.nX;
            switch obj.Header.mode
                case 0
                    pixels = io.MrcFile.cropColumns(rawSlab, columnIndices, allColumns);
                    if obj.IsSignedByte
                        pixels = bitxor(pixels, uint8(128));   % int8 -128..127 -> 0..255, order kept
                    end
                case 12
                    pixels = io.MrcFile.halfToSingle(io.MrcFile.cropColumns(rawSlab, columnIndices, allColumns));
                case 16
                    [~, numRows, numSections] = size(rawSlab);
                    pixels = reshape(rawSlab, 3, obj.Header.nX, numRows, numSections);
                    pixels = permute(pixels(:, columnIndices, :, :), [2 3 4 1]);
                case 101
                    [bytesPerRow, numRows, numSections] = size(rawSlab);
                    pixels = zeros(2 * bytesPerRow, numRows, numSections, 'uint8');
                    pixels(1:2:end, :, :) = bitand(rawSlab, uint8(15));
                    pixels(2:2:end, :, :) = bitshift(rawSlab, -4);
                    pixels = pixels(columnIndices, :, :);
                otherwise
                    pixels = io.MrcFile.cropColumns(rawSlab, columnIndices, allColumns);
            end
        end

        function className = decodedClass(obj)
            % DECODEDCLASS - Class of the pixels before conversion.
            switch obj.Header.mode
                case 1;       className = 'int16';
                case {2, 12}; className = 'single';
                case 6;       className = 'uint16';
                otherwise;    className = 'uint8';
            end
        end
    end

    methods (Static)
        function completed = write(filename, img, options)
            % WRITE - Write a MIB volume as an MRC file (MRC2014 with the IMOD header extensions).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      completed = io.MrcFile.write(filename, img)
            %      completed = io.MrcFile.write(filename, img, PixelSizeA=[x y z], Name=Value)
            %
            % Writes ``img`` (MIB orientation, ``[height width depth]``) slab by
            % slab: each slab is flipped to MRC orientation (rows bottom-up, the
            % inverse of :meth:`read`), cast to the file class and appended, so
            % the extra memory is one slab, not a copy of the volume. Before the
            % data, the header statistics (DMIN, DMAX, DMEAN, RMS) are computed
            % on the native class, the sum of squares in double blocks of 16 M
            % elements; NaN is left out of the statistics.
            %
            % The MRC mode follows the class of ``img``:
            %
            % ===================  ====  =============================================
            % class                MODE  note
            % ===================  ====  =============================================
            % uint8, logical       0     unsigned bytes: ``imodFlags`` bit 0 clear
            % int8                 0     signed bytes: ``imodFlags`` bit 0 set
            % int16                1
            % uint16               6
            % single, double       2     double is written as float32
            % uint32, int32,       6, 1  the narrowest of uint16 / int16 that holds
            % uint64, int64        or 2  the values, else float32 when all values are
            %                            within +-2^24 (exact); otherwise refused
            % ===================  ====  =============================================
            %
            % The file is little endian, with MAPC/MAPR/MAPS = 1 2 3,
            % ``CELLA = dimensions .* PixelSizeA`` and ``MX/MY/MZ`` = dimensions,
            % so :class:`io.loaders.ImodLoader` reads the pixel size back.
            % ``OriginA`` goes to XORIGIN/YORIGIN/ZORIGIN as the coordinate of
            % the first voxel, with ``imodFlags`` bit 2 (value 4, "origin sign
            % inverted from the MRC definition") set: what IMOD 4.11+ writes and
            % UCSF Chimera expects. The y origin is MIB's ``ymin`` although the
            % file stores the last MIB row first, so the bounding box
            % round-trips through MIB; in IMOD the y axis runs the other way, as
            % for every MRC file MIB writes. The first label records MIB and the
            % date. A cancelled or failed write
            % deletes the partial file.
            %
            % Input Arguments:
            %   - **filename** - [char] output path; an existing file is replaced
            %   - **img** - [H W D] real numeric or logical array; a fourth
            %     dimension larger than 1 (colour) is refused
            %
            % Name-Value Arguments:
            %   - **PixelSizeA** - [1x3 double] voxel size x, y, z in Angstrom;
            %     default ``[1 1 1]``
            %   - **OriginA** - [1x3 double] coordinate x, y, z of the first voxel
            %     in Angstrom (the MIB bounding box minimum); default ``[0 0 0]``
            %   - **Labels** - [cellstr] up to 9 extra text labels, 80 characters each
            %   - **SlabBytes** - [double] approximate bytes per written slab;
            %     default ``128e6``
            %   - **CancelFcn** - [function_handle] returns ``true`` to stop;
            %     checked before every slab
            %   - **ProgressFcn** - [function_handle] ``fcn(sectionsDone, numSections)``
            %     called after every slab
            %
            % Output Arguments:
            %   - **completed** - [logical] ``false`` when cancelled (no file is left)
            %
            % **Example** - save a segmentation as MRC with 5 nm voxels:
            %
            %   .. code-block:: matlab
            %
            %      io.MrcFile.write('labels.mrc', labels, PixelSizeA=[50 50 50]);
            %
            arguments
                filename (1,:) char
                img {mustBeNumericOrLogical, mustBeReal, mustBeNonempty}
                options.PixelSizeA (1,3) double {mustBePositive, mustBeFinite} = [1 1 1]
                options.OriginA (1,3) double {mustBeFinite} = [0 0 0]
                options.Labels cell = {}
                options.SlabBytes (1,1) double {mustBePositive} = 128e6
                options.CancelFcn = []
                options.ProgressFcn = []
            end
            if ndims(img) > 3
                error('io:MrcFile:notGrayscale', ...
                    'MRC files hold one channel; the image has %d colour channels.', size(img, 4));
            end
            [height, width, numSections] = size(img);

            % header statistics: range and sum on the native class (no copy),
            % the sum of squares in double blocks of 16 M elements as a dot product
            numElements = numel(img);
            [minValue, maxValue] = bounds(img, 'all');
            minValue = double(minValue);
            maxValue = double(maxValue);
            meanValue = sum(img, 'all', 'double', 'omitnan') / numElements;
            blockSize = 2^24;
            sumSquares = 0;
            for firstElement = 1:blockSize:numElements
                block = double(img(firstElement:min(firstElement + blockSize - 1, numElements)));
                if isfloat(img); block(isnan(block)) = 0; end
                sumSquares = sumSquares + block * block';
            end
            rmsValue = sqrt(max(sumSquares / numElements - meanValue^2, 0));

            imodFlags = 4;   % bit 2: the origin is the coordinate of the first voxel
            switch class(img)
                case {'uint8', 'logical'}
                    mode = 0; fileClass = 'uint8';
                case 'int8'
                    mode = 0; fileClass = 'int8'; imodFlags = bitor(imodFlags, 1);
                case 'int16'
                    mode = 1; fileClass = 'int16';
                case 'uint16'
                    mode = 6; fileClass = 'uint16';
                case {'single', 'double'}
                    mode = 2; fileClass = 'single';
                otherwise   % 32 and 64 bit integers
                    if minValue >= 0 && maxValue <= 65535
                        mode = 6; fileClass = 'uint16';
                    elseif minValue >= -32768 && maxValue <= 32767
                        mode = 1; fileClass = 'int16';
                    elseif max(abs([minValue maxValue])) <= 2^24
                        mode = 2; fileClass = 'single';
                    else
                        error('io:MrcFile:valueRange', ...
                            'Values %g - %g of the %s image do not fit any MRC mode without loss.', ...
                            minValue, maxValue, class(img));
                    end
            end
            precisions = dictionary(["uint8" "int8" "int16" "uint16" "single"], ...
                ["uint8" "int8" "int16" "uint16" "float32"]);
            precision = char(precisions(fileClass));
            bytesPerSample = numel(typecast(cast(0, fileClass), 'uint8'));

            labels = [{sprintf('Microscopy Image Browser %s', ...
                char(datetime('now', 'Format', 'dd-MMM-yyyy HH:mm:ss')))}, reshape(options.Labels, 1, [])];
            headerBytes = io.MrcFile.buildHeader([width height numSections], mode, options.PixelSizeA, ...
                options.OriginA, [minValue maxValue meanValue rmsValue], imodFlags, labels(1:min(end, 10)));

            fileId = fopen(filename, 'w', 'ieee-le');
            if fileId < 0
                error('io:MrcFile:openFailed', 'Cannot open %s for writing.', filename);
            end
            sectionsPerSlab = max(1, floor(options.SlabBytes / (height * width * bytesPerSample)));
            completed = false;
            try
                io.MrcFile.writeAndCheck(fileId, headerBytes, 'uint8');
                for firstSection = 1:sectionsPerSlab:numSections
                    if ~isempty(options.CancelFcn) && options.CancelFcn(); break; end
                    lastSection = min(firstSection + sectionsPerSlab - 1, numSections);
                    stored = cast(pagetranspose(img(end:-1:1, :, firstSection:lastSection)), fileClass);
                    io.MrcFile.writeAndCheck(fileId, stored, precision);
                    if ~isempty(options.ProgressFcn); options.ProgressFcn(lastSection, numSections); end
                    completed = lastSection == numSections;
                end
            catch err
                fclose(fileId);
                delete(filename);
                rethrow(err);
            end
            fclose(fileId);
            if ~completed; delete(filename); end
        end

        function conversion = rawConversion()
            % RAWCONVERSION - Conversion that returns the decoded values unchanged.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      pixels = mrc.read(Conversion=io.MrcFile.rawConversion())
            %
            conversion = io.MrcFile.makeConversion('', 'raw', 0, 1);
        end

        function conversion = floatConversion(minValue, maxValue, method)
            % FLOATCONVERSION - Float -> unsigned integer mapping for a density range.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      conversion = io.MrcFile.floatConversion(minValue, maxValue)
            %      conversion = io.MrcFile.floatConversion(minValue, maxValue, method)
            %
            % Without ``method`` the default rule of
            % :meth:`io.loaders.BaseImageLoader.convertFloatImage` picks it:
            % counts stored as float (``minValue >= 0``, ``maxValue <= 65535`` and at
            % least 256 levels wide) keep their integer part; anything else is
            % stretched from ``[minValue maxValue]`` to 0-65535, so a normalised
            % tomogram (mean 0, sd 1) keeps its grey levels.
            %
            % Input Arguments:
            %   - **minValue**, **maxValue** - [double] density range; for
            %     ``'drop'`` only ``maxValue`` matters, it selects the class
            %   - **method** - *(optional)* [char] ``'drop'`` - keep the integer
            %     part, in ``uint16``, or in ``uint32`` when ``maxValue > 65535``
            %     (negative values become 0); ``'stretch'`` - map
            %     ``[minValue maxValue]`` to 0-65535 in ``uint16``
            %
            % Output Arguments:
            %   - **conversion** - [struct] see the class description
            %
            if nargin < 3 || isempty(method)
                if minValue >= 0 && maxValue <= 65535 && maxValue - minValue >= 256
                    method = 'drop';
                else
                    method = 'stretch';
                end
            end
            switch method
                case 'drop'
                    if maxValue > 65535
                        conversion = io.MrcFile.makeConversion('uint32', 'drop', 0, 1);
                    else
                        conversion = io.MrcFile.makeConversion('uint16', 'drop', 0, 1);
                    end
                case 'stretch'
                    densityRange = max(maxValue - minValue, eps('single'));
                    conversion = io.MrcFile.makeConversion('uint16', 'stretch', minValue, 65535 / densityRange);
                otherwise
                    error('io:MrcFile:badConversion', 'Unknown float conversion method "%s".', method);
            end
        end

        function pixels = applyConversion(pixels, conversion)
            % APPLYCONVERSION - Map decoded pixels to the output class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      pixels = io.MrcFile.applyConversion(pixels, conversion)
            %
            % ``'offset'`` subtracts in int32, so an int16 shift never overflows;
            % ``'drop'`` truncates towards zero; ``'stretch'`` computes in single.
            % The final cast saturates out-of-range values and turns NaN into 0.
            %
            switch conversion.method
                case 'raw'
                    % returned as decoded
                case 'none'
                    pixels = cast(pixels, conversion.outputClass);
                case 'offset'
                    if isa(pixels, 'int16') && conversion.offset >= -32768 && conversion.offset <= 0
                        % int16 value - offset in uint16 arithmetic, no int32 copy:
                        % flipping the sign bit gives value + 32768, and subtracting
                        % 32768 + offset (>= 0) saturates values below the offset to 0
                        pixels = reshape(bitxor(typecast(pixels(:), 'uint16'), uint16(32768)), size(pixels));
                        if conversion.offset > -32768
                            pixels = pixels - uint16(32768 + conversion.offset);
                        end
                        pixels = cast(pixels, conversion.outputClass);
                    else
                        pixels = cast(int32(pixels) - int32(conversion.offset), conversion.outputClass);
                    end
                case 'drop'
                    pixels = cast(fix(pixels), conversion.outputClass);
                case 'stretch'
                    pixels = cast((single(pixels) - single(conversion.offset)) * single(conversion.scale), ...
                        conversion.outputClass);
                otherwise
                    error('io:MrcFile:badConversion', 'Unknown conversion method "%s".', conversion.method);
            end
        end

        function values = halfToSingle(halfBits)
            % HALFTOSINGLE - Decode IEEE 754 half-precision bit patterns to single.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      values = io.MrcFile.halfToSingle(halfBits)
            %
            % Vectorised decode of ``uint16`` bit patterns: normal numbers,
            % subnormals (exponent 0), and Inf/NaN (exponent 31). No toolbox
            % ``half`` type is needed.
            %
            % Input Arguments:
            %   - **halfBits** - [uint16] stored float16 values
            %
            % Output Arguments:
            %   - **values** - [single] same size
            %
            halfBits = uint16(halfBits);
            signFactor = 1 - 2 * single(bitshift(halfBits, -15));
            exponent = single(bitand(bitshift(halfBits, -10), uint16(31)));
            mantissa = single(bitand(halfBits, uint16(1023)));

            values = signFactor .* (2 .^ (exponent - 15)) .* (1 + mantissa / 1024);
            isSubnormal = exponent == 0;
            values(isSubnormal) = signFactor(isSubnormal) .* mantissa(isSubnormal) * single(2^-24);
            isSpecial = exponent == 31;
            if any(isSpecial(:))
                specialValues = signFactor(isSpecial) * Inf;
                specialValues(mantissa(isSpecial) ~= 0) = NaN;
                values(isSpecial) = specialValues;
            end
        end
    end

    methods (Static, Access = private)
        function pixels = cropColumns(pixels, columnIndices, allColumns)
            % CROPCOLUMNS - Keep the requested columns; no copy when all are kept.
            if ~allColumns
                pixels = pixels(columnIndices, :, :);
            end
        end

        function headerBytes = buildHeader(dimensions, mode, pixelSizeA, originA, statistics, imodFlags, labels)
            % BUILDHEADER - 1024-byte little-endian MRC2014 / IMOD header for :meth:`write`.
            %
            % ``dimensions`` = [nX nY nZ]; ``originA`` = [x y z] in Angstrom;
            % ``statistics`` = [min max mean rms];
            % ``labels`` = cellstr, at most 10, truncated / space-padded to 80.
            % Fields not set here (starts, extended header, tilt angles)
            % are 0. NVERSION is 20140; the machine stamp is ``0x44 0x44``.
            headerBytes = zeros(1024, 1, 'uint8');
            function putValues(byteOffset, values, className)
                bytes = typecast(cast(values(:)', className), 'uint8');
                headerBytes(byteOffset + 1:byteOffset + numel(bytes)) = bytes;
            end
            putValues(0, dimensions, 'int32');                  % NX NY NZ
            putValues(12, mode, 'int32');                       % MODE
            putValues(28, dimensions, 'int32');                 % MX MY MZ
            putValues(40, dimensions .* pixelSizeA, 'single');  % CELLA, Angstrom
            putValues(52, [90 90 90], 'single');                % CELLB
            putValues(64, [1 2 3], 'int32');                    % MAPC MAPR MAPS
            putValues(76, statistics(1:3), 'single');           % DMIN DMAX DMEAN
            putValues(108, 20140, 'int32');                     % NVERSION
            putValues(152, io.MrcFile.IMOD_STAMP, 'int32');     % imodStamp
            putValues(156, imodFlags, 'int32');                 % imodFlags
            putValues(196, originA, 'single');                  % XORIGIN YORIGIN ZORIGIN
            headerBytes(209:212) = uint8('MAP ');               % MAP
            headerBytes(213:216) = uint8([68 68 0 0]);          % MACHST, little endian
            putValues(216, statistics(4), 'single');            % RMS
            putValues(220, numel(labels), 'int32');             % NLABL
            for labelIndex = 1:numel(labels)
                label = blanks(80);
                text = labels{labelIndex}(1:min(end, 80));
                label(1:numel(text)) = text;
                headerBytes(224 + (labelIndex - 1) * 80 + (1:80)) = uint8(label);
            end
        end

        function writeAndCheck(fileId, values, precision)
            % WRITEANDCHECK - fwrite that errors when not every value was written (disk full).
            count = fwrite(fileId, values, precision);
            if count ~= numel(values)
                error('io:MrcFile:writeFailed', 'Only %d of %d values were written; is the disk full?', ...
                    count, numel(values));
            end
        end

        function conversion = makeConversion(outputClass, method, offset, scale)
            % MAKECONVERSION - Build a conversion struct.
            conversion = struct('outputClass', outputClass, 'method', method, ...
                'offset', offset, 'scale', scale, 'needsScan', false);
        end

        function range = validRange(range, maxValue, name)
            % VALIDRANGE - Default NaN to the full extent and check the bounds.
            if any(isnan(range)); range = [1 maxValue]; end
            if range(1) < 1 || range(2) > maxValue || range(1) > range(2) || any(range ~= round(range))
                error('io:MrcFile:badRange', '%s [%g %g] is outside 1-%d.', name, range(1), range(2), maxValue);
            end
        end

        function endianness = detectEndianness(headerBytes)
            % DETECTENDIANNESS - Byte order from MACHST, else from plausible dimensions.
            machineStamp = headerBytes(213:214).';
            if isequal(machineStamp, uint8([68 65])) || isequal(machineStamp, uint8([68 68]))
                endianness = 'ieee-le';
                return;
            elseif isequal(machineStamp, uint8([17 17]))
                endianness = 'ieee-be';
                return;
            end
            % no usable stamp (pre-MRC2014 writers): MatTomo's dimension test
            dimensions = double(typecast(headerBytes(1:12), 'int32'));
            if any(dimensions < 0) || all(dimensions > 65535)
                endianness = 'ieee-be';
            else
                endianness = 'ieee-le';
            end
        end

        function header = parseHeader(headerBytes, endianness)
            % PARSEHEADER - Header bytes -> struct with MatTomo field names.
            headerBytes = headerBytes(:);
            words = typecast(headerBytes, 'int32');
            floats = typecast(headerBytes, 'single');
            shorts = typecast(headerBytes, 'int16');
            if strcmp(endianness, 'ieee-be')
                words = swapbytes(words);
                floats = swapbytes(floats);
                shorts = swapbytes(shorts);
            end
            wordAt = @(index) double(words(index));          % 1-based 4-byte word index
            floatAt = @(index) double(floats(index));
            shortAt = @(byteOffset) double(shorts(byteOffset / 2 + 1));   % 0-based byte offset

            header = struct();
            header.nX = wordAt(1);
            header.nY = wordAt(2);
            header.nZ = wordAt(3);
            header.mode = wordAt(4);
            header.nXStart = wordAt(5);
            header.nYStart = wordAt(6);
            header.nZStart = wordAt(7);
            header.mX = wordAt(8);
            header.mY = wordAt(9);
            header.mZ = wordAt(10);
            header.cellDimensionX = floatAt(11);
            header.cellDimensionY = floatAt(12);
            header.cellDimensionZ = floatAt(13);
            header.cellAngleX = floatAt(14);
            header.cellAngleY = floatAt(15);
            header.cellAngleZ = floatAt(16);
            header.mapColumns = wordAt(17);
            header.mapRows = wordAt(18);
            header.mapSections = wordAt(19);
            header.minDensity = floatAt(20);
            header.maxDensity = floatAt(21);
            header.meanDensity = floatAt(22);
            header.spaceGroup = wordAt(23);
            header.nBytesExtended = wordAt(24);
            header.creatorID = shortAt(96);
            header.extType = deblank(char(headerBytes(105:108).'));
            header.nVersion = wordAt(28);
            header.nBytesPerSection = shortAt(128);
            header.serialEMType = shortAt(130);
            header.imodStamp = wordAt(39);
            header.imodFlags = wordAt(40);
            header.idtype = shortAt(160);
            header.lens = shortAt(162);
            header.nd1 = shortAt(164);
            header.nd2 = shortAt(166);
            header.vd1 = shortAt(168);
            header.vd2 = shortAt(170);
            header.tiltAngles = double(floats(44:49)).';
            header.xOrigin = floatAt(50);
            header.yOrigin = floatAt(51);
            header.zOrigin = floatAt(52);
            header.map = char(headerBytes(209:212).');
            header.machineStamp = headerBytes(213:216).';
            header.densityRMS = floatAt(55);
            header.nLabels = max(0, min(10, wordAt(56)));
            labels = cell(header.nLabels, 1);
            for labelIndex = 1:header.nLabels
                firstByte = 225 + (labelIndex - 1) * 80;
                labels{labelIndex} = deblank(char(headerBytes(firstByte:firstByte + 79).'));
            end
            header.labels = labels;
        end

        function isSigned = isMode0Signed(header)
            % ISMODE0SIGNED - Signed-byte decision for mode 0 (port of MatTomo getReadBytesAsSigned).
            %
            % IMOD-stamped headers: ``imodFlags`` bit 0. Others: guessed from the
            % density range. ``READ_MODE0_SIGNED`` < 0 forces unsigned, > 0 signed
            % (for IMOD headers only values beyond -1/1 override the flag, as in IMOD).
            environmentValue = str2double(getenv('READ_MODE0_SIGNED'));
            if isnan(environmentValue); environmentValue = 0; end

            if header.imodStamp == io.MrcFile.IMOD_STAMP
                isSigned = logical(bitand(header.imodFlags, 1));
                if environmentValue < -1
                    isSigned = false;
                elseif environmentValue > 1
                    isSigned = true;
                end
                return;
            end

            minDensity = header.minDensity;
            maxDensity = header.maxDensity;
            if minDensity < 0 && maxDensity < 128
                isSigned = true;
            elseif minDensity < 0 && maxDensity > 128
                isSigned = -minDensity > maxDensity - 128;
            else
                isSigned = false;
            end
            if environmentValue < 0
                isSigned = false;
            elseif environmentValue > 0
                isSigned = true;
            end
        end
    end
end
