function resliceDataset(obj, sliceNumbers, orientation, BatchOptIn)
% RESLICEDATASET - Keep only specified or randomly picked slices; remove all others.
%
% Syntax:
%   .. code-block:: matlab
%
%       obj.resliceDataset()
%       obj.resliceDataset(sliceNumbers)
%       obj.resliceDataset(sliceNumbers, orientation)
%       obj.resliceDataset(sliceNumbers, orientation, BatchOptIn)
%
% Batch-compatible dispatcher.  Shows an interactive dialog when called
% without ``BatchOptIn``.  Accepts MATLAB range expressions such as
% ``'1:10:end'`` in the ``SliceNumbers`` field, or the number of slices to
% pick at random when ``Mode`` is ``'Random selection'``.  Delegates to
% ``MibDataset.resliceDataset``.
%
% Input Arguments:
%   - **sliceNumbers** - *(optional)* index vector of slices to keep, or
%     ``[]`` for interactive input
%   - **orientation** - *(optional)* dimension to reslice:
%     ``1`` = height (y), ``2`` = width (x), ``3`` = depth (z).
%     Default: ``obj.orientation`` of the active dataset
%   - **BatchOptIn** - *(optional)* struct for batch processing mode; when
%     ``NaN``, returns default options via the ``SyncBatch`` event.
%
%     - ``.Mode`` - [cell] how the kept slices are defined (default: ``{'Interval slicing'}``).
%       Allowed values:
%
%       - ``'Interval slicing'`` - keep the slices listed in ``SliceNumbers``
%       - ``'Random selection'`` - keep ``SliceNumbers`` slices picked at random without
%         repetition from the whole dimension; the picked slices stay in their original order
%
%     - ``.Dimension`` - [cell] reslice dimension (default: ``{'depth'}``).
%       Allowed values: ``{'height', 'width', 'depth'}``
%     - ``.SliceNumbers`` - [string] MATLAB index expression; ``'end'`` is
%       substituted with the actual maximum (default: ``'1:2:end'``). In the
%       ``'Random selection'`` mode: number of slices to pick, a whole number from ``1`` to
%       the number of slices, for example ``'10'``; anything else gives an error and
%       the dataset is not changed
%     - ``.RandomStart`` - [logical] shift the start of each ``start:step:stop``
%       range in ``SliceNumbers`` by a random whole number from ``0`` to
%       ``step-1`` (default: ``false``). A shift by the full step is not used: it
%       gives the same series as no shift, but without its first slice. The shift
%       is limited so that at least one slice of the range is kept. Each range gets
%       its own shift; single indices and ranges without a step are not changed.
%       For a negative step the start is shifted in the direction of the step.
%       Not used in the ``'Random selection'`` mode
%     - ``.RandomSeed`` - [cell] ``{value, [0 2^32-1], 'on'}``, seed of the random generator used
%       by ``RandomStart`` and by the ``'Random selection'`` mode (default: ``0``). ``0`` takes a new
%       seed from the clock on each run; any other whole number gives the same slices each
%       time for the same settings and number of slices. The generator is a separate stream,
%       the state of the global MATLAB generator is not changed
%     - ``.showWaitbar`` - [logical] show the progress dialog (default: ``true``)
%     - ``.id`` - *(optional)* dataset index 1-9, default = ``obj.getActiveId()``
%
% When slices are picked at random, the result (starting slice or number of slices, the kept
% slices and the used seed) is reported in a message box, or in the command window in the
% batch mode.  With ``RandomSeed = 0`` the reported seed is the one taken from the clock;
% entering it as ``RandomSeed`` repeats the same pick.
%
% Usage:
%   **Example 1** - interactive
%
%   .. code-block:: matlab
%
%
%     obj.mibModel.resliceDataset();
%
%   **Example 2** - keep every 10th z-slice via batch
%
%   .. code-block:: matlab
%
%
%     BatchOpt.Dimension    = {'depth'};
%     BatchOpt.SliceNumbers = '1:10:end';
%     obj.mibModel.resliceDataset([], [], BatchOpt);
%
%   **Example 3** - keep every 10th z-slice, starting from a random slice between 1 and 10
%
%   .. code-block:: matlab
%
%
%     BatchOpt.Dimension    = {'depth'};
%     BatchOpt.SliceNumbers = '1:10:end';
%     BatchOpt.RandomStart  = true;
%     obj.mibModel.resliceDataset([], [], BatchOpt);
%
%   **Example 4** - keep 10 randomly picked z-slices, the same ones on each run
%
%   .. code-block:: matlab
%
%
%     BatchOpt.Mode         = {'Random selection'};
%     BatchOpt.Dimension    = {'depth'};
%     BatchOpt.SliceNumbers = '10';
%     BatchOpt.RandomSeed   = {5};
%     obj.mibModel.resliceDataset([], [], BatchOpt);
%

% Updates
%

