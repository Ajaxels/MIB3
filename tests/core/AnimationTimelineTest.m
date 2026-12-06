classdef AnimationTimelineTest < matlab.unittest.TestCase
% Tests for core.AnimationTimeline - the document of the 3D viewer animation editor.
%
% The class is pure (no GUI), so every test builds its own timeline from synthetic
% camera states and checks the evaluated frames against values computed by hand:
%   camera keys    - end points reproduce position, target, up vector and zoom exactly
%   orbit          - the camera keeps its distance around the target, dolly and zoom
%                    are geometric, opposite keys orbit about the up vector
%   rotation       - a 360 degree block returns to its entry state, 90 degrees about Z
%   insertion      - a block inside a segment pins the path before it and ripples the rest
%   tracks         - linear / step / hold, curve and color, run together with the camera
%   serialization  - JSON round trip, unknown format, legacy .animation import

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
        end
    end

    methods (Test, TestTags = {'Unit'})

        %% ---------------- camera keys and orbit interpolation ----------------
        function cameraKey_endpoints_reproduceAllFourFields(testCase)
            timeline = core.AnimationTimeline(121);
            state0 = AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1);
            state1 = AnimationTimelineTest.cameraState([0 20 5], [1 2 3], [0.2 0 1], 2.5);
            timeline.addCameraKey(1, state0);
            timeline.addCameraKey(121, state1);

            first = timeline.evaluateCamera(1);
            last = timeline.evaluateCamera(121);
            testCase.verifyEqual(first, state0, 'frame of the first key must give its state exactly');
            testCase.verifyEqual(last, state1, 'frame of the last key must give its state exactly');
            testCase.verifyEqual(timeline.evaluateCamera(200), state1, 'after the last key the camera must hold');
        end

        function emptyCameraTrack_returnsEmpty(testCase)
            timeline = core.AnimationTimeline();
            testCase.verifyEmpty(timeline.evaluateCamera(10), ...
                'an empty camera track must not animate the camera');
        end

        function orbit_sameDirection_onlyDistanceAndZoomChange(testCase)
            timeline = core.AnimationTimeline(101);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addCameraKey(101, AnimationTimelineTest.cameraState([40 0 0], [0 0 0], [0 0 1], 4));

            middle = timeline.evaluateCamera(51);
            testCase.verifyEqual(middle.position, [20 0 0], 'AbsTol', 1e-9, ...
                'distance must be geometric: sqrt(10*40) = 20, direction unchanged');
            testCase.verifyEqual(middle.zoom, 2, 'AbsTol', 1e-12, 'zoom must be geometric: sqrt(1*4) = 2');
            testCase.verifyEqual(middle.upVector, [0 0 1], 'AbsTol', 1e-12, 'up vector must stay');
        end

        function orbit_keepsDistanceAroundTarget(testCase)
            timeline = core.AnimationTimeline(91);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addCameraKey(91, AnimationTimelineTest.cameraState([0 10 0], [0 0 0], [0 0 1], 1));

            distances = zeros(1, 91);
            for frame = 1:91
                state = timeline.evaluateCamera(frame);
                distances(frame) = norm(state.position - state.target);
            end
            testCase.verifyEqual(distances, repmat(10, 1, 91), 'AbsTol', 1e-9, ...
                'the camera must orbit at a constant distance, not cut the corner');
            middle = timeline.evaluateCamera(46);
            testCase.verifyEqual(middle.position, [10 10 0]/sqrt(2), 'AbsTol', 1e-9, ...
                'half way the camera must be at 45 degrees');
        end

        function orbit_oppositeKeys_orbitAboutUpVector(testCase)
            timeline = core.AnimationTimeline(101);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addCameraKey(101, AnimationTimelineTest.cameraState([-10 0 0], [0 0 0], [0 0 1], 1));

            middle = timeline.evaluateCamera(51);
            testCase.verifyEqual(norm(middle.position), 10, 'AbsTol', 1e-9, ...
                'opposite keys must not make the camera pass through the target');
            testCase.verifyEqual(middle.position(3), 0, 'AbsTol', 1e-9, ...
                'the orbit must stay in the plane perpendicular to the up vector');
        end

        function orbit_targetMovesLinearly(testCase)
            timeline = core.AnimationTimeline(101);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addCameraKey(101, AnimationTimelineTest.cameraState([20 0 0], [10 0 0], [0 0 1], 1));

            middle = timeline.evaluateCamera(51);
            testCase.verifyEqual(middle.target, [5 0 0], 'AbsTol', 1e-12, 'target must move linearly');
            testCase.verifyEqual(middle.position, [15 0 0], 'AbsTol', 1e-9, ...
                'camera must keep its offset from the moving target');
        end

        function easing_values(testCase)
            testCase.verifyEqual(core.AnimationTimeline.applyEasing(0.25, 'easeInOut'), 0.15625, 'AbsTol', 1e-12);
            testCase.verifyEqual(core.AnimationTimeline.applyEasing(0.5, 'easeInOut'), 0.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(core.AnimationTimeline.applyEasing(0.5, 'easeIn'), 0.25, 'AbsTol', 1e-12);
            testCase.verifyEqual(core.AnimationTimeline.applyEasing(0.5, 'easeOut'), 0.75, 'AbsTol', 1e-12);
            testCase.verifyEqual(core.AnimationTimeline.applyEasing(1.5, 'linear'), 1, 'fraction must be clamped');
        end

        %% ---------------- rotation blocks ----------------
        function rotation360_returnsToEntryState(testCase)
            timeline = core.AnimationTimeline(61);
            entry = AnimationTimelineTest.cameraState([10 0 3], [0 0 0], [0 0 1], 1.5);
            timeline.addCameraKey(1, entry);
            timeline.addRotation(1, 60, struct('axis', 'Z', 'angle', 360));

            testCase.verifyNumElements(timeline.cameraItems, 2, 'a key at the block start must stay its entry');
            exitState = timeline.evaluateCamera(61);
            testCase.verifyEqual(exitState.position, entry.position, 'AbsTol', 1e-9, ...
                'after 360 degrees the camera must be back at the start');
            halfWay = timeline.evaluateCamera(31);
            testCase.verifyEqual(halfWay.position, [-10 0 3], 'AbsTol', 1e-9, ...
                'half way through 360 degrees about Z the camera must be opposite');
            testCase.verifyEqual(halfWay.zoom, 1.5, 'rotation must not change the zoom');
        end

        function rotation90_exitFeedsNextSegment(testCase)
            timeline = core.AnimationTimeline(101);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addRotation(1, 20, struct('axis', 'cameraUp', 'angle', 90));
            timeline.addCameraKey(101, AnimationTimelineTest.cameraState([0 20 0], [0 0 0], [0 0 1], 1));

            exitState = timeline.evaluateCamera(21);
            testCase.verifyEqual(exitState.position, [0 10 0], 'AbsTol', 1e-9, ...
                '90 degrees about the up vector [0 0 1] turns +X into +Y');
            after = timeline.evaluateCamera(61);
            testCase.verifyEqual(after.position, [0 sqrt(200) 0], 'AbsTol', 1e-9, ...
                'the segment after the block must start from the rotated exit state');
        end

        function rotation_emptyTrack_needsEntryState(testCase)
            timeline = core.AnimationTimeline(100);
            testCase.verifyError(@() timeline.addRotation(10, 30), 'MIB:AnimationTimeline:noEntryState');
            timeline.addRotation(10, 30, struct(), AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            testCase.verifyEqual({timeline.cameraItems.type}, {'key', 'rotation'}, ...
                'a key must be inserted at the start of the first block');
        end

        function rotation_insideSegment_pinsPathAndRipples(testCase)
            timeline = core.AnimationTimeline(101);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addCameraKey(101, AnimationTimelineTest.cameraState([0 -30 5], [2 0 0], [0 0.3 1], 3));
            pathBefore = arrayfun(@(frame) timeline.evaluateCamera(frame), 1:40);
            lastKeyBefore = timeline.cameraItems(2);

            timeline.addRotation(40, 30, struct('axis', 'Z', 'angle', 360));

            testCase.verifyEqual({timeline.cameraItems.type}, {'key', 'key', 'rotation', 'key'}, ...
                'a key must be pinned at the block start');
            testCase.verifyEqual([timeline.cameraItems.frame], [1 40 40 131], ...
                'the key after the block must ripple by the block duration');
            testCase.verifyEqual(timeline.noFrames, 131, 'the timeline must grow to fit the rippled key');
            pathAfter = arrayfun(@(frame) timeline.evaluateCamera(frame), 1:40);
            for frame = 1:40
                testCase.verifyEqual(pathAfter(frame).position, pathBefore(frame).position, 'AbsTol', 1e-9, ...
                    sprintf('the path before the block must not change (frame %d)', frame));
                testCase.verifyEqual(pathAfter(frame).zoom, pathBefore(frame).zoom, 'AbsTol', 1e-9);
            end
            lastKeyAfter = timeline.cameraItems(4);
            testCase.verifyEqual(lastKeyAfter.position, lastKeyBefore.position, 'the rippled key keeps its state');
        end

        function rotation_insideBlock_errors(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();
            testCase.verifyError(@() timeline.addRotation(20, 10), 'MIB:AnimationTimeline:insideBlock');
            testCase.verifyError(@() timeline.addCameraKey(20, AnimationTimelineTest.cameraState([1 0 0], [0 0 0], [0 0 1], 1)), ...
                'MIB:AnimationTimeline:overlap');
        end

        function propertySegment_exponentialAndEasing(testCase)
            timeline = core.AnimationTimeline(100, 10);
            timeline.setKey('Viewer.AmbientLight', 1, 0.1, 'numeric');
            timeline.setKey('Viewer.AmbientLight', 21, 0.9);
            testCase.verifyEqual(timeline.tracks(1).keys(1).easingOut, 'linear', 'a new key must have linear easing');
            timeline.setKeyInterpolation('Viewer.AmbientLight', 1, 'exponential');
            values = timeline.evaluateTracks(11);
            testCase.verifyEqual(values(1).value, 0.3, 'AbsTol', 1e-12, 'exponential: geometric mean half way');
            timeline.setKeyEasing('Viewer.AmbientLight', 1, 'easeIn');
            values = timeline.evaluateTracks(11);
            testCase.verifyEqual(values(1).value, 0.1 * 9^0.25, 'AbsTol', 1e-12, 'easing reshapes the time first');

            timeline.setKey('Viewer.AmbientLight', 41, -0.5);
            timeline.setKeyInterpolation('Viewer.AmbientLight', 2, 'exponential');
            values = timeline.evaluateTracks(31);
            testCase.verifyEqual(values(1).value, 0.2, 'AbsTol', 1e-12, 'a sign change must fall back to linear');

            timeline.setKey('Viewer.backgroundColor', 1, [0 0 0], 'color');
            testCase.verifyError(@() timeline.setKeyInterpolation('Viewer.backgroundColor', 1, 'exponential'), ...
                'MIB:AnimationTimeline:invalidParameter');
            timeline.setKey('Volume.renderer', 1, 'VolumeRendering', 'choice');
            testCase.verifyError(@() timeline.setKeyInterpolation('Volume.renderer', 1, 'linear'), 'MIB:AnimationTimeline:stepOnly');
            testCase.verifyError(@() timeline.setKeyEasing('Viewer.AmbientLight', 1, 'wobble'), 'MIB:AnimationTimeline:invalidParameter');

            loaded = core.AnimationTimeline.fromStruct(jsondecode(jsonencode(timeline.toStruct())));
            testCase.verifyEqual(loaded.tracks(1).keys(1).interpolationOut, 'exponential');
            testCase.verifyEqual(loaded.tracks(1).keys(1).easingOut, 'easeIn', 'the easing must survive JSON');
        end

        function blockEndKey_followsTheRotation(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();   % key at 1, block 1..31
            timeline.setItemParameters(2, struct('angle', 90));
            otherView = AnimationTimelineTest.cameraState([0 7 0], [0 0 0], [0 0 1], 3);
            index = timeline.addCameraKey(31, otherView);
            testCase.verifyTrue(timeline.isBlockEndKey(index), 'a key at the block end must attach to it');
            exitState = timeline.evaluateCamera(31);
            testCase.verifyEqual(timeline.cameraItems(index).position, exitState.position, 'AbsTol', 1e-9, ...
                'the key must show the view the rotation ends with, not the current view');
            testCase.verifyEqual(timeline.cameraItems(index).zoom, exitState.zoom, 'AbsTol', 1e-12);

            timeline.addCameraKey(80, otherView);
            timeline.resizeBlock(2, 40);
            testCase.verifyEqual(timeline.cameraItems(3).frame, 41, 'the key must follow a longer block');
            testCase.verifyEqual(timeline.resizeBlock(2, 500), 78, 'the block must leave a frame for its key before the next key');
            testCase.verifyEqual(timeline.cameraItems(3).frame, 79);
            timeline.resizeBlock(2, 30);
            timeline.moveItem(2, 5);
            testCase.verifyEqual([timeline.cameraItems(2:3).frame], [5 35], 'the key must move with the block');
            timeline.setItemParameters(2, struct('angle', 180));
            exitState = timeline.evaluateCamera(35);
            testCase.verifyEqual(timeline.cameraItems(3).position, exitState.position, 'AbsTol', 1e-9, ...
                'a new angle must give the key the new end view');
            testCase.verifyError(@() timeline.updateCameraKey(3, otherView), 'MIB:AnimationTimeline:blockEndKey');

            timeline.moveItem(3, 50);
            testCase.verifyFalse(timeline.isBlockEndKey(3), 'moved later, the key must become an ordinary key');
            testCase.verifyEqual(timeline.cameraItems(3).position, exitState.position, 'AbsTol', 1e-9, ...
                'an ordinary key keeps the view the rotation ended with');
            testCase.verifyEqual(timeline.moveItem(3, 1), 36, 'an ordinary key must not attach by moving');

            timeline.moveItem(3, 35);   % clamped to 36, stays free
            timeline.addCameraKey(35, otherView);
            loaded = core.AnimationTimeline.fromStruct(jsondecode(jsonencode(timeline.toStruct())));
            testCase.verifyTrue(loaded.isBlockEndKey(3), 'a block-end key must survive JSON');
            loaded.changeFps(12);
            testCase.verifyTrue(loaded.isBlockEndKey(3), 'a block-end key must stay on the block end at another rate');
        end

        function removeItem_entryKeyOfFirstBlock_errors(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();
            testCase.verifyError(@() timeline.removeItem(1), 'MIB:AnimationTimeline:entryKeyRequired');
            timeline.removeItem(2);
            testCase.verifyNumElements(timeline.cameraItems, 1, 'a block can always be removed');
        end

        function moveItem_isClampedBetweenNeighbours(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();   % key at 1, block 1..31
            timeline.addCameraKey(50, AnimationTimelineTest.cameraState([5 0 0], [0 0 0], [0 0 1], 1));
            testCase.verifyEqual(timeline.moveItem(3, 10), 32, 'a key must stay after the end of the block');
            testCase.verifyEqual(timeline.moveItem(2, 30), 1, 'the block must keep its gap to the next key');
            testCase.verifyEqual(timeline.moveItem(3, 1000), timeline.noFrames, 'the last key must stay on the timeline');
            testCase.verifyEqual(timeline.resizeBlock(2, 500), timeline.cameraItems(3).frame - 1 - timeline.cameraItems(2).frame, ...
                'a block must not grow into the next key');
        end

        function setItemParameters_validates(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();
            timeline.setItemParameters(2, struct('axis', 'Y', 'angle', -90, 'easing', 'easeInOut'));
            testCase.verifyEqual(timeline.cameraItems(2).axis, 'Y');
            testCase.verifyError(@() timeline.setItemParameters(1, struct('axis', 'X')), 'MIB:AnimationTimeline:notRotation');
            testCase.verifyError(@() timeline.setItemParameters(1, struct('easingOut', 'bounce')), 'MIB:AnimationTimeline:invalidParameter');
        end

        %% ---------------- property tracks ----------------
        function tracks_linearStepAndHold(testCase)
            timeline = core.AnimationTimeline(100);
            timeline.setKey('Viewer.AmbientLight', 21, 0.2, 'numeric', 'Ambient light');
            timeline.setKey('Viewer.AmbientLight', 41, 0.6);
            timeline.setKey('Volume.colormapName', 1, 'gray', 'choice');
            timeline.setKey('Volume.colormapName', 50, 'jet');

            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 1, 'Viewer.AmbientLight'), 0.2, ...
                'before the first key the value must hold');
            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 31, 'Viewer.AmbientLight'), 0.4, 'AbsTol', 1e-12, ...
                'numeric keys must interpolate linearly');
            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 90, 'Viewer.AmbientLight'), 0.6, ...
                'after the last key the value must hold');
            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 49, 'Volume.colormapName'), 'gray', ...
                'choice values must change in a step');
            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 50, 'Volume.colormapName'), 'jet');

            timeline.setKeyInterpolation('Viewer.AmbientLight', 1, 'step');
            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 31, 'Viewer.AmbientLight'), 0.2, ...
                'a step key must hold its value until the next key');
            testCase.verifyError(@() timeline.setKeyInterpolation('Volume.colormapName', 1, 'linear'), ...
                'MIB:AnimationTimeline:stepOnly');
        end

        function tracks_setKeyAtSameFrame_replacesValue(testCase)
            timeline = core.AnimationTimeline(100);
            timeline.setKey('Volume.zSlice', 10, 5, 'numeric');
            timeline.setKey('Volume.zSlice', 10, 7);
            testCase.verifyNumElements(timeline.tracks(1).keys, 1, 'dragging a slider must not add duplicate keys');
            testCase.verifyEqual(timeline.tracks(1).keys(1).value, 7);
            testCase.verifyError(@() timeline.setKey('Volume.xSlice', 1, 3), 'MIB:AnimationTimeline:newTrackNeedsType');
        end

        function tracks_mutedTrack_isNotEvaluated(testCase)
            timeline = core.AnimationTimeline(100);
            timeline.setKey('Viewer.showBox', 1, true, 'logical');
            timeline.setTrackEnabled('Viewer.showBox', false);
            testCase.verifyEmpty(timeline.evaluateTracks(10), 'a muted track must not change the viewer');
        end

        function tracks_colorAndCurveInterpolate(testCase)
            timeline = core.AnimationTimeline(100);
            timeline.setKey('Viewer.backgroundColor', 1, [0 0 0], 'color');
            timeline.setKey('Viewer.backgroundColor', 101, [1 0.5 0]);
            timeline.setKey('Volume.alphaCurve', 1, struct('x', [0 1], 'y', [0 0]), 'curve');
            timeline.setKey('Volume.alphaCurve', 101, struct('x', [0 0.5 1], 'y', [1 1 0]));

            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 51, 'Viewer.backgroundColor'), [0.5 0.25 0], 'AbsTol', 1e-12);
            curve = AnimationTimelineTest.valueOf(timeline, 51, 'Volume.alphaCurve');
            testCase.verifyNumElements(curve.x, 256, 'curves must be resampled to the 256-point alphamap');
            testCase.verifyEqual(curve.y(1), 0.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(curve.y(end), 0, 'AbsTol', 1e-12);
            endCurve = AnimationTimelineTest.valueOf(timeline, 101, 'Volume.alphaCurve');
            testCase.verifyEqual(endCurve.x, [0 0.5 1], 'at a key the original curve must be returned');
        end

        function cameraAndTrack_runTogether(testCase)
            timeline = core.AnimationTimeline(121);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addCameraKey(121, AnimationTimelineTest.cameraState([0 10 0], [0 0 0], [0 0 1], 1));
            timeline.setKey('Volume.zSlice', 1, 10, 'numeric');
            timeline.setKey('Volume.zSlice', 121, 200);

            middleCamera = timeline.evaluateCamera(61);
            testCase.verifyEqual(middleCamera.position, [10 10 0]/sqrt(2), 'AbsTol', 1e-9);
            testCase.verifyEqual(AnimationTimelineTest.valueOf(timeline, 61, 'Volume.zSlice'), 105, 'AbsTol', 1e-12, ...
                'the slice must move while the camera flies');
        end

        function setNoFrames_protectsItems(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();   % block ends at 31
            timeline.setKey('Volume.zSlice', 80, 3, 'numeric');
            testCase.verifyError(@() timeline.setNoFrames(50), 'MIB:AnimationTimeline:itemsBeyondEnd');
            timeline.setNoFrames(20, true);
            testCase.verifyNumElements(timeline.cameraItems, 1, 'the block past the end must be cut');
            testCase.verifyEmpty(timeline.tracks(1).keys, 'the key past the end must be cut');
            testCase.verifyEqual(timeline.noFrames, 20);
        end

        function changeFps_keepsTimesInSeconds(testCase)
            timeline = core.AnimationTimeline(240, 24);
            state = AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1);
            timeline.addCameraKey(1, state);
            timeline.addCameraKey(25, state);                                   % 1 s
            timeline.addRotation(49, 48, struct('ripple', false));              % 2 s .. 4 s
            timeline.setKey('Volume.zSlice', 121, 10, 'numeric');               % 5 s

            timeline.changeFps(12);
            items = timeline.cameraItems;
            testCase.verifyEqual(timeline.fps, 12);
            testCase.verifyEqual([items.frame], [1 13 25], 'keys and the block start must keep their time');
            testCase.verifyEqual(items(3).duration, 24, 'a 2 s block must last 24 frames at 12 fps');
            testCase.verifyEqual(timeline.tracks(1).keys(1).frame, 61, 'a key at 5 s must be at frame 61 at 12 fps');
            testCase.verifyEqual(timeline.noFrames, 120, 'the animation must keep its length in seconds');

            timeline.changeFps(24);
            testCase.verifyEqual([timeline.cameraItems.frame], [1 25 49], 'doubling the rate back must restore the frames');
        end

        function changeFps_collision_errorsAndKeepsTimeline(testCase)
            timeline = core.AnimationTimeline(48, 24);
            timeline.setKey('Volume.zSlice', 10, 1, 'numeric');
            timeline.setKey('Volume.zSlice', 11, 2);
            testCase.verifyError(@() timeline.changeFps(2), 'MIB:AnimationTimeline:fpsCollision');
            testCase.verifyEqual(timeline.fps, 24, 'a refused change must leave the rate');
            testCase.verifyEqual([timeline.tracks(1).keys.frame], [10 11], 'a refused change must leave the keys');
        end

        function renderRange_clampsScalesAndRoundTrips(testCase)
            timeline = core.AnimationTimeline(240, 24);
            testCase.verifyEqual(timeline.playRange(), [1 240], 'no range must mean the whole animation');
            timeline.setRenderRange(1, 240);
            testCase.verifyEmpty(timeline.renderRange, 'a range covering everything must be stored as empty');
            testCase.verifyError(@() timeline.setRenderRange(100, 50), 'MIB:AnimationTimeline:invalidParameter');

            timeline.setRenderRange(25, 120);                                 % 1 s .. 5 s
            testCase.verifyEqual(timeline.frameToTime(25), 1);
            testCase.verifyEqual(timeline.timeToFrame(1.01), 25, 'a time must map to the nearest frame');
            loaded = core.AnimationTimeline.fromStruct(jsondecode(jsonencode(timeline.toStruct())));
            testCase.verifyEqual(loaded.renderRange, [25 120], 'the range must survive JSON');

            timeline.changeFps(12);
            testCase.verifyEqual(timeline.renderRange, [13 60], 'the range must keep its times at another rate');
            timeline.setNoFrames(40);
            testCase.verifyEqual(timeline.renderRange, [13 40], 'a shorter animation must clamp the range');
        end

        function keyFrames_listsKeysAndBlockEdges(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();
            timeline.setKey('Volume.zSlice', 45, 3, 'numeric');
            testCase.verifyEqual(timeline.keyFrames(), [1 31 45]);
        end

        function copy_isIndependent(testCase)
            timeline = AnimationTimelineTest.keyAndBlock();
            snapshot = timeline.copy();
            timeline.removeItem(2);
            timeline.setKey('Volume.zSlice', 5, 3, 'numeric');
            testCase.verifyNumElements(snapshot.cameraItems, 2, 'an undo snapshot must not follow later edits');
            testCase.verifyEmpty(snapshot.tracks);
        end

        %% ---------------- serialization ----------------
        function json_roundTrip_keepsEverything(testCase)
            folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            filename = fullfile(folder, 'test_animation.json');

            timeline = AnimationTimelineTest.keyAndBlock();
            timeline.fps = 30;
            timeline.addCameraKey(60, AnimationTimelineTest.cameraState([1.5 -2.25 3], [0.1 0.2 0.3], [0 1 0], 2));
            timeline.setItemParameters(3, struct('easingOut', 'easeOut'));
            timeline.datasetInfo = struct('filename', 'cells.tif', 'boundingBox', [0 10 0 20 0 5]);
            timeline.setKey('Viewer.AmbientLight', 7, 0.3, 'numeric', 'Ambient light');
            timeline.setKey('Volume.colormapName', 1, 'gray', 'choice');
            timeline.setKey('Volume.colormapName', 40, 'jet');
            timeline.setKey('Viewer.showBox', 3, false, 'logical');
            timeline.setKey('Viewer.backgroundColor', 9, [0.1 0.2 0.3], 'color');
            timeline.setKey('Volume.alphaCurve', 2, struct('x', [0 0.3 1], 'y', [1 0.5 0]), 'curve');
            timeline.setTrackEnabled('Viewer.showBox', false);

            timeline.saveJson(filename);
            loaded = core.AnimationTimeline.loadJson(filename);

            original = timeline.toStruct();
            restored = loaded.toStruct();
            testCase.verifyEqual(restored.fps, 30);
            testCase.verifyEqual(restored.datasetInfo, original.datasetInfo);
            testCase.verifyEqual(restored.camera, original.camera, 'AbsTol', 1e-12, 'camera items must survive the JSON round trip');
            testCase.verifyEqual(restored.tracks, original.tracks, 'AbsTol', 1e-12, 'tracks must survive the JSON round trip');
            testCase.verifyEqual(loaded.evaluateCamera(45), timeline.evaluateCamera(45), 'AbsTol', 1e-9);
        end

        function json_unknownFormat_errors(testCase)
            folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            filename = fullfile(folder, 'other.json');
            fileId = fopen(filename, 'w');
            fprintf(fileId, '{"format": "something-else", "camera": []}');
            fclose(fileId);
            testCase.verifyError(@() core.AnimationTimeline.loadJson(filename), 'MIB:AnimationTimeline:unknownFormat');
        end

        function fromStruct_ofToStruct_isIdentity(testCase)
            % the preferences keep the timeline as toStruct output, without JSON
            timeline = AnimationTimelineTest.keyAndBlock();
            timeline.setKey('Volume.zSlice', 4, 9, 'numeric');
            restored = core.AnimationTimeline.fromStruct(timeline.toStruct());
            testCase.verifyEqual(restored.toStruct(), timeline.toStruct());
        end

        function legacyImport_spreadsKeysOverFrames(testCase)
            folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            filename = fullfile(folder, 'old.animation');
            animPath.CameraPosition = [10 0 0; 0 10 0; -10 0 0];
            animPath.CameraUpVector = [0 0 1; 0 0 1; 0 0 1];
            animPath.CameraTarget = [0 0 0; 0 0 0; 1 1 1];
            save(filename, 'animPath', '-mat');

            timeline = core.AnimationTimeline.importLegacyAnimation(filename, 121);
            testCase.verifyEqual([timeline.cameraItems.frame], [1 61 121]);
            testCase.verifyEqual(timeline.cameraItems(3).target, [1 1 1]);
            testCase.verifyEqual(timeline.cameraItems(2).position, [0 10 0]);
            testCase.verifyEqual([timeline.cameraItems.zoom], [1 1 1]);
        end
    end

    methods (Static, Access = private)
        function state = cameraState(position, target, upVector, zoom)
            state = struct('position', position, 'target', target, 'upVector', upVector, 'zoom', zoom);
        end

        function timeline = keyAndBlock()
            % a key at frame 1 followed by a 360 degree block over frames 1..31
            timeline = core.AnimationTimeline(100);
            timeline.addCameraKey(1, AnimationTimelineTest.cameraState([10 0 0], [0 0 0], [0 0 1], 1));
            timeline.addRotation(1, 30);
        end

        function value = valueOf(timeline, frame, trackId)
            values = timeline.evaluateTracks(frame);
            value = values(strcmp({values.id}, trackId)).value;
        end
    end
end
