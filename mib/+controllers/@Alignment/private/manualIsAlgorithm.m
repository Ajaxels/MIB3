function tf = manualIsAlgorithm(algorithmName)
% MANUALISALGORITHM - True for the algorithms that run as an interactive session in the image view.
%
% Syntax:
%   .. code-block:: matlab
%
%      tf = manualIsAlgorithm(algorithmName)
%
% Private helper of the Manual modes. ``'Manual'`` aligns consecutive slices,
% ``'Color channels, manual'`` aligns the colour channels to a reference
% channel; both start a session with :meth:`Manual_Alignment` and share its
% settings button, its Apply / Cancel buttons and its batch-mode rejection.
%
% Input Arguments:
%   - **algorithmName** - [char] item of the Algorithm dropdown
%
% Output Arguments:
%   - **tf** - [logical] ``true`` for one of the two manual algorithms

% Updates
%

tf = ismember(algorithmName, {'Manual', 'Color channels, manual'});
end