if nargin < 3; orientation  = []; end
if nargin < 2; sliceNumbers = []; end

%% populate BatchOpt with default values
BatchOpt    = struct();
BatchOpt.id = obj.getActiveId();
BatchOpt.Mode = {'Interval slicing', {'Interval slicing', 'Random selection'}};

if isempty(orientation); orientation = obj.I{BatchOpt.id}.orientation; end
if orientation == 0;     orientation = obj.I{BatchOpt.id}.orientation; end

switch orientation
    case 1; BatchOpt.Dimension = {'height'};
    case 2; BatchOpt.Dimension = {'width'};
    case 3; BatchOpt.Dimension = {'depth'};
    otherwise
        utils.dlgs.showErrorDialog(obj.getProgressBarParent(), ...
            sprintf('MibModel.resliceDataset: unsupported orientation %d', orientation), 'Error');
        notify(obj, 'StopProtocol');
        return;
end
BatchOpt.Dimension{2} = {'height', 'width', 'depth'};

if isempty(sliceNumbers)
    BatchOpt.SliceNumbers = '1:2:end';
else
    BatchOpt.SliceNumbers = num2str(sliceNumbers);
end
BatchOpt.RandomStart = false;
BatchOpt.RandomSeed  = {0, [0, 2^32-1], 'on'};
BatchOpt.showWaitbar = true;

BatchOpt.mibBatchSectionName = 'Ribbon -> Dataset';
BatchOpt.mibBatchActionName  = 'Slice -> Stride reslicing';
BatchOpt.mibBatchTooltip.Mode         = 'Interval slicing: keep the listed slices; Random selection: keep a number of randomly picked slices';
BatchOpt.mibBatchTooltip.Dimension    = 'Dimension to reslice';
BatchOpt.mibBatchTooltip.SliceNumbers = 'Interval slicing: indices of slices to keep, for example "1, 10:10:end"; Random selection: number of slices to pick, for example "10"';
BatchOpt.mibBatchTooltip.RandomStart  = 'Interval slicing: start from a randomly picked slice, for example "1:5:end" starts from any of the slices 1 to 5';
BatchOpt.mibBatchTooltip.RandomSeed   = 'Seed for Random start and Random selection; 0 - different slices each time, any other number - the same slices each time';
BatchOpt.mibBatchTooltip.showWaitbar  = 'Show or not the progress bar during execution';

if nargin == 4  % batch mode
    if isstruct(BatchOptIn) == 0
        if isscalar(BatchOptIn) && isnan(BatchOptIn)
            BatchOpt = rmfield(BatchOpt, 'id');
            notify(obj, 'SyncBatch', core.ToggleEventData(BatchOpt));
        else
            ErrorDlgOpt.winTitle       = 'BatchOpt Error';
            ErrorDlgOpt.optionalPrefix = 'Error in MibModel.resliceDataset';
            ErrorDlgOpt.err            = 'A structure as the 4th parameter is required!';
            notify(obj, 'ShowErrorDialog', core.ToggleEventData(ErrorDlgOpt));
        end
        return;
    else
        BatchOpt = utils.updateBatchOptCombineFields_Shared(BatchOpt, BatchOptIn);
    end
end

%% interactive dialog
if nargin < 4
    dlgOpt.WindowHeight = 346;
    dlgOpt.HeaderLines = 2;
    answer = utils.dlgs.inputUniversalDlg(obj.getProgressBarParent(), ...
        sprintf('Slice range: 1:%d\n(all others will be deleted)', obj.I{BatchOpt.id}.dim_yxzct(orientation)), ...
        {'Mode:', 'Dimension:', ...
         sprintf('Interval slicing: slices to keep (e.g. 1, 5, 20:30, 50:5:end)\nRandom selection: number of slices to pick (e.g. 10)'), ...
         'Random start (1:5:end starts from a random slice 1 to 5):', ...
         'Random seed (0 - different slices each time):'}, ...
        {[BatchOpt.Mode{2}, find(ismember(BatchOpt.Mode{2}, BatchOpt.Mode{1}), 1)], ...
         [BatchOpt.Dimension{2}, find(ismember(BatchOpt.Dimension{2}, BatchOpt.Dimension{1}), 1)], ...
         BatchOpt.SliceNumbers, BatchOpt.RandomStart, ...
         struct('Spinner', true, 'Value', BatchOpt.RandomSeed{1}, 'Limits', BatchOpt.RandomSeed{2}, 'Step', 1, 'Round', true)}, ...
        'Reslice dataset', dlgOpt);
    if isempty(answer); return; end

    BatchOpt.Mode(1) = answer(1);
    BatchOpt.Dimension(1) = answer(2);
    BatchOpt.SliceNumbers = answer{3};
    BatchOpt.RandomStart = answer{4};
    BatchOpt.RandomSeed{1} = answer{5};
end

%% define parameters - after the dialog, which may change the dimension
switch BatchOpt.Dimension{1}
    case 'height'; orientation = 1;
    case 'width';  orientation = 2;
    case 'depth';  orientation = 3;
