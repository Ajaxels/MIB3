function result = convertAbsoluteToRelativePath(absolutePath, relativePath, templateText)
% CONVERTABSOLUTETORELATIVEPATH - convert absolute path into relative path, where the part of the absolute.
%
% Syntax:
%   .. code-block:: matlab
%
%       function result = convertAbsoluteToRelativePath(absolutePath, relativePath, templateText)
%
% path that is matching the relative path is replaced with the
% templateText.
%
% Input Arguments:
%   - **absolutePath** - string with the absolute path, for example "c:\myfiles\dir1\subdir1"
%   - **relativePath** - string with the relative path, for example "c:\myfiles\dir2\subdir2"
%   - **templateText** - string with the template text to be inserted instead of the relativePath, for example "[RELATIVE]"
%
% Output Arguments:
%   - **result** - string with the replaced string.
%     When relativePath is not found in the absolutePath, result is equal to
%     absolutePath. Otherwise, the result = "[RELATIVE]\..\..\dir1\subdir1"
%
% Usage:
%
%   .. note::
%      The reverse operation is done using ``deepmib.convertRelativeToAbsolutePath``.
%
%   **Example 1** - convert an absolute path to a relative one
%
%   .. code-block:: matlab
%
%      absolutePath = 'c:\myfiles\dir1\subdir1';
%      relativePath = 'c:\myfiles\dir2\subdir2';
%      templateText = '[RELATIVE]';
%      result = deepmib.convertAbsoluteToRelativePath(absolutePath, relativePath, templateText);
%      % result = '[RELATIVE]\..\..\dir1\subdir1'
%

result = absolutePath;

% fix the slash characters 
absolutePath = strrep(absolutePath, '/', filesep);
absolutePath = strrep(absolutePath, '\', filesep);
relativePath = strrep(relativePath, '/', filesep);
relativePath = strrep(relativePath, '\', filesep);

if ispc
    % check whether the absolutePath and relativePath are on different logical drives
    % if they are on different drives return []
    if ~strcmpi(absolutePath(1:2), relativePath(1:2))
        return;
    end
end

if contains(absolutePath, relativePath, 'IgnoreCase', true)
    % relative path is included into the abosulte path
    % the root of a drive ends with a slash ("C:\"), it has to stay in the result
    if relativePath(end) == filesep; templateText = [templateText filesep]; end
    result = strrep(absolutePath, relativePath, templateText);
else
    clippedPath = fileparts(relativePath);
    % the root is reached and the paths have no common part, for example they are on different
    % network servers: the absolute path is returned
    if isempty(clippedPath) || strcmp(clippedPath, relativePath); return; end
    result = deepmib.convertAbsoluteToRelativePath(absolutePath, clippedPath, fullfile(templateText, '..'));
end
end
