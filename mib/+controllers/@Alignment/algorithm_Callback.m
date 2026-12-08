function algorithm_Callback(obj)
% ALGORITHM_CALLBACK - Toggle widget enable/disable based on the selected algorithm.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.algorithm_Callback()
%
% Reads ``obj.view.handles.Algorithm.Value``, then enables only the widgets
% relevant to that algorithm. ``HDD_Mode`` is enabled only for drift / template
% / feature-based; AMST disables ``Subarea`` and forces ``cropped`` mode;
% ``Automatic feature-based`` (v1) disables ``Subarea`` because it always
% detects on the whole slice (v2 honours it); the feature-based variants
% restrict ``TransformationType`` to a method-specific subset. The manual
% rectangle widgets (``minX/maxX/minY/maxY``, ``getSearchWindow``) are enabled
% only while ``Subarea`` is enabled and set to ``'Manually specified'``. The
% ``Subarea`` value itself is kept, so it is restored when switching back.
% For ``Manual``, ``previewFeaturesBtn`` becomes the settings button of that
% mode (:meth:`manualSettingsDlg`, ``settings_16px.png`` icon); the mlapp icon
% and tooltip (``obj.previewButtonDefaults``) come back with any other
% algorithm, which also ends a running Manual session. ``BigData_PyramidLevel``
% is disabled for ``Manual``, which works at the pyramid level on screen.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.Alignment.algorithm_Callback: triggered\n');
end
h = obj.view.handles;
methodSelected = h.Algorithm.Value;

% Default: turn off all situational widgets
optionalTags = {'ColorChannel','IntensityGradient','TransformationType', ...
    'TransformationMode','CorrelateWith','TransformationDegree', ...
    'FeatureDetectorType','previewFeaturesBtn','MedianSize', ...
    'UseParallelComputing'};
for k = 1:numel(optionalTags)
    if isfield(h, optionalTags{k})
        h.(optionalTags{k}).Enable = 'off';
    end
end
subareaEnabled = true;

hddModeValue = h.HDD_Mode.Value;
h.HDD_Mode.Enable = 'off';
h.HDD_Mode.Value = false;

helpText = '';
switch methodSelected
    case 'Drift correction'
        helpText = 'Use Drift correction for small shifts between comparably sized images.';
        enableWidgets(h, {'ColorChannel','IntensityGradient','CorrelateWith','HDD_Mode'});
        h.HDD_Mode.Value = hddModeValue;

    case 'Template matching'
        helpText = 'Use Template matching when one stack is smaller than the other.';
        enableWidgets(h, {'ColorChannel','IntensityGradient','CorrelateWith'});

    case {'Automatic feature-based', 'Automatic feature-based v2'}
        helpText = 'Use automatic feature detection to align slices.';
        enableWidgets(h, {'TransformationType','TransformationMode','FeatureDetectorType', ...
            'previewFeaturesBtn','ColorChannel','HDD_Mode','UseParallelComputing'});
        h.HDD_Mode.Value = hddModeValue;

        if strcmp(methodSelected, 'Automatic feature-based')
            allowed = {'similarity', 'affine', 'projective'};
            subareaEnabled = false;     % v1 always detects on the whole slice
        else
            allowed = {'translation', 'rigid', 'similarity', 'affine'};
        end
        h.TransformationType.Items = allowed;
        h.TransformationType.Value = allowed{1};
        obj.BatchOpt.TransformationType{2} = allowed;
        obj.BatchOpt.TransformationType{1} = allowed{1};

    case 'AMST: median-smoothed template'
        helpText = sprintf(['Align dataset to a Z-median-smoothed version of itself, compensating ' ...
            'for local deformations.\nThe dataset must be pre-aligned with Drift correction.']);
        enableWidgets(h, {'TransformationType','previewFeaturesBtn','ColorChannel', 'MedianSize','UseParallelComputing'});

        allowed = {'similarity', 'affine', 'projective'};
        h.TransformationType.Items = allowed;
        h.TransformationType.Value = 'affine';
        obj.BatchOpt.TransformationType{2} = allowed;
        obj.BatchOpt.TransformationType{1} = 'affine';

        h.TransformationMode.Value = 'cropped';
        obj.BatchOpt.TransformationMode{1} = 'cropped';
        subareaEnabled = false;

    case 'Single landmark point'
        helpText = sprintf(['Use the Brush or Annotation tool to mark two corresponding spots on ' ...
            'consecutive slices.\nThe dataset is translated to align the marked spots.']);
        % BigData honours extended/cropped; the in-memory path always extends, so
        % only expose the choice for BigData. Default to extended either way.
        if obj.isBigData; enableWidgets(h, {'TransformationMode'}); end
        h.TransformationMode.Value = 'extended';
        obj.BatchOpt.TransformationMode{1} = 'extended';

    case 'Three landmark points'
        helpText = sprintf(['Use the Brush tool to mark three corresponding spots on consecutive ' ...
            'slices. The dataset is transformed to align the marked spots. ' ...
            '\n\nThe Landmark mode is recommended instead.']);
        if obj.isBigData; enableWidgets(h, {'TransformationMode'}); end
        h.TransformationMode.Value = 'extended';
        obj.BatchOpt.TransformationMode{1} = 'extended';

    case 'Landmarks, multi points'
        helpText = sprintf(['Use annotation name to mark corresponding points or selection-with-brush to mark corresponding spots on ' ...
            'consecutive slices.\nThe dataset is transformed to align the marked areas.']);
        enableWidgets(h, {'TransformationType','TransformationMode'});
        allowed = {'non reflective similarity', 'similarity', 'affine', 'projective'};
        h.TransformationType.Items = allowed;
        obj.BatchOpt.TransformationType{2} = allowed;

    case 'Color channels, multi points'
        helpText = sprintf(['Select the colour channel to move and use annotations to identify ' ...
            'corresponding spots:\ntext = point id\nvalue = colour channel id.']);
        enableWidgets(h, {'TransformationType','TransformationMode','ColorChannel'});
        allowed = {'non reflective similarity', 'similarity', 'affine', 'projective'};
        h.TransformationType.Items = allowed;
        obj.BatchOpt.TransformationType{2} = allowed;
        h.TransformationMode.Value = 'cropped';
        obj.BatchOpt.TransformationMode{1} = 'cropped';

    case 'Manual'
        helpText = sprintf(['Align each slice to the previous one with the mouse in the image view. ' ...
            'Press Continue to start, align the pairs, press Continue again to apply.']);
        enableWidgets(h, {'TransformationType','TransformationMode','ColorChannel','previewFeaturesBtn'});
        allowed = {'translation', 'rigid', 'similarity', 'affine'};
        h.TransformationType.Items = allowed;
        if ~ismember(h.TransformationType.Value, allowed); h.TransformationType.Value = allowed{1}; end
        obj.BatchOpt.TransformationType{2} = allowed;
        obj.BatchOpt.TransformationType{1} = h.TransformationType.Value;
        subareaEnabled = false;
