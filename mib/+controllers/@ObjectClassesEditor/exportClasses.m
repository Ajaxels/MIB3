function exportClasses(obj)
% EXPORTCLASSES - Save the ranges and their classes to a CSV file (button Save).
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.exportClasses()
%
% Writes one row per range of ``labels.objectClasses`` of the active dataset
% with the columns ``First``, ``Last``, ``Class``; a range with no class (one
% that takes indices out of an enclosing range) has an empty ``Class``. The
% file is read back by importClasses. The dialog starts in the folder of the
% model file, or of the image when the model was not saved yet.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ObjectClassesEditor.exportClasses: triggered\n');
end
[dataset, problem] = obj.activeDataset();
if ~isempty(problem); return; end
objectClasses = dataset.labels.objectClasses;
if isempty(objectClasses.ranges)
    uialert(obj.view.gui, 'There are no ranges to save', 'Save', 'Icon', 'info');
    return;
end

startFolder = fileparts(dataset.labels.filename);
if isempty(startFolder) || ~isfolder(startFolder)
    startFolder = fileparts(dataset.image.filename);
end
[filename, pathname] = uiputfile({'*.csv', 'Comma-separated values (*.csv)'}, ...
    'Save object classes', fullfile(startFolder, 'ObjectClasses.csv'));
figure(obj.view.gui);
if isequal(filename, 0); return; end

classNames = repmat({''}, size(objectClasses.ranges, 1), 1);
named = objectClasses.ranges(:, 3) > 0;
classNames(named) = objectClasses.names(objectClasses.ranges(named, 3));
exportTable = table(objectClasses.ranges(:, 1), objectClasses.ranges(:, 2), classNames, ...
    'VariableNames', {'First', 'Last', 'Class'});
try
    writetable(exportTable, fullfile(pathname, filename));
catch err
    uialert(obj.view.gui, err.message, 'Save');
    return;
end
fprintf('MIB: %d object class ranges saved to %s\n', height(exportTable), fullfile(pathname, filename));
end
