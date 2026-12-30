# MIB3 for Windows - signing through the Microsoft Store

The Store signs the package, so Smart App Control accepts it. Partner Center product "Microscopy
Image Browser", Store ID `9NPH3CQ79HL6`. Findings and background:
`development/private/mib3_exe_signing.md` (author's workstations only, not in git).

## Every release

1. Set the version in `mib/+utils/getMibVersion.m` only. A release is `year.MM`, e.g.
   `2027.01`, the development builds after it are `2027.01.01`, `2027.01.02`, ..., the next
   release is e.g. `2027.05`. The Store accepts only increasing versions: a fixed release takes
   the next build number.
2. Website `web-update3/mib3_*.txt`, line 1: `2027.01` for the release `2027.01`, `2027.0101` for the build
   `2027.01.01`.
3. In MATLAB R2026a run:
   - `deployment/deploymentScript_Win_runtime.m` -> `deployed\win_runtime\files` (`RUNTIME_ROOT`
     in it must point to the MATLAB Runtime of the same release)
   - `deployment/packageMsix_Win.m` -> `deployed\win_runtime\msix\MIB3_<version>.msix`
4. Test locally in PowerShell, then start "Microscopy Image Browser" from the Start menu:
   ```powershell
   Get-AppxPackage *MicroscopyImageBrowser* | Remove-AppxPackage
   Add-AppxPackage -Register "C:\MATLAB\MIB3\deployed\win_runtime\msix\layout\AppxManifest.xml"
   ```
   Then close MIB and start it once more as on a PC without MATLAB: the command below removes the
   MATLAB folders from `PATH` for this start only (on our PCs they hide a Runtime that MIB does not
   find). MIB must open; the console stays open and its first line must be
   `MIB installation path: C:\MATLAB\MIB3\deployed\win_runtime\msix\layout`. A failure shows
   "Could not find version ... of the MATLAB Runtime" in that console:
   ```powershell
   $package = Get-AppxPackage *MicroscopyImageBrowser*
   Invoke-CommandInDesktopPackage -PackageFamilyName $package.PackageFamilyName -AppId MIB3 -Command cmd.exe -Args "/k set PATH=C:\Windows\system32;C:\Windows&& `"$($package.InstallLocation)\MIB3_start.exe`""
   ```
5. Partner Center -> **Update** (a new submission copies all pages of the last one): Packages ->
   remove the old `.msix`, upload the new one; Store listings -> "What's new in this version";
   Submit for certification. Certification takes up to a few days. Other pages: change only when
   something changed (values in "Submission 1" below).

The ordinary installer still comes from `deploymentScript_Win.m`.

## First submission - still to do

- [x] Windows App Certification Kit: **skipped** - optional, and with the bundled Runtime (3,321
      exe/dll files) it ran for days (stopped 2026-12-12). Partner Center certifies every upload
      anyway and reports what fails
- [x] Submission 1 filed 2026-12-14: `MIB3_2026.11.43.0.msix`, private audience (values below)
- [x] Certification passed, "In Microsoft Store" (private) 2026-12-15
- [x] Add the reporting user's Microsoft account to the customer group "MIB3 testers" (Partner
      Center -> Customer groups; no new submission needed). Must be a personal account, the one
      they use in the Microsoft Store. Group has 2 accounts, updated 2026-12-15; the same day the
      user found the app but "Get" failed with Store error **0x80131500** (generic Store error;
      first suspects: access not yet propagated, Store app signed in with another account)
      **A private app is not found by Store search**, not even by group members. Send them the
      Store link: press Win+R and paste `ms-windows-store://pdp/?productid=9NPH3CQ79HL6` (works,
      2026-12-15; the web link https://apps.microsoft.com/detail/restricted/9NPH3CQ79HL6 is the
      alternative). It opens the Store app, which must be signed in with that account (Store app
      -> profile icon, not only the browser). New group members can take up to a day to get access
- [x] Store install on a PC with Smart App Control **off**: works (2026-12-16). The Runtime loads only
      from the package, an installed MATLAB is not used. To test it, remove the local test copy
      first (`Remove-AppxPackage`, step 4 above): `(Get-AppxPackage *MicroscopyImageBrowser*).InstallLocation`
      must show `...\WindowsApps\...`
