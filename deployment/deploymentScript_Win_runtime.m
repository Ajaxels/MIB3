%% COMPILE MIB3 FOR WINDOWS WITH THE MATLAB RUNTIME INCLUDED
% The build for the Microsoft Store package: the same build as
% deploymentScript_Win.m, written to deployed/win_runtime/files instead of
% deployed/win/files, with a copy of the MATLAB Runtime in
% deployed/win_runtime/files/runtime and without an installer. Pack it
% afterwards with packageMsix_Win.m.
%
% The Runtime has to be inside the package: a program started from an MSIX
% package does not search PATH for DLLs, so it never finds an installed MATLAB
% Runtime and closes at once (see deployment/win_how_to_sign_mib.md).
%
% RUNTIME_ROOT is a MATLAB Runtime folder of the same release as this MATLAB,
% the folder that contains VersionInfo.xml and runtime\win64\mclmcrrt*.dll.
% All settings except this one are taken from deploymentScript_Win.m.

RUNTIME_ROOT = "D:\MATLAB\R2026a_MCR\R2026a";  % <-- UPDATE THE PATH

run(fullfile(fileparts(mfilename('fullpath')), "deploymentScript_Win.m"));

% next message
fprintf('Continue with packageMsix_Win.m\n')
