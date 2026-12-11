function importClasses(obj)
% IMPORTCLASSES - Read ranges and their classes from a CSV file (button Load).
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.importClasses()
%
% Reads a table with the columns ``First``, ``Last``, ``Class`` (names in any
% letter case; a file without these names uses its first three columns), as
% written by exportClasses or by a spreadsheet. An empty ``Class`` means "no
% class". The user chooses to replace the current classes or to add the rows
% to them. The rows are applied in file order through
% ``core.ObjectClasses.assign``; the first row that fails (not a whole
% number, beyond the model capacity, crossing another range) cancels the whole
% load with a message naming that row, and the model keeps its classes.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ObjectClassesEditor.importClasses: triggered\n');
end
[dataset, problem] = obj.activeDataset();
if ~isempty(problem); return; end

startFolder = fileparts(dataset.labels.filename);
if isempty(startFolder) || ~isfolder(startFolder)
    startFolder = fileparts(dataset.image.filename);
end
[filename, pathname] = uigetfile({'*.csv', 'Comma-separated values (*.csv)'}, ...
    'Load object classes', startFolder);
figure(obj.view.gui);
if isequal(filename, 0); return; end

try
    importTable = readtable(fullfile(pathname, filename), 'TextType', 'char', ...
        'Delimiter', ',', 'VariableNamingRule', 'preserve');
catch err
    uialert(obj.view.gui, err.message, 'Load');
    return;
end
columnNames = lower(importTable.Properties.VariableNames);
columns = [find(strcmp(columnNames, 'first'), 1), find(strcmp(columnNames, 'last'), 1), ...
    find(strcmp(columnNames, 'class'), 1)];
if numel(columns) < 3
    columns = 1:3;
end
if width(importTable) < 3 || height(importTable) == 0
    uialert(obj.view.gui, 'The file needs the columns First, Last and Class and at least one row', 'Load');
    return;
end
firstIndices = importTable{:, columns(1)};
lastIndices = importTable{:, columns(2)};
classNames = importTable{:, columns(3)};
if isnumeric(classNames)    % an all-empty column is read as NaN
    classNames = repmat({''}, height(importTable), 1);
end
if ~isnumeric(firstIndices) || ~isnumeric(lastIndices)
    uialert(obj.view.gui, 'The First and Last columns must hold numbers', 'Load');
    return;
end

newClasses = dataset.labels.objectClasses;
if newClasses.hasClasses()
    answer = uiconfirm(obj.view.gui, sprintf('Add the %d ranges of the file to the current object classes, or replace them?', ...
        height(importTable)), 'Load', 'Options', {'Add', 'Replace', 'Cancel'}, ...
        'DefaultOption', 1, 'CancelOption', 3);
    switch answer
        case 'Replace'
            newClasses = core.ObjectClasses();
        case 'Cancel'
            return;
    end
end

capacity = dataset.labels.maxMaterials;
for rowId = 1:height(importTable)
    try
        if lastIndices(rowId) > capacity
            error('The index %d is above the capacity of this model, %d', lastIndices(rowId), capacity);
        end
        className = classNames{rowId};
        if ~ischar(className); className = ''; end
        newClasses = newClasses.assign(firstIndices(rowId), lastIndices(rowId), className);
    catch err
        uialert(obj.view.gui, sprintf('Row %d of the file: %s\n\nNothing was loaded.', rowId, err.message), 'Load');
        return;
    end
end
if obj.applyClasses(newClasses)
    fprintf('MIB: %d object class ranges loaded from %s\n', height(importTable), fullfile(pathname, filename));
end
end
