function volumeData = clearModelBuffers(app, volumeData, uhOhFcn)
%CLEARMODELBUFFERS Vycisti buffery modelov a prekresli zobrazenie.

    [acquired, lockCleanup] = acquireUiLock(app); %#ok<ASGLU>
    if ~acquired
        return;
    end

    app.Stav.Text = "Čistím modelový buffer...";

    app.modelView = [];
    app.modelViewOverlay = [];

    if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Hlavny')
        app.zobrazenieVlastnosti.Hlavny.plotHandle = gobjects(0);
    end
    if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Overlay')
        app.zobrazenieVlastnosti.Overlay.plotHandle = gobjects(0);
    end

    app.ViditelnostSwitch.Value = 'Off';
    app.ViditelnostOverlaySwitch.Value = 'Off';
    volumeData.HlavnyZobrazeny = false;
    volumeData.OverlayZobrazeny = false;

    if isprop(app.ZobrazitVybraneButton, 'Value')
        app.ZobrazitVybraneButton.Value = false;
    end

    success = true;
    try
        redrawModelView(app, volumeData, uhOhFcn, true);
    catch ME
        success = false;
        uhOhFcn(sprintf("Chyba pri čistení zobrazenia: %s", ME.message));
    end

    if success
        app.Stav.Text = "Načítané modely boli úspešne vymazané z dočasnej pamäte programu.";
    end
end
