%% PACKAGE THE MATLAB VERSION OF MIB3
% Packs the MATLAB version of MIB3 into deployed/matlab/MIB3_Matlab_<version>.zip,
% for example MIB3_Matlab_2026-12.zip. The website and "Update" in MIB use the
% same file under the name MIB3_Matlab.zip.
%
% The files are taken from the last commit (git archive) and not from the
% folder. Everything that is not in git is therefore left out: .asv files,
% mib/plugins/MyPlugins, local preference overrides, docs/.cache. For the same
% reason changes that are not committed yet are NOT in the archive; the script
% lists them in a warning. For a release run it on the commit with the tag.
%
% "mib" has to stay at the top level of the archive: "Update" in MIB unpacks it
% over the existing installation (updateBtn_Callback in
% mib/+controllers/@UpdateCheck/UpdateCheck.m).
%
% Requires git on the system path; works on Windows, Linux and macOS. No
% toolboxes and no MATLAB Compiler are needed.

PROJECT_ROOT = string(fileparts(fileparts(mfilename('fullpath'))));
OS_ID = 'matlab';
PACKAGE_CONTENT = ["mib", "docs", "docs_api", "deployment", "LICENSE", "README.md"];

% the version (release "2027.01", development build "2027.01.58") is written
% down only in mib/+utils/getMibVersion.m
VERSION_FILE = "mib/+utils/getMibVersion.m";
addpath(fullfile(PROJECT_ROOT, "mib"));
[~, VERSION] = utils.getMibVersion();
VERSION = string(VERSION);

gitCommand = sprintf('git -C "%s"', PROJECT_ROOT);
contentList = char(join(PACKAGE_CONTENT, " "));

% changed files and new files that are not ignored by git: none of these changes get into the archive
[status, changedFiles] = system(sprintf('%s status --porcelain --untracked-files=all -- %s', gitCommand, contentList));
if status ~= 0
    error('packageMatlab:noGit', 'git does not work in %s:\n%s', PROJECT_ROOT, changedFiles);
end
if contains(changedFiles, VERSION_FILE)
    % the name of the archive would not match the version inside it
    error('packageMatlab:versionNotCommitted', '%s has changes that are not committed, commit it first', VERSION_FILE);
end
if ~isempty(strtrim(changedFiles))
    warning('packageMatlab:notCommitted', ...
        'These files are not committed, the archive gets their last committed version or not at all:\n%s', changedFiles);
end

% stop when something essential is missing or a backup file was committed by mistake
[status, committedFiles] = system(sprintf('%s ls-tree -r --name-only HEAD -- %s', gitCommand, contentList));
if status ~= 0
    error('packageMatlab:noFileList', 'git could not list the files:\n%s', committedFiles);
end
committedFiles = splitlines(string(strtrim(committedFiles)));
missingFiles = setdiff(["mib/mib3.m", VERSION_FILE, "docs/html/index.html", "LICENSE", "README.md"], committedFiles);
if ~isempty(missingFiles)
    error('packageMatlab:missingFiles', 'Missing in the last commit: %s', join(missingFiles, ", "));
end
unwantedFiles = committedFiles(endsWith(committedFiles, ".asv") | contains(committedFiles, "/MyPlugins/"));
if ~isempty(unwantedFiles)
    error('packageMatlab:unwantedFiles', 'These files should not be in git:\n%s', join(unwantedFiles, newline));
end

% the version in the file name as in the other installers: 2026.12 -> 2026-12, 2026.12.51 -> 2026-1251
versionParts = split(VERSION, ".");
outputDir = fullfile(PROJECT_ROOT, "deployed", OS_ID);
outputFile = fullfile(outputDir, sprintf("MIB3_Matlab_%s-%s.zip", versionParts(1), join(versionParts(2:end), "")));
if ~isfolder(outputDir); mkdir(outputDir); end

% autocrlf and eol: the same line endings (LF) on every system, whatever the git settings of the computer
fprintf('Packing %d files...\n', numel(committedFiles));
[status, commandOutput] = system(sprintf( ...
    '%s -c core.autocrlf=false -c core.eol=lf archive --format=zip -9 --output="%s" HEAD %s', ...
    gitCommand, outputFile, contentList));
if status ~= 0
    error('packageMatlab:archiveFailed', 'git archive failed:\n%s', commandOutput);
end

[~, commitName] = system(sprintf('%s log -1 --format="%%h, %%ad, %%s" --date=short', gitCommand));
outputInfo = dir(outputFile);
fprintf('MIB3 %s is packed: %s (%.0f MB)\nCommit: %s\n', VERSION, outputFile, outputInfo.bytes/1e6, strtrim(commitName));