- [x] Version 2026.11.43 closed at once on a PC without MATLAB: "Could not find version 26.1 of the
      MATLAB Runtime". Not Smart App Control: the launcher in MIB3.exe looks for the Runtime on
      `PATH` only. Fixed 2026-12-17: the package starts `MIB3_start.exe` (`mib3_start.cs`), which
      adds the Runtime of the package to `PATH`
- [x] Fixed version rebuilt: `MIB3_2026.11.47.0.msix`, both tests of step 4 passed (2026-12-19)
- [ ] Submit it (step 5), then ask the reporting user to update from the Store and try again
- [ ] Expected next problem: MIB's own MEX files are unsigned and unpacked outside the package
      (`%LOCALAPPDATA%\MathWorks\MatlabRuntimeCache`), so Smart App Control may block them.
      Start does not depend on them since 2026-12-17: `utils.getInstallationPath` uses .NET instead
      of `GetExeLocation.mexw64`, and `io.zarr.pinNativeLibrary` continues without its MEX files.
      To test: zarr, supervoxels, random forest, StarDist, fast marching, region growing
- [ ] Test on a PC with Smart App Control **on**: add the reporting user's Microsoft account to the
      private audience, or use a fresh Windows 11 VM. Check: starts, opens an image, zarr, DeepMIB
- [ ] Decision: Store route works or not - record in `mib3_exe_signing.md`

## Submission 1 (2026-12-14) - what was entered

The suggested values the first submission was filed with; Partner Center holds the live text. A
new submission copies them, so this is for reference and for a new product.

**Pricing and availability**
- Markets: all worldwide markets, plus future markets
- Visibility: **Private audience**, customer group with the author's own Microsoft account. Switch
  to Public audience only after the test on a Smart App Control PC
- Schedule: release as soon as possible, stop acquisition never
- Base price: **Free**; no free trial, no sale pricing
- Organizational licensing: default (volume acquisition allowed, no offline licensing)

**Properties**
- Category: Photo + video; secondary: Education
- Privacy policy: "Yes, my product uses personal information" (the update check goes online) ->
  https://mib.helsinki.fi/mib_privacy.html
- Support info: website https://mib.helsinki.fi; no phone or postal address (shown publicly)
- Display mode: empty (Mixed Reality only)
- Product declarations: only "Customers can install this product to alternate drives or removable
  storage" (4.7 GB download, 7.5 GB installed). No OneDrive backup (settings are in
  `%USERPROFILE%\Matlab`), no generative AI (SAM and DeepMIB segment, they do not create content)
- System requirements: keyboard + mouse (minimum and recommended); memory 8 GB minimum, 16 GB
  recommended; video memory 6 GB recommended; processor "64-bit x64 processor" / "Multi-core 64-bit
  x64 processor"; graphics recommended "NVIDIA GPU with CUDA support for DeepMIB training and
  prediction"

**Age ratings** (IARC questionnaire): app type **All Other App Types**; every question **No**
(downloaded content, user content sharing, online content - pretrained networks are tools, not
media -, age-restricted products, location, digital purchases, cash rewards, browser, news or
educational, ratings board / physical media) -> lowest rating (3+). The IARC certificate comes by
email after publication.

**Packages**: `MIB3_2026.11.43.0.msix` (4.4 GB as shown), v2026.11.43.0, x64, Windows.Desktop
min 10.0.19041.0. Device family: only Windows 10/11 Desktop; "Let Microsoft decide ... future device
families" off. The warning "restricted capabilities require approval: runFullTrust" is expected and
answered in Submission options.

