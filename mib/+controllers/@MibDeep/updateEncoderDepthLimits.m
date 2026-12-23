function updateEncoderDepthLimits(obj)
% UPDATEENCODERDEPTHLIMITS - set the allowed encoder depth for the selected architecture and encoder.
%
% Syntax:
%   .. code-block:: matlab
%
%       obj.updateEncoderDepthLimits()
%
% The number of downsampling levels of DeepLab v3+ and Z2C + DLv3 can be 3 to 7 with the Resnet18 and
% Resnet50 encoders (:func:`deepmib.setDeepLabEncoderDepth`); with Xception and InceptionResnetv2 it is
% always 4 and the widget is disabled. The other architectures get the limits ``[1 Inf]`` and the state of
% their widget is not touched, it is defined in :func:`selectArchitecture`.
%
% The limits are stored in ``obj.BatchOpt.T_EncoderDepth{2}``, because updateWidgets applies them from
% there, and a value outside of them is moved to the closest limit. Called whenever the architecture or the
% encoder may have changed: from selectArchitecture, updateBatchOptFromGUI, loadConfig and selectNetwork.
%

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.MibDeep.updateEncoderDepthLimits: triggered\n');
end

encoderDepthLimits = [1 Inf];
if ismember(obj.BatchOpt.Architecture{1}, {'DeepLab v3+', 'Z2C + DLv3'})
    encoderDepthLimits = [3 7];     % selectArchitecture recognizes these architectures by the limits
    if ismember(obj.BatchOpt.T_EncoderNetwork{1}, {'Resnet18', 'Resnet50'})
        obj.view.handles.T_EncoderDepth.Enable = 'on';
    else
        obj.BatchOpt.T_EncoderDepth{1} = 4;
        obj.view.handles.T_EncoderDepth.Enable = 'off';
    end
end
obj.BatchOpt.T_EncoderDepth{1} = min(max(round(obj.BatchOpt.T_EncoderDepth{1}), encoderDepthLimits(1)), encoderDepthLimits(2));
obj.BatchOpt.T_EncoderDepth{2} = encoderDepthLimits;
obj.view.handles.T_EncoderDepth.RoundFractionalValues = 'on';
obj.view.handles.T_EncoderDepth.Limits = encoderDepthLimits;
obj.view.handles.T_EncoderDepth.Value = obj.BatchOpt.T_EncoderDepth{1};
end
