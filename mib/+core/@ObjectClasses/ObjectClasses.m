classdef ObjectClasses
    % OBJECTCLASSES - object classes of an instance model (65535+ materials).
    %
    % An instance model (``core.MibLabels`` with 65535 / 4294967295 materials,
    % ``core.MibLabels63`` with 16383 / 1073741823) numbers its objects but has
    % no names for them: ``labels.materialNames`` holds only the indices shown in
    % the two slots of the segmentation table. This value class gives objects a
    % class name (a cell or organelle type, ...) by index ranges.
    %
    % **Storage**
    %
    %   - ``names`` - ``{N x 1}`` cellstr, class names; the position is the class id
    %   - ``ranges`` - ``[M x 3]`` double, ``[first last classId]`` per row; a
    %     single object is a range with ``first == last``; ``classId`` 0 means
    %     "explicitly no class" and takes an index or a sub-range out of an
    %     enclosing named range
    %   - ``colors`` - ``[N x 3]`` RGB 0-1, one per class; a new class gets the
    %     first ``defaultColor`` no other class has. Used only when the user
    %     recolours the objects by class (``paintColorTable``); the model's
    %     own colour table stays the source of the displayed colours
    %
    % **Rules**
    %
    %   - Ranges may be nested but must not cross; ``assign`` refuses a range
    %     that crosses an existing one (error id
    %     ``core:ObjectClasses:crossingRange``).
    %   - The narrowest range containing an index gives its class.
    %   - After each edit the table is normalized (see ``normalize``): rows that
    %     do not change any lookup are dropped, unused names are dropped and the
    %     class ids are renumbered. Class ids are therefore not stable across
    %     edits; refer to a class by name.
    %
    % **Persistence**: the object is never written to a file. ``toStruct``
    % gives a plain struct (``names``, ``ranges``, ``colors``) that is stored as
    % the ``modelObjectClasses`` variable of a ``.model`` file and in the
    % ``mibMaterials.objectClasses`` attribute of a BigData model store; the
    % constructor accepts that struct back, including the shapes ``jsondecode``
    % produces (a single range row decoded as a 3 x 1 column, a single name as
    % char, an empty list as ``[]``). A struct without ``colors`` (saved before
    % colours existed) or with a wrong number of rows gets default colours.
    %
    % Value class: edits return the modified object,
    % ``labels.objectClasses = labels.objectClasses.assign(1000, 2000, 'Cell type A')``.
    %
    % Object classes are meaningful only for instance models numbered through
    % the volume (``labels.objects3D == true``); for a model numbered per slice
    % the same index names a different object on every slice. Callers check
    % that, this class does not.
    %
    % **Example**
    %
    %   .. code-block:: matlab
    %
    %      oc = core.ObjectClasses();
    %      oc = oc.assign(1000, 2000, 'Cell type A');
    %      oc = oc.assign(1235, 1235, 'Cell type B');   % one object of the range
    %      oc = oc.assign(1500, 1500, '');              % take 1500 out of the range
    %      oc.classNameOf([999 1000 1235 1500])         % {'', 'Cell type A', 'Cell type B', ''}
    %      oc.displayName(1235)                         % '1235 (Cell type B)'

    properties
        names = cell(0, 1)
        % {N x 1} cellstr, class names; the position in the list is the class id
        ranges = zeros(0, 3)
        % [M x 3] double, [first last classId]; classId 0 = explicitly no class
        colors = zeros(0, 3)
        % [N x 3] double 0-1, colour of each class (row = class id); a new
        % class gets one from defaultColor, setColor changes it
        varyColors = false
        % logical, how the objects were last painted with the class colours:
        % false = the class colour, true = a shade per object. The editor
        % repaints a class in this style when its colour changes
    end

    methods
        function obj = ObjectClasses(source)
            % OBJECTCLASSES - Constructor: empty, or from a stored struct.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = core.ObjectClasses()
            %      obj = core.ObjectClasses(storedStruct)
            %
            % Input Arguments:
            %   - **source** - *(optional)* struct with ``names`` and ``ranges``
            %     (from ``toStruct``, a ``.model`` file or a decoded JSON
            %     attribute), or a ``core.ObjectClasses`` (returned as is).
            %     Anything else, or a struct that does not validate, gives an
            %     empty object with a warning (``core:ObjectClasses:invalid``) -
            %     a damaged table must not stop a model from loading.

            if nargin < 1 || isempty(source); return; end
            if isa(source, 'core.ObjectClasses'); obj = source; return; end
            if ~isstruct(source) || ~isfield(source, 'names') || ~isfield(source, 'ranges')
                warning('core:ObjectClasses:invalid', 'Object classes ignored: a struct with "names" and "ranges" is expected');
                return;
            end
            try
                classNames = source.names;
                if isempty(classNames)
                    classNames = cell(0, 1);
                elseif ischar(classNames) || isstring(classNames)
                    classNames = cellstr(classNames);
                end
                classNames = reshape(cellfun(@char, classNames, 'UniformOutput', false), [], 1);

                classRanges = double(source.ranges);
                if isempty(classRanges)
                    classRanges = zeros(0, 3);
                elseif size(classRanges, 2) ~= 3 && numel(classRanges) == 3
                    classRanges = reshape(classRanges, 1, 3);   % jsondecode gives a single row as a column
                end
                if size(classRanges, 2) ~= 3 || any(classRanges(:) ~= round(classRanges(:))) || ...
                        any(classRanges(:, 1) < 1) || any(classRanges(:, 2) < classRanges(:, 1)) || ...
                        any(classRanges(:, 3) < 0) || any(classRanges(:, 3) > numel(classNames))
                    error('core:ObjectClasses:invalid', 'malformed ranges');
                end

                % colours: optional (absent from tables saved before they
                % existed); a missing or malformed list is generated
                classColors = zeros(0, 3);
                if isfield(source, 'colors') && ~isempty(source.colors)
                    classColors = double(source.colors);
                    if size(classColors, 2) ~= 3 && numel(classColors) == 3
                        classColors = reshape(classColors, 1, 3);   % jsondecode: one row as a column
                    end
                end
                if size(classColors, 1) ~= numel(classNames) || size(classColors, 2) ~= 3 || ...
                        any(classColors(:) < 0 | classColors(:) > 1)
                    classColors = cell2mat(arrayfun(@core.ObjectClasses.defaultColor, ...
                        (1:numel(classNames))', 'UniformOutput', false));
                    if isempty(classColors); classColors = zeros(0, 3); end
                end
            catch err
                warning('core:ObjectClasses:invalid', 'Object classes ignored: %s', err.message);
                return;
            end
            obj.names = classNames;
            obj.ranges = classRanges;
            obj.colors = classColors;
            if isfield(source, 'varyColors') && isscalar(source.varyColors)
                obj.varyColors = logical(source.varyColors);
            end
            obj = obj.normalize();
        end

        function result = hasClasses(obj)
            % HASCLASSES - true when at least one range names a class.
            result = any(obj.ranges(:, 3) > 0);
        end

        function classIds = classIdOf(obj, indices)
            % CLASSIDOF - Class id of each index (0 = no class).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      classIds = obj.classIdOf(indices)
            %
            % Input Arguments:
            %   - **indices** - numeric array of material indices
            %
            % Output Arguments:
            %   - **classIds** - double array of the size of ``indices``
            %
            % The rows are applied from the widest to the narrowest, so the
            % narrowest range containing an index decides. Since ranges never
            % cross, two rows of the same width cannot both contain an index.
            % Cost is O(numel(indices) x rows).
            classIds = zeros(size(indices));
            if isempty(obj.ranges); return; end
            indices = double(indices);
            [~, order] = sort(obj.ranges(:, 2) - obj.ranges(:, 1), 'descend');
            for rowId = order'
                hit = indices >= obj.ranges(rowId, 1) & indices <= obj.ranges(rowId, 2);
                classIds(hit) = obj.ranges(rowId, 3);
            end
        end

        function classNames = classNameOf(obj, indices)
            % CLASSNAMEOF - Class name of each index; ``''`` when it has none.
            %
            % Output Arguments:
            %   - **classNames** - cellstr of the size of ``indices``
            classIds = obj.classIdOf(indices);
            classNames = repmat({''}, size(classIds));
            named = classIds > 0;
            classNames(named) = obj.names(classIds(named));
        end

        function label = displayName(obj, index)
            % DISPLAYNAME - ``'1235 (Cell type A)'``, or ``'1235'`` without a class.
            %
            % Input Arguments:
            %   - **index** - numeric scalar, or a char holding the number
            %     (the form ``labels.materialNames`` stores it in); a char that
            %     is not a number is returned unchanged
            if ischar(index) || isstring(index)
                label = char(index);
                index = str2double(index);
                if isnan(index); return; end
            end
            label = sprintf('%d', index);
            className = obj.classNameOf(index);
            if ~isempty(className{1})
                label = sprintf('%d (%s)', index, className{1});
            end
        end

        function rows = enclosingRanges(obj, index)
            % ENCLOSINGRANGES - Rows that contain ``index``, narrowest first.
            %
            % Output Arguments:
            %   - **rows** - ``[K x 3]`` ``[first last classId]``; the first
            %     row (when any) is the one that gives the class of ``index``
            if isempty(obj.ranges); rows = zeros(0, 3); return; end
            hit = obj.ranges(:, 1) <= index & obj.ranges(:, 2) >= index;
            rows = obj.ranges(hit, :);
            [~, order] = sort(rows(:, 2) - rows(:, 1), 'ascend');
            rows = rows(order, :);
        end

        function obj = assign(obj, first, last, className)
            % ASSIGN - Give the indices first..last a class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = obj.assign(first, last, className)
            %
            % Input Arguments:
            %   - **first**, **last** - integers, ``1 <= first <= last``
            %   - **className** - char; an existing name reuses that class, a
            %     new one creates it; ``''`` means "no class" for the range
            %
            % When a row with exactly this range exists its class is replaced,
            % otherwise a row is added. Ranges nested in this one keep their own
            % class, so naming the range 1000-2000 does not undo an override of
            % 1235 inside it. ``''`` writes classId 0, which ``normalize`` then
            % drops when nothing encloses the range (so it removes a range) and
            % keeps when an enclosing range is named (so it takes the range out).
            %
            % Errors:
            %   - ``core:ObjectClasses:wrongRange`` - not integers, or
            %     ``first > last``, or ``first < 1``
            %   - ``core:ObjectClasses:crossingRange`` - the range crosses an
            %     existing one (overlaps it without either containing the other)
            if ~isscalar(first) || ~isscalar(last) || first ~= round(first) || ...
                    last ~= round(last) || first < 1 || first > last
                error('core:ObjectClasses:wrongRange', 'Wrong range %g-%g: whole numbers from 1 upwards, the first not above the last', first, last);
            end
            first = double(first);
            last = double(last);
            className = strtrim(char(className));

            exact = obj.ranges(:, 1) == first & obj.ranges(:, 2) == last;
            others = obj.ranges(~exact, :);
            intersects = others(:, 1) <= last & others(:, 2) >= first;
            containsNew = others(:, 1) <= first & others(:, 2) >= last;
            insideNew = others(:, 1) >= first & others(:, 2) <= last;
            crossing = find(intersects & ~containsNew & ~insideNew, 1);
            if ~isempty(crossing)
                error('core:ObjectClasses:crossingRange', ...
                    'The range %d-%d crosses the existing range %d-%d.\nRanges may lie inside each other, but must not partly overlap', ...
                    first, last, others(crossing, 1), others(crossing, 2));
            end

            [obj, classId] = obj.classIdForName(className);
            if any(exact)
                obj.ranges(exact, 3) = classId;
            else
                obj.ranges(end+1, :) = [first, last, classId];
            end
            obj = obj.normalize();
        end

        function obj = removeRange(obj, first, last)
            % REMOVERANGE - Delete the row with exactly this range.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = obj.removeRange(first, last)
            %
            % Unlike ``assign(first, last, '')``, which writes "no class" and so
            % keeps an exclusion inside a named enclosing range, this removes
            % the row: its indices take the class of the enclosing range again.
            % Rows nested in it are kept. A range without a row does nothing.
            exact = obj.ranges(:, 1) == first & obj.ranges(:, 2) == last;
            if ~any(exact); return; end
            obj.ranges(exact, :) = [];
            obj = obj.normalize();
        end

        function obj = replaceRange(obj, oldFirst, oldLast, first, last, className)
            % REPLACERANGE - Change a row: its range, its class or both.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = obj.replaceRange(oldFirst, oldLast, first, last, className)
            %
            % Same as ``removeRange(oldFirst, oldLast)`` followed by
            % ``assign(first, last, className)``, except that the table is not
            % normalized in between: an exclusion nested in the old range would
            % otherwise look redundant for a moment and be dropped before the
            % new range encloses it again. Errors as ``assign``; on error the
            % object is unchanged.
            exact = obj.ranges(:, 1) == oldFirst & obj.ranges(:, 2) == oldLast;
            obj.ranges(exact, :) = [];
            obj = obj.assign(first, last, className);
        end

        function obj = renameClass(obj, oldName, newName)
            % RENAMECLASS - Rename a class everywhere it is used.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = obj.renameClass(oldName, newName)
            %
            % ``newName`` equal to another existing class merges the two (all
            % ranges of ``oldName`` move to it). ``''`` removes the class: its
            % ranges get classId 0 and are then dropped or kept as exclusions by
            % ``normalize``. An unknown ``oldName`` does nothing.
            oldId = find(strcmp(obj.names, strtrim(char(oldName))), 1);
            if isempty(oldId); return; end
            newName = strtrim(char(newName));
            targetId = find(strcmp(obj.names, newName), 1);
            if isempty(newName)
                obj.ranges(obj.ranges(:, 3) == oldId, 3) = 0;
            elseif isempty(targetId)
                obj.names{oldId} = newName;
            else
                obj.ranges(obj.ranges(:, 3) == oldId, 3) = targetId;
            end
            obj = obj.normalize();
        end

        function obj = remap(obj, oldIds, newIds)
            % REMAP - Move the classes along with a renumbering of the objects.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = obj.remap(oldIds)
            %      obj = obj.remap(oldIds, newIds)
            %
            % Input Arguments:
            %   - **oldIds** - numeric vector, the index of each object before
            %     the renumbering
            %   - **newIds** - *(optional)* numeric vector of the same length,
            %     the index of the same object afterwards; all different.
            %     Default ``1:numel(oldIds)``, which is what a squeeze does
            %     (objects ``[3 7 1500]`` become ``1 2 3``)
            %
            % Every object keeps the class it had, written as runs of
            % consecutive new indices with the same class; an object without a
            % class gets no row. Old rows that contain a new object index are
            % dropped - the indices they named now belong to other objects, and
            % the runs say what those objects are. A single-index row of an
            % object that moved is dropped too: it named that object, and its
            % class has moved with it. Other rows are kept: no object sits
            % there, so they still describe indices that new objects will get,
            % e.g. a range planned for one cell type above the squeezed
            % objects. A kept row cannot cross a run, since a run consists of
            % new object indices only.
            oldIds = reshape(double(oldIds), 1, []);
            if nargin < 3; newIds = 1:numel(oldIds); end
            newIds = reshape(double(newIds), 1, []);
            movedOldIds = oldIds(oldIds ~= newIds);
            classIds = obj.classIdOf(oldIds);
            [newIds, order] = sort(newIds);
            classIds = classIds(order);
            nObjects = numel(newIds);

            runs = zeros(0, 3);
            keep = true(size(obj.ranges, 1), 1);
            if nObjects > 0
                runStarts = find([true, diff(newIds) ~= 1 | diff(classIds) ~= 0]);
                runEnds = [runStarts(2:end) - 1, nObjects];
                runs = [newIds(runStarts)', newIds(runEnds)', classIds(runStarts)'];
                runs = runs(runs(:, 3) > 0, :);

                % number of new indices <= last, minus the number < first
                edges = [-Inf, newIds, Inf];
                atOrBelowLast = discretize(obj.ranges(:, 2), edges) - 1;
                belowFirst = discretize(obj.ranges(:, 1) - 0.5, edges) - 1;
                keep = atOrBelowLast - belowFirst == 0 & ...
                    ~(obj.ranges(:, 1) == obj.ranges(:, 2) & ismember(obj.ranges(:, 1), movedOldIds));
            end
            obj.ranges = [runs; obj.ranges(keep, :)];
            obj = obj.normalize();
        end

        function obj = assignIndices(obj, indices, className)
            % ASSIGNINDICES - Give a class to a set of scattered object indices.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = obj.assignIndices(indices, className)
            %
            % Input Arguments:
            %   - **indices** - numeric array of object indices; zeros,
            %     duplicates and order do not matter
            %   - **className** - char, as in ``assign``; ``''`` removes the
            %     class of these indices
            %
            % Used for "all objects under the Selection or the Mask" (classesFromLayer), whose indices are arbitrary
            % (after a watershed or DeepMIB) and would give one row per object.
            % Consecutive indices are written as one range instead. Rows lying
            % completely inside such a run are deleted first - every index they
            % cover is in the run and gets the new class. A run that would cross
            % an existing range is written index by index (a single index never
            % crosses). Afterwards every index in ``indices`` has ``className``.
            indices = unique(double(indices(:)))';
            indices = indices(indices >= 1 & indices == round(indices));
            if isempty(indices); return; end
            runStarts = find([true, diff(indices) ~= 1]);
            runEnds = [runStarts(2:end) - 1, numel(indices)];
            for runId = 1:numel(runStarts)
                first = indices(runStarts(runId));
                last = indices(runEnds(runId));
                inside = obj.ranges(:, 1) >= first & obj.ranges(:, 2) <= last & ...
                    ~(obj.ranges(:, 1) == first & obj.ranges(:, 2) == last);
                candidate = obj;
                candidate.ranges(inside, :) = [];
                try
                    obj = candidate.assign(first, last, className);
                catch err
                    if ~strcmp(err.identifier, 'core:ObjectClasses:crossingRange'); rethrow(err); end
                    for index = first:last
                        obj = obj.assign(index, index, className);
                    end
                end
            end
        end

        function obj = setColor(obj, className, color)
            % SETCOLOR - Change the colour of a class.
            %
            % Input Arguments:
            %   - **className** - char, an existing class; an unknown name does nothing
            %   - **color** - [1 x 3] RGB, 0-1
            classId = find(strcmp(obj.names, className), 1);
            if isempty(classId); return; end
            obj = obj.alignColors();
            obj.colors(classId, :) = min(max(double(color(1:3)), 0), 1);
        end

        function colorTable = paintColorTable(obj, colorTable, highestIndex, varyColors)
            % PAINTCOLORTABLE - Write the class colours into a material colour table.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      colorTable = obj.paintColorTable(colorTable, highestIndex)
            %      colorTable = obj.paintColorTable(colorTable, highestIndex, varyColors)
            %
            % Input Arguments:
            %   - **colorTable** - [K x 3] ``labels.materialColors``; row = index
            %   - **highestIndex** - the highest object index to colour, usually
            %     ``labels.materialsCount``; indices up to 65535 are always coloured
            %   - **varyColors** - *(optional)* logical, default ``false``: every
            %     object gets its own shade of the class colour
            %     (``utils.varyObjectColors``: same hue, saturation and value
            %     moved per index), so touching objects of one class can be told
            %     apart; ``[]`` = the stored ``varyColors``
            %
            % Output Arguments:
            %   - **colorTable** - the table with the row of every classified
            %     index set to its class colour; rows of indices without a class
            %     are unchanged. A table shorter than needed is extended with
            %     random colours
            %
            % The renderer colours index ``i`` with row ``mod(i-1, 65535)+1`` (a
            % uint32 model has more indices than colour rows), so indices above
            % 65535 share a row with a lower one; the higher index is written
            % last and wins. The colours are a one-off recolouring, nothing
            % keeps them in sync with later class edits.
            if nargin < 4 || isempty(varyColors); varyColors = obj.varyColors; end
            obj = obj.alignColors();
            highestIndex = max(65535, double(highestIndex));
            rowsNeeded = min(65535, highestIndex);
            if size(colorTable, 1) < rowsNeeded
                colorTable = [colorTable; rand(rowsNeeded - size(colorTable, 1), 3)];
            end
            if ~obj.hasClasses(); return; end
            % only the indices inside a named range can get a colour
            namedRows = obj.ranges(obj.ranges(:, 3) > 0, :);
            indices = cell(size(namedRows, 1), 1);
            for rowId = 1:size(namedRows, 1)
                indices{rowId} = namedRows(rowId, 1):min(namedRows(rowId, 2), highestIndex);
            end
            indices = unique([indices{:}]);
            classIds = obj.classIdOf(indices);
            named = classIds > 0;
            colorRows = mod(indices(named) - 1, 65535) + 1;
            objectColors = obj.colors(classIds(named), :);
            if varyColors
                objectColors = utils.varyObjectColors(objectColors, indices(named));
            end
            colorTable(colorRows, :) = objectColors;
        end

        function colorTable = repaintChanges(obj, colorTable, previous, highestIndex)
            % REPAINTCHANGES - Recolor the objects whose class or class colour changed.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      colorTable = newClasses.repaintChanges(colorTable, previousClasses, highestIndex)
            %
            % Input Arguments:
            %   - **colorTable** - [K x 3] ``labels.materialColors``; row = index
            %   - **previous** - core.ObjectClasses before the edit
            %   - **highestIndex** - as in ``paintColorTable``
            %
            % Output Arguments:
            %   - **colorTable** - an index whose class name, class colour or
            %     paint style (``varyColors``) differs between ``previous`` and
            %     this object gets the colour of its new class (a shade of it
            %     when ``varyColors``); an index that lost its class gets a
            %     random colour, since the colour it has stood for that class.
            %     Indices whose class did not change keep their colours, so
            %     colours the user set by other means survive edits elsewhere
            %
            % Called after every edit of the class table, so the colours of the
            % objects follow their classes. Only indices inside a row of either
            % table can change; they are checked up to ``highestIndex``
            % (at least 65535), the colour row is ``mod(i-1, 65535)+1``.
            obj = obj.alignColors();
            previous = previous.alignColors();
            highestIndex = max(65535, double(highestIndex));
            rowsNeeded = min(65535, highestIndex);
            if size(colorTable, 1) < rowsNeeded
                colorTable = [colorTable; rand(rowsNeeded - size(colorTable, 1), 3)];
            end
            allRows = [obj.ranges; previous.ranges];
            if isempty(allRows); return; end
            indices = cell(size(allRows, 1), 1);
            for rowId = 1:size(allRows, 1)
                indices{rowId} = allRows(rowId, 1):min(allRows(rowId, 2), highestIndex);
            end
            indices = unique([indices{:}]);
            if isempty(indices); return; end

            newIds = obj.classIdOf(indices);
            oldIds = previous.classIdOf(indices);
            newNames = obj.classNameOf(indices);
            oldNames = previous.classNameOf(indices);
            newColors = NaN(numel(indices), 3);
            newColors(newIds > 0, :) = obj.colors(newIds(newIds > 0), :);
            oldColors = NaN(numel(indices), 3);
            oldColors(oldIds > 0, :) = previous.colors(oldIds(oldIds > 0), :);
            colorChanged = any(abs(newColors - oldColors) > 1e-9 | xor(isnan(newColors), isnan(oldColors)), 2)';
            changed = ~strcmp(newNames, oldNames) | colorChanged | ...
                (newIds > 0 & obj.varyColors ~= previous.varyColors);
            if ~any(changed); return; end

            named = changed & newIds > 0;
            if any(named)
                objectColors = obj.colors(newIds(named), :);
                if obj.varyColors
                    objectColors = utils.varyObjectColors(objectColors, indices(named));
                end
                colorTable(mod(indices(named) - 1, 65535) + 1, :) = objectColors;
            end
            unnamed = changed & newIds == 0;
            if any(unnamed)
                colorTable(mod(indices(unnamed) - 1, 65535) + 1, :) = rand(nnz(unnamed), 3);
            end
        end

        function result = toStruct(obj)
            % TOSTRUCT - Plain struct for saving: ``names``, ``ranges``, ``colors``, ``varyColors``.
            obj = obj.alignColors();
            result = struct('names', {obj.names}, 'ranges', obj.ranges, 'colors', obj.colors, ...
                'varyColors', obj.varyColors);
        end

        function result = subset(obj, classNames)
            % SUBSET - The table with only some of its classes; the indices of the others get no class.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      result = obj.subset(classNames)
            %
            % Input Arguments:
            %   - **classNames** - cellstr, the classes to keep; unknown names
            %     are ignored
            %
            % Output Arguments:
            %   - **result** - core.ObjectClasses with the kept classes in their
            %     order in this table (ids 1..K), with their colours. Every row
            %     of a dropped class becomes a "no class" row, so an object of a
            %     dropped class nested in a range of a kept class does not take
            %     the class of that range; ``normalize`` then removes the rows
            %     that no longer change any lookup.
            %
            % Used by the conversion to materials of selected classes
            % (``controllers.ObjectClassesEditor.convertToMaterials``): material
            % ``k`` = class ``k`` of the subset.
            obj = obj.alignColors();
            keep = ismember(obj.names, classNames);
            newIds = zeros(numel(obj.names), 1);
            newIds(keep) = 1:nnz(keep);
            result = obj;
            result.names = obj.names(keep);
            result.colors = obj.colors(keep, :);
            named = result.ranges(:, 3) > 0;
            result.ranges(named, 3) = newIds(result.ranges(named, 3));
            result = result.normalize();
        end
    end

    methods (Static)
        function color = defaultColor(classId)
            % DEFAULTCOLOR - Colour of the class number ``classId``: hues spread by the golden ratio.
            hue = mod(0.05 + (classId - 1) * 0.618033988749895, 1);
            color = hsv2rgb([hue, 0.75, 0.95]);
        end
    end

    methods (Access = private)
        function [obj, classId] = classIdForName(obj, className)
            % CLASSIDFORNAME - Id of the class ``className``, created when new; 0 for ''.
            classId = 0;
            if isempty(className); return; end
            classId = find(strcmp(obj.names, className), 1);
            if isempty(classId)
                obj = obj.alignColors();
                % the first default colour no other class has
                candidate = 1;
                while ~isempty(obj.colors) && any(all(abs(obj.colors - core.ObjectClasses.defaultColor(candidate)) < 1e-6, 2))
                    candidate = candidate + 1;
                end
                obj.names{end+1, 1} = className;
                obj.colors(end+1, :) = core.ObjectClasses.defaultColor(candidate);
                classId = numel(obj.names);
            end
        end

        function obj = alignColors(obj)
            % ALIGNCOLORS - One colour row per class: pad with default colours, cut extra rows.
            %
            % Guards against tables built before colours existed (an object
            % kept in memory, or one assembled field by field in a test).
            nNames = numel(obj.names);
            nColors = size(obj.colors, 1);
            if nColors < nNames
                for classId = nColors+1:nNames
                    obj.colors(classId, 1:3) = core.ObjectClasses.defaultColor(classId);
                end
            elseif nColors > nNames
                obj.colors = obj.colors(1:nNames, :);
            end
            if nNames == 0; obj.colors = zeros(0, 3); end
        end

        function obj = normalize(obj)
            % NORMALIZE - Drop redundant rows and unused names; sort the rows.
            %
            % A row is redundant when its class equals the class of its
            % innermost enclosing row (0 when no row encloses it). All redundant
            % rows are dropped in one pass, which is safe: for an index inside
            % rows c1 (innermost) .. ck, a dropped row ci has ci == c(i+1), so
            % the innermost kept row has the class c1 had, and when every row is
            % dropped c1 == ... == ck == 0. Duplicate rows (same first and last)
            % keep the last one. O(rows^2).
            classRanges = obj.ranges;

            % duplicates: keep the last written row of each exact range
            [~, lastOfEach] = unique(classRanges(:, 1:2), 'rows', 'last');
            classRanges = classRanges(sort(lastOfEach), :);

            nRows = size(classRanges, 1);
            redundant = false(nRows, 1);
            for rowId = 1:nRows
                encloses = classRanges(:, 1) <= classRanges(rowId, 1) & classRanges(:, 2) >= classRanges(rowId, 2);
                encloses(rowId) = false;
                parentClass = 0;
                if any(encloses)
                    candidates = find(encloses);
                    [~, narrowest] = min(classRanges(candidates, 2) - classRanges(candidates, 1));
                    parentClass = classRanges(candidates(narrowest), 3);
                end
                redundant(rowId) = classRanges(rowId, 3) == parentClass;
            end
            classRanges(redundant, :) = [];

            % drop unused names (with their colours) and renumber the class ids
            obj = obj.alignColors();
            used = false(numel(obj.names), 1);
            used(classRanges(classRanges(:, 3) > 0, 3)) = true;
            newIds = zeros(numel(obj.names), 1);
            newIds(used) = 1:nnz(used);
            named = classRanges(:, 3) > 0;
            classRanges(named, 3) = newIds(classRanges(named, 3));
            obj.names = obj.names(used);
            obj.colors = obj.colors(used, :);

            % outer rows before the rows nested in them
            obj.ranges = sortrows(classRanges, [1 -2]);
            if isempty(obj.ranges); obj.ranges = zeros(0, 3); end
        end
    end
end
