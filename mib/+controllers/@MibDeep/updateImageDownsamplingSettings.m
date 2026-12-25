function updateImageDownsamplingSettings(obj)
% UPDATEIMAGEDOWNSAMPLINGSETTINGS - update settings for resizing of images before prediction.
%
% Syntax:
%   .. code-block:: matlab
%
%       obj.updateImageDownsamplingSettings()
%
% Callback of the settings button next to "Image downsampling". The settings are stored in
% ``obj.ImageDownsamplingOpt`` and used when ``BatchOpt.P_ImageDownsampling`` is true, see
% :func:`deepmib.getDownsampledSize`.
%
% The fields of the dialog:
%
%   - "Resize by" - ``.Mode``;
%   - "Keep aspect ratio" - ``.KeepAspectRatio``;
%   - "Downsampling factor" - ``.Factor``: one number is used for all dimensions, two numbers
%     are X and Y (Z becomes 1), three are X, Y and Z. At least 1. Shown as one number while
%     the aspect ratio is kept, which uses only the first one;
%   - "Image size" - ``.ImageSize``, width and height. The field starts with the input size of the
%     network (``BatchOpt.T_InputPatchSize``), until the "Image size" mode is selected.
%
% StarDist has one scale for all dimensions, so its dialog has only the factor, from 0.1; values
% below 1 enlarge the image.

if obj.mibModel.preferences.System.DeveloperMode
    fprintf('controllers.MibDeep.updateImageDownsamplingSettings: triggered\n');
end

    dlgTitle = 'Image downsampling settings';
    options.WindowStyle = 'normal';
    options.WindowWidth = 480;
    options.mibPath = obj.mibModel.mibPath;
    downsamplingOpt = obj.ImageDownsamplingOpt;
    errorText = '';

    if strcmp(obj.BatchOpt.Workflow{1}, '2D Instance')     % StarDist, the button is disabled for SOLOv2
        prompts = {sprintf('Downsampling factor:\n2 makes images 2 times smaller, 0.5 makes them 2 times larger')};
        defAns = {sprintf('%.8g', downsamplingOpt.Factor(1))};
        answer = utils.dlgs.inputUniversalDlg(obj.view.gui, '', prompts, defAns, dlgTitle, options);
        if isempty(answer); return; end

        factor = str2double(answer{1});
        if ~(factor >= 0.1 && isfinite(factor))
            errorText = 'Downsampling factor should be a number of at least 0.1';
        end
        downsamplingOpt.Factor = [factor factor factor];
    else
        options.HeaderLines = 2;
        modeList = {'Downsampling factor', 'Image size'};
        imageSize = downsamplingOpt.ImageSize;
        if isempty(imageSize) || strcmp(downsamplingOpt.Mode, 'Downsampling factor')
            inputPatchSize = str2num(obj.BatchOpt.T_InputPatchSize); %#ok<ST2NM> [height width depth colors]
            imageSize = inputPatchSize([2 1]);
        end
        factorText = sprintf('%.8g, %.8g, %.8g', downsamplingOpt.Factor);
        if downsamplingOpt.KeepAspectRatio; factorText = sprintf('%.8g', downsamplingOpt.Factor(1)); end

        prompts = {'Resize by:'; ...
            'Keep aspect ratio'; ...
            sprintf('Downsampling factor:\none number, or X, Y, Z when the aspect ratio is not kept; Z is for 3D networks'); ...
            sprintf('Image size, width, height (pixels):\nwhen the aspect ratio is kept, images are fitted inside this size')};
        defAns = {[modeList, {find(strcmp(modeList, downsamplingOpt.Mode))}]; ...
            downsamplingOpt.KeepAspectRatio; ...
            factorText; ...
            sprintf('%d, %d', imageSize)};
        answer = utils.dlgs.inputUniversalDlg(obj.view.gui, ...
            'Images are resized before prediction, results are returned at the original size', ...
            prompts, defAns, dlgTitle, options);
        if isempty(answer); return; end

        factor = str2num(answer{3}); %#ok<ST2NM>
        imageSize = str2num(answer{4}); %#ok<ST2NM>
        if ~ismember(numel(factor), 1:3) || any(factor < 1) || any(~isfinite(factor))
            errorText = 'Downsampling factor should be one, two or three numbers of at least 1';
        elseif numel(imageSize) ~= 2 || any(imageSize < 1) || any(imageSize ~= round(imageSize)) || any(isinf(imageSize))
            errorText = 'Image size should be two positive integers: width, height';
        else
            switch numel(factor)
                case 1; factor = [factor factor factor];
                case 2; factor(3) = 1;
            end
            downsamplingOpt.Mode = answer{1};
            downsamplingOpt.KeepAspectRatio = logical(answer{2});
            downsamplingOpt.Factor = factor(:)';
            downsamplingOpt.ImageSize = imageSize(:)';
        end
    end

    if ~isempty(errorText)
        mgsOpt.MsgBoxOnly = true;
        mgsOpt.Icon = 'puffin_error';
        utils.dlgs.inputUniversalDlg(obj.view.gui, errorText, {}, {}, 'Wrong settings', mgsOpt);
        return;
    end

    obj.ImageDownsamplingOpt = downsamplingOpt;
    obj.updateDownsamplingWidgets();
end
