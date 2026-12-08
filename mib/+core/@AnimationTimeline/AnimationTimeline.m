classdef AnimationTimeline < matlab.mixin.Copyable
    % ANIMATIONTIMELINE - Document of an animation for the 3D volume viewer (``controllers.VolRenApp``).
    %
    % Holds a camera track and any number of property tracks placed on a timeline of
    % ``noFrames`` frames, evaluates them for any frame, and saves/loads them as JSON.
    % The class has no GUI dependencies: ``controllers.AnimationEditor`` edits it,
    % ``controllers.VolRenApp.animationApplyFrame`` applies an evaluated frame to the
    % viewer, ``controllers.MakeMovie`` records it.
    %
    % **Camera track** (:attr:`cameraItems`) - a sorted, non-overlapping sequence of
    %
    % - **keys**: a camera state (position, target, up vector, zoom) at one frame;
    % - **rotation blocks**: the camera orbits about an axis through the target by
    %   ``angle`` degrees between ``frame`` and ``frame + duration``.
    %
    % Every item has an *entry* and an *exit* state. For a key both are its own
    % state. A rotation block enters with the exit state of the item before it and
    % exits with that state rotated by ``angle``. Between two items the camera is
    % interpolated from the exit state of the left item to the entry state of the
    % right one, using the ``interpolationOut`` / ``easingOut`` of the left item (so
    % the segment settings live on the left item, as in video editors). Before the
    % first item and after the last the camera holds. An empty camera track leaves the
    % camera untouched (:meth:`evaluateCamera` returns ``[]``).
    %
    % A key placed exactly at the end of a rotation block (``frame + duration``) is a
    % **block-end key** (:meth:`isBlockEndKey`): it has no view of its own, its state
    % is always the exit state of the block, and it follows the block end when the
    % block is moved or resized. It marks where the camera is after the rotation and
    % lets the next segment start there. Its stored state is refreshed after every
    % edit, so moving it away from the block end (``moveItem``) turns it into an
    % ordinary key with the view the rotation ended with.
    %
    % Invariants, enforced by the editing methods:
    %
    % - items never overlap; item B may start where item A ends only when B is a
    %   rotation block (back-to-back blocks, or a block starting on its entry key) or
    %   when B is a key and A a rotation block (block-end key);
    % - a non-empty camera track starts with a key, so every block has an entry state.
    %
    % **Property tracks** (:attr:`tracks`) - one per animated VolRenApp property
    % (ids such as ``'Volume.zSlice'``). They are independent of the camera track and
    % are evaluated for the same frame, so a slice can move while the camera flies.
    % Between keys the value follows the ``interpolationOut`` and ``easingOut`` of the
    % left key: ``'linear'`` (numeric, color, curve types), ``'exponential'`` (numeric)
    % or ``'step'`` (always for logical and choice types), with the time between the
    % keys reshaped by the easing. Before the first key / after the last the value holds.
    %
    % Frames are 1-based integers. Camera coordinates are the world units of the
    % viewer (``viewer3d``), i.e. after ``VolRenApp.scalingTransform``.
    %
    % **Example** - a key, a 360 degree spin and a moving slice:
    %
    %   .. code-block:: matlab
    %
    %      timeline = core.AnimationTimeline(240, 24);
    %      timeline.addCameraKey(1, core.AnimationTimeline.cameraStateFromViewer(viewer));
    %      timeline.addRotation(1, 120, struct('axis', 'cameraUp', 'angle', 360));
    %      timeline.setKey('Volume.zSlice', 1, 10, 'numeric', 'Z slice');
    %      timeline.setKey('Volume.zSlice', 240, 200);
    %      state = timeline.evaluateCamera(60);     % camera at frame 60
    %      values = timeline.evaluateTracks(60);    % zSlice = 105 at frame 60
    %      timeline.saveJson('movie_animation.json');

    % Updates
    %

    properties
        fps (1,1) double {mustBePositive} = 24
        % frames per second; speed of the preview and default frame rate of the movie
        noFrames (1,1) double {mustBeInteger, mustBePositive} = 240
        % length of the timeline in frames; use :meth:`setNoFrames` to shorten it safely
        cameraItems
        % struct array (1 x N) of camera items sorted by ``frame``, fields:
        %
        % - ``.type`` - ``'key'`` or ``'rotation'``
        % - ``.frame`` - frame of the key, or first frame of the rotation block
        % - ``.duration`` - ``0`` for a key; length of the block in frames (``>= 1``)
        % - ``.position``, ``.target``, ``.upVector`` - ``[x y z]`` camera state of a key (``[]`` for a block)
        % - ``.zoom`` - ``CameraZoom`` of a key (``[]`` for a block)
        % - ``.axis`` - rotation axis of a block: ``'cameraUp'`` (up vector of the entry state), ``'X'``, ``'Y'``, ``'Z'``
        % - ``.angle`` - rotation angle of a block in degrees, signed (right-hand rule about the axis)
        % - ``.easing`` - easing of the rotation: ``'linear'``, ``'easeIn'``, ``'easeOut'``, ``'easeInOut'``
        % - ``.interpolationOut`` - interpolation of the segment to the next item; ``'orbit'``
        % - ``.easingOut`` - easing of the segment to the next item
        tracks
        % struct array (1 x M) of property tracks, fields:
        %
        % - ``.id`` - property id, e.g. ``'Volume.zSlice'``, ``'Model.materialAlpha:3'``
        % - ``.label`` - name shown in the editor
        % - ``.valueType`` - ``'numeric'``, ``'logical'``, ``'choice'``, ``'color'``, ``'curve'``
        % - ``.enabled`` - ``false`` mutes the track
        % - ``.keys`` - struct array sorted by frame: ``.frame``, ``.value``, ``.interpolationOut``
        %   (``'linear'``, ``'exponential'``, ``'step'``) and ``.easingOut`` (see :attr:`easingModes`)
        %   of the change to the next key
        renderRange = []
        % ``[firstFrame lastFrame]`` of the part of the animation that is played and
        % recorded into a movie; empty = the whole animation. Set it with
        % :meth:`setRenderRange`, read the frames in use with :meth:`playRange`
        datasetInfo = struct()
        % struct with information about the dataset the animation was made for
        % (e.g. ``.filename``, ``.boundingBox``, ``.pixSize``); informative only, used to warn
        % when an animation is loaded for a different dataset
    end

    properties (Constant)
        formatName = 'MIB-animation'
        % value of the ``format`` field of the JSON file
        formatVersion = 1
        % version of the JSON format written by this class
        valueTypes = {'numeric', 'logical', 'choice', 'color', 'curve'}
        % allowed value types of property tracks
        easingModes = {'linear', 'easeIn', 'easeOut', 'easeInOut'}
        % allowed easing modes, as stored in the JSON file
        easingLabels = {'Constant', 'Slow start', 'Slow end', 'Slow start and end'}
        % names of :attr:`easingModes` shown to the user, who sets the *Transition speed* of a
        % segment or rotation (easing is a video-editing term)
        interpolationModes = {'orbit'}
        % allowed camera interpolation modes of a segment
        propertyInterpolationModes = {'linear', 'exponential', 'step'}
        % interpolation modes of property keys; which ones a value type accepts:
        % :meth:`allowedInterpolations`
        rotationAxes = {'cameraUp', 'X', 'Y', 'Z'}
        % allowed rotation axes
    end

    methods
        function obj = AnimationTimeline(noFrames, fps)
            % ANIMATIONTIMELINE - Create an empty timeline.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = core.AnimationTimeline()
            %      obj = core.AnimationTimeline(noFrames, fps)
            %
            % Input Arguments:
            %   - **noFrames** *(optional)* - [numeric] length of the timeline in frames (default: ``240``)
            %   - **fps** *(optional)* - [numeric] frames per second (default: ``24``)

            if nargin >= 1 && ~isempty(noFrames); obj.noFrames = noFrames; end
            if nargin >= 2 && ~isempty(fps); obj.fps = fps; end
            obj.cameraItems = repmat(core.AnimationTimeline.cameraItemTemplate(), 1, 0);
            obj.tracks = repmat(core.AnimationTimeline.trackTemplate(), 1, 0);
        end

        %% ------------------------- camera track -------------------------
        function index = addCameraKey(obj, frame, cameraState)
            % ADDCAMERAKEY - Add a camera key, or update the key already at that frame.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      index = obj.addCameraKey(frame, cameraState)
            %
            % Input Arguments:
            %   - **frame** - [numeric] frame of the key, rounded to an integer ``>= 1``
            %   - **cameraState** - [struct] ``.position``, ``.target``, ``.upVector`` (``[x y z]``)
            %     and ``.zoom``; see :meth:`cameraStateFromViewer`
            %
            % Output Arguments:
            %   - **index** - [numeric] index of the key in :attr:`cameraItems`
            %
            % A key at the end of a rotation block becomes a block-end key: its state is the
            % exit state of the block, ``cameraState`` is not used (see the class description).
            % Adding a key where a block-end key already is changes nothing.
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:overlap`` - the frame is inside a rotation block; a key
            %     there would make the camera jump

            frame = core.AnimationTimeline.checkFrame(frame);
            cameraState = core.AnimationTimeline.checkCameraState(cameraState);

            items = obj.cameraItems;
            if ~isempty(items)
                existing = find([items.frame] == frame & strcmp({items.type}, 'key'), 1);
                if ~isempty(existing)
                    if ~obj.isBlockEndKey(existing)
                        items(existing) = core.AnimationTimeline.setItemState(items(existing), cameraState);
                        obj.cameraItems = items;
                        obj.syncBlockEndKeys();
                    end
                    index = existing;
                    return;
                end
            end

            newKey = core.AnimationTimeline.makeKey(frame, cameraState);
            items = core.AnimationTimeline.sortCameraItems([items, newKey]);
            [isValid, message] = core.AnimationTimeline.validateCameraItems(items);
            if ~isValid
                error('MIB:AnimationTimeline:overlap', 'A camera keyframe cannot be added at frame %d: %s', frame, message);
            end
            obj.cameraItems = items;
            obj.noFrames = max(obj.noFrames, frame);
            index = find([items.frame] == frame & strcmp({items.type}, 'key'), 1);
            obj.syncBlockEndKeys();
        end

        function isEndKey = isBlockEndKey(obj, index)
            % ISBLOCKENDKEY - ``true`` for a camera key at the end of the rotation block before it.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      isEndKey = obj.isBlockEndKey(index)
            %      mask = obj.isBlockEndKey()          % for every camera item
            %
            % Input Arguments:
            %   - **index** *(optional)* - [numeric] index of the camera item
            %
            % Output Arguments:
            %   - **isEndKey** - [logical] see the class description
            isEndKey = core.AnimationTimeline.blockEndKeyMask(obj.cameraItems);
            if nargin > 1; isEndKey = isEndKey(index); end
        end

        function index = addRotation(obj, frame, duration, parameters, entryState)
            % ADDROTATION - Insert a rotation block into the camera track.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      index = obj.addRotation(frame, duration)
            %      index = obj.addRotation(frame, duration, parameters)
            %      index = obj.addRotation(frame, duration, parameters, entryState)
            %
            % The block starts with the camera state the track has at ``frame``. To keep
            % that true for any insertion point:
            %
            % - on an empty track a key with ``entryState`` is added at ``frame`` first;
            % - before the first key, a key holding the first key's state is added at ``frame``;
            % - inside a segment between two items, a key holding the interpolated state at
            %   ``frame`` is added, so the path before the block is unchanged (it inherits
            %   the segment settings of the item before it).
            %
            % With ``ripple`` (default) every item after the insertion point is shifted
            % right by ``duration`` and :attr:`noFrames` grows when needed. Without it the
            % block must fit into the free space.
            %
            % Input Arguments:
            %   - **frame** - [numeric] first frame of the block
            %   - **duration** - [numeric] length of the block in frames, ``>= 1``
            %   - **parameters** *(optional)* - [struct] any of:
            %
            %     - ``.axis`` - ``'cameraUp'`` (default), ``'X'``, ``'Y'``, ``'Z'``
            %     - ``.angle`` - degrees, signed (default: ``360``)
            %     - ``.easing`` - easing of the rotation (default: ``'linear'``)
            %     - ``.interpolationOut``, ``.easingOut`` - settings of the segment after the block
            %     - ``.ripple`` - [logical] shift the following items (default: ``true``)
            %
            %   - **entryState** *(optional)* - [struct] camera state used only when the camera
            %     track is empty
            %
            % Output Arguments:
            %   - **index** - [numeric] index of the new block in :attr:`cameraItems`
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:noEntryState`` - empty camera track and no ``entryState``
            %   - ``MIB:AnimationTimeline:insideBlock`` - ``frame`` is inside another rotation block
            %   - ``MIB:AnimationTimeline:overlap`` - without ripple, the block does not fit

            if nargin < 4 || isempty(parameters); parameters = struct(); end
            if nargin < 5; entryState = []; end
            frame = core.AnimationTimeline.checkFrame(frame);
            duration = core.AnimationTimeline.checkDuration(duration);
            ripple = true;
            if isfield(parameters, 'ripple'); ripple = logical(parameters.ripple); parameters = rmfield(parameters, 'ripple'); end

            block = core.AnimationTimeline.cameraItemTemplate();
            block.type = 'rotation';
            block.frame = frame;
            block.duration = duration;
            block.position = [];
            block.target = [];
            block.upVector = [];
            block.zoom = [];
            block = core.AnimationTimeline.applyItemParameters(block, parameters);

            items = obj.cameraItems;
            if isempty(items)
                if isempty(entryState)
                    error('MIB:AnimationTimeline:noEntryState', ...
                        'There is no camera keyframe yet: a camera view is needed to start the rotation from');
                end
                newItems = [core.AnimationTimeline.makeKey(frame, core.AnimationTimeline.checkCameraState(entryState)), block];
            else
                starts = [items.frame];
                ends = starts + [items.duration];
                isRotation = strcmp({items.type}, 'rotation');
                if any(isRotation & starts < frame & ends > frame)
                    error('MIB:AnimationTimeline:insideBlock', ...
                        'Frame %d is inside another rotation', frame);
                end

                previousIndex = find(ends <= frame, 1, 'last');
                if isempty(previousIndex)
                    % before the first key: hold the first key's state
                    before = core.AnimationTimeline.makeKey(frame, obj.evaluateCamera(frame));
                    after = items;
                else
                    before = items(1:previousIndex);
                    after = items(previousIndex+1:end);
                    if ends(previousIndex) < frame && ~isempty(after)
                        % inside a segment: pin the interpolated state so the path before stays
                        entryKey = core.AnimationTimeline.makeKey(frame, obj.evaluateCamera(frame));
                        entryKey.interpolationOut = items(previousIndex).interpolationOut;
                        entryKey.easingOut = items(previousIndex).easingOut;
                        before = [before, entryKey];
                    end
                end
                if ripple
                    for itemId = 1:numel(after)
                        after(itemId).frame = after(itemId).frame + duration;
                    end
                end
                newItems = [before, block, after];
            end

            [isValid, message] = core.AnimationTimeline.validateCameraItems(newItems);
            if ~isValid
                error('MIB:AnimationTimeline:overlap', 'The rotation does not fit at frame %d: %s', frame, message);
            end
            obj.cameraItems = newItems;
            obj.noFrames = max(obj.noFrames, max([newItems.frame] + [newItems.duration]));
            index = find([newItems.frame] == frame & strcmp({newItems.type}, 'rotation'), 1);
            obj.syncBlockEndKeys();
        end

        function updateCameraKey(obj, index, cameraState)
            % UPDATECAMERAKEY - Replace the camera state of a key.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.updateCameraKey(index, cameraState)
            %
            % Input Arguments:
            %   - **index** - [numeric] index of the key in :attr:`cameraItems`
            %   - **cameraState** - [struct] new camera state, see :meth:`addCameraKey`
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:blockEndKey`` - the key is a block-end key; its view
            %     comes from the rotation

            obj.checkItemIndex(index);
            if ~strcmp(obj.cameraItems(index).type, 'key')
                error('MIB:AnimationTimeline:notKey', 'Camera item %d is not a keyframe', index);
            end
            if obj.isBlockEndKey(index)
                error('MIB:AnimationTimeline:blockEndKey', ['This camera keyframe follows the end of the rotation ' ...
                    'and shows the view the rotation ends with. Move it to a later time to give it its own view.']);
            end
            obj.cameraItems(index) = core.AnimationTimeline.setItemState(obj.cameraItems(index), ...
                core.AnimationTimeline.checkCameraState(cameraState));
            obj.syncBlockEndKeys();
        end

        function setItemParameters(obj, index, parameters)
            % SETITEMPARAMETERS - Change settings of a camera item or of the segment after it.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setItemParameters(index, parameters)
            %
            % Input Arguments:
            %   - **index** - [numeric] index of the item in :attr:`cameraItems`
            %   - **parameters** - [struct] any of ``.interpolationOut``, ``.easingOut`` (any item) and
            %     ``.axis``, ``.angle``, ``.easing`` (rotation blocks only)
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:invalidParameter`` - unknown value
            %   - ``MIB:AnimationTimeline:notRotation`` - rotation settings given for a key

            obj.checkItemIndex(index);
            obj.cameraItems(index) = core.AnimationTimeline.applyItemParameters(obj.cameraItems(index), parameters);
            obj.syncBlockEndKeys();
        end

        function newFrame = moveItem(obj, index, newFrame)
            % MOVEITEM - Move a camera item, clamped between its neighbours.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      newFrame = obj.moveItem(index, newFrame)
            %
            % Items keep their order. A key stays at least one frame after the end of the
            % previous item; a rotation block may touch it. The last item may not end after
            % :attr:`noFrames`. A block-end key may stay where it is; moved later, it becomes
            % an ordinary key with the view the rotation ends with. A key is never attached
            % to a block end by moving it, so its own view is not lost. A rotation block
            % takes its block-end key along.
            %
            % Input Arguments:
            %   - **index** - [numeric] index of the item in :attr:`cameraItems`
            %   - **newFrame** - [numeric] requested frame
            %
            % Output Arguments:
            %   - **newFrame** - [numeric] frame the item was placed at

            obj.checkItemIndex(index);
            item = obj.cameraItems(index);
            hasEndKey = strcmp(item.type, 'rotation') && index < numel(obj.cameraItems) && obj.isBlockEndKey(index + 1);
            [lowerFrame, upperFrame] = obj.itemFrameLimits(index, item.duration);
            if lowerFrame > upperFrame
                newFrame = item.frame;   % no room to move
                return;
            end
            newFrame = min(max(round(newFrame), lowerFrame), upperFrame);
            obj.cameraItems(index).frame = newFrame;
            if hasEndKey; obj.cameraItems(index + 1).frame = newFrame + item.duration; end
            obj.syncBlockEndKeys();
        end

        function newDuration = resizeBlock(obj, index, newDuration)
            % RESIZEBLOCK - Change the duration of a rotation block, clamped to the free space after it.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      newDuration = obj.resizeBlock(index, newDuration)
            %
            % Input Arguments:
            %   - **index** - [numeric] index of the rotation block
            %   - **newDuration** - [numeric] requested duration in frames
            %
            % Output Arguments:
            %   - **newDuration** - [numeric] duration that was set
            %
            % A block-end key moves with the end of the block.

            obj.checkItemIndex(index);
            item = obj.cameraItems(index);
            if ~strcmp(item.type, 'rotation')
                error('MIB:AnimationTimeline:notRotation', 'Camera item %d is not a rotation', index);
            end
            noItems = numel(obj.cameraItems);
            hasEndKey = index < noItems && obj.isBlockEndKey(index + 1);
            nextIndex = index + 1 + hasEndKey;
            if nextIndex <= noItems
                nextItem = obj.cameraItems(nextIndex);
                maxEnd = nextItem.frame - ~strcmp(nextItem.type, 'rotation');
            else
                maxEnd = obj.noFrames;
            end
            newDuration = min(max(round(newDuration), 1), max(1, maxEnd - item.frame));
            obj.cameraItems(index).duration = newDuration;
            if hasEndKey; obj.cameraItems(index + 1).frame = item.frame + newDuration; end
            obj.syncBlockEndKeys();
        end

        function removeItem(obj, index)
            % REMOVEITEM - Remove a camera item.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.removeItem(index)
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:entryKeyRequired`` - the first key cannot be removed
            %     while a rotation block follows it; the block would have no entry state

            obj.checkItemIndex(index);
            items = obj.cameraItems;
            items(index) = [];
            [isValid, message] = core.AnimationTimeline.validateCameraItems(items);
            if ~isValid
                error('MIB:AnimationTimeline:entryKeyRequired', 'This camera item cannot be removed: %s', message);
            end
            obj.cameraItems = items;
            obj.syncBlockEndKeys();
        end

        function clearCamera(obj)
            % CLEARCAMERA - Remove all camera items.
            obj.cameraItems = repmat(core.AnimationTimeline.cameraItemTemplate(), 1, 0);
        end

        function state = evaluateCamera(obj, frame)
            % EVALUATECAMERA - Camera state at a frame.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      state = obj.evaluateCamera(frame)
            %
            % Input Arguments:
            %   - **frame** - [numeric] frame; may be fractional
            %
            % Output Arguments:
            %   - **state** - [struct] ``.position``, ``.target``, ``.upVector``, ``.zoom``;
            %     ``[]`` when the camera track is empty (the camera is not animated)

            items = obj.cameraItems;
            if isempty(items); state = []; return; end
            [entries, exits] = obj.cameraAnchors();
            starts = [items.frame];
            ends = starts + [items.duration];

            if frame <= starts(1)
                state = entries(1);
                return;
            end
            noItems = numel(items);
            for itemId = 1:noItems
                if frame >= starts(itemId) && frame <= ends(itemId)
                    if strcmp(items(itemId).type, 'rotation')
                        fraction = core.AnimationTimeline.applyEasing((frame - starts(itemId)) / items(itemId).duration, items(itemId).easing);
                        state = core.AnimationTimeline.rotateState(entries(itemId), ...
                            core.AnimationTimeline.rotationAxisVector(items(itemId).axis, entries(itemId)), ...
                            items(itemId).angle * fraction);
                    else
                        state = entries(itemId);
                    end
                    return;
                end
                if itemId < noItems && frame > ends(itemId) && frame < starts(itemId+1)
                    fraction = (frame - ends(itemId)) / (starts(itemId+1) - ends(itemId));
                    fraction = core.AnimationTimeline.applyEasing(fraction, items(itemId).easingOut);
                    state = core.AnimationTimeline.interpolateCamera(exits(itemId), entries(itemId+1), ...
                        fraction, items(itemId).interpolationOut);
                    return;
                end
            end
            state = exits(noItems);
        end

        function [entries, exits] = cameraAnchors(obj)
            % CAMERAANCHORS - Entry and exit camera states of every camera item.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      [entries, exits] = obj.cameraAnchors()
            %
            % Output Arguments:
            %   - **entries** - [struct array] camera state at the start of each item
            %   - **exits** - [struct array] camera state at the end of each item; for a rotation
            %     block, the entry rotated by the full ``angle``

            items = obj.cameraItems;
            noItems = numel(items);
            if noItems == 0
                entries = struct('position', {}, 'target', {}, 'upVector', {}, 'zoom', {});
                exits = entries;
                return;
            end
            if ~strcmp(items(1).type, 'key')
                error('MIB:AnimationTimeline:entryKeyRequired', 'The camera path must start with a keyframe');
            end
            entries = repmat(core.AnimationTimeline.itemState(items(1)), 1, noItems);
            exits = entries;
            isEndKey = core.AnimationTimeline.blockEndKeyMask(items);
            for itemId = 1:noItems
                if isEndKey(itemId)
                    % block-end key: the view the rotation before it ends with
                    entries(itemId) = exits(itemId-1);
                    exits(itemId) = entries(itemId);
                elseif strcmp(items(itemId).type, 'key')
                    entries(itemId) = core.AnimationTimeline.itemState(items(itemId));
                    exits(itemId) = entries(itemId);
                else
                    entries(itemId) = exits(itemId-1);
                    exits(itemId) = core.AnimationTimeline.rotateState(entries(itemId), ...
                        core.AnimationTimeline.rotationAxisVector(items(itemId).axis, entries(itemId)), ...
                        items(itemId).angle);
                end
            end
        end

        %% ------------------------- property tracks -------------------------
        function index = setKey(obj, trackId, frame, value, valueType, label)
            % SETKEY - Set the value of a property track at a frame; creates the track when needed.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      index = obj.setKey(trackId, frame, value)                     % existing track
            %      index = obj.setKey(trackId, frame, value, valueType)          % new track
            %      index = obj.setKey(trackId, frame, value, valueType, label)
            %
            % A key already at ``frame`` gets the new value. A new key gets the default
            % interpolation of the type: ``'linear'`` for numeric, color and curve,
            % ``'step'`` for logical and choice.
            %
            % Input Arguments:
            %   - **trackId** - [char] property id, e.g. ``'Volume.zSlice'``
            %   - **frame** - [numeric] frame of the key
            %   - **value** - value of the key:
            %
            %     - numeric: real finite scalar
            %     - logical: scalar
            %     - choice: char or string
            %     - color: ``[r g b]`` in ``[0..1]``
            %     - curve: struct with ``.x`` and ``.y`` vectors in ``[0..1]`` (alpha curve)
            %
            %   - **valueType** *(optional)* - [char] one of :attr:`valueTypes`; required for a new track
            %   - **label** *(optional)* - [char] name shown in the editor (default: ``trackId``)
            %
            % Output Arguments:
            %   - **index** - [numeric] index of the track in :attr:`tracks`
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:newTrackNeedsType`` - unknown track and no ``valueType``
            %   - ``MIB:AnimationTimeline:invalidValue`` - the value does not fit the type

            frame = core.AnimationTimeline.checkFrame(frame);
            index = obj.trackIndex(trackId);
            if isempty(index)
                if nargin < 5 || isempty(valueType)
                    error('MIB:AnimationTimeline:newTrackNeedsType', ...
                        'Property "%s" is not animated yet; its value type is needed to add it', trackId);
                end
                if ~ismember(valueType, core.AnimationTimeline.valueTypes)
                    error('MIB:AnimationTimeline:invalidParameter', 'Unknown value type "%s"', valueType);
                end
                if nargin < 6 || isempty(label); label = trackId; end
                newTrack = core.AnimationTimeline.trackTemplate();
                newTrack.id = char(trackId);
                newTrack.label = char(label);
                newTrack.valueType = char(valueType);
                obj.tracks(end+1) = newTrack;
                index = numel(obj.tracks);
            end

            trackType = obj.tracks(index).valueType;
            value = core.AnimationTimeline.normalizeValue(value, trackType);
            keys = obj.tracks(index).keys;
            keyIndex = [];
            if ~isempty(keys); keyIndex = find([keys.frame] == frame, 1); end
            if ~isempty(keyIndex)
                keys(keyIndex).value = value;
            else
                newKey = core.AnimationTimeline.keyTemplate();
                newKey.frame = frame;
                newKey.value = value;
                newKey.interpolationOut = core.AnimationTimeline.defaultInterpolation(trackType);
                keys(end+1) = newKey;
                [~, order] = sort([keys.frame]);
                keys = keys(order);
            end
            obj.tracks(index).keys = keys;
            obj.noFrames = max(obj.noFrames, frame);
        end

        function newFrame = moveKey(obj, trackId, keyIndex, newFrame)
            % MOVEKEY - Move a key of a property track, clamped between its neighbours.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      newFrame = obj.moveKey(trackId, keyIndex, newFrame)
            %
            % Output Arguments:
            %   - **newFrame** - [numeric] frame the key was placed at

            index = obj.requireTrack(trackId);
            keys = obj.tracks(index).keys;
            obj.checkKeyIndex(keys, keyIndex);
            lowerFrame = 1;
            upperFrame = obj.noFrames;
            if keyIndex > 1; lowerFrame = keys(keyIndex-1).frame + 1; end
            if keyIndex < numel(keys); upperFrame = keys(keyIndex+1).frame - 1; end
            newFrame = min(max(round(newFrame), lowerFrame), upperFrame);
            obj.tracks(index).keys(keyIndex).frame = newFrame;
        end

        function removeKey(obj, trackId, keyIndex)
            % REMOVEKEY - Remove a key of a property track; the track itself stays.
            index = obj.requireTrack(trackId);
            obj.checkKeyIndex(obj.tracks(index).keys, keyIndex);
            obj.tracks(index).keys(keyIndex) = [];
        end

        function setKeyInterpolation(obj, trackId, keyIndex, mode)
            % SETKEYINTERPOLATION - Interpolation from a key to the next one.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setKeyInterpolation(trackId, keyIndex, mode)
            %
            % Input Arguments:
            %   - **mode** - [char] one of :meth:`allowedInterpolations` for the type of the
            %     track: ``'linear'``, ``'exponential'`` (numeric only) or ``'step'``; logical
            %     and choice tracks accept ``'step'`` only
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:invalidParameter`` - unknown mode, or ``'exponential'``
            %     for a track that is not numeric
            %   - ``MIB:AnimationTimeline:stepOnly`` - anything but ``'step'`` for a logical or
            %     choice track

            index = obj.requireTrack(trackId);
            obj.checkKeyIndex(obj.tracks(index).keys, keyIndex);
            valueType = obj.tracks(index).valueType;
            if ~ismember(mode, core.AnimationTimeline.propertyInterpolationModes)
                error('MIB:AnimationTimeline:invalidParameter', 'Unknown interpolation "%s"', mode);
            end
            if ~strcmp(mode, 'step') && ~core.AnimationTimeline.isInterpolatable(valueType)
                error('MIB:AnimationTimeline:stepOnly', 'Values of type "%s" can only change in steps', valueType);
            end
            if ~ismember(mode, core.AnimationTimeline.allowedInterpolations(valueType))
                error('MIB:AnimationTimeline:invalidParameter', 'Interpolation "%s" is not available for values of type "%s"', ...
                    mode, valueType);
            end
            obj.tracks(index).keys(keyIndex).interpolationOut = char(mode);
        end

        function setKeyEasing(obj, trackId, keyIndex, mode)
            % SETKEYEASING - Easing of the change from a key to the next one.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setKeyEasing(trackId, keyIndex, mode)
            %
            % The easing reshapes the time between the two keys (as for camera segments);
            % it has no effect with ``'step'`` interpolation.
            %
            % Input Arguments:
            %   - **mode** - [char] one of :attr:`easingModes`

            index = obj.requireTrack(trackId);
            obj.checkKeyIndex(obj.tracks(index).keys, keyIndex);
            if ~ismember(mode, core.AnimationTimeline.easingModes)
                error('MIB:AnimationTimeline:invalidParameter', 'Unknown easing "%s"', mode);
            end
            obj.tracks(index).keys(keyIndex).easingOut = char(mode);
        end

        function setTrackEnabled(obj, trackId, enabled)
            % SETTRACKENABLED - Mute (``false``) or unmute (``true``) a property track.
            index = obj.requireTrack(trackId);
            obj.tracks(index).enabled = logical(enabled);
        end

        function removeTrack(obj, trackId)
            % REMOVETRACK - Remove a property track with all its keys.
            index = obj.requireTrack(trackId);
            obj.tracks(index) = [];
        end

        function clearTracks(obj)
            % CLEARTRACKS - Remove all property tracks.
            obj.tracks = repmat(core.AnimationTimeline.trackTemplate(), 1, 0);
        end

        function index = trackIndex(obj, trackId)
            % TRACKINDEX - Index of a track in :attr:`tracks`, ``[]`` when there is none.
            if isempty(obj.tracks)
                index = [];
            else
                index = find(strcmp({obj.tracks.id}, trackId), 1);
            end
        end

        function values = evaluateTracks(obj, frame)
            % EVALUATETRACKS - Values of all enabled, non-empty property tracks at a frame.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      values = obj.evaluateTracks(frame)
            %
            % Input Arguments:
            %   - **frame** - [numeric] frame; may be fractional
            %
            % Output Arguments:
            %   - **values** - [struct array] ``.id``, ``.valueType``, ``.value``; muted tracks and
            %     tracks without keys are not listed

            values = struct('id', {}, 'valueType', {}, 'value', {});
            for trackId = 1:numel(obj.tracks)
                track = obj.tracks(trackId);
                if ~track.enabled || isempty(track.keys); continue; end
                trackFrames = [track.keys.frame];
                if frame <= trackFrames(1)
                    value = track.keys(1).value;
                elseif frame >= trackFrames(end)
                    value = track.keys(end).value;
                else
                    leftKey = find(trackFrames <= frame, 1, 'last');
                    if trackFrames(leftKey) == frame || strcmp(track.keys(leftKey).interpolationOut, 'step') ...
                            || ~core.AnimationTimeline.isInterpolatable(track.valueType)
                        value = track.keys(leftKey).value;
                    else
                        fraction = (frame - trackFrames(leftKey)) / (trackFrames(leftKey+1) - trackFrames(leftKey));
                        fraction = core.AnimationTimeline.applyEasing(fraction, track.keys(leftKey).easingOut);
                        value = core.AnimationTimeline.interpolateValue(track.keys(leftKey).value, ...
                            track.keys(leftKey+1).value, fraction, track.valueType, track.keys(leftKey).interpolationOut);
                    end
                end
                values(end+1).id = track.id; %#ok<AGROW>
                values(end).valueType = track.valueType;
                values(end).value = value;
            end
        end

        %% ------------------------- timeline -------------------------
        function frames = keyFrames(obj)
            % KEYFRAMES - Sorted frames of all keys and block edges, for previous/next key navigation.
            frames = [];
            if ~isempty(obj.cameraItems)
                frames = [obj.cameraItems.frame, [obj.cameraItems.frame] + [obj.cameraItems.duration]];
            end
            for trackId = 1:numel(obj.tracks)
                if ~isempty(obj.tracks(trackId).keys)
                    frames = [frames, obj.tracks(trackId).keys.frame]; %#ok<AGROW>
                end
            end
            frames = unique(frames);
        end

        function lastFrame = lastUsedFrame(obj)
            % LASTUSEDFRAME - Last frame occupied by a camera item or a key; ``0`` for an empty timeline.
            lastFrame = 0;
            if ~isempty(obj.cameraItems)
                lastFrame = max([obj.cameraItems.frame] + [obj.cameraItems.duration]);
            end
            for trackId = 1:numel(obj.tracks)
                if ~isempty(obj.tracks(trackId).keys)
                    lastFrame = max([lastFrame, obj.tracks(trackId).keys.frame]);
                end
            end
        end

        function setNoFrames(obj, noFrames, cutItems)
            % SETNOFRAMES - Change the length of the timeline.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setNoFrames(noFrames)
            %      obj.setNoFrames(noFrames, cutItems)
            %
            % Input Arguments:
            %   - **noFrames** - [numeric] new length in frames
            %   - **cutItems** *(optional)* - [logical] remove the camera items ending after
            %     ``noFrames`` and the keys after it (default: ``false``)
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:itemsBeyondEnd`` - items end after ``noFrames`` and
            %     ``cutItems`` is ``false``

            if nargin < 3; cutItems = false; end
            noFrames = core.AnimationTimeline.checkFrame(noFrames);
            if obj.lastUsedFrame() > noFrames
                if ~cutItems
                    error('MIB:AnimationTimeline:itemsBeyondEnd', ...
                        'Keyframes or rotations end after frame %d; shorten them first or cut them', noFrames);
                end
                if ~isempty(obj.cameraItems)
                    obj.cameraItems([obj.cameraItems.frame] + [obj.cameraItems.duration] > noFrames) = [];
                end
                for trackId = 1:numel(obj.tracks)
                    if ~isempty(obj.tracks(trackId).keys)
                        obj.tracks(trackId).keys([obj.tracks(trackId).keys.frame] > noFrames) = [];
                    end
                end
            end
            obj.noFrames = noFrames;
            if ~isempty(obj.renderRange)
                obj.setRenderRange(min(obj.renderRange(1), noFrames), min(obj.renderRange(2), noFrames));
            end
        end

        function setRenderRange(obj, firstFrame, lastFrame)
            % SETRENDERRANGE - Set the part of the animation that is played and recorded into a movie.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.setRenderRange(firstFrame, lastFrame)
            %      obj.setRenderRange([], [])     % the whole animation
            %
            % ``lastFrame`` is clamped to :attr:`noFrames`. A range covering the whole
            % animation is stored as empty, so that it follows when the animation gets longer.
            %
            % Input Arguments:
            %   - **firstFrame** - [numeric] first frame of the range
            %   - **lastFrame** - [numeric] last frame of the range, ``>= firstFrame``
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:invalidParameter`` - the range ends before it starts

            if isempty(firstFrame) && isempty(lastFrame)
                obj.renderRange = [];
                return;
            end
            firstFrame = core.AnimationTimeline.checkFrame(firstFrame);
            lastFrame = core.AnimationTimeline.checkFrame(lastFrame);
            if lastFrame < firstFrame
                error('MIB:AnimationTimeline:invalidParameter', 'The range must not end (frame %d) before it starts (frame %d)', ...
                    lastFrame, firstFrame);
            end
            lastFrame = min(lastFrame, obj.noFrames);
            firstFrame = min(firstFrame, lastFrame);
            if firstFrame == 1 && lastFrame == obj.noFrames
                obj.renderRange = [];
            else
                obj.renderRange = [firstFrame, lastFrame];
            end
        end

        function range = playRange(obj)
            % PLAYRANGE - ``[firstFrame lastFrame]`` played and recorded: :attr:`renderRange`, or the whole animation.
            if isempty(obj.renderRange)
                range = [1, obj.noFrames];
            else
                range = min(obj.renderRange, obj.noFrames);
            end
        end

        function seconds = frameToTime(obj, frame)
            % FRAMETOTIME - Time of a frame in seconds; frame 1 is at 0 s.
            seconds = (frame - 1) / obj.fps;
        end

        function frame = timeToFrame(obj, seconds)
            % TIMETOFRAME - Frame shown at a time in seconds (the nearest one), ``>= 1``.
            frame = max(1, round(seconds * obj.fps) + 1);
        end

        function changeFps(obj, newFps)
            % CHANGEFPS - Change the frames per second, keeping the time of every key.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.changeFps(newFps)
            %
            % The timeline is defined in seconds: frame ``f`` is shown at
            % ``(f - 1) / fps`` seconds. Every camera item, block end and property key is
            % moved to the frame nearest to its old time at the new rate
            % (``round((f - 1) * newFps / fps) + 1``), and :attr:`noFrames` is scaled the same
            % way, so the animation keeps its length in seconds. A rotation block keeps at
            % least one frame. Nothing is changed when the new rate is too low to keep the
            % items apart.
            %
            % Input Arguments:
            %   - **newFps** - [numeric] new frames per second, ``> 0``
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:invalidParameter`` - not a positive finite number
            %   - ``MIB:AnimationTimeline:fpsCollision`` - at the new rate two camera items would
            %     overlap, or two keys of a track would fall onto the same frame

            if ~(isnumeric(newFps) && isscalar(newFps) && isfinite(newFps) && newFps > 0)
                error('MIB:AnimationTimeline:invalidParameter', 'Frames per second must be a positive number');
            end
            ratio = newFps / obj.fps;
            toNewFrame = @(frame) round((frame - 1) * ratio) + 1;

            items = obj.cameraItems;
            isEndKey = core.AnimationTimeline.blockEndKeyMask(items);
            for itemId = 1:numel(items)
                newEnd = toNewFrame(items(itemId).frame + items(itemId).duration);
                items(itemId).frame = toNewFrame(items(itemId).frame);
                if strcmp(items(itemId).type, 'rotation')
                    items(itemId).duration = max(1, newEnd - items(itemId).frame);
                elseif isEndKey(itemId)
                    items(itemId).frame = items(itemId-1).frame + items(itemId-1).duration;   % stays on the block end
                end
            end
            [isValid, message] = core.AnimationTimeline.validateCameraItems(items);
            if ~isValid
                error('MIB:AnimationTimeline:fpsCollision', ...
                    'At %g frames per second the camera keyframes and rotations would overlap: %s', newFps, message);
            end

            trackList = obj.tracks;
            for trackId = 1:numel(trackList)
                if isempty(trackList(trackId).keys); continue; end
                newFrames = toNewFrame([trackList(trackId).keys.frame]);
                if numel(unique(newFrames)) < numel(newFrames)
                    error('MIB:AnimationTimeline:fpsCollision', ...
                        'At %g frames per second keyframes of "%s" would fall onto the same frame', ...
                        newFps, trackList(trackId).label);
                end
                for keyId = 1:numel(newFrames)
                    trackList(trackId).keys(keyId).frame = newFrames(keyId);
                end
            end

            obj.cameraItems = items;
            obj.syncBlockEndKeys();
            obj.tracks = trackList;
            obj.fps = newFps;
            obj.noFrames = max([round(obj.noFrames * ratio), 1, obj.lastUsedFrame()]);
            if ~isempty(obj.renderRange)
                % the range ends at the end of its last frame, at lastFrame / fps seconds
                newFirst = toNewFrame(obj.renderRange(1));
                obj.setRenderRange(newFirst, max(newFirst, round(obj.renderRange(2) * ratio)));
            end
        end

        %% ------------------------- serialization -------------------------
        function documentStruct = toStruct(obj)
            % TOSTRUCT - The timeline as a plain struct, ready for ``jsonencode`` or the preferences.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      documentStruct = obj.toStruct()
            %
            % Lists are stored as cell arrays of structs, so a list with one element is
            % still written as a JSON array. Keys carry only the camera fields, rotation
            % blocks only the rotation fields.
            %
            % Output Arguments:
            %   - **documentStruct** - [struct] ``.format``, ``.version``, ``.fps``, ``.noFrames``,
            %     ``.renderRange`` (``[]`` = whole animation), ``.datasetInfo``, ``.camera`` (cell),
            %     ``.tracks`` (cell)

            documentStruct.format = core.AnimationTimeline.formatName;
            documentStruct.version = core.AnimationTimeline.formatVersion;
            documentStruct.fps = obj.fps;
            documentStruct.noFrames = obj.noFrames;
            documentStruct.renderRange = obj.renderRange;
            documentStruct.datasetInfo = obj.datasetInfo;

            camera = cell(1, numel(obj.cameraItems));
            for itemId = 1:numel(obj.cameraItems)
                item = obj.cameraItems(itemId);
                if strcmp(item.type, 'key')
                    camera{itemId} = struct('type', 'key', 'frame', item.frame, ...
                        'position', item.position, 'target', item.target, 'upVector', item.upVector, ...
                        'zoom', item.zoom, 'interpolationOut', item.interpolationOut, 'easingOut', item.easingOut);
                else
                    camera{itemId} = struct('type', 'rotation', 'frame', item.frame, 'duration', item.duration, ...
                        'axis', item.axis, 'angle', item.angle, 'easing', item.easing, ...
                        'interpolationOut', item.interpolationOut, 'easingOut', item.easingOut);
                end
            end
            documentStruct.camera = camera;

            trackList = cell(1, numel(obj.tracks));
            for trackId = 1:numel(obj.tracks)
                track = obj.tracks(trackId);
                keys = cell(1, numel(track.keys));
                for keyId = 1:numel(track.keys)
                    keys{keyId} = struct('frame', track.keys(keyId).frame, ...
                        'value', {track.keys(keyId).value}, ...
                        'interpolationOut', track.keys(keyId).interpolationOut, ...
                        'easingOut', track.keys(keyId).easingOut);
                end
                trackList{trackId} = struct('id', track.id, 'label', track.label, ...
                    'valueType', track.valueType, 'enabled', track.enabled, 'keys', {keys});
            end
            documentStruct.tracks = trackList;
        end

        function saveJson(obj, filename)
            % SAVEJSON - Save the timeline to a JSON file.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj.saveJson(filename)
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:cannotWrite`` - the file cannot be opened for writing

            jsonText = jsonencode(obj.toStruct(), 'PrettyPrint', true);
            fileId = fopen(filename, 'w', 'n', 'UTF-8');
            if fileId < 0
                error('MIB:AnimationTimeline:cannotWrite', 'Cannot write the animation file:\n%s', filename);
            end
            closeFile = onCleanup(@() fclose(fileId));
            fprintf(fileId, '%s', jsonText);
        end
    end

    methods (Static)
        function obj = fromStruct(documentStruct)
            % FROMSTRUCT - Build a timeline from :meth:`toStruct` output or decoded JSON.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = core.AnimationTimeline.fromStruct(documentStruct)
            %
            % Accepts both the cell lists of :meth:`toStruct` and what ``jsondecode``
            % makes of them (struct arrays or cells, column vectors). Missing optional
            % fields get their defaults; fields this version does not know are ignored.
            % A ``version`` newer than :attr:`formatVersion` gives a warning.
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:unknownFormat`` - not an MIB animation
            %   - ``MIB:AnimationTimeline:invalidCamera`` - the camera items overlap or do not start with a key
            %   - ``MIB:AnimationTimeline:invalidValue`` - a key value does not fit its track type

            if ~isstruct(documentStruct) || ~isfield(documentStruct, 'format') ...
                    || ~strcmp(documentStruct.format, core.AnimationTimeline.formatName)
                error('MIB:AnimationTimeline:unknownFormat', 'This is not an MIB animation (format "%s" expected)', ...
                    core.AnimationTimeline.formatName);
            end
            if isfield(documentStruct, 'version') && documentStruct.version > core.AnimationTimeline.formatVersion
                warning('MIB:AnimationTimeline:newerVersion', ...
                    'The animation was saved by a newer MIB (format version %d); unknown settings are ignored', documentStruct.version);
            end

            obj = core.AnimationTimeline();
            if isfield(documentStruct, 'noFrames'); obj.noFrames = documentStruct.noFrames; end
            if isfield(documentStruct, 'fps'); obj.fps = documentStruct.fps; end
            if isfield(documentStruct, 'datasetInfo') && isstruct(documentStruct.datasetInfo)
                obj.datasetInfo = documentStruct.datasetInfo;
                if isfield(obj.datasetInfo, 'boundingBox')
                    obj.datasetInfo.boundingBox = double(obj.datasetInfo.boundingBox(:)');
                end
            end

            % camera items
            cameraList = {};
            if isfield(documentStruct, 'camera'); cameraList = core.AnimationTimeline.asCellOfStructs(documentStruct.camera); end
            items = repmat(core.AnimationTimeline.cameraItemTemplate(), 1, numel(cameraList));
            for itemId = 1:numel(cameraList)
                source = cameraList{itemId};
                item = core.AnimationTimeline.cameraItemTemplate();
                item.type = char(source.type);
                item.frame = double(source.frame);
                switch item.type
                    case 'key'
                        state.position = source.position;
                        state.target = source.target;
                        state.upVector = source.upVector;
                        state.zoom = 1;
                        if isfield(source, 'zoom'); state.zoom = source.zoom; end
                        item = core.AnimationTimeline.setItemState(item, core.AnimationTimeline.checkCameraState(state));
                        parameters = struct();
                    case 'rotation'
                        item.duration = core.AnimationTimeline.checkDuration(source.duration);
                        item.position = [];
                        item.target = [];
                        item.upVector = [];
                        item.zoom = [];
                        parameters = core.AnimationTimeline.copyFields(source, {'axis', 'angle', 'easing'});
                    otherwise
                        error('MIB:AnimationTimeline:invalidCamera', 'Unknown camera item type "%s"', item.type);
                end
                parameters = core.AnimationTimeline.copyFields(source, {'interpolationOut', 'easingOut'}, parameters);
                items(itemId) = core.AnimationTimeline.applyItemParameters(item, parameters);
            end
            items = core.AnimationTimeline.sortCameraItems(items);
            [isValid, message] = core.AnimationTimeline.validateCameraItems(items);
            if ~isValid
                error('MIB:AnimationTimeline:invalidCamera', 'The camera path is not valid: %s', message);
            end
            obj.cameraItems = items;
            obj.syncBlockEndKeys();

            % property tracks
            trackList = {};
            if isfield(documentStruct, 'tracks'); trackList = core.AnimationTimeline.asCellOfStructs(documentStruct.tracks); end
            for trackId = 1:numel(trackList)
                source = trackList{trackId};
                trackName = char(source.id);
                if ~isempty(obj.trackIndex(trackName))
                    error('MIB:AnimationTimeline:invalidParameter', 'Property "%s" is listed twice', trackName);
                end
                if ~ismember(source.valueType, core.AnimationTimeline.valueTypes)
                    error('MIB:AnimationTimeline:invalidParameter', 'Unknown value type "%s" of property "%s"', source.valueType, trackName);
                end
                track = core.AnimationTimeline.trackTemplate();
                track.id = trackName;
                track.label = trackName;
                if isfield(source, 'label'); track.label = char(source.label); end
                track.valueType = char(source.valueType);
                if isfield(source, 'enabled'); track.enabled = logical(source.enabled); end

                keyList = {};
                if isfield(source, 'keys'); keyList = core.AnimationTimeline.asCellOfStructs(source.keys); end
                keys = repmat(core.AnimationTimeline.keyTemplate(), 1, numel(keyList));
                for keyId = 1:numel(keyList)
                    keys(keyId).frame = core.AnimationTimeline.checkFrame(keyList{keyId}.frame);
                    keys(keyId).value = core.AnimationTimeline.normalizeValue(keyList{keyId}.value, track.valueType);
                    keys(keyId).interpolationOut = core.AnimationTimeline.defaultInterpolation(track.valueType);
                    if isfield(keyList{keyId}, 'interpolationOut') ...
                            && ismember(keyList{keyId}.interpolationOut, core.AnimationTimeline.allowedInterpolations(track.valueType))
                        keys(keyId).interpolationOut = char(keyList{keyId}.interpolationOut);
                    end
                    if isfield(keyList{keyId}, 'easingOut') && ismember(keyList{keyId}.easingOut, core.AnimationTimeline.easingModes)
                        keys(keyId).easingOut = char(keyList{keyId}.easingOut);
                    end
                end
                if ~isempty(keys)
                    [~, order] = sort([keys.frame]);
                    keys = keys(order);
                end
                track.keys = keys;
                obj.tracks(end+1) = track;
            end
            obj.noFrames = max(obj.noFrames, obj.lastUsedFrame());
            if isfield(documentStruct, 'renderRange') && numel(documentStruct.renderRange) == 2
                obj.setRenderRange(documentStruct.renderRange(1), documentStruct.renderRange(2));
            end
        end

        function obj = loadJson(filename)
            % LOADJSON - Load a timeline from a JSON file written by :meth:`saveJson`.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = core.AnimationTimeline.loadJson(filename)
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:invalidJson`` - the file is not valid JSON
            %   - errors of :meth:`fromStruct`

            jsonText = fileread(filename);
            try
                documentStruct = jsondecode(jsonText);
            catch err
                error('MIB:AnimationTimeline:invalidJson', 'The animation file is not valid JSON:\n%s\n\n%s', filename, err.message);
            end
            obj = core.AnimationTimeline.fromStruct(documentStruct);
        end

        function obj = importLegacyAnimation(filename, noFrames)
            % IMPORTLEGACYANIMATION - Convert an old ``.animation`` file (MIB before the animation editor).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      obj = core.AnimationTimeline.importLegacyAnimation(filename, noFrames)
            %
            % The old files are MAT files with ``animPath.CameraPosition``,
            % ``.CameraUpVector`` and ``.CameraTarget`` (``[key, xyz]``) and no timing.
            % The keys are spread evenly over ``noFrames`` with zoom ``1``. The camera path
            % differs from the old one: the old code used a Cartesian spline along the
            % camera distance, the timeline interpolates by orbiting the target.
            %
            % Input Arguments:
            %   - **filename** - [char] full name of the ``.animation`` file
            %   - **noFrames** - [numeric] length of the new timeline; raised to the number of keys
            %     when smaller
            %
            % Errors:
            %   - ``MIB:AnimationTimeline:legacyFormat`` - the file has no ``animPath`` with camera positions

            fileContent = load(filename, '-mat');
            if ~isfield(fileContent, 'animPath') || ~isfield(fileContent.animPath, 'CameraPosition') ...
                    || isempty(fileContent.animPath.CameraPosition)
                error('MIB:AnimationTimeline:legacyFormat', 'The file has no animation path:\n%s', filename);
            end
            animPath = fileContent.animPath;
            noKeys = size(animPath.CameraPosition, 1);
            noFrames = max(round(noFrames), noKeys);
            obj = core.AnimationTimeline(noFrames);
            if noKeys == 1
                frames = 1;
            else
                frames = round(linspace(1, noFrames, noKeys));
            end
            for keyId = 1:noKeys
                state.position = animPath.CameraPosition(keyId, :);
                state.target = [0 0 0];
                if isfield(animPath, 'CameraTarget') && size(animPath.CameraTarget, 1) >= keyId
                    state.target = animPath.CameraTarget(keyId, :);
                end
                state.upVector = [0 0 1];
                if isfield(animPath, 'CameraUpVector') && size(animPath.CameraUpVector, 1) >= keyId
                    state.upVector = animPath.CameraUpVector(keyId, :);
                end
                state.zoom = 1;
                obj.addCameraKey(frames(keyId), state);
            end
        end

        function modes = allowedInterpolations(valueType)
            % ALLOWEDINTERPOLATIONS - Interpolation modes a property value type accepts.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      modes = core.AnimationTimeline.allowedInterpolations(valueType)
            %
            % Numeric: ``'linear'``, ``'exponential'``, ``'step'``; color and curve:
            % ``'linear'``, ``'step'``; logical and choice: ``'step'``.
            %
            % Input Arguments:
            %   - **valueType** - [char] one of :attr:`valueTypes`
            %
            % Output Arguments:
            %   - **modes** - [cell] in the order of :attr:`propertyInterpolationModes`
            switch valueType
                case 'numeric'
                    modes = core.AnimationTimeline.propertyInterpolationModes;
                case {'color', 'curve'}
                    modes = {'linear', 'step'};
                otherwise
                    modes = {'step'};
            end
        end

        function state = cameraStateFromViewer(viewer)
            % CAMERASTATEFROMVIEWER - Camera state of a ``viewer3d`` (or any object/struct with the same properties).
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      state = core.AnimationTimeline.cameraStateFromViewer(viewer)
            %
            % Output Arguments:
            %   - **state** - [struct] ``.position``, ``.target``, ``.upVector`` (``CameraPosition``,
            %     ``CameraTarget``, ``CameraUpVector``) and ``.zoom`` (``CameraZoom``), as double rows

            state.position = double(viewer.CameraPosition(:)');
            state.target = double(viewer.CameraTarget(:)');
            state.upVector = double(viewer.CameraUpVector(:)');
            state.zoom = double(viewer.CameraZoom);
        end

        function state = interpolateCamera(state0, state1, fraction, mode)
            % INTERPOLATECAMERA - Camera state between two states.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      state = core.AnimationTimeline.interpolateCamera(state0, state1, fraction)
            %      state = core.AnimationTimeline.interpolateCamera(state0, state1, fraction, mode)
            %
            % ``'orbit'`` (the only mode so far) moves the camera around the target instead
            % of along a straight line, so keys on opposite sides of the volume do not make
            % the camera fly through it:
            %
            % - target: linear;
            % - distance camera - target: geometric, ``r0^(1-s) * r1^s``, so a dolly in or out
            %   looks even in speed;
            % - view direction: spherical (slerp). For opposite directions the camera orbits
            %   about the up vector;
            % - up vector: slerp. It is not orthogonalised against the view direction, so the
            %   end points reproduce the keys exactly (``viewer3d`` projects it anyway); only
            %   when it turns parallel to the view direction is it replaced by the
            %   orthogonalised up vector of a key;
            % - zoom: geometric.
            %
            % Because slerp moves at constant speed along the arc, splitting a segment at
            % any point (as :meth:`addRotation` does) does not change the path.
            %
            % Input Arguments:
            %   - **state0**, **state1** - [struct] camera states, see :meth:`cameraStateFromViewer`
            %   - **fraction** - [numeric] ``0`` gives ``state0``, ``1`` gives ``state1``; clamped
            %   - **mode** *(optional)* - [char] interpolation mode (default: ``'orbit'``)
            %
            % Output Arguments:
            %   - **state** - [struct] interpolated camera state

            if nargin < 4; mode = 'orbit'; end
            if ~ismember(mode, core.AnimationTimeline.interpolationModes)
                error('MIB:AnimationTimeline:invalidParameter', 'Unknown camera interpolation "%s"', mode);
            end
            if fraction <= 0; state = state0; return; end
            if fraction >= 1; state = state1; return; end

            state.target = (1-fraction)*state0.target + fraction*state1.target;

            upVector0 = core.AnimationTimeline.unitVector(state0.upVector);
            upVector1 = core.AnimationTimeline.unitVector(state1.upVector);
            offset0 = state0.position - state0.target;
            offset1 = state1.position - state1.target;
            distance0 = norm(offset0);
            distance1 = norm(offset1);
            if distance0 > 0 && distance1 > 0
                distance = distance0^(1-fraction) * distance1^fraction;
                orbitAxis = core.AnimationTimeline.unitVector((1-fraction)*upVector0 + fraction*upVector1);
                if ~any(orbitAxis); orbitAxis = upVector0; end
                direction = core.AnimationTimeline.slerpUnitVectors(offset0/distance0, offset1/distance1, fraction, orbitAxis);
                state.position = state.target + distance*direction;
            else
                % the camera sits on the target in one of the keys: no direction to orbit
                state.position = state.target + (1-fraction)*offset0 + fraction*offset1;
                direction = core.AnimationTimeline.unitVector(state.position - state.target);
            end

            upVector = core.AnimationTimeline.slerpUnitVectors(upVector0, upVector1, fraction, direction);
            if any(direction) && norm(cross(upVector, direction)) < 1e-3
                % up vector parallel to the view direction: use a key's up, orthogonalised
                upVector = core.AnimationTimeline.unitVector(upVector0 - dot(upVector0, direction)*direction);
                if ~any(upVector)
                    upVector = core.AnimationTimeline.unitVector(upVector1 - dot(upVector1, direction)*direction);
                end
                if ~any(upVector)
                    upVector = core.AnimationTimeline.perpendicularVector(direction);
                end
            end
            state.upVector = upVector;

            if state0.zoom > 0 && state1.zoom > 0
                state.zoom = state0.zoom^(1-fraction) * state1.zoom^fraction;
            else
                state.zoom = (1-fraction)*state0.zoom + fraction*state1.zoom;
            end
            state = orderfields(state, {'position', 'target', 'upVector', 'zoom'});
        end

        function state = rotateState(state, axisVector, angleDegrees)
            % ROTATESTATE - Rotate a camera state about an axis through its target.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      state = core.AnimationTimeline.rotateState(state, axisVector, angleDegrees)
            %
            % Rotates the camera offset (``position - target``) and the up vector by
            % ``angleDegrees`` about ``axisVector`` (Rodrigues formula, right-hand rule).
            % The target and the zoom are unchanged.
            %
            % Input Arguments:
            %   - **state** - [struct] camera state
            %   - **axisVector** - [numeric] ``[x y z]`` rotation axis, any length > 0
            %   - **angleDegrees** - [numeric] rotation angle in degrees
            %
            % Output Arguments:
            %   - **state** - [struct] rotated camera state

            rotationMatrix = core.AnimationTimeline.rotationMatrix(axisVector, angleDegrees);
            offset = state.position - state.target;
            state.position = state.target + (rotationMatrix * offset(:))';
            state.upVector = (rotationMatrix * state.upVector(:))';
        end

        function fraction = applyEasing(fraction, mode)
            % APPLYEASING - Map a linear fraction ``[0..1]`` through an easing curve.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      fraction = core.AnimationTimeline.applyEasing(fraction, mode)
            %
            % Input Arguments:
            %   - **fraction** - [numeric] ``0..1``; clamped
            %   - **mode** - [char] ``'linear'``, ``'easeIn'`` (``s^2``), ``'easeOut'``
            %     (``1-(1-s)^2``), ``'easeInOut'`` (smoothstep, ``3s^2 - 2s^3``)

            fraction = min(max(fraction, 0), 1);
            switch mode
                case 'linear'
                case 'easeIn'
                    fraction = fraction.^2;
                case 'easeOut'
                    fraction = 1 - (1-fraction).^2;
                case 'easeInOut'
                    fraction = 3*fraction.^2 - 2*fraction.^3;
                otherwise
                    error('MIB:AnimationTimeline:invalidParameter', 'Unknown easing "%s"', mode);
            end
        end

        function value = interpolateValue(value0, value1, fraction, valueType, mode)
            % INTERPOLATEVALUE - Interpolation of a property value between two keys.
            %
            % Syntax:
            %   .. code-block:: matlab
            %
            %      value = core.AnimationTimeline.interpolateValue(value0, value1, fraction, valueType)
            %      value = core.AnimationTimeline.interpolateValue(value0, value1, fraction, valueType, mode)
            %
            % - numeric: linear, or with ``mode = 'exponential'`` geometric,
            %   ``value0 * (value1 / value0)^fraction``: the value changes by the same factor
            %   in each frame, which looks even for quantities perceived as ratios (opacity,
            %   light, zoom-like scales). Exponential needs two values of the same sign that
            %   are not zero; otherwise it falls back to linear;
            % - color: linear, clamped to ``[0..1]``;
            % - curve (alpha curve, struct ``.x``, ``.y``): both curves are resampled to 256
            %   points over ``x = 0..1`` and their ``y`` interpolated; at the end points the
            %   original curve is returned unchanged;
            % - logical and choice: ``value0`` until ``fraction`` reaches 1.
            %
            % Input Arguments:
            %   - **value0**, **value1** - values of the left and the right key
            %   - **fraction** - [numeric] ``0..1``, after easing
            %   - **valueType** - [char] one of :attr:`valueTypes`
            %   - **mode** *(optional)* - [char] ``'linear'`` (default) or ``'exponential'``

            if nargin < 5; mode = 'linear'; end
            if fraction <= 0; value = value0; return; end
            if fraction >= 1; value = value1; return; end
            switch valueType
                case 'numeric'
                    if strcmp(mode, 'exponential') && value0 * value1 > 0
                        value = value0 * (value1 / value0)^fraction;
                    else
                        value = (1-fraction)*value0 + fraction*value1;
                    end
                case 'color'
                    value = min(max((1-fraction)*value0 + fraction*value1, 0), 1);
                case 'curve'
                    grid = linspace(0, 1, 256);
                    curve0 = min(max(interp1(value0.x, value0.y, grid, 'linear', 'extrap'), 0), 1);
                    curve1 = min(max(interp1(value1.x, value1.y, grid, 'linear', 'extrap'), 0), 1);
                    value = struct('x', grid, 'y', (1-fraction)*curve0 + fraction*curve1);
                otherwise
                    value = value0;
            end
        end
    end

    methods (Access = private)
        function checkItemIndex(obj, index)
            % CHECKITEMINDEX - Error when ``index`` is not a camera item.
            if ~isscalar(index) || index < 1 || index > numel(obj.cameraItems) || index ~= round(index)
                error('MIB:AnimationTimeline:invalidIndex', 'There is no camera item %g', index);
            end
        end

        function index = requireTrack(obj, trackId)
            % REQUIRETRACK - Index of a track; error when it does not exist.
            index = obj.trackIndex(trackId);
            if isempty(index)
                error('MIB:AnimationTimeline:unknownTrack', 'Property "%s" is not animated', trackId);
            end
        end

        function [lowerFrame, upperFrame] = itemFrameLimits(obj, index, duration)
            % ITEMFRAMELIMITS - Allowed start frames of camera item ``index`` with ``duration``.
            %
            % A block-end key may stay on the block end (lower limit = block end); any other
            % key stays one frame after the previous item. For a rotation block with a
            % block-end key the upper limit comes from the item after that key, since the
            % key moves with the block.
            items = obj.cameraItems;
            isEndKey = core.AnimationTimeline.blockEndKeyMask(items);
            isRotation = strcmp(items(index).type, 'rotation');
            lowerFrame = 1;
            if index > 1
                lowerFrame = items(index-1).frame + items(index-1).duration + (~isRotation && ~isEndKey(index));
            end
            nextIndex = index + 1;
            if isRotation && nextIndex <= numel(items) && isEndKey(nextIndex); nextIndex = nextIndex + 1; end
            if nextIndex <= numel(items)
                upperFrame = items(nextIndex).frame - ~strcmp(items(nextIndex).type, 'rotation') - duration;
            else
                upperFrame = obj.noFrames - duration;
            end
        end

        function syncBlockEndKeys(obj)
            % SYNCBLOCKENDKEYS - Store the exit state of its rotation block in every block-end key.
            %
            % The evaluation does not need it (``cameraAnchors`` takes the block exit), but the
            % stored state is what the editor shows and what a key keeps when it is moved
            % away from the block end. Called at the end of every edit of the camera items.
            isEndKey = core.AnimationTimeline.blockEndKeyMask(obj.cameraItems);
            if ~any(isEndKey); return; end
            [~, exits] = obj.cameraAnchors();
            for itemId = find(isEndKey)
                obj.cameraItems(itemId) = core.AnimationTimeline.setItemState(obj.cameraItems(itemId), exits(itemId-1));
            end
        end
    end

    methods (Static, Access = private)
        function item = cameraItemTemplate()
            % CAMERAITEMTEMPLATE - Camera item with all fields at their defaults (a key at frame 1).
            item = struct('type', 'key', 'frame', 1, 'duration', 0, ...
                'position', [0 0 1], 'target', [0 0 0], 'upVector', [0 1 0], 'zoom', 1, ...
                'axis', 'cameraUp', 'angle', 360, 'easing', 'linear', ...
                'interpolationOut', 'orbit', 'easingOut', 'linear');
        end

        function track = trackTemplate()
            % TRACKTEMPLATE - Property track without keys.
            track = struct('id', '', 'label', '', 'valueType', 'numeric', 'enabled', true, 'keys', []);
            track.keys = repmat(core.AnimationTimeline.keyTemplate(), 1, 0);
        end

        function key = keyTemplate()
            % KEYTEMPLATE - Key of a property track.
            key = struct('frame', 1, 'value', 0, 'interpolationOut', 'linear', 'easingOut', 'linear');
        end

        function key = makeKey(frame, cameraState)
            % MAKEKEY - Camera key item from a frame and a (checked) camera state.
            key = core.AnimationTimeline.cameraItemTemplate();
            key.frame = frame;
            key = core.AnimationTimeline.setItemState(key, cameraState);
        end

        function item = setItemState(item, cameraState)
            % SETITEMSTATE - Copy a camera state into a key item.
            item.position = cameraState.position;
            item.target = cameraState.target;
            item.upVector = cameraState.upVector;
            item.zoom = cameraState.zoom;
        end

        function state = itemState(item)
            % ITEMSTATE - Camera state of a key item.
            state = struct('position', item.position, 'target', item.target, ...
                'upVector', item.upVector, 'zoom', item.zoom);
        end

        function state = checkCameraState(state)
            % CHECKCAMERASTATE - Validate a camera state; returns it with double row vectors.
            requiredFields = {'position', 'target', 'upVector', 'zoom'};
            if ~isstruct(state) || ~all(isfield(state, requiredFields))
                error('MIB:AnimationTimeline:invalidCameraState', ...
                    'A camera state needs the fields position, target, upVector and zoom');
            end
            cleanState = struct();
            for fieldId = 1:3
                vector = double(state.(requiredFields{fieldId})(:)');
                if numel(vector) ~= 3 || any(~isfinite(vector))
                    error('MIB:AnimationTimeline:invalidCameraState', 'Camera %s must be a finite [x y z] vector', requiredFields{fieldId});
                end
                cleanState.(requiredFields{fieldId}) = vector;
            end
            if ~any(cleanState.upVector)
                error('MIB:AnimationTimeline:invalidCameraState', 'The camera up vector must not be zero');
            end
            zoom = double(state.zoom);
            if ~isscalar(zoom) || ~isfinite(zoom) || zoom <= 0
                error('MIB:AnimationTimeline:invalidCameraState', 'Camera zoom must be a positive number');
            end
            cleanState.zoom = zoom;
            state = cleanState;
        end

        function item = applyItemParameters(item, parameters)
            % APPLYITEMPARAMETERS - Validate and copy rotation/segment settings into a camera item.
            fieldNames = fieldnames(parameters);
            for fieldId = 1:numel(fieldNames)
                name = fieldNames{fieldId};
                value = parameters.(name);
                switch name
                    case {'axis', 'angle', 'easing'}
                        if ~strcmp(item.type, 'rotation')
                            error('MIB:AnimationTimeline:notRotation', 'Only rotation blocks have the setting "%s"', name);
                        end
                end
                switch name
                    case 'axis'
                        allowed = core.AnimationTimeline.rotationAxes;
                    case {'easing', 'easingOut'}
                        allowed = core.AnimationTimeline.easingModes;
                    case 'interpolationOut'
                        allowed = core.AnimationTimeline.interpolationModes;
                    case 'angle'
                        if ~isnumeric(value) || ~isscalar(value) || ~isfinite(value)
                            error('MIB:AnimationTimeline:invalidParameter', 'The rotation angle must be a finite number');
                        end
                        item.angle = double(value);
                        continue;
                    otherwise
                        error('MIB:AnimationTimeline:invalidParameter', 'Unknown camera item setting "%s"', name);
                end
                if ~(ischar(value) || isstring(value)) || ~ismember(char(value), allowed)
                    error('MIB:AnimationTimeline:invalidParameter', 'Unknown %s "%s"', name, char(string(value)));
                end
                item.(name) = char(value);
            end
        end

        function items = sortCameraItems(items)
            % SORTCAMERAITEMS - Sort by frame; a key goes before a rotation block starting at the same frame.
            if numel(items) < 2; return; end
            [~, order] = sortrows([[items.frame]', double(strcmp({items.type}, 'rotation'))']);
            items = items(order);
        end

        function [isValid, message] = validateCameraItems(items)
            % VALIDATECAMERAITEMS - Check the invariants of the camera track.
            isValid = true;
            message = '';
            if isempty(items); return; end
            if ~strcmp(items(1).type, 'key')
                isValid = false;
                message = 'the camera path must start with a keyframe';
                return;
            end
            for itemId = 2:numel(items)
                previousEnd = items(itemId-1).frame + items(itemId-1).duration;
                mayTouch = strcmp(items(itemId).type, 'rotation') || strcmp(items(itemId-1).type, 'rotation');
                if ~(items(itemId).frame > previousEnd || (mayTouch && items(itemId).frame == previousEnd))
                    isValid = false;
                    if items(itemId-1).duration > 0
                        message = sprintf('frame %d is inside the rotation ending at frame %d', items(itemId).frame, previousEnd);
                    else
                        message = sprintf('there is already a camera keyframe at frame %d', previousEnd);
                    end
                    return;
                end
            end
        end

        function isEndKey = blockEndKeyMask(items)
            % BLOCKENDKEYMASK - ``true`` for each camera item that is a key exactly at the end of the rotation block before it.
            isEndKey = false(1, numel(items));
            for itemId = 2:numel(items)
                previous = items(itemId-1);
                isEndKey(itemId) = strcmp(items(itemId).type, 'key') && strcmp(previous.type, 'rotation') ...
                    && items(itemId).frame == previous.frame + previous.duration;
            end
        end

        function axisVector = rotationAxisVector(axisName, entryState)
            % ROTATIONAXISVECTOR - Axis vector of a rotation block.
            switch axisName
                case 'cameraUp'
                    axisVector = entryState.upVector;
                case 'X'
                    axisVector = [1 0 0];
                case 'Y'
                    axisVector = [0 1 0];
                case 'Z'
                    axisVector = [0 0 1];
            end
        end

        function matrix = rotationMatrix(axisVector, angleDegrees)
            % ROTATIONMATRIX - Rodrigues rotation matrix about ``axisVector`` by ``angleDegrees``.
            axisVector = core.AnimationTimeline.unitVector(axisVector);
            if ~any(axisVector)
                error('MIB:AnimationTimeline:invalidParameter', 'The rotation axis must not be zero');
            end
            angle = deg2rad(angleDegrees);
            crossMatrix = [0, -axisVector(3), axisVector(2); ...
                axisVector(3), 0, -axisVector(1); ...
                -axisVector(2), axisVector(1), 0];
            matrix = cos(angle)*eye(3) + sin(angle)*crossMatrix + (1-cos(angle))*(axisVector(:)*axisVector(:)');
        end

        function vector = slerpUnitVectors(vector0, vector1, fraction, fallbackAxis)
            % SLERPUNITVECTORS - Spherical interpolation of two unit vectors.
            % For (nearly) opposite vectors the arc is the rotation about ``fallbackAxis``
            % made perpendicular to ``vector0``.
            cosAngle = min(max(dot(vector0, vector1), -1), 1);
            angle = acos(cosAngle);
            if angle < 1e-9
                vector = vector0;
            elseif pi - angle < 1e-3
                axisVector = fallbackAxis - dot(fallbackAxis, vector0)*vector0;
                if norm(axisVector) < 1e-9
                    axisVector = core.AnimationTimeline.perpendicularVector(vector0);
                end
                vector = (core.AnimationTimeline.rotationMatrix(axisVector, rad2deg(angle)*fraction) * vector0(:))';
            else
                vector = (sin((1-fraction)*angle)*vector0 + sin(fraction*angle)*vector1) / sin(angle);
            end
            vector = core.AnimationTimeline.unitVector(vector);
        end

        function vector = unitVector(vector)
            % UNITVECTOR - Normalise a vector; a zero vector stays zero.
            vectorLength = norm(vector);
            if vectorLength > 0; vector = vector / vectorLength; end
        end

        function vector = perpendicularVector(vector)
            % PERPENDICULARVECTOR - Any unit vector perpendicular to ``vector``.
            [~, smallest] = min(abs(vector));
            helper = zeros(1, 3);
            helper(smallest) = 1;
            vector = core.AnimationTimeline.unitVector(cross(vector, helper));
        end

        function value = normalizeValue(value, valueType)
            % NORMALIZEVALUE - Validate a property value and bring it to its canonical form.
            switch valueType
                case 'numeric'
                    isValid = (isnumeric(value) || islogical(value)) && isscalar(value) && isfinite(value);
                    if isValid; value = double(value); end
                case 'logical'
                    isValid = (islogical(value) || isnumeric(value)) && isscalar(value);
                    if isValid; value = logical(value); end
                case 'choice'
                    isValid = ischar(value) || (isstring(value) && isscalar(value));
                    if isValid; value = char(value); end
                case 'color'
                    isValid = isnumeric(value) && numel(value) == 3 && all(isfinite(value(:)));
                    if isValid; value = min(max(double(value(:)'), 0), 1); end
                case 'curve'
                    isValid = isstruct(value) && isscalar(value) && all(isfield(value, {'x', 'y'})) ...
                        && numel(value.x) == numel(value.y) && numel(value.x) >= 2;
                    if isValid; value = struct('x', double(value.x(:)'), 'y', double(value.y(:)')); end
                otherwise
                    isValid = false;
            end
            if ~isValid
                error('MIB:AnimationTimeline:invalidValue', 'The value does not fit a property of type "%s"', valueType);
            end
        end

        function mode = defaultInterpolation(valueType)
            % DEFAULTINTERPOLATION - ``'linear'`` for interpolatable types, ``'step'`` otherwise.
            if core.AnimationTimeline.isInterpolatable(valueType)
                mode = 'linear';
            else
                mode = 'step';
            end
        end

        function result = isInterpolatable(valueType)
            % ISINTERPOLATABLE - ``true`` for numeric, color and curve values.
            result = ismember(valueType, {'numeric', 'color', 'curve'});
        end

        function frame = checkFrame(frame)
            % CHECKFRAME - Round a frame to an integer and require ``>= 1``.
            if ~isnumeric(frame) || ~isscalar(frame) || ~isfinite(frame) || round(frame) < 1
                error('MIB:AnimationTimeline:invalidFrame', 'A frame must be a number >= 1');
            end
            frame = double(round(frame));
        end

        function duration = checkDuration(duration)
            % CHECKDURATION - Round a block duration to an integer and require ``>= 1``.
            if ~isnumeric(duration) || ~isscalar(duration) || ~isfinite(duration) || round(duration) < 1
                error('MIB:AnimationTimeline:invalidParameter', 'The duration of a rotation block must be >= 1 frame');
            end
            duration = double(round(duration));
        end

        function checkKeyIndex(keys, keyIndex)
            % CHECKKEYINDEX - Error when ``keyIndex`` is not a key of the track.
            if ~isscalar(keyIndex) || keyIndex < 1 || keyIndex > numel(keys) || keyIndex ~= round(keyIndex)
                error('MIB:AnimationTimeline:invalidIndex', 'There is no keyframe %g of this property', keyIndex);
            end
        end

        function list = asCellOfStructs(value)
            % ASCELLOFSTRUCTS - A list from toStruct (cell) or jsondecode (struct array, cell, []) as a 1 x N cell.
            if isempty(value)
                list = {};
            elseif isstruct(value)
                list = num2cell(value(:)');
            elseif iscell(value)
                list = value(:)';
            else
                error('MIB:AnimationTimeline:invalidParameter', 'A list of objects was expected');
            end
        end

        function target = copyFields(source, fieldNames, target)
            % COPYFIELDS - Copy the listed fields that exist in ``source`` into ``target``.
            if nargin < 3; target = struct(); end
            for fieldId = 1:numel(fieldNames)
                if isfield(source, fieldNames{fieldId})
                    target.(fieldNames{fieldId}) = source.(fieldNames{fieldId});
                end
            end
        end
    end
end