end
maxSlice = obj.I{BatchOpt.id}.dim_yxzct(orientation);

%%
randomSelection = strcmp(BatchOpt.Mode{1}, 'Random selection');
if randomSelection || BatchOpt.RandomStart
    % own stream, seeded from the clock when the seed is 0: the global generator starts from the
    % same seed in each MATLAB session, which would repeat the same "random" slices
    randomSeed = BatchOpt.RandomSeed{1};
    if randomSeed == 0; randomSeed = 'shuffle'; end
    randomStream = RandStream('mt19937ar', 'Seed', randomSeed);
end

sliceStr = strrep(BatchOpt.SliceNumbers, 'end', num2str(maxSlice));

startingSlices = [];    % picked starting slices, one per range with a step
if randomSelection
    numberOfSlices = str2double(BatchOpt.SliceNumbers);
    if ~(numberOfSlices >= 1 && numberOfSlices <= maxSlice && mod(numberOfSlices, 1) == 0)    % also catches NaN
        utils.dlgs.showErrorDialog(obj.getProgressBarParent(), ...
            sprintf('Random selection needs the number of slices to pick: a whole number from 1 to %d', maxSlice), 'Error');
        notify(obj, 'StopProtocol');
        return;
    end
    sliceStr = char(strjoin(string(sort(randperm(randomStream, maxSlice, numberOfSlices))), ', '));
elseif BatchOpt.RandomStart
    rangeElement = '([^\s,;:\[\]]+)';
    [ranges, separators] = regexp(sliceStr, ...
        [rangeElement '\s*:\s*' rangeElement '\s*:\s*' rangeElement], 'tokens', 'split');
    for rangeId = 1:numel(ranges)
        rangeValues = str2num(strjoin(ranges{rangeId}, ', ')); %#ok<ST2NM>  % [start, step, stop]
        if numel(rangeValues) == 3
            maxShift = floor(min(abs(rangeValues(2)) - 1, abs(rangeValues(3) - rangeValues(1))));
            if maxShift > 0
                rangeValues(1) = rangeValues(1) + sign(rangeValues(2)) * randi(randomStream, [0, maxShift]);
            end
            startingSlices(end+1) = rangeValues(1); %#ok<AGROW>
            ranges{rangeId} = sprintf('%.15g:%.15g:%.15g', rangeValues);
        else    % not a valid range, keep the text for the format check below
            ranges{rangeId} = strjoin(ranges{rangeId}, ':');
        end
    end
    sliceStr = strjoin(separators, ranges);
end
keepSlices = str2num(sliceStr); %#ok<ST2NM>

if isempty(keepSlices)
    utils.dlgs.showErrorDialog(obj.getProgressBarParent(), 'Wrong slice number format!', 'Error');
    return;
end

dsOpts.showWaitbar  = BatchOpt.showWaitbar;
dsOpts.ParentFigure = obj.mibGUI;
dsOpts.sliceExpression = sliceStr;  % start, step and stop for the action log
result = obj.I{BatchOpt.id}.resliceDataset(keepSlices, orientation, dsOpts);
if result == 0; notify(obj, 'StopProtocol'); return; end

% count user's points
obj.preferences.Users.Tiers.numberOfTransformations = obj.preferences.Users.Tiers.numberOfTransformations + 1;
notify(obj, 'UpdateUserScore');

BatchOpt = rmfield(BatchOpt, 'id');
notify(obj, 'SyncBatch', core.ToggleEventData(BatchOpt));
% no keepBackup: the dimensions changed and no snapshot was stored, so older undo entries must be cleared
notify(obj, 'NewDataset', core.ToggleEventData(struct('index', obj.getActiveId())));
notify(obj, 'ShowImage');

if randomSelection || BatchOpt.RandomStart
    details = sprintf('Kept slices: %s (%d in total)', sliceStr, numel(keepSlices));
    if ~randomSelection && isempty(startingSlices)
        message = 'Random start was not used: there is no range with a step, such as 1:5:end';
    else
        if randomSelection
            message = sprintf('Random selection, picked slices: %d of %d', numel(keepSlices), maxSlice);
        else
            message = sprintf('Random start, starting slice: %s', strjoin(string(startingSlices), ', '));
        end
        details = sprintf('%s\nRandom seed: %d', details, randomStream.Seed);
    end
    if nargin < 4
        msgOpt.MsgBoxOnly   = true;
        msgOpt.Icon         = 'puffin_info';
        msgOpt.HeaderLines  = 2;
        utils.dlgs.inputUniversalDlg(obj.getProgressBarParent(), message, {''}, {details}, 'Reslice dataset', msgOpt);
    else    % a message box would stop a batch protocol on each dataset
        fprintf('Reslice dataset: %s\n    %s\n', message, strrep(details, newline, sprintf('\n    ')));
    end
end
end
