function [sourceData, volumeData] = refreshSourceDataUI(app, sourceData, volumeData, uhOhFcn, isStartup)
%REFRESHSOURCEDATAUI Nacita sourceData a savedData, vycisti cache a zosynchronizuje UI.
%   isStartup = true pri spusteni aplikacie (vyresetuje vyber v ListBoxe).

    arguments
        app
        sourceData = struct()
        volumeData = struct()
        uhOhFcn = []
        isStartup (1,1) logical = false
    end

    if ~isStartup
        [acquired, lockCleanup] = acquireUiLock(app); %#ok<ASGLU>
        if ~acquired
            return;
        end
    end

    if ~isstruct(sourceData)
        sourceData = struct();
    end
    if ~isstruct(volumeData)
        volumeData = struct();
    end

    scanDicomMetadata('clearCache');
    sourceData.metaInfo = [];
    sourceData.filterSpec = struct('axis', 'none', 'value', 'all');
    sourceData.filterSummary = [];
    sourceData.useSkips = struct('tf', false);

    [sourceData.Content, sourceData.Path, inputName, ...
        volumeData.Content, volumeData.Path, volumeName] = loadSourceData(app.Stav);

    if ~isempty(inputName)
        itemsCell = cellstr(inputName(:));
        prevVal = app.DostupneSadyListBox.Value;
        app.DostupneSadyListBox.Items = inputName(:);
        if isStartup || isempty(prevVal)
            app.DostupneSadyListBox.Value = {};
        else
            keepMask = ismember(cellstr(string(prevVal)), itemsCell);
            kept = cellstr(string(prevVal));
            kept = kept(keepMask);
            if isempty(kept)
                app.DostupneSadyListBox.Value = {};
            else
                app.DostupneSadyListBox.Value = kept;
            end
        end
    else
        app.DostupneSadyListBox.Items = {};
        app.DostupneSadyListBox.Value = {};

        if isempty(volumeName)
            if hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
                app.UIFigure.Pointer = 'arrow';
                drawnow;
            end
            msg = "Vstupné dáta neboli úspešne načítané. Naplňte vstupný priečinok sourceData DICOM snímkami rozdelenými do podpriečinkov a znovu spustite ich načítavanie.";
            if ~isempty(uhOhFcn)
                uhOhFcn(msg);
            else
                app.Stav.Text = msg;
            end
        else
            app.Stav.Text = "Nemáte žiadne vstupné dáta, ale máte uložené modely. Toto je chyba len v prípade, že vstupné dáta máte a skript ich nevie nájsť.";
        end
    end

    if isempty(app.DostupneSadyListBox.Value)
        app.VytvoritModelButton.Enable = "off";
    else
        app.VytvoritModelButton.Enable = "on";
    end

    sourceData = syncMetadataFilterUI(app, sourceData, 'selection');

    if ~isempty(volumeName)
        newItems = ["BEZ MODELU"; volumeName(:)];
    else
        newItems = "BEZ MODELU";
        if ~isempty(inputName)
            app.Stav.Text = "Nemáte žiadne uložené modely. Toto je chyba len v prípade, že uložené modely máte a skript ich nevie nájsť.";
        end
    end

    prevMain = string(app.ModelDropDown.Value);
    prevOverlay = string(app.ModelOverlayDropDown.Value);

    app.ModelDropDown.Items = newItems;
    app.ModelOverlayDropDown.Items = newItems;

    if ~isStartup && any(newItems == prevMain)
        app.ModelDropDown.Value = char(prevMain);
    else
        app.ModelDropDown.Value = 'BEZ MODELU';
    end

    if ~isStartup && any(newItems == prevOverlay)
        app.ModelOverlayDropDown.Value = char(prevOverlay);
    else
        app.ModelOverlayDropDown.Value = 'BEZ MODELU';
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end
