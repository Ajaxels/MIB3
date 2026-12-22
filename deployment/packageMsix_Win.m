%% PACKAGE MIB3 FOR THE MICROSOFT STORE (MSIX)
% Run after deploymentScript_Win_runtime.m: packs the compiled files of
% deployed/win_runtime/files, the MATLAB Runtime in their "runtime" folder
% included, into deployed/win_runtime/msix/MIB3_<version>.msix for upload to
% Partner Center. The Store signs the package on upload, so no certificate is
% needed here. Steps and state: deployment/win_how_to_sign_mib.md.
%
% The Runtime has to be inside the package: a program started from an MSIX
% package does not search PATH for DLLs, so an installed Runtime is never
% found and MIB closes at once (crash 0xc06d007e). The manifest therefore
% adds runtime\runtime\win64 and runtime\bin\win64 of the package to the DLL
% search path (uap6:LoaderSearchPathOverride, at most 5 folders, package
% folders only).
%
% That is not enough for the launcher inside MIB3.exe, which looks for
% mclmcrrt*.dll in the folders of PATH only. The package therefore starts
% MIB3_start.exe (mib3_start.cs), which adds the Runtime folder of the package
% to PATH and starts MIB3.exe. A PC with MATLAB or the MATLAB Runtime on PATH
% hides this problem: test as described in win_how_to_sign_mib.md.
%
% Requires the Windows SDK (makeappx.exe), found automatically under
% "Windows Kits\10\bin". GitHub's Windows runners have it preinstalled.
%
% Local test without signing (Windows Developer Mode on), in PowerShell:
%   Get-AppxPackage *MicroscopyImageBrowser* | Remove-AppxPackage
%   Add-AppxPackage -Register "C:\MATLAB\MIB3\deployed\win_runtime\msix\layout\AppxManifest.xml"
% then start "Microscopy Image Browser" from the Start menu.

PROJECT_ROOT = string(fileparts(fileparts(mfilename('fullpath'))));
OS_ID = 'win_runtime';

% the version (release "2027.01.00", development build "2027.01.58") is written
% down only in mib/+utils/getMibVersion.m; the web-update file uses the numeric form 2027.0158

% the same source deploymentScript_Win.m used for the compiled exe. The Store
% accepts only a package version higher than the last upload: a rebuilt release
% takes the next build number.
addpath(fullfile(PROJECT_ROOT, "mib"));
[~, VERSION] = utils.getMibVersion();
VERSION = string(VERSION);

% Product identity from Partner Center -> Product management -> Product identity;
% must match exactly, or the upload is rejected
IDENTITY_NAME = "IlyaBelevich.MicroscopyImageBrowser";
IDENTITY_PUBLISHER = "CN=1E0D953C-C1A5-48A2-8252-DBC5976E08CB";
PUBLISHER_DISPLAY_NAME = "Ilya Belevich";
DISPLAY_NAME = "Microscopy Image Browser";
DESCRIPTION = "Processing, segmentation and visualization of multidimensional microscopy datasets";

% The Store wants Major.Minor.Build.Revision, each part 0-65535, Revision 0:
% "2027.01.58" -> 2027.1.58.0, "2027.01.00" -> 2027.1.0.0, "2026.10" -> 2026.10.0.0
versionParts = str2double(split(VERSION, "."));
if ~ismember(numel(versionParts), [2, 3]) || any(isnan(versionParts)) || ...
        any(versionParts ~= round(versionParts)) || any(versionParts > 65535)
    error('packageMsix:badVersion', 'the version must look like "2027.01.58", got "%s"', VERSION);
end
if numel(versionParts) == 2; versionParts(3) = 0; end
packageVersion = sprintf('%d.%d.%d.0', versionParts);

filesDir = fullfile(PROJECT_ROOT, "deployed", OS_ID, "files");
if ~isfile(fullfile(filesDir, "MIB3.exe"))
    error('packageMsix:noBuild', 'MIB3.exe is missing in %s, run deploymentScript_Win_runtime.m first', filesDir);
end
if isempty(dir(fullfile(filesDir, "runtime", "runtime", "win64", "mclmcrrt*.dll")))
    error('packageMsix:noRuntime', ['The MATLAB Runtime is missing in %s, run deploymentScript_Win_runtime.m ' ...
        'first: without it the package does not start'], fullfile(filesDir, "runtime"));
end

