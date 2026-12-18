function projectPath = findMapsProject(filePath)
% FINDMAPSPROJECT - Tell whether a file is a Thermo Fisher Maps project.
%
% Syntax:
%   .. code-block:: matlab
%
%      projectPath = utils.stitch.findMapsProject(filePath)
%
% The counterpart of :func:`utils.stitch.findAtlasSidecars` and
% :func:`utils.stitch.findMdocSidecar` for Maps: a non-empty result is the "is
% this a Maps project?" test a caller branches on.
%
% The extension alone does not decide it, because Maps uses the generic ``.xml``.
% The file has to open with Maps' own root element (``PerseusProject``), and only
% its first 4 KB are read - a project file is easily 15 MB.
%
% Input Arguments:
%   - **filePath** - [char] full path to the file to test.
%
% Output Arguments:
%   - **projectPath** - [char] ``filePath`` when it is a Maps project, ``''`` for
%     anything else (another XML file, another format, a missing file).
%
% **Example** - branch on the kind of position file:
%
%   .. code-block:: matlab
%
%      if ~isempty(utils.stitch.findMapsProject(selectedFile))
%          project = utils.stitch.readMapsProject(selectedFile);
%      end
%
% See also utils.stitch.readMapsProject, utils.stitch.buildLayoutMaps

arguments
    filePath (1,:) char
end

projectPath = '';
[~, ~, extension] = fileparts(filePath);
if ~strcmpi(extension, '.xml') || ~isfile(filePath); return; end

fileId = fopen(filePath, 'r');
if fileId < 0; return; end
fileHead = fread(fileId, [1 4096], 'uint8=>char');
fclose(fileId);

% The first element, past a byte order mark, an XML declaration and comments.
rootName = regexp(fileHead, '<([A-Za-z_][\w:.-]*)', 'tokens', 'once');
if ~isempty(rootName) && strcmp(rootName{1}, 'PerseusProject')
    projectPath = filePath;
end

end
