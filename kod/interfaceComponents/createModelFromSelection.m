function [volumeData, createdMeta, app] = createModelFromSelection(app, sourceData, volumeData, uhOhFcn, allowDerivedNormalize)
%CREATEMODELFROMSELECTION Zostavi 3D model z vybranych DICOM sad a vykresli ho.
%   Osetruje chyby pri stavbe zoznamu suborov, citani DICOM a alokacii mriezky
%   pred prepisanim existujuceho app.modelView.

    arguments
        app
        sourceData
        volumeData
        uhOhFcn = []
        allowDerivedNormalize = []
    end

    createdMeta = struct();

    [acquired, lockCleanup] = acquireUiLock(app); %#ok<ASGLU>
    if ~acquired
        return;
    end

    if hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
        prevPointer = app.UIFigure.Pointer;
        app.UIFigure.Pointer = 'watch';
        cleanupPtr = onCleanup(@() restorePointer(app.UIFigure, prevPointer)); %#ok<NASGU>
    end

    function reportError(msg)
        if hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
        end
        if ~isempty(uhOhFcn)
            uhOhFcn(msg);
        elseif hasAttr(app, 'Stav') && ~isempty(app.Stav)
            app.Stav.Text = string(msg);
        end
    end

    if ~isstruct(sourceData) || ~isfield(sourceData, 'Path') ...
            || strlength(string(sourceData.Path)) == 0
        reportError("Vstupný priečinok sourceData nie je načítaný. Najskôr obnovte zoznam dát.");
        return;
    end

    if ~hasAttr(app, 'DostupneSadyListBox') || isempty(app.DostupneSadyListBox.Value)
        reportError("Vyberte aspoň jednu sadu DICOM snímok.");
        return;
    end

    [filterSpec, useSkips, activeTab] = resolveSliceFilter(app, sourceData);

    selectedSets = app.DostupneSadyListBox.Value;
    metaInfo = [];
    if isfield(sourceData, 'metaInfo') && isstruct(sourceData.metaInfo) ...
            && isfield(sourceData.metaInfo, 'selectedSets') ...
            && isfield(sourceData.metaInfo, 'sourcePath') ...
            && isequal(sourceData.metaInfo.selectedSets, reshape(string(selectedSets), 1, [])) ...
            && strcmp(char(sourceData.metaInfo.sourcePath), char(sourceData.Path))
        metaInfo = sourceData.metaInfo;
    end

    try
        if isempty(metaInfo)
            app.Stav.Text = "Čítam metadáta vybraných sád...";
            drawnow;
            metaInfo = scanDicomMetadata(sourceData.Path, selectedSets, app.Stav);
        end

        [fileList, filterSummary] = filterDicomFiles(metaInfo, filterSpec, useSkips);
    catch ME
        reportError(sprintf("Chyba pri príprave zoznamu snímok: %s", ME.message));
        return;
    end

    if isempty(fileList)
        reportError("Nebolo možné vytvoriť model. Gratulujem, táto chybová hláška je veľmi vzácna.");
        return;
    end

    if ~isempty(filterSummary.selectedRecords) && isfield(filterSummary.selectedRecords, 'frameOfRefUID')
        selRecs = filterSummary.selectedRecords;
        selMeta = struct( ...
            'patientIDs', {uniqueStrings({selRecs.patientID})}, ...
            'studyUIDs', {uniqueStrings({selRecs.studyUID})}, ...
            'studyDates', {uniqueStrings({selRecs.studyDate})}, ...
            'frameOfRefUIDs', {uniqueStrings({selRecs.frameOfRefUID})}, ...
            'manufacturers', {uniqueStrings({selRecs.manufacturer})});
        compat = checkSpatialCompatibility(selMeta);
        if ~compat.isCompatible ...
                && hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isUiFig(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
            choice = uiconfirm(app.UIFigure, ...
                sprintf('%s\n\nChcete napriek tomu tieto sady zlúčiť do jedného modelu?', compat.message), ...
                'Nekompatibilné DICOM sady', ...
                'Options', {'Pokračovať', 'Zrušiť'}, ...
                'DefaultOption', 2, ...
                'CancelOption', 2, ...
                'Icon', 'warning');
            if ~strcmp(choice, 'Pokračovať')
                app.Stav.Text = "Tvorba modelu bola zrušená pre nezhodu metadát.";
                return;
            end
            app.UIFigure.Pointer = 'watch';
            drawnow;
        end
    end

    if ~isempty(filterSummary.selectedRecords) ...
            && isfield(filterSummary.selectedRecords, 'hasValidPS') ...
            && isfield(filterSummary.selectedRecords, 'isValidDicom')
        selRecs = filterSummary.selectedRecords;
        validDicomRecs = selRecs([selRecs.isValidDicom]);
        nMissingPS = nnz(~[validDicomRecs.hasValidPS]);
        if nMissingPS > 0
            if nMissingPS < numel(validDicomRecs)
                psMsg = sprintf( ...
                    "Upozornenie: %d z %d vybraných snímok nemá DICOM údaj PixelSpacing, pričom ostatné ho majú. Zmiešané mierky (1 pixel = 1 mm vs. skutočná mierka) môžu skresliť polohu rezov. Odsúhlaste pokračovanie.", ...
                    nMissingPS, numel(validDicomRecs));
            else
                psMsg = sprintf( ...
                    "Upozornenie: Vybrané snímky (%d z %d) nemajú DICOM údaj PixelSpacing. Model sa zostaví v mierke 1 pixel = 1 mm. Odsúhlaste pokračovanie.", ...
                    nMissingPS, numel(validDicomRecs));
            end
            reportError(psMsg);
            if hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
                app.UIFigure.Pointer = 'watch';
                drawnow;
            end
        end
    end

    if filterSummary.hasPositionDuplicates ...
            && hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isUiFig(app.UIFigure)
        app.UIFigure.Pointer = 'arrow';
        drawnow;
        choice = uiconfirm(app.UIFigure, ...
            sprintf('Na rovnakej priestorovej polohe je až %d snímok (napr. viac kanálov alebo ech). Bez výberu filtra sa ich hodnoty spriemerujú. Chcete pokračovať?', ...
                filterSummary.maxPerPosition), ...
            'Viac snímok na rovnakej polohe', ...
            'Options', {'Pokračovať', 'Zrušiť'}, ...
            'DefaultOption', 2, ...
            'CancelOption', 2, ...
            'Icon', 'warning');
        if ~strcmp(choice, 'Pokračovať')
            app.Stav.Text = "Tvorba modelu bola zrušená. Zvoľte filter metadát.";
            return;
        end
        app.UIFigure.Pointer = 'watch';
        drawnow;
    end

    if hasAttr(app, 'InterpolaciaDropDown')
        interpMethod = app.InterpolaciaDropDown.Value;
        app.zobrazenieVlastnosti.Interpolacia = interpMethod;
    elseif isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Interpolacia')
        interpMethod = app.zobrazenieVlastnosti.Interpolacia;
    else
        interpMethod = 'vypnutá';
        app.zobrazenieVlastnosti.Interpolacia = interpMethod;
    end

    smoothOblique = false;
    if hasAttr(app, 'VyhladitRezyCheckBox') && ~isempty(app.VyhladitRezyCheckBox)
        smoothOblique = logical(app.VyhladitRezyCheckBox.Value);
        app.zobrazenieVlastnosti.VyhladitRezy = smoothOblique;
    elseif isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'VyhladitRezy')
        smoothOblique = logical(app.zobrazenieVlastnosti.VyhladitRezy);
    end

    normalizeOrientations = false;
    if hasAttr(app, 'VyrovnatJasCheckBox') && ~isempty(app.VyrovnatJasCheckBox)
        normalizeOrientations = logical(app.VyrovnatJasCheckBox.Value);
        app.zobrazenieVlastnosti.VyrovnatJas = normalizeOrientations;
    elseif isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'VyrovnatJas')
        normalizeOrientations = logical(app.zobrazenieVlastnosti.VyrovnatJas);
    end

    hasDerivedSlices = false;
    if ~isempty(filterSummary.selectedRecords) && isfield(filterSummary.selectedRecords, 'imageType')
        imgTypes = upper(string({filterSummary.selectedRecords.imageType}));
        hasDerivedSlices = any(contains(imgTypes, "DERIVED"));
    end

    if normalizeOrientations && hasDerivedSlices
        if ~isempty(allowDerivedNormalize)
            if ~logical(allowDerivedNormalize)
                normalizeOrientations = false;
                if hasAttr(app, 'VyrovnatJasCheckBox') && ~isempty(app.VyrovnatJasCheckBox)
                    app.VyrovnatJasCheckBox.Value = false;
                end
                app.zobrazenieVlastnosti.VyrovnatJas = false;
            end
        elseif hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isUiFig(app.UIFigure)
            app.UIFigure.Pointer = 'arrow';
            drawnow;
            choice = uiconfirm(app.UIFigure, ...
                sprintf('Vybrané DICOM snímky obsahujú odvodenú kvantitatívnu mapu (ImageType obsahuje DERIVED, napr. T1/T2/T2* v ms), ale voľba „Vyrovnať jas medzi orientáciami“ je zapnutá.\n\nMultiplikatívne vyrovnanie jasu zmení fyzikálne hodnoty mapy. Chcete ho pre tento model vypnúť?'), ...
                'Vyrovnanie jasu pri kvantitatívnej mape', ...
                'Options', {'Vypnúť a pokračovať', 'Ponechať zapnuté', 'Zrušiť'}, ...
                'DefaultOption', 1, ...
                'CancelOption', 3, ...
                'Icon', 'warning');
            if strcmp(choice, 'Vypnúť a pokračovať')
                normalizeOrientations = false;
                if hasAttr(app, 'VyrovnatJasCheckBox') && ~isempty(app.VyrovnatJasCheckBox)
                    app.VyrovnatJasCheckBox.Value = false;
                end
                app.zobrazenieVlastnosti.VyrovnatJas = false;
                app.UIFigure.Pointer = 'watch';
                drawnow;
            elseif strcmp(choice, 'Ponechať zapnuté')
                app.UIFigure.Pointer = 'watch';
                drawnow;
            else
                app.Stav.Text = "Tvorba modelu bola zrušená.";
                return;
            end
        else
            normalizeOrientations = false;
            if hasAttr(app, 'VyrovnatJasCheckBox') && ~isempty(app.VyrovnatJasCheckBox)
                app.VyrovnatJasCheckBox.Value = false;
            end
            app.zobrazenieVlastnosti.VyrovnatJas = false;
        end
    end

    app.Stav.Text = "Vytváram model...";
    drawnow;

    try
        [vol, xVec, yVec, zVec, provenance] = PlanesToVolume(fileList, interpMethod, app.Stav, smoothOblique, normalizeOrientations);
        provenance.sourceSets = cellstr(reshape(string(selectedSets), 1, []));
        provenance.filterMode = char(activeTab);
        provenance.filterSpec = filterSpec;
        provenance.useSkips = useSkips;
        createdMeta = provenance;
        stats = computeModelStats(vol);
    catch ME
        reportError(sprintf("Chyba pri tvorbe modelu: %s", ME.message));
        return;
    end

    app.modelView = struct( ...
        'Volume', vol, ...
        'X_grid', xVec, ...
        'Y_grid', yVec, ...
        'Z_grid', zVec, ...
        'stats', stats, ...
        'metadata', provenance);
    app.modelViewOverlay = [];

    volumeData.HlavnyZobrazeny = true;
    volumeData.OverlayZobrazeny = false;
    app.ViditelnostSwitch.Value = 'On';
    app.ViditelnostOverlaySwitch.Value = 'Off';

    app.Stav.Text = "Zobrazujem model...";
    drawnow;

    drawOk = false;
    try
        drawOk = redrawModelView(app, volumeData, uhOhFcn, true);
    catch ME
        reportError(sprintf("Niečo sa katastroficky pokazilo pri vykresľovaní modelu (%s). Gratulujem!", ME.message));
        return;
    end

    if drawOk
        app.Stav.Text = "Model zobrazený.";
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end

function out = uniqueStrings(rawCells)
    sv = strtrim(string(rawCells));
    sv = sv(~ismissing(sv) & strlength(sv) > 0);
    if isempty(sv)
        out = {};
    else
        out = cellstr(unique(sv, 'stable'));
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
