function proceed = manualConfirmDiscard(obj)
% MANUALCONFIRMDISCARD - Ask before a Manual session with aligned pairs is thrown away.
%
% Syntax:
%   .. code-block:: matlab
%
%      proceed = manualConfirmDiscard(obj)
%
% Private helper of the Manual mode, used by ``closeWindow`` and by the
% Cancel button (``closeBtn`` while the session runs, :meth:`gui_Callbacks`).
% Returns ``true`` at once when no pair was aligned - there is nothing to lose
% - otherwise only when the user chooses Discard.
%
% Output Arguments:
%   - **proceed** - [logical] ``true`` = end the session without applying it

% Updates
%

proceed = true;
if isempty(obj.manual) || ~any(obj.manual.pairs.changed); return; end
questOpt.Icon = 'puffin_question';
questOpt.WindowStyle = 'modal';
answer = utils.dlgs.inputQuestDlg(obj.view.gui, ...
    sprintf('Discard the manual alignment of %d slice pair(s)? Nothing has been applied yet.', ...
    nnz(obj.manual.pairs.changed)), 'Manual alignment', 'Discard', 'Keep aligning', 'Keep aligning', questOpt);
proceed = strcmp(answer, 'Discard');
end
