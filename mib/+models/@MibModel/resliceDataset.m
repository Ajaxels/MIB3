function resliceDataset(obj, sliceNumbers, orientation, BatchOptIn)
% RESLICEDATASET - Keep only specified slices; remove all others (stride-reslicing).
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
% ``'1:10:end'`` in the ``SliceNumbers`` field.  Delegates to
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
%     - ``.Dimension`` - [cell] reslice dimension (default: ``{'depth'}``).
%       Allowed values: ``{'height', 'width', 'depth'}``
%     - ``.SliceNumbers`` - [string] MATLAB index expression; ``'end'`` is
%       substituted with the actual maximum (default: ``'1:2:end'``)
%     - ``.RandomStart`` - [logical] shift the start of each ``start:step:stop``
%       range in ``SliceNumbers`` by a random whole number from ``0`` to
%       ``step-1`` (default: ``false``). A shift by the full step is not used: it
%       gives the same series as no shift, but without its first slice. The shift
%       is limited so that at least one slice of the range is kept. Each range gets
%       its own shift; single indices and ranges without a step are not changed.
%       For a negative step the start is shifted in the direction of the step.
%       The picked starting slice and the resulting slice expression are reported
%       in a message box, or in the command window in the batch mode
%     - ``.showWaitbar`` - [logical] show the progress dialog (default: ``true``)
%     - ``.id`` - *(optional)* dataset index 1-9, default = ``obj.getActiveId()``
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

% Updates
%

if nargin < 3; orientation  = []; end
if nargin < 2; sliceNumbers = []; end

%% populate BatchOpt with default values
BatchOpt    = struct();
BatchOpt.id = obj.getActiveId();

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
BatchOpt.showWaitbar = true;

BatchOpt.mibBatchSectionName = 'Ribbon -> Dataset';
BatchOpt.mibBatchActionName  = 'Slice -> Stride reslicing';
BatchOpt.mibBatchTooltip.Dimension    = 'Dimension to reslice';
BatchOpt.mibBatchTooltip.SliceNumbers = 'Indices of slices to keep, for example: "1, 10:10:end"';
BatchOpt.mibBatchTooltip.RandomStart  = 'Start from a randomly picked slice, for example "1:5:end" starts from any of the slices 1 to 5';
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
    dlgOpt.WindowHeight = 244;
    dlgOpt.HeaderLines = 2;
    answer = utils.dlgs.inputUniversalDlg(obj.getProgressBarParent(), ...
        sprintf('Slice range: 1:%d\n(all others will be deleted)', obj.I{BatchOpt.id}.dim_yxzct(orientation)), ...
        {'Dimension:', 'Slice index(es) to keep (e.g. 1, 5, 10, 20:30, 50:5:end):', ...
         'Random start (1:5:end starts from a random slice 1 to 5):'}, ...
        {[BatchOpt.Dimension{2}, find(ismember(BatchOpt.Dimension{2}, BatchOpt.Dimension{1}), 1)], ...
         BatchOpt.SliceNumbers, BatchOpt.RandomStart}, ...
        'Reslice dataset', dlgOpt);
    if isempty(answer); return; end

    BatchOpt.Dimension(1) = answer(1);
    BatchOpt.SliceNumbers = answer{2};
    BatchOpt.RandomStart = answer{3};
end

%% define parameters - after the dialog, which may change the dimension
switch BatchOpt.Dimension{1}
    case 'height'; orientation = 1;
    case 'width';  orientation = 2;
    case 'depth';  orientation = 3;
end
maxSlice = obj.I{BatchOpt.id}.dim_yxzct(orientation);

%%
sliceStr = strrep(BatchOpt.SliceNumbers, 'end', num2str(maxSlice));

startingSlices = [];    % picked starting slices, one per range with a step
if BatchOpt.RandomStart
    % own stream seeded from the clock: the global generator starts from the same seed in each
    % MATLAB session, which would repeat the same "random" starts
    randomStream = RandStream('mt19937ar', 'Seed', 'shuffle');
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

if BatchOpt.RandomStart
    if isempty(startingSlices)
        message = 'Random start was not used: there is no range with a step, such as 1:5:end';
    else
        message = sprintf('Random start, starting slice: %s', strjoin(string(startingSlices), ', '));
    end
    details = sprintf('Kept slices: %s (%d in total)', sliceStr, numel(keepSlices));
    if nargin < 4
        msgOpt.MsgBoxOnly   = true;
        msgOpt.Icon         = 'puffin_info';
        msgOpt.HeaderLines  = 2;
        msgOpt.WindowHeight = 170;
        utils.dlgs.inputUniversalDlg(obj.getProgressBarParent(), message, {''}, {details}, 'Reslice dataset', msgOpt);
    else    % a message box would stop a batch protocol on each dataset
        fprintf('Reslice dataset: %s\n    %s\n', message, details);
    end
end
end
