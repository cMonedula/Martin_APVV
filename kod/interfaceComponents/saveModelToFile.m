function volumeData = saveModelToFile(app, volumeData, uhOhFcn, allowOverwrite)
%SAVEMODELTOFILE Ulozi aktualny model app.modelView do priecinka savedData.
%   Uklada Volume ako single a suradnice osi ako 1D vektory x_vec, y_vec, z_vec.
%   Ak cielovy subor uz existuje, vyziada potvrdenie cez uiconfirm (alebo
%   pouzije volitelny parameter allowOverwrite pri automatickom testovani).

    arguments
        app
        volumeData = struct()
        uhOhFcn = []
        allowOverwrite = []
    end

    [acquired, lockCleanup] = acquireUiLock(app); %#ok<ASGLU>
    if ~acquired
        return;
    end

    function reportError(msg)
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        if ~isempty(uhOhFcn)
            uhOhFcn(msg);
        else
            app.Stav.Text = string(msg);
        end
    end

    if ~isstruct(app.modelView) ...
            || ~isfield(app.modelView, 'Volume') ...
            || ~isfield(app.modelView, 'X_grid') ...
            || ~isfield(app.modelView, 'Y_grid') ...
            || ~isfield(app.modelView, 'Z_grid') ...
            || isempty(app.modelView.Volume)
        reportError("Nie je vytvorený ani načítaný žiadny model na uloženie.");
        return;
    end

    modelMeno = strtrim(string(app.MenoSuboruEditField.Value));
    modelMeno = regexprep(modelMeno, '\.mat$', '', 'ignorecase');

    if strlength(modelMeno) == 0
        reportError("Zadajte meno súboru pred uložením modelu.");
        return;
    end

    if ~isempty(regexp(char(modelMeno), '[<>:"/\\|?*]', 'once'))
        reportError("Meno súboru obsahuje nepovolené znaky.");
        return;
    end

    if isstruct(volumeData) && isfield(volumeData, 'Path') ...
            && strlength(string(volumeData.Path)) > 0 && isfolder(volumeData.Path)
        saveDir = char(volumeData.Path);
    else
        saveDir = fullfile(pwd, 'savedData');
        if ~isfolder(saveDir)
            [ok, mkMsg] = mkdir(saveDir);
            if ~ok
                reportError(sprintf("Nepodarilo sa vytvoriť priečinok savedData: %s", mkMsg));
                return;
            end
        end
    end

    filePath = fullfile(saveDir, char(modelMeno + ".mat"));

    if isfile(filePath)
        if ~isempty(allowOverwrite)
            if ~logical(allowOverwrite)
                app.Stav.Text = "Ukladanie modelu bolo zrušené.";
                return;
            end
        elseif ~isempty(app.UIFigure) && isUiFig(app.UIFigure)
            choice = uiconfirm(app.UIFigure, ...
                sprintf('Súbor "%s.mat" už existuje. Chcete ho prepísať?', modelMeno), ...
                'Potvrdiť prepísanie', ...
                'Options', {'Prepísať', 'Zrušiť'}, ...
                'DefaultOption', 2, ...
                'CancelOption', 2, ...
                'Icon', 'warning');
            if ~strcmp(choice, 'Prepísať')
                app.Stav.Text = "Ukladanie modelu bolo zrušené.";
                return;
            end
        end
    end

    if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
        prevPointer = app.UIFigure.Pointer;
        app.UIFigure.Pointer = 'watch';
        cleanupPtr = onCleanup(@() restorePointer(app.UIFigure, prevPointer)); %#ok<NASGU>
    end

    app.Stav.Text = sprintf("Ukladám model %s.mat...", modelMeno);
    drawnow;

    Volume = single(app.modelView.Volume);
    [x_vec, y_vec, z_vec] = extractAxisVectors( ...
        app.modelView.X_grid, ...
        app.modelView.Y_grid, ...
        app.modelView.Z_grid);

    formatVersion = 2; %#ok<NASGU>
    if isfield(app.modelView, 'metadata') && isstruct(app.modelView.metadata)
        metadata = app.modelView.metadata;
    else
        metadata = struct('version', '1.2', 'legacySource', true);
    end
    metadata.formatVersion = 2;
    metadata.savedAt = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));

    try
        save(filePath, "formatVersion", "Volume", "x_vec", "y_vec", "z_vec", "metadata");
    catch ME
        reportError(sprintf("Nepodarilo sa uložiť model: %s", ME.message));
        return;
    end

    clear("formatVersion", "Volume", "x_vec", "y_vec", "z_vec", "metadata");

    volumeContent = dir(fullfile(saveDir, '*.mat'));
    volumeContent = volumeContent(~[volumeContent.isdir]);
    volumeData.Content = volumeContent;
    volumeData.Path = string(saveDir);

    if ~isempty(volumeContent)
        volumeNames = erase(string({volumeContent.name}), ".mat");
        newItems = ["BEZ MODELU"; volumeNames(:)];
    else
        newItems = "BEZ MODELU";
    end

    prevMain = string(app.ModelDropDown.Value);
    prevOverlay = string(app.ModelOverlayDropDown.Value);

    app.ModelDropDown.Items = newItems;
    app.ModelOverlayDropDown.Items = newItems;

    if any(newItems == prevMain)
        app.ModelDropDown.Value = char(prevMain);
    else
        app.ModelDropDown.Value = 'BEZ MODELU';
    end

    if any(newItems == prevOverlay)
        app.ModelOverlayDropDown.Value = char(prevOverlay);
    else
        app.ModelOverlayDropDown.Value = 'BEZ MODELU';
    end

    app.Stav.Text = sprintf("Model bol uložený ako %s.mat.", modelMeno);
end

function [x_vec, y_vec, z_vec] = extractAxisVectors(X_in, Y_in, Z_in)
    if isvector(X_in)
        x_vec = single(reshape(X_in, 1, []));
    else
        x_vec = single(reshape(X_in(1, :, 1), 1, []));
    end

    if isvector(Y_in)
        y_vec = single(reshape(Y_in, 1, []));
    else
        y_vec = single(reshape(Y_in(:, 1, 1), 1, []));
    end

    if isvector(Z_in)
        z_vec = single(reshape(Z_in, 1, []));
    else
        z_vec = single(reshape(Z_in(1, 1, :), 1, []));
    end
end

function tf = isUiFig(fig)
    tf = false;
    if isempty(fig) || ~isgraphics(fig)
        return;
    end
    try
        tf = logical(matlab.ui.internal.isUIFigure(fig)) ...
            && isprop(fig, 'Visible') && strcmpi(char(string(fig.Visible)), 'on');
    catch
        tf = false;
    end
end

function restorePointer(fig, prevPointer)
    if ~isempty(fig) && isgraphics(fig)
        fig.Pointer = prevPointer;
    end
end
