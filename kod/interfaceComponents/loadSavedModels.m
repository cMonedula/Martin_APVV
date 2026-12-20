function volumeData = loadSavedModels(app, volumeData, uhOhFcn, allowMismatch)
%LOADSAVEDMODELS Nacita vybrane ulozene modely zo savedData a prekresli ich.
%   Podporuje novy kompaktny format (Volume, x_vec, y_vec, z_vec, volitelne
%   metadata) aj starsi format (Volume, X_grid, Y_grid, Z_grid).

    if nargin < 4
        allowMismatch = [];
    end

    [acquired, lockCleanup] = acquireUiLock(app); %#ok<ASGLU>
    if ~acquired
        return;
    end

    if isprop(app.ZobrazitVybraneButton, 'Value')
        shouldLoad = logical(app.ZobrazitVybraneButton.Value);
    else
        shouldLoad = true;
    end

    if ~shouldLoad
        return;
    end

    if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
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
            if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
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
            if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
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

    SUPPORTED_FORMAT_VERSION = 2;
    legacyNames = {};
    newerNames = {};
    if volumeData.HlavnyZobrazeny && isstruct(app.modelView) && isfield(app.modelView, 'formatVersion')
        if app.modelView.formatVersion < SUPPORTED_FORMAT_VERSION
            legacyNames{end + 1} = char(mainName);
        elseif app.modelView.formatVersion > SUPPORTED_FORMAT_VERSION
            newerNames{end + 1} = char(mainName);
        end
    end
    if volumeData.OverlayZobrazeny && isstruct(app.modelViewOverlay) && isfield(app.modelViewOverlay, 'formatVersion')
        if app.modelViewOverlay.formatVersion < SUPPORTED_FORMAT_VERSION
            legacyNames{end + 1} = char(overlayName);
        elseif app.modelViewOverlay.formatVersion > SUPPORTED_FORMAT_VERSION
            newerNames{end + 1} = char(overlayName);
        end
    end

    if ~isempty(legacyNames)
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        uhOhFcn(sprintf( ...
            "Upozornenie: %s bol uložený v staršom neoverziovanom formáte .mat (bez metadát o pôvode). Zobrazí sa v režime kompatibility; odporúčame ho uložiť znova. Odsúhlaste pokračovanie.", ...
            strjoin(legacyNames, ', ')));
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'watch';
            drawnow;
        end
    end

    if ~isempty(newerNames)
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        uhOhFcn(sprintf( ...
            "Upozornenie: %s používa novšiu verziu formátu .mat než táto aplikácia podporuje (verzia %d). Niektoré údaje sa nemusia načítať správne. Odsúhlaste pokračovanie.", ...
            strjoin(newerNames, ', '), SUPPORTED_FORMAT_VERSION));
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'watch';
            drawnow;
        end
    end

    overlayCancelled = false;
    if volumeData.HlavnyZobrazeny && volumeData.OverlayZobrazeny
        metaMain = getStructOrEmpty(app.modelView, 'metadata');
        metaOverlay = getStructOrEmpty(app.modelViewOverlay, 'metadata');
        bboxMain = computeModelBBox(app.modelView);
        bboxOverlay = computeModelBBox(app.modelViewOverlay);
        compat = checkSpatialCompatibility(metaMain, metaOverlay, bboxMain, bboxOverlay);

        if ~compat.isCompatible
            proceed = true;
            if ~isempty(allowMismatch)
                proceed = logical(allowMismatch);
            elseif ~isempty(app.UIFigure) && isUiFig(app.UIFigure)
                app.UIFigure.Pointer = 'arrow';
                drawnow;
                choice = uiconfirm(app.UIFigure, ...
                    sprintf('%s\n\nChcete modely napriek tomu preložiť?', compat.message), ...
                    'Nekompatibilné modely', ...
                    'Options', {'Pokračovať', 'Zrušiť preloženie'}, ...
                    'DefaultOption', 2, ...
                    'CancelOption', 2, ...
                    'Icon', 'warning');
                proceed = strcmp(choice, 'Pokračovať');
                if proceed
                    app.UIFigure.Pointer = 'watch';
                    drawnow;
                end
            end
            if ~proceed
                app.modelViewOverlay = [];
                volumeData.OverlayZobrazeny = false;
                app.ViditelnostOverlaySwitch.Value = 'Off';
                overlayCancelled = true;
            end
        end
    end

    success = true;
    drawOk = false;
    try
        drawOk = redrawModelView(app, volumeData, uhOhFcn, true);
    catch ME
        success = false;
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        uhOhFcn(sprintf("Chyba pri vykresľovaní modelu: %s", ME.message));
    end

    if overlayCancelled && success && drawOk
        if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        uhOhFcn("Preloženie bolo zrušené pre nezhodu metadát alebo polohy. Zobrazujem iba hlavný model.");
    elseif success && drawOk && (volumeData.HlavnyZobrazeny || volumeData.OverlayZobrazeny)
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

    if isfield(loadedData, 'metadata') && isstruct(loadedData.metadata)
        metadata = loadedData.metadata;
    else
        metadata = struct();
    end

    if isfield(loadedData, 'formatVersion') && isscalar(loadedData.formatVersion) ...
            && isnumeric(loadedData.formatVersion) && isfinite(loadedData.formatVersion)
        fileVer = double(loadedData.formatVersion);
    elseif isfield(metadata, 'formatVersion') && isscalar(metadata.formatVersion) ...
            && isnumeric(metadata.formatVersion) && isfinite(metadata.formatVersion)
        fileVer = double(metadata.formatVersion);
    else
        fileVer = 1;
    end

    volSingle = single(loadedData.Volume);
    modelStruct = struct( ...
        'Volume', volSingle, ...
        'X_grid', x_vec, ...
        'Y_grid', y_vec, ...
        'Z_grid', z_vec, ...
        'stats', computeModelStats(volSingle), ...
        'metadata', metadata, ...
        'formatVersion', fileVer, ...
        'isLegacyFormat', fileVer < 2);
end

function s = getStructOrEmpty(parent, fieldName)
    if isstruct(parent) && isfield(parent, fieldName) && isstruct(parent.(fieldName))
        s = parent.(fieldName);
    else
        s = struct();
    end
end

function bbox = computeModelBBox(modelBuf)
    bbox = [];
    if ~isstruct(modelBuf) ...
            || ~isfield(modelBuf, 'X_grid') ...
            || ~isfield(modelBuf, 'Y_grid') ...
            || ~isfield(modelBuf, 'Z_grid')
        return;
    end
    xv = double(modelBuf.X_grid(:));
    yv = double(modelBuf.Y_grid(:));
    zv = double(modelBuf.Z_grid(:));
    if isempty(xv) || isempty(yv) || isempty(zv)
        return;
    end
    bbox = [min(xv), max(xv); min(yv), max(yv); min(zv), max(zv)];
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