**Store listings**: English (United States) only (from the package), no other languages.
- Description:
  > Microscopy Image Browser (MIB) is an application for processing, segmentation and
  > visualization of multidimensional (2D-4D) light and electron microscopy datasets.
  >
  > MIB combines manual, semi-automatic and deep learning segmentation tools in one place. Images
  > can be filtered, aligned and corrected, objects segmented and quantified, and the results
  > visualized in 3D or exported to other programs. Datasets larger than the computer memory can be
  > opened in the BigData mode.
  >
  > MIB is developed at the Electron Microscopy Unit, Institute of Biotechnology, University of
  > Helsinki. It is free for non-commercial use. This package includes the MATLAB Runtime; no
  > MATLAB installation is needed.
  >
  > Documentation and tutorials: https://mib.helsinki.fi
  > Please cite: Belevich I, Joensuu M, Kumar D, Vihinen H, Jokitalo E (2016) Microscopy Image
  > Browser: A Platform for Segmentation and Analysis of Multidimensional Datasets. PLoS Biol
  > 14(1): e1002340.
- What's new: empty for the first submission
- Product features:
  - Opens many microscopy formats (TIF, Bio-Formats, MRC, Amira, HDF5, Zarr, and more)
  - Manual and semi-automatic segmentation: brush, magic wand, interpolation, graph cut, watershed
  - DeepMIB: train and apply deep learning networks for 2D and 3D segmentation
  - Segment Anything (SAM) assisted segmentation
  - BigData mode for datasets larger than memory
  - Image filters, stack alignment and contrast normalization
  - Quantification of segmented objects, annotations and measurements
  - 3D visualization and animation
  - Extendable with plugins
- Screenshots: PNG, 1366 x 768 or larger, at least 1 (4 recommended)
- 1:1 App tile icon 300 x 300: `deployed\win_runtime\msix\StoreListingLogo_300px.png`; poster art,
  trailers, hero art, Xbox images: none (the Store uses the package logos)
- Short description: "Segmentation, processing and visualization of 2D-4D light and electron
  microscopy images, with deep learning tools. Free for non-commercial use."
- Keywords (max 7, max 21 words): microscopy; image segmentation; electron microscopy; deep
  learning; image analysis; 3D visualization; light microscopy
- Copyright and trademark info: "Copyright (c) 2010-2026 Ilya Belevich, Merja Joensuu, Darshan
  Kumar, Helena Vihinen and Eija Jokitalo, University of Helsinki. MATLAB(r). (c) 1984 - 2026 The
  MathWorks, Inc."
- Additional license terms: the whole of `mib/licenses/LICENSE_MIB_Standalone` (non-commercial use,
  required by the academic Compiler license; incorporates the MATLAB Runtime license)
- Developed by: "Ilya Belevich, Electron Microscopy Unit, University of Helsinki"

**Submission options**
- Publishing hold: publish as soon as it passes certification (private audience, so only the group
  sees it)
- runFullTrust justification:
  > Microscopy Image Browser is a desktop (Win32) scientific application compiled with MATLAB
  > Compiler and packaged as MSIX for distribution through the Store. It runs as a standard
  > full-trust desktop process: it opens and saves large user image datasets (often several GB, from
  > local, network and removable drives), uses the GPU (CUDA) for deep learning segmentation through
  > the bundled MATLAB Runtime, loads its native libraries and MEX files, and starts the Java
  > runtime included in the MATLAB Runtime. These operations are not possible in an AppContainer, so
  > the app needs runFullTrust. It does not install drivers or services and does not modify system
  > settings.
- Notes for certification (link "Additional Testing Information" -> Description, then "Save
  description"; no credentials):
  > No account or login is needed.
  > On start, a console window opens together with the main window; this is intended (it shows log
  > messages).
  > The first start can take up to a minute: the bundled MATLAB Runtime unpacks its components into
  > the user's profile.
  > To test: start Microscopy Image Browser, open any TIF or PNG image, and use the segmentation
  > tools in the ribbon.
  > The package contains the MATLAB Runtime R2026a by MathWorks, redistributed together with the
  > application as permitted by the MathWorks license; this explains the package size.
  > The app connects to the internet only to check for updates and, on user request, to download
  > optional pretrained networks.

## Later

- [ ] Store install (exe path contains `\WindowsApps\`): plugins and the preferences override file
      from a user folder; no zip download from the update check
- [ ] Pack and upload from the GitHub Windows build
