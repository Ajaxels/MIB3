function [tileSetIdx, unknownEntries] = matchMapsTileSets(project, requested)
% MATCHMAPSTILESETS - Tile sets of a Maps project named by a list of names.
%
% Syntax:
%   .. code-block:: matlab
%
%      tileSetIdx = utils.stitch.matchMapsTileSets(project, requested)
%      [tileSetIdx, unknownEntries] = utils.stitch.matchMapsTileSets(project, requested)
%
% The one place that says what an entry of ``BatchOpt.MapsTileSets`` stands for:
% the ``.path`` of a tile set is that tile set, the name of a GROUP is every tile
% set below it in natural order of their names. Upper and lower case, ``/`` for
% ``\`` and a trailing ``\`` make no difference.
%
% Input Arguments:
%   - **project** - [struct] as returned by :func:`utils.stitch.readMapsProject`
%   - **requested** - [cell|char] names in stack order; a char with line breaks is
%     split into lines. Empty entries are skipped
%
% Output Arguments:
%   - **tileSetIdx** - [1 x N double] indices into ``project.tileSets`` in stack
%     order; a tile set named twice is kept at its first place
%   - **unknownEntries** - [cell] entries that match nothing
%
% **Example** - the tile sets of one group:
%
%   .. code-block:: matlab
%
%      tileSetIdx = utils.stitch.matchMapsTileSets(project, '094IK-Wa2-100nm\Left-4.5nm');
%      disp({project.tileSets(tileSetIdx).path}');
%
% See also utils.stitch.readMapsProject, utils.stitch.buildLayoutMaps,
% utils.dlgs.selectMapsTileSetsDlg

arguments
    project struct
    requested
end

if ischar(requested) || isstring(requested); requested = splitlines(char(requested)); end
requested = strtrim(requested(:)');
requested = requested(~cellfun(@isempty, requested));
allPaths = {project.tileSets.path};

tileSetIdx = [];
unknownEntries = {};
for entry = requested
    name = strip(strrep(entry{1}, '/', '\'), 'right', '\');
    isMatch = strcmpi(allPaths, name);
    if ~any(isMatch); isMatch = startsWith(allPaths, [name, '\'], 'IgnoreCase', true); end
    if ~any(isMatch)
        unknownEntries{end + 1} = entry{1}; %#ok<AGROW>
        continue;
    end
    [~, matchedIdx] = ismember(utils.stitch.naturalSortFiles(allPaths(isMatch)), allPaths);
    tileSetIdx = [tileSetIdx, matchedIdx(:)']; %#ok<AGROW>
end
tileSetIdx = unique(tileSetIdx, 'stable');
end