% makeappx.exe of the newest installed Windows SDK
sdkBin = fullfile(getenv('ProgramFiles(x86)'), 'Windows Kits', '10', 'bin');
makeappxList = dir(fullfile(sdkBin, '10.*', 'x64', 'makeappx.exe'));
if isempty(makeappxList)
    error('packageMsix:noSdk', 'makeappx.exe not found under %s, install the Windows SDK', sdkBin);
end
% each hit sits in bin\<10.0.x.y>\x64: rank the version folders numerically,
% since "10.0.9..." would sort after "10.0.26100..." as text
sdkVersionNames = regexp(string({makeappxList.folder}), '10\.\d+\.\d+\.\d+', 'match', 'once');
sdkVersionKeys = arrayfun(@(name) str2double(split(name, "."))' * [1e15; 1e10; 1e5; 1], sdkVersionNames);
[~, newestIndex] = max(sdkVersionKeys);
makeappx = fullfile(makeappxList(newestIndex).folder, 'makeappx.exe');

% Package layout: the compiled files plus the manifest and the tile logos.
% The logos go to "StoreLogos", not "Assets": the compiled files already have
% an "assets" folder, and Windows folder names are case-insensitive.
% robocopy /MIR copies only what changed since the previous packing (the
% Runtime is several GB) and removes everything else from the layout, the
% logos and the manifest of the previous packing too; /XF skips the build logs
% of MATLAB Compiler. Exit codes below 8 mean success.
msixDir = fullfile(PROJECT_ROOT, "deployed", OS_ID, "msix");
layoutDir = fullfile(msixDir, "layout");
robocopyStatus = system(sprintf('robocopy "%s" "%s" /MIR /MT:16 /XF *.log /NFL /NDL /NJH /NP', filesDir, layoutDir));
if robocopyStatus >= 8
    error('packageMsix:layoutCopy', 'robocopy failed with exit code %d', robocopyStatus);
end

% MIB3_start.exe, the program the package starts; csc.exe is a part of Windows.
% Compiled after robocopy /MIR, which would remove it from the layout
cscCompiler = fullfile(getenv('WINDIR'), 'Microsoft.NET', 'Framework64', 'v4.0.30319', 'csc.exe');
[status, output] = system(sprintf('"%s" /nologo /target:exe /platform:x64 /optimize /out:"%s" "%s"', ...
    cscCompiler, fullfile(layoutDir, "MIB3_start.exe"), fullfile(PROJECT_ROOT, "deployment", "mib3_start.cs")));
if status ~= 0
    error('packageMsix:startProgram', 'compiling mib3_start.cs failed with exit code %d:\n%s', status, output);
end

% Tile logos from deployment/mib_logo.png (RGBA, about 300 px): padded with
% transparent pixels to a square first, so that resizing does not stretch it.
% The 300x300 copy next to the .msix is for Partner Center -> Store listing.
logoDir = fullfile(layoutDir, "StoreLogos");
mkdir(logoDir);
[logoImage, ~, logoAlpha] = imread(fullfile(PROJECT_ROOT, "deployment", "mib_logo.png"));
if isempty(logoAlpha); logoAlpha = 255 * ones(size(logoImage, 1), size(logoImage, 2), 'like', logoImage); end
squareSide = max(size(logoImage, 1), size(logoImage, 2));
padRows = squareSide - size(logoImage, 1);
padColumns = squareSide - size(logoImage, 2);
padBefore = floor([padRows, padColumns] / 2);
padAfter = [padRows, padColumns] - padBefore;
logoImage = padarray(padarray(logoImage, padBefore, 0, 'pre'), padAfter, 0, 'post');
logoAlpha = padarray(padarray(logoAlpha, padBefore, 0, 'pre'), padAfter, 0, 'post');

logoSizes = dictionary(["StoreLogo", "Square44x44Logo", "Square150x150Logo"], [50, 44, 150]);
logoNames = keys(logoSizes);
for logoIndex = 1:numel(logoNames)
    logoSize = logoSizes(logoNames(logoIndex));
    imwrite(imresize(logoImage, [logoSize, logoSize], "bicubic"), ...
        fullfile(logoDir, logoNames(logoIndex) + ".png"), ...
        'Alpha', imresize(logoAlpha, [logoSize, logoSize], "bicubic"));
end
% the 44x44 icon (taskbar, Start menu list) has its own drawing without the
% lettering, which is unreadable at that size; it replaces the resized one
copyfile(fullfile(PROJECT_ROOT, "deployment", "mib_logo_44px.png"), fullfile(logoDir, "Square44x44Logo.png"));
imwrite(imresize(logoImage, [300, 300], "bicubic"), fullfile(msixDir, "StoreListingLogo_300px.png"), ...
    'Alpha', imresize(logoAlpha, [300, 300], "bicubic"));

% runFullTrust: MIB is an ordinary desktop program, not a sandboxed Store app
manifestText = join([
    "<?xml version=""1.0"" encoding=""utf-8""?>"
    "<Package xmlns=""http://schemas.microsoft.com/appx/manifest/foundation/windows10"""
    "         xmlns:uap=""http://schemas.microsoft.com/appx/manifest/uap/windows10"""
    "         xmlns:rescap=""http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"""
    "         xmlns:uap6=""http://schemas.microsoft.com/appx/manifest/uap/windows10/6"""
    "         IgnorableNamespaces=""uap rescap uap6"">"
    "  <Identity Name=""" + IDENTITY_NAME + """ Publisher=""" + IDENTITY_PUBLISHER + """"
    "            Version=""" + packageVersion + """ ProcessorArchitecture=""x64"" />"
    "  <Properties>"
    "    <DisplayName>" + DISPLAY_NAME + "</DisplayName>"
    "    <PublisherDisplayName>" + PUBLISHER_DISPLAY_NAME + "</PublisherDisplayName>"
    "    <Logo>StoreLogos\StoreLogo.png</Logo>"
    "  </Properties>"
    "  <Dependencies>"
    "    <TargetDeviceFamily Name=""Windows.Desktop"" MinVersion=""10.0.19041.0"" MaxVersionTested=""10.0.26100.0"" />"
    "  </Dependencies>"
    "  <Resources>"
    "    <Resource Language=""en-us"" />"
    "  </Resources>"
    "  <Applications>"
    "    <Application Id=""MIB3"" Executable=""MIB3_start.exe"" EntryPoint=""Windows.FullTrustApplication"">"
    "      <uap:VisualElements DisplayName=""" + DISPLAY_NAME + """ Description=""" + DESCRIPTION + """"
    "                          BackgroundColor=""transparent"""
    "                          Square150x150Logo=""StoreLogos\Square150x150Logo.png"""
    "                          Square44x44Logo=""StoreLogos\Square44x44Logo.png"" />"
    "    </Application>"
    "  </Applications>"
    "  <Capabilities>"
    "    <rescap:Capability Name=""runFullTrust"" />"
    "  </Capabilities>"
    "  <Extensions>"
    "    <uap6:Extension Category=""windows.loaderSearchPathOverride"">"
    "      <uap6:LoaderSearchPathOverride>"
    "        <uap6:LoaderSearchPathEntry FolderPath=""runtime\runtime\win64"" />"
    "        <uap6:LoaderSearchPathEntry FolderPath=""runtime\bin\win64"" />"
    "      </uap6:LoaderSearchPathOverride>"
    "    </uap6:Extension>"
    "  </Extensions>"
    "</Package>"
    ], newline);
writelines(manifestText, fullfile(layoutDir, "AppxManifest.xml"));

msixFile = fullfile(msixDir, "MIB3_" + packageVersion + ".msix");
fprintf('Packing %s with %s\n', msixFile, makeappx);
[status, output] = system(sprintf('"%s" pack /d "%s" /p "%s" /o', makeappx, layoutDir, msixFile));
disp(output);
if status ~= 0
    error('packageMsix:makeappxFailed', 'makeappx failed with exit code %d, see the output above', status);
end

fprintf('Done: %s\n', msixFile);
fprintf('Test locally in PowerShell, then start "Microscopy Image Browser" from the Start menu:\n');
fprintf('   1. start powershell\n');
fprintf('   2. Remove old version with\n');
fprintf('     >> Get-AppxPackage *MicroscopyImageBrowser* | Remove-AppxPackage\n');
fprintf('   3. Add new one with\n');
fprintf('     >> Add-AppxPackage -Register "C:\MATLAB\MIB3\deployed\win_runtime\msix\layout\AppxManifest.xml"\n');
fprintf('   4. Start "Microscopy Image Browser" from the Start menu\n');

fprintf('Done: %s\nUpload it in Partner Center -> Packages.\n', msixFile);