end

% previewFeaturesBtn opens the settings of the Manual mode, with the settings icon
if isfield(h, 'previewFeaturesBtn') && ~isempty(obj.previewButtonDefaults)
    if strcmp(methodSelected, 'Manual')
        h.previewFeaturesBtn.Icon = fullfile(obj.mibModel.mibPath, 'assets', 'icons', 'settings_16px.png');
        h.previewFeaturesBtn.Tooltip = 'Settings of the manual alignment: correlation area and overlay colours';
    else
        h.previewFeaturesBtn.Icon = obj.previewButtonDefaults.Icon;
        h.previewFeaturesBtn.Tooltip = obj.previewButtonDefaults.Tooltip;
    end
end

% The BigData analysis level is not used by Manual: it shows and correlates at
% the pyramid level on screen
if isfield(h, 'BigData_PyramidLevel')
    h.BigData_PyramidLevel.Enable = ~strcmp(methodSelected, 'Manual');
end

% A Manual session runs only while Manual is the selected algorithm
if ~strcmp(methodSelected, 'Manual') && ~isempty(obj.manual)
    obj.manualStop('The manual alignment session was ended because another algorithm was selected; nothing was applied.');
end

% Subarea and its manual-rectangle widgets; the rectangle is editable only
% while Subarea is available and set to 'Manually specified'
h.Subarea.Enable = subareaEnabled;
manualAreaEnabled = subareaEnabled && strcmp(h.Subarea.Value, 'Manually specified');
manualAreaTags = {'minX', 'maxX', 'minY', 'maxY', 'getSearchWindow'};
for k = 1:numel(manualAreaTags)
    if isfield(h, manualAreaTags{k})
        h.(manualAreaTags{k}).Enable = manualAreaEnabled;
    end
end

h.landmarkHelpText.Text = helpText;
h.landmarkHelpText.Tooltip = helpText;

end

function enableWidgets(h, tags)
% ENABLEWIDGETS - Local helper that turns ``Enable = 'on'`` on every present widget tag.
for k = 1:numel(tags)
    if isfield(h, tags{k})
        h.(tags{k}).Enable = 'on';
    end
end
end
