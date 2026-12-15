function loadProtocol(obj)
% LOADPROTOCOL - load a protocol from a .mibProtocol file via a dialog.
%
% Syntax:
%   .. code-block:: matlab
%
%       obj.loadProtocol()
%
% Stores an undo snapshot before replacing the current protocol.
%
% Usage:
%   Example 1::
%
%     obj.loadProtocol();
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.BatchProcessing.loadProtocol: triggered\n');
end

if isempty(obj.mibModel.I{obj.mibModel.id}.image.filename)
    path = obj.mibModel.currentDirectory;
else
    path = fileparts(obj.mibModel.I{obj.mibModel.id}.image.filename);
    if isempty(path); path = obj.mibModel.currentDirectory; end
end

[filename, path] = utils.dlgs.mibUiGetFile(...
    {'*.mibProtocol',  'Matlab format (*.mibProtocol)'; ...
    '*.*',  'All Files (*.*)'}, ...
    'Load a protocol...', path);
if isequal(filename,0); return; end % check for cancel

res = load(fullfile(path, filename{1}), '-mat');
obj.backupProtocol();   % store the current protocol
obj.Protocol = res.Protocol;
% protocols saved up to build 2026.11.44 start Image converter as the plugin
% 'ImageConverter' of 'Ribbon -> Plugins'; it is now controllers.ImageConverter
% of 'Ribbon -> Home'
for stepId = 1:numel(obj.Protocol)
    if strcmp(obj.Protocol(stepId).mibBatchActionName, 'Convert image files')
        obj.Protocol(stepId).Command = strrep(obj.Protocol(stepId).Command, ...
            '''ImageConverter''', '''controllers.ImageConverter''');
        obj.Protocol(stepId).mibBatchSectionName = 'Ribbon -> Home';
    end
end
obj.protocolListIndex = 1;
obj.updateProtocolList();
obj.protocolList_SelectionCallback();
end
