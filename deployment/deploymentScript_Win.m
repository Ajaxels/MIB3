%% UPDATE THE VERSION in mib/+utils/getMibVersion.m!
%% ADDONS:
% - Computer Vision Toolbox Model for SOLOv2 Instance Segmentation
% - Deep Learning Toolbox Converter for ONNX Model Format
% - Deep Learning Toolbox Converter for TensorFlow Models

% the MIB3 folder is taken from the location of this script, so it works on any
% computer and on GitHub without editing. Run the whole script (F5): when only
% a section or a selection is run, MATLAB does not know where the script is
PROJECT_ROOT = string(fileparts(fileparts(mfilename('fullpath'))));
if ~isfile(fullfile(PROJECT_ROOT, "mib", "mib3.m"))
    error('deploymentScript:noProjectRoot', ...
        'mib/mib3.m was not found in "%s", run the whole deployment script (F5) and not a part of it', PROJECT_ROOT);
end

% the version (release "2027.01", development build "2027.01.58") is written
% down only in mib/+utils/getMibVersion.m; the web-update file uses the numeric form 2027.0158
addpath(fullfile(PROJECT_ROOT, "mib"));
[~, VERSION] = utils.getMibVersion();
VERSION = string(VERSION);
SHOW_TERMINAL = true;

% deploymentScript_Win_runtime.m sets RUNTIME_ROOT and runs this script: the
% build then goes to deployed/win_runtime, gets a copy of that MATLAB Runtime
% next to the exe (for the Microsoft Store package, see packageMsix_Win.m)
% and no installer. RUNTIME_ROOT is cleared at once, so that a later run of
% this script in the same workspace makes the ordinary build again.
if exist('RUNTIME_ROOT', 'var')
    runtimeRoot = string(RUNTIME_ROOT);
    clear RUNTIME_ROOT
else
    runtimeRoot = "";
end
includeRuntime = strlength(runtimeRoot) > 0;
if includeRuntime
    OS_ID = 'win_runtime';
    % the Runtime must be of the release that compiles: compare VersionInfo.xml
    % of the Runtime with this MATLAB before spending time on the build
    runtimeInfoFile = fullfile(runtimeRoot, "VersionInfo.xml");
    if ~isfile(runtimeInfoFile) || isempty(dir(fullfile(runtimeRoot, "runtime", "win64", "mclmcrrt*.dll")))
        error('deploymentScript:noRuntime', 'No MATLAB Runtime in %s', runtimeRoot);
    end
    runtimeInfo = readstruct(runtimeInfoFile);
    if string(runtimeInfo.release) ~= "R" + version('-release')
        error('deploymentScript:runtimeRelease', 'The MATLAB Runtime in %s is %s, this MATLAB is R%s', ...
            runtimeRoot, string(runtimeInfo.release), version('-release'));
    end
    if ~startsWith(string(version), string(runtimeInfo.version))
        warning('deploymentScript:runtimeUpdate', 'The MATLAB Runtime is %s, this MATLAB is %s', ...
            string(runtimeInfo.version), version);
    end
else
    OS_ID = 'win';  % win, mac, linux
end

% Plugin folders under mib/plugins that must not be shipped, e.g. personal
% or unreleased plugins. compiler.build.StandaloneApplicationOptions has no
% exclude property, so instead of pointing the build at mib/plugins directly
% a filtered copy of that folder is staged in tempdir and used both for the
% compiled archive and for the installer.
EXCLUDE_PLUGINS = "MyPlugins";

stagedPlugins = fullfile(tempdir, "MIB3_build_staging", "plugins");
if isfolder(stagedPlugins); rmdir(stagedPlugins, "s"); end
copyfile(fullfile(PROJECT_ROOT, "mib", "plugins"), stagedPlugins);
for pluginIndex = 1:numel(EXCLUDE_PLUGINS)
    excludedFolder = fullfile(stagedPlugins, EXCLUDE_PLUGINS(pluginIndex));
    if isfolder(excludedFolder); rmdir(excludedFolder, "s"); end
end

