function volumeData = loadSavedModels(app, volumeData, uhOhFcn)
%LOADSAVEDMODELS Nacita vybrane ulozene modely zo savedData a prekresli ich.
%   Podporuje novy kompaktny format (Volume, x_vec, y_vec, z_vec) aj starsi
%   format (Volume, X_grid, Y_grid, Z_grid).

    if isprop(app.ZobrazitVybraneButton, 'Value')
        shouldLoad = logical(app.ZobrazitVybraneButton.Value);
    else
        shouldLoad = true;
    end

    if ~shouldLoad
        return;
    end

    if ~isempty(app.UIFigure) && isvalid(app.UIFigure)
        prevPointer = app.UIFigure.Pointer;
        app.UIFigure.Pointer = 'watch';
        cleanupPtr = onCleanup(@() restorePointer(app.UIFigure, prevPointer)); %#ok<NASGU>
    end

    if isstruct(volumeData) && isfield(volumeData, 'Path') ...
            && strlength(string(volumeData.Path)) > 0 && isfolder(volumeData.Path)
        saveDir = char(volumeData.Path);
    else
        saveDir = fullfile(pwd, 'savedData');
    end

    mainName = string(app.ModelDropDown.Value);
    if ~strcmp(mainName, 'BEZ MODELU')
        mainPath = fullfile(saveDir, char(mainName + ".mat"));
        app.Stav.Text = "Načítavam hlavný model " + mainName + "...";
        drawnow;
        try
            app.modelView = readSavedModelFile(mainPath);
            volumeData.HlavnyZobrazeny = true;
            app.ViditelnostSwitch.Value = 'On';
            app.Stav.Text = "Hlavný model " + mainName + " načítaný.";
            drawnow limitrate;
        catch ME
            app.modelView = [];
            volumeData.HlavnyZobrazeny = false;
            if ~isempty(app.UIFigure) && isvalid(app.UIFigure)
                app.UIFigure.Pointer = 'arrow';
                drawnow;
            end
            uhOhFcn(sprintf("Nepodarilo sa načítať model %s: %s", mainName, ME.message));
            return;
        end
    else
        app.modelView = [];
        volumeData.HlavnyZobrazeny = false;
        app.ViditelnostSwitch.Value = 'Off';
    end

    overlayName = string(app.ModelOverlayDropDown.Value);
    if ~strcmp(overlayName, 'BEZ MODELU')
        overlayPath = fullfile(saveDir, char(overlayName + ".mat"));
        app.Stav.Text = "Načítavam preložený model " + overlayName + "...";
        drawnow;
        try
            app.modelViewOverlay = readSavedModelFile(overlayPath);
            volumeData.OverlayZobrazeny = true;
            app.ViditelnostOverlaySwitch.Value = 'On';
            app.Stav.Text = "Preložený model " + overlayName + " načítaný.";
            drawnow limitrate;
        catch ME
            app.modelViewOverlay = [];
            volumeData.OverlayZobrazeny = false;
            if ~isempty(app.UIFigure) && isvalid(app.UIFigure)
                app.UIFigure.Pointer = 'arrow';
                drawnow;
            end
            uhOhFcn(sprintf("Nepodarilo sa načítať preložený model %s: %s", overlayName, ME.message));
            return;
        end
    else
        app.modelViewOverlay = [];
        volumeData.OverlayZobrazeny = false;
        app.ViditelnostOverlaySwitch.Value = 'Off';
    end

    success = true;
    try
        redrawModelView(app, volumeData, uhOhFcn);
    catch ME
        success = false;
        if ~isempty(app.UIFigure) && isvalid(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        uhOhFcn(sprintf("Chyba pri vykresľovaní modelu: %s", ME.message));
    end

    if success && (volumeData.HlavnyZobrazeny || volumeData.OverlayZobrazeny)
        app.Stav.Text = "Model zobrazený.";
    end
end

function modelStruct = readSavedModelFile(filePath)
    if ~isfile(filePath)
        error('loadSavedModels:FileNotFound', 'Súbor "%s" neexistuje.', filePath);
    end

    loadedData = load(filePath);
    if ~isfield(loadedData, 'Volume')
        error('loadSavedModels:MissingField', 'Súbor "%s" neobsahuje premennú "Volume".', filePath);
    end

    if isfield(loadedData, 'x_vec') && isfield(loadedData, 'y_vec') && isfield(loadedData, 'z_vec')
        x_vec = single(reshape(loadedData.x_vec, 1, []));
        y_vec = single(reshape(loadedData.y_vec, 1, []));
        z_vec = single(reshape(loadedData.z_vec, 1, []));
    elseif isfield(loadedData, 'X_grid') && isfield(loadedData, 'Y_grid') && isfield(loadedData, 'Z_grid')
        X_in = loadedData.X_grid;
        Y_in = loadedData.Y_grid;
        Z_in = loadedData.Z_grid;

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
    else
        missing = {};
        if ~isfield(loadedData, 'x_vec') && ~isfield(loadedData, 'X_grid')
            missing{end+1} = 'x_vec/X_grid';
        end
        if ~isfield(loadedData, 'y_vec') && ~isfield(loadedData, 'Y_grid')
            missing{end+1} = 'y_vec/Y_grid';
        end
        if ~isfield(loadedData, 'z_vec') && ~isfield(loadedData, 'Z_grid')
            missing{end+1} = 'z_vec/Z_grid';
        end
        error('loadSavedModels:MissingField', 'Súbor "%s" neobsahuje súradnice: %s.', ...
            filePath, strjoin(missing, ', '));
    end

    volSingle = single(loadedData.Volume);
    modelStruct = struct( ...
        'Volume', volSingle, ...
        'X_grid', x_vec, ...
        'Y_grid', y_vec, ...
        'Z_grid', z_vec, ...
        'stats', computeModelStats(volSingle));
end

function restorePointer(fig, prevPointer)
    if ~isempty(fig) && isvalid(fig)
        fig.Pointer = prevPointer;
    end
end
