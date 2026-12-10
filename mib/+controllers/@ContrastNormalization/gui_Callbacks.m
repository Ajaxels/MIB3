function gui_Callbacks(obj, source, event) %#ok<INUSD>
% GUI_CALLBACKS - Dispatcher for every ContrastNormalization widget callback.
%
% Syntax:
%   .. code-block:: matlab
%
%      obj.gui_Callbacks(source, event)
%
% Routes by ``source.Tag`` to the appropriate action method.  ``Target``,
% ``Mode``, ``ColChannel`` and ``PerChannelValues`` also update the
% context-sensitive widgets. With ``PerChannelValues`` on and a single
% channel picked, the ``Mean`` / ``Std`` / ``Gain`` / ``Offset`` spinners
% write that channel's entry of ``ChannelMean`` / ``ChannelStd`` /
% ``ChannelGain`` / ``ChannelOffset`` and leave the common values unchanged;
% turning the checkbox on, or picking a channel, first gives every channel of
% the dataset an entry (:meth:`padChannelValues`). All other widgets fall
% through to :meth:`updateBatchOptFromGUI`.
%
% Input Arguments:
%   - **obj** - :class:`controllers.ContrastNormalization` instance.
%   - **source** - widget handle that fired the event.
%   - **event** - event data (unused).

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.ContrastNormalization.gui_Callbacks/%s: triggered\n', source.Tag);
end
switch source.Tag
    case 'continueBtn'
        obj.continueBtn_Callback();

    case 'measureBtn'
        obj.measureBtn_Callback();

    case 'closeBtn'
        obj.closeWindow();

    case 'helpBtn'
        helpFilPath = fullfile(fileparts(obj.mibModel.mibPath), 'docs', 'html', 'user-interface', 'ribbon', 'image', 'normalize.html');
        utils.openHelpPage(helpFilPath, ...
            'http://mib.helsinki.fi/help/main3/user-interface/ribbon/image/normalize.html');

    case 'Target'
        obj.updateBatchOptFromGUI(source);
        obj.updateContextualWidgets();

    case 'Mode'
        obj.updateBatchOptFromGUI(source);
        obj.updateContextualWidgets();

    case {'Mean', 'Std', 'Gain', 'Offset'}
        % with per-channel values the spinners edit the channel picked in ColChannel
        colorCh = obj.editedChannel();
        if isempty(colorCh)
            obj.updateBatchOptFromGUI(source);
        else
            fieldName = ['Channel' source.Tag];
            values = obj.channelValues(fieldName);
            values(end+1:colorCh) = NaN;
            values(colorCh) = source.Value;
            obj.setChannelValues(fieldName, values);
        end

    case {'ColChannel', 'PerChannelValues'}
        obj.updateBatchOptFromGUI(source);
        if obj.BatchOpt.PerChannelValues
            obj.padChannelValues(obj.mibModel.I{obj.mibModel.getActiveId()}.image.colors);
        end
        obj.updateContextualWidgets();

    otherwise
        obj.updateBatchOptFromGUI(source);
end

end