% The built user documentation ships next to the executable so that the Help
% buttons open local pages instead of mib.helsinki.fi. Both the installer and
% the copy loop at the end of this script name the destination folder after
% (
% the basename of the source, so docs/html cannot be listed directly - a
% staged folder called "docs" holding "html" gives the wanted docs/html layout.
docsSource = fullfile(PROJECT_ROOT, "docs", "html");
if ~isfolder(docsSource)
    error('deploymentScript:noDocs', ...
        'Built documentation is missing in %s, build docs before packaging', docsSource);
end
stagedDocs = fullfile(tempdir, "MIB3_build_staging", "docs");
if isfolder(stagedDocs); rmdir(stagedDocs, "s"); end
copyfile(docsSource, fullfile(stagedDocs, "html"));

% Licenses of the third-party code sit next to that code in mib/external,
% which is compiled into the archive and not shipped as a folder, so they
% are gathered into licenses/external of a staged copy of mib/licenses.
% The file naming is not uniform (*_license.txt, LICENSE, license.txt,
% license_matGeom.txt, ...), so every file with "license" in its name is
% taken, and its subfolder under mib/external is kept so that, e.g.,
% HistThresh/LICENSE do not overwrite each other.
externalRoot = fullfile(PROJECT_ROOT, "mib", "external");
stagedLicenses = fullfile(tempdir, "MIB3_build_staging", "licenses");
if isfolder(stagedLicenses); rmdir(stagedLicenses, "s"); end
copyfile(fullfile(PROJECT_ROOT, "mib", "licenses"), stagedLicenses);
licenseFiles = dir(fullfile(externalRoot, "**", "*"));
licenseFiles = licenseFiles(~[licenseFiles.isdir] & ...
    contains({licenseFiles.name}, "license", "IgnoreCase", true));
if isempty(licenseFiles)
    error('deploymentScript:noExternalLicenses', ...
        'No license files of external packages found in %s', externalRoot);
end
for fileIndex = 1:numel(licenseFiles)
    relativeFolder = extractAfter(string(licenseFiles(fileIndex).folder), strlength(externalRoot));
    targetFolder = fullfile(stagedLicenses, "external", relativeFolder);
    if ~isfolder(targetFolder); mkdir(targetFolder); end
    copyfile(fullfile(licenseFiles(fileIndex).folder, licenseFiles(fileIndex).name), targetFolder);
end

% Create target build options object, set build properties and build.
%buildOpts = compiler.build.StandaloneApplicationOptions(fullfile(PROJECT_ROOT, "mib", "mib3.m"));
buildOpts = compiler.build.StandaloneApplicationOptions(fullfile(PROJECT_ROOT, "mib", "mib3_deploy.m"));

buildOpts.AdditionalFiles = [
    fullfile(PROJECT_ROOT, "mib", "+controllers"), ...
    fullfile(PROJECT_ROOT, "mib", "+core"), ...
    fullfile(PROJECT_ROOT, "mib", "+deepmib"), ...
    fullfile(PROJECT_ROOT, "mib", "+io"), ...
    fullfile(PROJECT_ROOT, "mib", "+models"), ...
    fullfile(PROJECT_ROOT, "mib", "+utils"), ...
    fullfile(PROJECT_ROOT, "mib", "+views"), ...
    fullfile(PROJECT_ROOT, "mib", "assets"), ...
    fullfile(PROJECT_ROOT, "mib", "external"), ...
    fullfile(PROJECT_ROOT, "mib", "jars"), ...
    fullfile(PROJECT_ROOT, "mib", "legacy"), ...
    stagedPlugins, ...
    ];

buildOpts.AutoDetectDataFiles = true;
buildOpts.OutputDir = fullfile(PROJECT_ROOT, "deployed", OS_ID, "files");
buildOpts.ObfuscateArchive = false;
buildOpts.Verbose = true;
buildOpts.EmbedArchive = true;
buildOpts.ExecutableIcon = fullfile(PROJECT_ROOT, "mib", "assets", "icons", "mib_icon.png");
buildOpts.ExecutableName = "MIB3";
buildOpts.ExecutableSplashScreen = fullfile(PROJECT_ROOT, "mib", "assets", "images", "splashscreen.jpg");
buildOpts.ExecutableVersion = VERSION;
% log file logs all output of the software from console:
% buildOpts.RuntimeLogFile = fullfile(PROJECT_ROOT, "deployed", OS_ID, 'log_file.txt');
buildOpts.SupportPackages = "autodetect";  % none, autodetect
buildOpts.TreatInputsAsNumeric = false;
if SHOW_TERMINAL
    buildResult = compiler.build.standaloneApplication(buildOpts);  % application with the terminal
else
    buildResult = compiler.build.standaloneWindowsApplication(buildOpts);  % application without terminal
end

% Create package options object, set package properties and package.
packageOpts = compiler.package.InstallerOptions(buildResult);
packageOpts.ApplicationName = "MIB3";
packageOpts.AuthorEmail = "ilya.belevich@helsinki.fi";
packageOpts.AuthorCompany = "University of Helsinki";
packageOpts.DefaultInstallationDir = "%ProgramFiles%/MIB3";
packageOpts.InstallerIcon = fullfile(PROJECT_ROOT, "mib", "assets", "icons", "mib_icon.png");
packageOpts.InstallerLogo = fullfile(PROJECT_ROOT, "mib", "assets", "images", "splashscreen_side.jpg");
packageOpts.InstallerName = "MIB3_Win";
packageOpts.InstallerSplash = fullfile(PROJECT_ROOT, "mib", "assets", "images", "splashscreen.jpg");
packageOpts.OutputDir = fullfile(PROJECT_ROOT, "deployed", OS_ID, "installer");
packageOpts.Verbose = true;
packageOpts.Version = VERSION;

packageOpts.Summary = "Image processing, segmentation and visualization of multidimensional microscopy datasets";
packageOpts.Description = join([ ...
    "Microscopy Image Browser (MIB) is a free open-source package for processing, segmentation, analysis and visualization of multidimensional (2D-4D) microscopy datasets.", ...
    "", ...
    "Key features: import and export of the most common microscopy and volume formats, alignment and stitching of image stacks, contrast and intensity adjustments, manual and automatic segmentation including deep learning (DeepMIB), quantification of 2D and 3D objects, direct 3D visualization and custom plugins.", ...
    "", ...
    "Developed at the Electron Microscopy Unit, Institute of Biotechnology, University of Helsinki.", ...
    "http://mib.helsinki.fi", ...
    "", ...
    "This standalone version is compiled under an academic MATLAB license, its use for commercial purposes is prohibited. See the licenses folder of the installation for the full terms."], newline);

% names of the folders as they appear next to the executable
AdditionalFolders = [...
    "assets", ...
    "jars", ...
    "licenses", ...
    "plugins", ...
    "docs"];

% sources for the folders above; licenses, plugins and docs are taken from
% the staged copies so that the external licenses are included,
% EXCLUDE_PLUGINS are missing from the installer as well and the
% documentation keeps its docs/html nesting
AdditionalFolderSources = [...
    fullfile(PROJECT_ROOT, "mib", "assets"), ...
    fullfile(PROJECT_ROOT, "mib", "jars"), ...
    stagedLicenses, ...
    stagedPlugins, ...
    stagedDocs];

AdditionalFiles = [...
    fullfile(PROJECT_ROOT, "mib", "mib3_override_params.md")];

packageAdditionalFiles = AdditionalFolderSources(:);

% append individual files
packageAdditionalFiles = [packageAdditionalFiles; AdditionalFiles(:)];

packageOpts.AdditionalFiles = packageAdditionalFiles;
% the Store package is made from the files folder by packageMsix_Win.m, an
% installer of the runtime build would be the ordinary installer once more
if ~includeRuntime
    compiler.package.installer(buildResult, "Options", packageOpts);
end

% copy folders
for i = 1:numel(AdditionalFolders)
    src = packageAdditionalFiles(i);
    dst = fullfile(PROJECT_ROOT, "deployed", OS_ID, "files", AdditionalFolders(i));
    copyfile(src, dst);
end

% copyfile only adds files, so drop excluded plugins left in the output
% folder by an earlier build
for pluginIndex = 1:numel(EXCLUDE_PLUGINS)
    excludedFolder = fullfile(PROJECT_ROOT, "deployed", OS_ID, "files", "plugins", EXCLUDE_PLUGINS(pluginIndex));
    if isfolder(excludedFolder); rmdir(excludedFolder, "s"); end
end

% copy individual files
for i = numel(AdditionalFolders)+1:numel(packageAdditionalFiles)
    src = packageAdditionalFiles(i);
    [~, fname, ext] = fileparts(src);
    dst = fullfile(PROJECT_ROOT, "deployed", OS_ID, "files", fname + ext);
    copyfile(src, dst);
end

% the MATLAB Runtime next to the exe, in files/runtime; packageMsix_Win.m adds
% its runtime\win64 and bin\win64 to the DLL search path of the package.
% robocopy /MIR copies only what changed since the previous build and removes
% files that are no longer in the Runtime; exit codes below 8 mean success
if includeRuntime
    runtimeTarget = fullfile(PROJECT_ROOT, "deployed", OS_ID, "files", "runtime");
    fprintf('Copying the MATLAB Runtime from %s to %s\n', runtimeRoot, runtimeTarget);
    robocopyStatus = system(sprintf('robocopy "%s" "%s" /MIR /MT:16 /NFL /NDL /NJH /NP', runtimeRoot, runtimeTarget));
    if robocopyStatus >= 8
        error('deploymentScript:runtimeCopy', 'robocopy failed with exit code %d', robocopyStatus);
    end
end
