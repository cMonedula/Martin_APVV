function results = runTests()
%RUNTESTS Spusti zakladne regresne testy aplikacie bez otvarania GUI.
%   Pouzitie:
%     runTests
%     res = runTests();

    rootDir = fileparts(mfilename('fullpath'));
    addpath(genpath(rootDir));

    tmpDir = tempname;
    mkdir(tmpDir);
    cleanupTmp = onCleanup(@() safeRmdir(tmpDir)); %#ok<NASGU>

    tests = { ...
        'fileSortingAndSkips', @() testFileSortingAndSkips(tmpDir); ...
        'PlanesToVolume',     @() testPlanesToVolume(tmpDir); ...
        'computeModelStats',  @() testComputeModelStats(); ...
        'saveAndLoadModels',  @() testSaveAndLoadModels(tmpDir); ...
        'visualizers',        @() testVisualizers(); ...
        'uiLock',             @() testUiLock(); ...
        'metadataFilter',     @() testMetadataFilter(tmpDir); ...
        'orientationNorm',    @() testOrientationNormalization(tmpDir); ...
        'boundaryZeroMask',   @() testBoundaryNoZeroBleed(tmpDir); ...
        'provenanceCompat',   @() testProvenanceAndCompatibility(tmpDir); ...
        'orthogonalSlices',   @() testOrthogonalSlices()};

    nTests = size(tests, 1);
    results = struct('name', {}, 'passed', {}, 'message', {});
    nPassed = 0;

    fprintf('Spúšťam %d regresných testov...\n', nTests);
    for i = 1:nTests
        tName = tests{i, 1};
        tFcn = tests{i, 2};
        try
            tFcn();
            results(i) = struct('name', tName, 'passed', true, 'message', '');
            nPassed = nPassed + 1;
            fprintf('  [PASS] %s\n', tName);
        catch ME
            results(i) = struct('name', tName, 'passed', false, 'message', ME.message);
            fprintf('  [FAIL] %s: %s\n', tName, ME.message);
        end
    end

    fprintf('Výsledok: %d/%d testov úspešných.\n', nPassed, nTests);
    if nargout == 0 && nPassed < nTests
        error('runTests:Failed', 'Niektoré testy zlyhali (%d z %d).', nTests - nPassed, nTests);
    end
end

function testFileSortingAndSkips(tmpDir)
    scanDicomMetadata('clearCache');
    srcDir = fullfile(tmpDir, 'src');
    setDir = fullfile(srcDir, 'sadaA');
    mkdir(setDir);
    mkdir(fullfile(setDir, 'podpriecinok'));

    names = {'img1.dcm', 'img2.dcm', 'img10.dcm', '.DS_Store', 'Thumbs.db', 'desktop.ini'};
    for i = 1:numel(names)
        fid = fopen(fullfile(setDir, names{i}), 'w');
        assert(fid > 0, 'Nepodarilo sa vytvoriť testovací súbor.');
        fclose(fid);
    end

    metaInfo = scanDicomMetadata(srcDir, {'sadaA'}, []);
    [filesAll, ~] = filterDicomFiles(metaInfo, struct('axis', 'none', 'value', 'all'), struct('tf', false));
    assert(numel(filesAll) == 3, 'Očakávané 3 platné súbory, nájdené %d.', numel(filesAll));
    [~, baseNames, exts] = fileparts(filesAll);
    sortedNames = strcat(baseNames, exts);
    assert(isequal(sortedNames, {'img1.dcm', 'img2.dcm', 'img10.dcm'}), ...
        'Nesprávne prirodzené triedenie súborov: %s', strjoin(sortedNames, ', '));

    % Prazdne hranice + krok = 2 + horny limit vacsi ako pocet suborov
    skips = struct('tf', true, 'start', [], 'step', 2, 'stop', 99);
    [filesStep, ~] = filterDicomFiles(metaInfo, struct('axis', 'none', 'value', 'all'), skips);
    assert(numel(filesStep) == 2, 'Očakávané 2 súbory pri kroku 2.');
    [~, b1, e1] = fileparts(filesStep{1});
    [~, b2, e2] = fileparts(filesStep{2});
    assert(strcmp([b1, e1], 'img1.dcm') && strcmp([b2, e2], 'img10.dcm'), ...
        'Nesprávny výber pri kroku 2.');
    scanDicomMetadata('clearCache');
end

function testPlanesToVolume(tmpDir)
    dcmDir = fullfile(tmpDir, 'dcm');
    mkdir(dcmDir);

    slope = 2.5;
    intercept = -10.0;
    nSlices = 4;
    fileList = cell(1, nSlices);

    for k = 1:nSlices
        img = uint16(10 * k + reshape(1:256, 16, 16));
        meta = struct( ...
            'Modality', 'MR', ...
            'PixelSpacing', [1; 1], ...
            'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
            'ImagePositionPatient', [0; 0; k - 1], ...
            'RescaleSlope', slope, ...
            'RescaleIntercept', intercept);
        fPath = fullfile(dcmDir, sprintf('slice_%02d.dcm', k));
        writeTestDicom(img, fPath, meta);
        fileList{k} = fPath;
    end

    expectedMin = double(11) * slope + intercept;
    expectedMax = double(10 * nSlices + 256) * slope + intercept;

    cases = { ...
        'vypnutá',              false, 'vypnutá'; ...
        'vypnutá',              true,  'vypnutá + vyhladiť rezy'; ...
        'griddedInterpolant',   false, 'griddedInterpolant'; ...
        'scatteredInterpolant', false, 'scatteredInterpolant'};
    for m = 1:size(cases, 1)
        label = cases{m, 3};
        [V, xv, yv, zv] = PlanesToVolume(fileList, cases{m, 1}, false, cases{m, 2});
        assert(isa(V, 'single'), 'Objem pre režim %s musí byť single.', label);
        assert(isvector(xv) && isa(xv, 'single') && isvector(yv) && isa(yv, 'single') ...
            && isvector(zv) && isa(zv, 'single'), ...
            'Osi pre režim %s musia byť 1D vektory single.', label);
        assert(isequal(size(V), [numel(yv), numel(xv), numel(zv)]), ...
            'Rozmer objemu pre režim %s nesedí s dĺžkou osí.', label);

        vals = V(isfinite(V));
        assert(~isempty(vals), 'Objem pre režim %s nemá konečné hodnoty.', label);
        assert(min(vals) >= expectedMin - 1e-2 && max(vals) <= expectedMax + 1e-2, ...
            'Hodnoty pre režim %s nie sú vo fyzikálnom rozsahu [%.2f, %.2f].', ...
            label, expectedMin, expectedMax);
        assert(max(vals) > 100, ...
            'RescaleSlope/RescaleIntercept neboli zachované pre režim %s.', label);
    end

    % Test ochrany pred prilis velkou mriezkou (GridTooLarge)
    hugeDir = fullfile(tmpDir, 'dcm_huge');
    mkdir(hugeDir);
    hugeFiles = cell(1, 2);
    for k = 1:2
        img = uint16(ones(16, 16) * 50);
        meta = struct( ...
            'Modality', 'MR', ...
            'PixelSpacing', [0.1; 0.1], ...
            'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
            'ImagePositionPatient', [0; 0; (k - 1) * 100000]);
        fPath = fullfile(hugeDir, sprintf('huge_%d.dcm', k));
        writeTestDicom(img, fPath, meta);
        hugeFiles{k} = fPath;
    end

    gotGridErr = false;
    try
        PlanesToVolume(hugeFiles, 'vypnutá', false);
    catch ME
        gotGridErr = strcmp(ME.identifier, 'PlanesToVolume:GridTooLarge');
    end
    assert(gotGridErr, 'Očakávaná výnimka PlanesToVolume:GridTooLarge pre vzdialené sady.');

    % Test poskodeneho DICOM suboru (InvalidDicom)
    badFile = fullfile(hugeDir, 'corrupt.dcm');
    fid = fopen(badFile, 'w');
    fwrite(fid, 'NOT_A_DICOM');
    fclose(fid);

    gotBadErr = false;
    try
        PlanesToVolume({badFile}, 'vypnutá', false);
    catch ME
        gotBadErr = strcmp(ME.identifier, 'PlanesToVolume:InvalidDicom');
    end
    assert(gotBadErr, 'Očakávaná výnimka PlanesToVolume:InvalidDicom pre poškodený súbor.');
end

function testComputeModelStats()
    sEmpty = computeModelStats(NaN(4, 4, 4, 'single'));
    assert(sEmpty.isEmpty, 'Objem zo samých NaN musí byť označený ako isEmpty.');

    rng(42);
    V = single(10 + 90 * rand(20, 20, 20));
    V(1, 1, 1) = single(10000); % odlahla spicka
    sDense = computeModelStats(V);
    assert(~sDense.isEmpty, 'Hustý objem nesmie byť isEmpty.');
    assert(sDense.isDense, 'Plný objem musí mať isDense = true.');
    assert(sDense.clim(2) < 5000, 'clim(2) musí potlačiť extrémnu odľahlú hodnotu.');

    Vs = NaN(16, 16, 16, 'single');
    Vs(:, :, 5) = single(25);
    Vs(:, 8, :) = single(50);
    sSparse = computeModelStats(Vs);
    assert(~sSparse.isDense, 'Riedky objem musí mať isDense = false.');
    assert(ismember(5, sSparse.slicePlanes.zIdx), 'slicePlanes.zIdx musí obsahovať rez 5.');
    assert(ismember(8, sSparse.slicePlanes.xIdx), 'slicePlanes.xIdx musí obsahovať rez 8.');
end

function testSaveAndLoadModels(tmpDir)
    saveDir = fullfile(tmpDir, 'saved');
    mkdir(saveDir);

    fig = figure('Visible', 'off');
    cleanupFig = onCleanup(@() closeIfValid(fig)); %#ok<NASGU>
    ax = axes(fig);

    V1 = single(reshape(1:(8*8*4), 8, 8, 4));
    x1 = single(0:7);
    y1 = single(0:7);
    z1 = single(0:3);

    app = makeMockApp(fig, ax, 'testModel', saveDir);
    app.modelView = struct('Volume', V1, 'X_grid', x1, 'Y_grid', y1, 'Z_grid', z1, ...
        'stats', computeModelStats(V1));

    volData = struct('Path', string(saveDir), 'Content', [], ...
        'HlavnyZobrazeny', false, 'OverlayZobrazeny', false);

    % 1) Ulozenie noveho kompaktneho .mat suboru
    volData = saveModelToFile(app, volData, @(msg) error('TestUnexpected:Save', '%s', msg), []);
    outFile = fullfile(saveDir, 'testModel.mat');
    assert(isfile(outFile), 'Uložený súbor testModel.mat neexistuje.');

    loaded = load(outFile);
    assert(isfield(loaded, 'formatVersion') && loaded.formatVersion == 2, ...
        'Uložený súbor musí obsahovať formatVersion == 2.');
    assert(isfield(loaded, 'Volume') && isa(loaded.Volume, 'single'), 'Uložený Volume musí byť single.');
    assert(isfield(loaded, 'x_vec') && isfield(loaded, 'y_vec') && isfield(loaded, 'z_vec'), ...
        'Nový súbor musí obsahovať 1D vektory x_vec, y_vec, z_vec.');
    assert(isvector(loaded.x_vec) && isvector(loaded.y_vec) && isvector(loaded.z_vec), ...
        'Súradnicové vektory musia byť 1D.');

    % 2) Zrusenie prepisu (allowOverwrite = false)
    V2 = V1 + single(500);
    app.modelView.Volume = V2;
    saveModelToFile(app, volData, @(msg) error('TestUnexpected:SaveCancel', '%s', msg), false);
    loadedAfterCancel = load(outFile);
    assert(isequal(loadedAfterCancel.Volume, V1), 'Zrušenie prepisu nesmie zmeniť pôvodný súbor.');

    % 3) Potvrdenie prepisu (allowOverwrite = true)
    saveModelToFile(app, volData, @(msg) error('TestUnexpected:SaveConfirm', '%s', msg), true);
    loadedAfterOverwrite = load(outFile);
    assert(isequal(loadedAfterOverwrite.Volume, V2), 'Potvrdený prepis musí uložiť nové dáta.');

    % 4) Spatna kompatibilita pre stary 3D meshgrid .mat subor
    Volume = double(V1); %#ok<NASGU>
    [X_grid, Y_grid, Z_grid] = meshgrid(double(x1), double(y1), double(z1)); %#ok<NASGU>
    legacyFile = fullfile(saveDir, 'legacyModel.mat');
    save(legacyFile, 'Volume', 'X_grid', 'Y_grid', 'Z_grid');

    app.ModelDropDown.Items = {'BEZ MODELU', 'testModel', 'legacyModel'};
    app.ModelDropDown.Value = 'testModel';
    app.ModelOverlayDropDown.Items = {'BEZ MODELU', 'testModel', 'legacyModel'};
    app.ModelOverlayDropDown.Value = 'legacyModel';

    legacyWarnings = {};
    function captureWarn(msg)
        legacyWarnings{end + 1} = char(string(msg));
    end
    volDataLoaded = loadSavedModels(app, volData, @captureWarn);
    assert(numel(legacyWarnings) == 1 && contains(legacyWarnings{1}, 'legacyModel') ...
        && ~contains(legacyWarnings{1}, 'testModel'), ...
        'Pri načítaní neoverziovaného súboru sa má zobraziť práve jedno upozornenie pre legacyModel.');
    assert(volDataLoaded.HlavnyZobrazeny, 'Hlavný model má byť po načítaní označený ako zobrazený.');
    assert(volDataLoaded.OverlayZobrazeny, 'Preložený model má byť po načítaní označený ako zobrazený.');
    assert(~isempty(ax.Children), 'Po loadSavedModels majú byť v osiach vykreslené objekty.');
end

function testVisualizers()
    fig = figure('Visible', 'off');
    cleanupFig = onCleanup(@() closeIfValid(fig)); %#ok<NASGU>
    ax = axes(fig);

    V = single(reshape(linspace(0, 100, 10*10*6), 10, 10, 6));
    xv = single(0:9);
    yv = single(0:9);
    zv = single(0:5);
    stats = computeModelStats(V);

    methods = {'scatter', 'patch', 'surf'};
    thresholds = {20, [25, 75]};

    for m = 1:numel(methods)
        for t = 1:numel(thresholds)
            cla(ax);
            props = struct( ...
                'cull', 1, ...
                'maskThreshold', thresholds{t}, ...
                'cmapName', 'gray', ...
                'markerBaseSize', 4, ...
                'marker', 'o', ...
                'renderMethod', methods{m}, ...
                'clim', stats.clim, ...
                'stats', stats);
            h = modelVisualizer(V, xv, yv, zv, ax, props, false);
            assert(~isempty(h) && all(isgraphics(h)), ...
                'Vizualizér %s nevrátil platný grafický objekt.', methods{m});
        end
    end

    % Intervalovy prah pre scatter musi filtrovat aj hornu hranicu
    cla(ax);
    propsInt = struct( ...
        'cull', 1, ...
        'maskThreshold', [30, 60], ...
        'cmapName', 'parula', ...
        'markerBaseSize', 4, ...
        'marker', 'o', ...
        'renderMethod', 'scatter', ...
        'clim', [0, 100], ...
        'stats', stats);
    hInt = modelVisualizer(V, xv, yv, zv, ax, propsInt, false);
    assert(numel(hInt) == 1 && isgraphics(hInt), 'Scatter vrátil neočakávaný handle.');
    nExpected = nnz(isfinite(V) & V >= 30 & V <= 60);
    assert(numel(hInt.XData) == nExpected, ...
        'Intervalový prah nevyfiltroval správny počet bodov (%d vs %d).', numel(hInt.XData), nExpected);

    % Dolna hranica presne na vMin musi zahrnut aj voxely s hodnotou vMin (0)
    cla(ax);
    propsMin = propsInt;
    propsMin.maskThreshold = [0, 100];
    hMin = modelVisualizer(V, xv, yv, zv, ax, propsMin, false);
    assert(numel(hMin.XData) == numel(V), ...
        'Pri dolnom prahu rovnom vMin musí byť zobrazený celý objem (%d vs %d).', numel(hMin.XData), numel(V));

    % Neznama farebna mapa musi bez chyby padnut na gray(256)
    ctxBad = prepareVisualizerData(V, xv, yv, zv, struct('cmapName', 'invalid_cmap_xyz'), false, false);
    assert(~ctxBad.isEmpty && isequal(ctxBad.cmap, gray(256)), ...
        'Neznáma farebná mapa sa musí nahradiť za gray(256).');

    % Outlier nad p99: farebna skala clim zostava na [p01, p99], ale horna
    % hranica maskovania musi pokryt cele [vMin, vMax], aby bod 10000 nezmizol
    Vout = single(reshape(linspace(10, 100, 10*10*6), 10, 10, 6));
    Vout(10, 10, 6) = single(10000);
    sOut = computeModelStats(Vout);
    assert(sOut.clim(2) < 5000 && sOut.vMax == 10000, ...
        'Očakávané clim(2) < 5000 a vMax == 10000.');

    cla(ax);
    mockApp = makeMockApp(fig, ax, 'outlier', '');
    mockApp.ViditelnostSwitch.Value = 'On';
    mockApp.modelView = struct('Volume', Vout, 'X_grid', xv, 'Y_grid', yv, 'Z_grid', zv, 'stats', sOut);
    volDataOut = struct('HlavnyZobrazeny', true, 'OverlayZobrazeny', false);
    redrawModelView(mockApp, volDataOut, @(msg) error('TestUnexpected:Outlier', '%s', msg), true);

    hScat = findobj(ax, 'Type', 'scatter');
    assert(numel(hScat) == 1 && isgraphics(hScat), 'Po redrawModelView má existovať scatter objekt.');
    outIdx = find(hScat.XData == 9 & hScat.YData == 9 & hScat.ZData == 5, 1);
    assert(~isempty(outIdx), ...
        'Najjasnejší voxel (vMax = 10000 nad p99) nesmie byť skrytý pri hornom posuvníku na maxime.');
    assert(all(abs(hScat.CData(outIdx, :) - [1, 1, 1]) < 1e-3), ...
        'Outlier nad clim(2) má byť ofarbený hornou farbou škály.');
    midIdx = find(hScat.XData == 4 & hScat.YData == 4 & hScat.ZData == 2, 1);
    assert(~isempty(midIdx) && hScat.CData(midIdx, 1) > 0.1 && hScat.CData(midIdx, 1) < 0.9, ...
        'Stredná tkanivová intenzita má zostať v strednom kontraste podľa clim.');
end

function testUiLock()
    fig = figure('Visible', 'off');
    cleanupFig = onCleanup(@() closeIfValid(fig)); %#ok<NASGU>

    btnCreate = uicontrol(fig, 'Style', 'pushbutton', 'Enable', 'on');
    btnSave   = uicontrol(fig, 'Style', 'pushbutton', 'Enable', 'on');
    btnLoad   = uicontrol(fig, 'Style', 'pushbutton', 'Enable', 'off');

    mockApp = struct( ...
        'UIFigure', fig, ...
        'VytvoritModelButton', btnCreate, ...
        'UlozModelButton', btnSave, ...
        'ZobrazitVybraneButton', btnLoad, ...
        'DostupneSadyListBox', struct('Value', {{'sadaA'}}));

    [acq1, c1] = acquireUiLock(mockApp);
    assert(acq1, 'Prvé zamknutie UI musí uspieť.');
    assert(strcmp(btnCreate.Enable, 'off') && strcmp(btnSave.Enable, 'off'), ...
        'Akčné tlačidlá majú byť počas zámku vypnuté.');

    [acq2, ~] = acquireUiLock(mockApp);
    assert(~acq2, 'Vnorené zamknutie UI musí byť zamietnuté.');

    clear c1;
    assert(strcmp(btnCreate.Enable, 'on') && strcmp(btnSave.Enable, 'on'), ...
        'Po uvoľnení zámku sa majú tlačidlá obnoviť na on.');
    assert(strcmp(btnLoad.Enable, 'off'), ...
        'Tlačidlo pôvodne vypnuté musí zostať vypnuté.');

    [acq3, c3] = acquireUiLock(mockApp); %#ok<ASGLU>
    assert(acq3, 'Po uvoľnení musí byť možné zámok znova získať.');
    clear c3;
end

function testMetadataFilter(tmpDir)
    scanDicomMetadata('clearCache');
    srcRoot = fullfile(tmpDir, 'meta_src');

    % 1) Multi-TE sada (3 polohy x 3 TE)
    teDir = fullfile(srcRoot, 'multiTE');
    mkdir(teDir);
    teVals = [10, 20, 30];
    idx = 0;
    for z = 0:2
        for e = 1:numel(teVals)
            idx = idx + 1;
            meta = struct( ...
                'Modality', 'MR', ...
                'PixelSpacing', [1; 1], ...
                'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
                'ImagePositionPatient', [0; 0; z], ...
                'EchoTime', teVals(e), ...
                'InstanceNumber', idx);
            writeTestDicom(uint16(ones(8, 8) * idx), fullfile(teDir, sprintf('im_%02d.dcm', idx)), meta);
        end
    end

    infoTE = scanDicomMetadata(srcRoot, {'multiTE'}, []);
    assert(strcmp(infoTE.availableFilters.primaryAxis, 'TE'), ...
        'Očakávaná primárna os filtra TE, získaná %s.', infoTE.availableFilters.primaryAxis);
    [filesTE, sumTE] = filterDicomFiles(infoTE, struct('axis', 'TE', 'value', 20), struct('tf', false));
    assert(numel(filesTE) == 3 && sumTE.maxPerPosition == 1 && ~sumTE.hasPositionDuplicates, ...
        'Filter TE = 20 musí vrátiť 3 jedinečné rezy.');

    % 2) Multi-TR sada (2 polohy x 2 TR)
    trDir = fullfile(srcRoot, 'multiTR');
    mkdir(trDir);
    trVals = [800, 3000];
    idx = 0;
    for z = 0:1
        for t = 1:numel(trVals)
            idx = idx + 1;
            meta = struct( ...
                'Modality', 'MR', ...
                'PixelSpacing', [1; 1], ...
                'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
                'ImagePositionPatient', [0; 0; z], ...
                'RepetitionTime', trVals(t), ...
                'InstanceNumber', idx);
            writeTestDicom(uint16(ones(8, 8) * idx), fullfile(trDir, sprintf('im_%02d.dcm', idx)), meta);
        end
    end

    infoTR = scanDicomMetadata(srcRoot, {'multiTR'}, []);
    assert(strcmp(infoTR.availableFilters.primaryAxis, 'TR'), ...
        'Očakávaná primárna os filtra TR, získaná %s.', infoTR.availableFilters.primaryAxis);
    [filesTR, sumTR] = filterDicomFiles(infoTR, struct('axis', 'TR', 'value', 3000), struct('tf', false));
    assert(numel(filesTR) == 2 && sumTR.maxPerPosition == 1, ...
        'Filter TR = 3000 musí vrátiť 2 jedinečné rezy.');

    % 3) Bruker-like 5-kanalova mapa bez rozlisovacieho TE/TR tagu
    chDir = fullfile(srcRoot, 'bruker5ch');
    mkdir(chDir);
    idx = 0;
    for z = 0:2
        for ch = 1:5
            idx = idx + 1;
            meta = struct( ...
                'Modality', 'MR', ...
                'ImageType', 'DERIVED\SECONDARY\OTHER', ...
                'SeriesDescription', 'Parametric map', ...
                'PixelSpacing', [1; 1], ...
                'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
                'ImagePositionPatient', [0; 0; z], ...
                'RescaleSlope', 0.1 * ch, ...
                'RescaleIntercept', 0, ...
                'InstanceNumber', idx);
            writeTestDicom(uint16(ones(8, 8) * 100), fullfile(chDir, sprintf('im_%02d.dcm', idx)), meta);
        end
    end

    infoCh = scanDicomMetadata(srcRoot, {'bruker5ch'}, []);
    assert(strcmp(infoCh.availableFilters.primaryAxis, 'channel'), ...
        'Očakávaná primárna os channel, získaná %s.', infoCh.availableFilters.primaryAxis);
    assert(infoCh.availableFilters.channelCount == 5, 'Očakávaný počet kanálov 5.');

    [~, sumUnfiltered] = filterDicomFiles(infoCh, struct('axis', 'channel', 'value', 'all'), struct('tf', false));
    assert(sumUnfiltered.hasPositionDuplicates && sumUnfiltered.maxPerPosition == 5, ...
        'Nefiltrovaná 5-kanálová sada musí hlásiť duplicity na polohe.');

    [filesCh3, sumCh3] = filterDicomFiles(infoCh, struct('axis', 'channel', 'value', 3), struct('tf', false));
    assert(numel(filesCh3) == 3 && sumCh3.maxPerPosition == 1 && ~sumCh3.hasPositionDuplicates, ...
        'Filter channel = 3 musí vrátiť 3 jedinečné rezy.');

    % Kombinacia metadata filtra so zaloznym Start/Step/Stop (priame volanie filterDicomFiles)
    [filesCombo, ~] = filterDicomFiles(infoCh, struct('axis', 'channel', 'value', 3), ...
        struct('tf', true, 'start', 1, 'step', 2, 'stop', []));
    assert(numel(filesCombo) == 2, ...
        'Kombinácia channel = 3 a krok 2 musí vrátiť 2 súbory.');

    % Mutual exclusion cez aktivnu zalozku TabGroup3 (resolveSliceFilter)
    tabFig = figure('Visible', 'off');
    cleanupTab = onCleanup(@() closeIfValid(tabFig)); %#ok<NASGU>
    tg = uitabgroup(tabFig);
    tMeta = uitab(tg, 'Title', 'Podľa metadát');
    tOrd  = uitab(tg, 'Title', 'Podľa poradia snímok');
    tabApp = struct( ...
        'TabGroup3', tg, ...
        'PodametadtTab', tMeta, ...
        'PodaporadiasnmokTab', tOrd, ...
        'FilterTypDropDown', struct('Value', 'channel'), ...
        'FilterHodnotaDropDown', struct('Value', 3), ...
        'StartSpinner', struct('Value', 1), ...
        'StepSpinner', struct('Value', 2), ...
        'StopSpinner', struct('Value', []));

    tg.SelectedTab = tMeta;
    [fsM, usM, atM] = resolveSliceFilter(tabApp, struct('StepZmeneny', true));
    assert(atM == "metadata" && strcmp(fsM.axis, 'channel') && fsM.value == 3 && ~usM.tf, ...
        'Pri aktívnej záložke Podľa metadát sa nesmie uplatniť Start/Step/Stop.');

    tg.SelectedTab = tOrd;
    [fsO, usO, atO] = resolveSliceFilter(tabApp, struct('StepZmeneny', false));
    assert(atO == "order" && strcmp(fsO.axis, 'none') && usO.tf && usO.step == 2, ...
        'Pri aktívnej záložke Podľa poradia snímok sa nesmie uplatniť filter metadát.');

    tabApp.StartSpinner.Value = [];
    tabApp.StepSpinner.Value = [];
    tabApp.StopSpinner.Value = [];
    [~, usEmpty, ~] = resolveSliceFilter(tabApp, struct('StepZmeneny', true));
    assert(~usEmpty.tf, ...
        'Po vymazaní všetkých troch číselníkov musí byť useSkips.tf = false.');

    scanDicomMetadata('clearCache');
end

function testOrientationNormalization(tmpDir)
    normDir = fullfile(tmpDir, 'orient_norm');
    mkdir(normDir);
    files = {};

    % Axial stack: 5 rezov, rozsah x=[0..9], y=[0..9], z=[2..6], intenzita 100
    for k = 1:5
        img = uint16(ones(10, 10) * 100);
        meta = struct( ...
            'Modality', 'MR', ...
            'PixelSpacing', [1; 1], ...
            'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
            'ImagePositionPatient', [0; 0; k + 1]);
        fPath = fullfile(normDir, sprintf('ax_%02d.dcm', k));
        writeTestDicom(img, fPath, meta);
        files{end + 1} = fPath; %#ok<AGROW>
    end

    % Coronal stack: 5 rezov, rozsah x=[0..9], y=[2..6], z=[0..9], intenzita 140
    for k = 1:5
        img = uint16(ones(10, 10) * 140);
        meta = struct( ...
            'Modality', 'MR', ...
            'PixelSpacing', [1; 1], ...
            'ImageOrientationPatient', [1; 0; 0; 0; 0; 1], ...
            'ImagePositionPatient', [0; k + 1; 0]);
        fPath = fullfile(normDir, sprintf('cor_%02d.dcm', k));
        writeTestDicom(img, fPath, meta);
        files{end + 1} = fPath; %#ok<AGROW>
    end

    % Bez vyrovnania musia zostat intenzity 100 aj 140
    [Vraw, ~, ~, ~] = PlanesToVolume(files, 'vypnutá', false, false, false);
    rawVals = Vraw(isfinite(Vraw));
    assert(max(rawVals) - min(rawVals) > 30, ...
        'Bez vyrovnania majú zostať rozdielne hladiny intenzít (~100 a ~140).');

    % S vyrovnanim pre 'vypnuta' aj 'griddedInterpolant' musi byt cele pole okolo ~100
    normModes = {'vypnutá', 'griddedInterpolant'};
    for i = 1:numel(normModes)
        [Vnorm, ~, ~, ~] = PlanesToVolume(files, normModes{i}, false, false, true);
        vals = Vnorm(isfinite(Vnorm));
        assert(abs(median(vals) - 100) < 5, ...
            'Vyrovnaný medián pre %s má byť blízko 100 (je %.2f).', normModes{i}, median(vals));
        assert(max(vals) - min(vals) < 10, ...
            'Rozpätie intenzít pre %s po vyrovnaní má byť malé (je %.2f).', ...
            normModes{i}, max(vals) - min(vals));
    end
end

function testBoundaryNoZeroBleed(tmpDir)
    t2Dir = fullfile(tmpDir, 'derived_t2');
    mkdir(t2Dir);
    files = cell(1, 4);

    % 4 synteticke DERIVED T2 rezy (konstantnych 60 ms v konkavnom C-tvare, vzduch = 0)
    for k = 1:4
        img = zeros(14, 14, 'uint16');
        if k <= 2
            img(3:11, 3:11) = uint16(60);
        else
            img(4:10, 4:10) = uint16(60);
        end
        img(6:8, 6:12) = uint16(0); % konkavna vzduchova dutina
        meta = struct( ...
            'Modality', 'MR', ...
            'ImageType', 'DERIVED\SECONDARY\OTHER', ...
            'PixelSpacing', [1; 1], ...
            'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
            'ImagePositionPatient', [0; 0; (k - 1) * 2], ...
            'RescaleSlope', 1, ...
            'RescaleIntercept', 0);
        fPath = fullfile(t2Dir, sprintf('t2_%02d.dcm', k));
        writeTestDicom(img, fPath, meta);
        files{k} = fPath;
    end

    cases = { ...
        'vypnutá',              false, 'vypnutá'; ...
        'vypnutá',              true,  'vypnutá + vyhladiť rezy'; ...
        'griddedInterpolant',   false, 'griddedInterpolant'; ...
        'scatteredInterpolant', false, 'scatteredInterpolant'};

    for i = 1:size(cases, 1)
        label = cases{i, 3};
        [V, ~, ~, ~] = PlanesToVolume(files, cases{i, 1}, false, cases{i, 2}, false, 'auto');
        vals = V(isfinite(V));
        assert(~isempty(vals), 'DERIVED T2 objem pre %s nesmie byť prázdny.', label);
        assert(all(vals >= 59.5 & vals <= 60.5), ...
            'Pre %s preniklo nulové pozadie do okraja tkaniva (min = %.2f, max = %.2f).', ...
            label, min(vals), max(vals));
        assert(isnan(V(1, 1, 1)), 'Vonkajšie pozadie pre %s má zostať NaN.', label);
        assert(isnan(V(7, 9, 4)), 'Konkávna vzduchová dutina pre %s má zostať NaN.', label);
    end

    % ORIGINAL snimka s nulovym pozadim musi v rezime 'auto' zachovat konecne nuly
    origDir = fullfile(tmpDir, 'orig_zero');
    mkdir(origDir);
    origFile = fullfile(origDir, 'orig_01.dcm');
    imgOrig = zeros(8, 8, 'uint16');
    imgOrig(3:6, 3:6) = uint16(100);
    metaOrig = struct( ...
        'Modality', 'MR', ...
        'ImageType', 'ORIGINAL\PRIMARY\OTHER', ...
        'PixelSpacing', [1; 1], ...
        'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
        'ImagePositionPatient', [0; 0; 0], ...
        'RescaleSlope', 1, ...
        'RescaleIntercept', 0);
    writeTestDicom(imgOrig, origFile, metaOrig);
    [Vorig, ~, ~, ~] = PlanesToVolume({origFile}, 'vypnutá', false, false, false, 'auto');
    assert(isfinite(Vorig(1, 1, 1)) && Vorig(1, 1, 1) == 0, ...
        'ORIGINAL snímka má v režime auto zachovať konečnú nulu.');
end

function testProvenanceAndCompatibility(tmpDir)
    pDir = fullfile(tmpDir, 'prov');
    mkdir(pDir);
    files = cell(1, 2);
    for k = 1:2
        img = uint16(ones(8, 8) * (50 + k));
        meta = struct( ...
            'Modality', 'MR', ...
            'PatientID', 'PAT_001', ...
            'StudyInstanceUID', '1.2.3.100', ...
            'FrameOfReferenceUID', '1.2.3.100.50', ...
            'Manufacturer', 'Siemens', ...
            'PixelSpacing', [1; 1], ...
            'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
            'ImagePositionPatient', [0; 0; k - 1]);
        fPath = fullfile(pDir, sprintf('p_%d.dcm', k));
        writeTestDicom(img, fPath, meta);
        files{k} = fPath;
    end

    [V, xv, yv, zv, prov] = PlanesToVolume(files, 'vypnutá', false, false, false, 'auto');
    assert(isequal(prov.patientIDs, {'PAT_001'}), 'provenance.patientIDs nesedí.');
    assert(isequal(prov.studyUIDs, {'1.2.3.100'}), 'provenance.studyUIDs nesedí.');
    assert(isequal(prov.frameOfRefUIDs, {'1.2.3.100.50'}), 'provenance.frameOfRefUIDs nesedí.');
    assert(isequal(prov.manufacturers, {'Siemens'}), 'provenance.manufacturers nesedí.');
    assert(prov.isQuantitative, 'Pri vypnutom normalizeOrientations má byť isQuantitative = true.');

    % Kontrola ulozenia metadata do .mat a nacitania bez chyby
    saveDir = fullfile(tmpDir, 'prov_saved');
    mkdir(saveDir);
    fig = figure('Visible', 'off');
    cleanupFig = onCleanup(@() closeIfValid(fig)); %#ok<NASGU>
    ax = axes(fig);
    app = makeMockApp(fig, ax, 'provModel', saveDir);
    app.modelView = struct('Volume', V, 'X_grid', xv, 'Y_grid', yv, 'Z_grid', zv, ...
        'stats', computeModelStats(V), 'metadata', prov);
    volData = struct('Path', string(saveDir), 'Content', [], ...
        'HlavnyZobrazeny', false, 'OverlayZobrazeny', false);
    saveModelToFile(app, volData, @(msg) error('TestUnexpected:ProvSave', '%s', msg), true);

    loaded = load(fullfile(saveDir, 'provModel.mat'));
    assert(isfield(loaded, 'metadata') && isequal(loaded.metadata.patientIDs, {'PAT_001'}) ...
        && isfield(loaded.metadata, 'savedAt'), ...
        'Uložený .mat súbor musí obsahovať metadata s patientIDs a savedAt.');

    % Kontroly kompatibility: rozdielny pacient, studia, FoR (neklinicky vs Bruker), nesprekryvajuce sa boxy
    rPat = checkSpatialCompatibility( ...
        struct('patientIDs', {{'P1'}}), struct('patientIDs', {{'P2'}}));
    assert(~rPat.isCompatible, 'Rozdielne PatientID musí byť označené ako nekompatibilné.');

    rStu = checkSpatialCompatibility( ...
        struct('studyUIDs', {{'1.1'}}), struct('studyUIDs', {{'1.2'}}));
    assert(~rStu.isCompatible, 'Rozdielne StudyInstanceUID musí byť označené ako nekompatibilné.');

    rSiemensFor = checkSpatialCompatibility( ...
        struct('studyUIDs', {{'1.1'}}, 'frameOfRefUIDs', {{'1.1.1'}}, 'manufacturers', {{'Siemens'}}), ...
        struct('studyUIDs', {{'1.1'}}, 'frameOfRefUIDs', {{'1.1.2'}}, 'manufacturers', {{'Siemens'}}));
    assert(~rSiemensFor.isCompatible, 'Rozdielne FrameOfReferenceUID pri Siemens musí varovať.');

    rBrukerFor = checkSpatialCompatibility( ...
        struct('studyUIDs', {{'1.1'}}, 'frameOfRefUIDs', {{'1.1.1'}}, 'manufacturers', {{'Bruker BioSpin MRI GmbH'}}), ...
        struct('studyUIDs', {{'1.1'}}, 'frameOfRefUIDs', {{'1.1.2'}}, 'manufacturers', {{'Bruker BioSpin MRI GmbH'}}));
    assert(rBrukerFor.isCompatible && ~isempty(rBrukerFor.notes), ...
        'Bruker série z rovnakej štúdie s rôznym FrameOfReferenceUID musia prejsť s poznámkou.');

    rBbox = checkSpatialCompatibility(struct(), struct(), ...
        [0 10; 0 10; 0 10], [50 60; 0 10; 0 10]);
    assert(~rBbox.isCompatible, 'Neprekrývajúce sa 3D bounding boxy musia varovať.');

    % Overenie zrusenia overlay pri neprekryvajucich sa modeloch v loadSavedModels
    formatVersion = 2; %#ok<NASGU>
    metadata = struct('formatVersion', 2); %#ok<NASGU>
    Volume = single(V); %#ok<NASGU>
    x_vec = single(xv + 100); y_vec = single(yv); z_vec = single(zv); %#ok<NASGU>
    save(fullfile(saveDir, 'farModel.mat'), 'formatVersion', 'Volume', 'x_vec', 'y_vec', 'z_vec', 'metadata');
    app.ModelDropDown.Items = {'BEZ MODELU', 'provModel', 'farModel'};
    app.ModelDropDown.Value = 'provModel';
    app.ModelOverlayDropDown.Items = {'BEZ MODELU', 'provModel', 'farModel'};
    app.ModelOverlayDropDown.Value = 'farModel';
    cancelWarn = "";
    vdRes = loadSavedModels(app, volData, @captureCancel, false);
    assert(vdRes.HlavnyZobrazeny && ~vdRes.OverlayZobrazeny, ...
        'Pri allowMismatch = false sa má neprekrývajúci overlay zrušiť.');
    assert(contains(cancelWarn, "Preloženie bolo zrušené"), ...
        'Pri zrušení nekompatibilného preloženia sa má zobraziť uhOh upozornenie.');

    function captureCancel(msg)
        cancelWarn = string(msg);
    end

    % Overenie detekcie chybajuceho PixelSpacing
    noPsRoot = fullfile(tmpDir, 'no_ps_src');
    noPsDir = fullfile(noPsRoot, 'noPS');
    mkdir(noPsDir);
    noPsFile = fullfile(noPsDir, 'slice1.dcm');
    metaNoPs = struct( ...
        'Modality', 'OT', ...
        'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
        'ImagePositionPatient', [0; 0; 0]);
    writeTestDicom(uint16(ones(8, 8) * 20), noPsFile, metaNoPs);
    infoNoPs = scanDicomMetadata(noPsRoot, {'noPS'}, []);
    assert(~infoNoPs.records(1).hasValidPS, 'Chýbajúce PixelSpacing musí nastaviť hasValidPS = false.');
    [~, ~, ~, ~, provNoPs] = PlanesToVolume({noPsFile}, 'vypnutá', false, false, false, 'auto');
    assert(provNoPs.missingPixelSpacingCount == 1, 'provenance.missingPixelSpacingCount má byť 1.');

    % Overenie bezpecnostnej poistky pre VyrovnatJasCheckBox pri DERIVED mape
    derivedNormRoot = fullfile(tmpDir, 'derived_norm_src');
    derivedNormDir = fullfile(derivedNormRoot, 't2_derived');
    mkdir(derivedNormDir);

    metaAx = struct( ...
        'Modality', 'MR', ...
        'ImageType', 'DERIVED\SECONDARY\OTHER', ...
        'PatientID', 'PAT_002', ...
        'StudyInstanceUID', '1.2.3.200', ...
        'FrameOfReferenceUID', '1.2.3.200.1', ...
        'PixelSpacing', [1; 1], ...
        'ImageOrientationPatient', [1; 0; 0; 0; 1; 0], ...
        'ImagePositionPatient', [0; 0; 4], ...
        'RescaleSlope', 1, ...
        'RescaleIntercept', 0);
    writeTestDicom(uint16(ones(8, 8) * 60), fullfile(derivedNormDir, 'ax_01.dcm'), metaAx);

    metaCor = metaAx;
    metaCor.ImageOrientationPatient = [1; 0; 0; 0; 0; 1];
    metaCor.ImagePositionPatient = [0; 4; 0];
    writeTestDicom(uint16(ones(8, 8) * 120), fullfile(derivedNormDir, 'cor_01.dcm'), metaCor);

    app.DostupneSadyListBox = struct('Value', {{'t2_derived'}});
    app.InterpolaciaDropDown = struct('Value', 'vypnutá');
    app.VyhladitRezyCheckBox = struct('Value', false);
    app.VyrovnatJasCheckBox = struct('Value', true);
    app.FilterTypDropDown = struct('Value', 'none');
    app.FilterHodnotaDropDown = struct('Value', 'all');
    srcData = struct('Path', string(derivedNormRoot), 'Content', [], 'StepZmeneny', false);
    errFcn = @(msg) error('TestUnexpected:DerivedNorm', '%s', msg);

    [vdSafe, metaSafe, appSafe] = createModelFromSelection(app, srcData, volData, errFcn, false);
    assert(vdSafe.HlavnyZobrazeny && metaSafe.isDerived ...
        && ~metaSafe.normalizeOrientations && metaSafe.isQuantitative ...
        && ~appSafe.VyrovnatJasCheckBox.Value && ~appSafe.zobrazenieVlastnosti.VyrovnatJas, ...
        'Pri allowDerivedNormalize = false sa musí vyrovnanie jasu vypnúť pre DERIVED mapu.');

    app.VyrovnatJasCheckBox.Value = true;
    app.zobrazenieVlastnosti.VyrovnatJas = true;
    [vdSafe2, metaSafe2, appSafe2] = createModelFromSelection(app, srcData, volData, errFcn);
    assert(vdSafe2.HlavnyZobrazeny && metaSafe2.isDerived ...
        && ~metaSafe2.normalizeOrientations && metaSafe2.isQuantitative ...
        && ~appSafe2.VyrovnatJasCheckBox.Value && ~appSafe2.zobrazenieVlastnosti.VyrovnatJas, ...
        'V bezhlavom režime bez explicitného povolenia sa musí vyrovnanie jasu pri DERIVED mape vypnúť.');

    app.VyrovnatJasCheckBox.Value = true;
    app.zobrazenieVlastnosti.VyrovnatJas = true;
    [vdForce, metaForce, appForce] = createModelFromSelection(app, srcData, volData, errFcn, true);
    assert(vdForce.HlavnyZobrazeny && metaForce.isDerived ...
        && metaForce.normalizeOrientations && ~metaForce.isQuantitative ...
        && appForce.VyrovnatJasCheckBox.Value && appForce.zobrazenieVlastnosti.VyrovnatJas, ...
        'Pri allowDerivedNormalize = true sa musí vyrovnanie jasu ponechať zapnuté.');
end

function testOrthogonalSlices()
    fig = figure('Visible', 'off');
    cleanupFig = onCleanup(@() closeIfValid(fig)); %#ok<NASGU>
    ax = axes(fig);

    % Husty 10x10x9 objem s NaN pozadim (simulacia DERIVED mapy)
    xv = single(0:9);
    yv = single(0:9);
    zv = single(0:8);
    V = NaN(10, 10, 9, 'single');
    for k = 1:9
        V(3:8, 3:8, k) = single(10 * k);
    end
    stats = computeModelStats(V);
    assert(stats.fillRatio > 0.35, 'Testovací objem má byť hustý (fillRatio > 0.35).');

    baseProps = struct( ...
        'cull', 1, ...
        'maskThreshold', [10, 90], ...
        'cmapName', 'gray', ...
        'markerBaseSize', 4, ...
        'marker', 'o', ...
        'renderMethod', 'surf', ...
        'clim', [10, 90], ...
        'stats', stats);

    % 1. Dense surf bez zapnutych checkboxov -> 3 ortogonalne nepriehladne rezy v strede
    cla(ax);
    hDef = modelVisualizerSurf(V, xv, yv, zv, ax, baseProps, false);
    assert(numel(hDef) == 3 && all(isgraphics(hDef)), ...
        'Hustý surf bez aktívnych osí má vykresliť 3 ortogonálne rezy.');
    for i = 1:numel(hDef)
        assert(max(hDef(i).AlphaData(:)) == 1, 'Hlavný hustý surf má byť nepriehľadný (alpha = 1).');
    end

    % 2. Dense surf selektivne X a Z na presnej pozicii 4
    cla(ax);
    pSel = baseProps;
    pSel.sliceView = struct('xOn', true, 'yOn', false, 'zOn', true, ...
        'xPos', 4, 'yPos', 4, 'zPos', 4, 'thickness', 0);
    hSel = modelVisualizerSurf(V, xv, yv, zv, ax, pSel, false);
    assert(numel(hSel) == 2 && all(isgraphics(hSel)), 'Selektívny surf (X + Z) má vykresliť 2 rezy.');
    zVals = cellfun(@(h) unique(double(h.ZData(:))), num2cell(hSel), 'UniformOutput', false);
    xVals = cellfun(@(h) unique(double(h.XData(:))), num2cell(hSel), 'UniformOutput', false);
    assert(any(cellfun(@(v) isscalar(v) && abs(v - 4) < 1e-6, zVals)) ...
        && any(cellfun(@(v) isscalar(v) && abs(v - 4) < 1e-6, xVals)), ...
        'Selektívne rezy musia ležať na súradniciach X = 4 a Z = 4.');

    % 3. Dense surf thick-slab MPR (zPos = 4, thickness = 2 -> priemer z = 2..6 = 30,40,50,60,70 -> 50)
    cla(ax);
    pThick = baseProps;
    pThick.sliceView = struct('xOn', false, 'yOn', false, 'zOn', true, ...
        'xPos', 4, 'yPos', 4, 'zPos', 4, 'thickness', 2);
    hThick = modelVisualizerSurf(V, xv, yv, zv, ax, pThick, false);
    assert(numel(hThick) == 1 && isgraphics(hThick), 'Thick-slab Z má vykresliť 1 rez.');
    rgbCenter = squeeze(double(hThick.CData(5, 5, :)));
    assert(all(abs(rgbCenter - 0.5) < 0.02), ...
        'Priemer cez vrstvu z = 2..6 má mať normalizovanú farbu 0.5 (je %.3f).', rgbCenter(1));
    assert(double(hThick.AlphaData(1, 1)) == 0, 'NaN roh pri thick-slab MPR musí mať AlphaData = 0.');

    % 4. Dense surf overlay anti-z-fighting na oboch stranach roviny Z = 4
    cla(ax);
    pOv = baseProps;
    pOv.isOverlay = true;
    pOv.overlayOffsetBothSides = true;
    pOv.sliceView = struct('xOn', false, 'yOn', false, 'zOn', true, ...
        'xPos', 4, 'yPos', 4, 'zPos', 4, 'thickness', 0);
    hOv = modelVisualizerSurf(V, xv, yv, zv, ax, pOv, false);
    assert(numel(hOv) == 2 && all(isgraphics(hOv)), ...
        'Preložený surf pri obojstrannom posune má vykresliť 2 roviny.');
    ovZs = sort(arrayfun(@(h) double(h.ZData(1, 1)), hOv));
    assert(ovZs(1) < 4 && ovZs(2) > 4, 'Obojstranný posun preloženého rezu musí obkolesovať Z = 4.');
    assert(abs(max(double(hOv(1).AlphaData(:))) - 0.72) < 1e-6, ...
        'Preložený surf má mať predvolenú priehľadnosť 0.72.');

    % 5. Scatter a Patch: zjednotenie (kriz rezov X +- 1 OR Z +- 1) a nenulovy rez pri thickness = 0
    for meth = {'scatter', 'patch'}
        pCloud = baseProps;
        pCloud.renderMethod = meth{1};
        pCloud.sliceView = struct('xOn', true, 'yOn', false, 'zOn', true, ...
            'xPos', 4, 'yPos', 4, 'zPos', 4, 'thickness', 1);
        ctx = prepareVisualizerData(V, xv, yv, zv, pCloud, false, true);
        assert(~ctx.isEmpty, 'Kríž rezov pre %s nesmie byť prázdny.', meth{1});
        assert(all((abs(ctx.x - 4) <= 1.0001) | (abs(ctx.z - 4) <= 1.0001)), ...
            'Všetky body %s musia ležať v X +- 1 alebo Z +- 1.', meth{1});
        assert(any(abs(ctx.x - 4) > 1.0001) && any(abs(ctx.z - 4) > 1.0001), ...
            'Kombinácia X a Z pre %s musí byť zjednotenie (kríž), nie prienik.', meth{1});

        pZero = pCloud;
        pZero.sliceView.thickness = 0;
        ctxZero = prepareVisualizerData(V, xv, yv, zv, pZero, false, true);
        assert(~ctxZero.isEmpty, 'Rez s hrúbkou 0 pre %s nesmie byť prázdny.', meth{1});
    end

    % 6. Live aktualizacia cez applyQuickViewUpdate ('slices' a 'resetslices') + vypnuty Culling pre husty surf
    mkS = @(val) struct('Value', val, 'Enable', 'on', 'Limits', [0 1], ...
        'Step', 1, 'MajorTicksMode', 'auto', 'MinorTicksMode', 'auto');
    mockApp = makeMockApp(fig, ax, 'slices', '');
    mockApp.RezXCheckBox = struct('Value', true, 'Enable', 'on');
    mockApp.RezYCheckBox = struct('Value', false, 'Enable', 'on');
    mockApp.RezZCheckBox = struct('Value', true, 'Enable', 'on');
    mockApp.RezXSlider = mkS(3); mockApp.RezXSpinner = mkS(3);
    mockApp.RezYSlider = mkS(4); mockApp.RezYSpinner = mkS(4);
    mockApp.RezZSlider = mkS(4); mockApp.RezZSpinner = mkS(4);
    mockApp.HrubkaRezuSpinner = mkS(0);
    mockApp.HrubkaRezuLabel = struct('Text', 'Hrúbka', 'Enable', 'on');
    mockApp.ResetRezovButton = struct('Enable', 'on');

    mockApp.modelView = struct('Volume', V, 'X_grid', xv, 'Y_grid', yv, 'Z_grid', zv, 'stats', stats);
    mockApp.zobrazenieVlastnosti.Hlavny.renderMethod = 'surf';
    mockApp.zobrazenieVlastnosti.Hlavny.clim = [10, 90];
    mockApp.zobrazenieVlastnosti.Hlavny.maskThreshold = [10, 90];
    mockApp.PrahSlider.Limits = [10, 90];
    mockApp.PrahSlider.Value = [10, 90];
    mockApp.DolnyPrahSpinner.Limits = [10, 90];
    mockApp.DolnyPrahSpinner.Value = 10;
    mockApp.HornyPrahSpinner.Limits = [10, 90];
    mockApp.HornyPrahSpinner.Value = 90;
    mockApp.MetodaDropDown.Value = 'surf';
    mockApp.ViditelnostSwitch.Value = 'On';
    vd = struct('HlavnyZobrazeny', true, 'OverlayZobrazeny', false);

    [~, sliceBounds, mockApp] = syncSliceControls(mockApp, vd, 'sync');
    assert(isequal(sliceBounds.xLim, [0, 9]) && isequal(sliceBounds.zLim, [0, 8]), ...
        'syncSliceControls má nastaviť limity podľa rozsahu objemu.');
    assert(isequal(mockApp.RezXSlider.Limits, [0, 9]) && isequal(mockApp.RezZSlider.Limits, [0, 8]), ...
        'Limity posuvníkov majú zodpovedať rozsahu objemu.');

    redrawModelView(mockApp, vd, @(msg) error('TestUnexpected:SlicesRedraw', '%s', msg), true);
    mockApp.zobrazenieVlastnosti.Hlavny.plotHandle = findobj(ax, 'Type', 'surface');

    mockApp.RezXSlider.Value = 5;
    mockApp.RezXSpinner.Value = 5;
    mockApp.RezZSlider.Value = 6;
    mockApp.RezZSpinner.Value = 6;
    [okSlice, mockApp] = applyQuickViewUpdate(mockApp, 'slices', 'both', vd);
    assert(okSlice, 'applyQuickViewUpdate(slices) pre surf má vrátiť true.');
    hSurfNow = findobj(ax, 'Type', 'surface');
    assert(numel(hSurfNow) == 2, 'Po aktualizácii X a Z rezov majú v osiach existovať 2 surface objekty.');

    [okReset, mockApp] = applyQuickViewUpdate(mockApp, 'resetslices', 'both', vd);
    assert(okReset && ~mockApp.RezXCheckBox.Value && ~mockApp.RezZCheckBox.Value ...
        && mockApp.HrubkaRezuSpinner.Value == 0, ...
        'resetslices má vypnúť všetky osi a vynulovať hrúbku rezu.');

    % Live in-place aktualizacia pre scatter
    mockApp.zobrazenieVlastnosti.Hlavny.renderMethod = 'scatter';
    mockApp.MetodaDropDown.Value = 'scatter';
    redrawModelView(mockApp, vd, @(msg) error('TestUnexpected:SlicesScatter', '%s', msg), true);
    hScatBefore = findobj(ax, 'Type', 'scatter');
    assert(numel(hScatBefore) == 1 && isgraphics(hScatBefore), 'Pre scatter má existovať 1 handle.');
    mockApp.zobrazenieVlastnosti.Hlavny.plotHandle = hScatBefore;
    nFull = numel(hScatBefore.XData);

    mockApp.RezZCheckBox.Value = true;
    mockApp.RezZSlider.Value = 4;
    mockApp.RezZSpinner.Value = 4;
    mockApp.HrubkaRezuSpinner.Value = 0;
    [okScatSlice, ~] = applyQuickViewUpdate(mockApp, 'slices', 'both', vd);
    assert(okScatSlice, 'applyQuickViewUpdate(slices) pre scatter má vrátiť true.');
    hScatAfter = findobj(ax, 'Type', 'scatter');
    assert(isequal(hScatBefore, hScatAfter) && numel(hScatAfter.XData) < nFull ...
        && numel(hScatAfter.XData) > 0, ...
        'In-place aktualizácia pre scatter má zachovať handle a orezať počet bodov.');
end

function app = makeMockApp(fig, ax, fileName, saveDir)
    mkCtrl = @(val) struct('Value', val, 'Enable', 'on', 'Limits', [0 1], ...
        'Step', 0.05, 'MajorTicksMode', 'auto', 'MinorTicksMode', 'auto');
    mkLbl = @() struct('Text', '', 'Enable', 'on');
    mkDD  = @(val, items) struct('Value', val, 'Items', {items}, 'Enable', 'on');

    app = struct();
    app.UIFigure = fig;
    app.UIAxes = ax;
    app.Stav = struct('Text', '');
    app.MenoSuboruEditField = struct('Value', fileName);
    app.ModelDropDown = mkDD('BEZ MODELU', {'BEZ MODELU'});
    app.ModelOverlayDropDown = mkDD('BEZ MODELU', {'BEZ MODELU'});
    app.ZobrazitVybraneButton = struct('Enable', 'on');

    app.CullingSpinner = mkCtrl(1);
    app.CullingSpinnerLabel = mkLbl();
    app.DolnyPrahSpinner = mkCtrl(0.2);
    app.DolnyPrahLabel = mkLbl();
    app.HornyPrahSpinner = mkCtrl(1);
    app.HornyPrahLabel = mkLbl();
    app.PrahSlider = mkCtrl([0.2, 1]);
    app.VelkostBodovSpinner = mkCtrl(4);
    app.VelkostBodovSlider = mkCtrl(4);
    app.VelkostBodovLabel = mkLbl();
    app.MapaDropDown = mkDD('gray', {'gray'});
    app.MapaDropDownLabel = mkLbl();
    app.ViditelnostSwitch = mkDD('Off', {'Off', 'On'});
    app.ViditelnostSwitchLabel = mkLbl();
    app.MarkerDropDown = mkDD('o', {'o'});
    app.MarkerDropDownLabel = mkLbl();
    app.MetodaDropDown = mkDD('scatter', {'scatter', 'surf', 'patch'});
    app.VykresovaciametdaDropDownLabel = mkLbl();

    app.CullingOverlaySpinner = mkCtrl(1);
    app.CullingOverlaySpinnerLabel = mkLbl();
    app.DolnyPrahOverlaySpinner = mkCtrl(0.2);
    app.DolnyPrahOverlayLabel = mkLbl();
    app.HornyPrahOverlaySpinner = mkCtrl(1);
    app.HornyPrahOverlayLabel = mkLbl();
    app.PrahOverlaySlider = mkCtrl([0.2, 1]);
    app.VelkostBodovOverlaySpinner = mkCtrl(4);
    app.VelkostBodovOverlaySlider = mkCtrl(4);
    app.VelkostBodovOverlayLabel = mkLbl();
    app.MapaOverlayDropDown = mkDD('parula', {'parula'});
    app.MapaOverlayDropDownLabel = mkLbl();
    app.ViditelnostOverlaySwitch = mkDD('Off', {'Off', 'On'});
    app.ViditelnostOverlaySwitchLabel = mkLbl();
    app.MarkerOverlayDropDown = mkDD('o', {'o'});
    app.MarkerOverlayDropDownLabel = mkLbl();
    app.MetodaOverlayDropDown = mkDD('scatter', {'scatter', 'surf', 'patch'});
    app.MetodaOverlayDropDownLabel = mkLbl();

    app.zobrazenieVlastnosti = struct( ...
        'FarbaPozadia', [0 0 0], ...
        'Interpolacia', 'vypnutá', ...
        'Hlavny', struct('cull', 1, 'maskThreshold', [0.2, 1], 'cmapName', 'gray', ...
            'markerBaseSize', 4, 'marker', 'o', 'renderMethod', 'scatter'), ...
        'Overlay', struct('cull', 1, 'maskThreshold', [0.2, 1], 'cmapName', 'parula', ...
            'markerBaseSize', 4, 'marker', 'o', 'renderMethod', 'scatter'));
    app.modelView = [];
    app.modelViewOverlay = [];
    app.saveDir = saveDir;
end

function closeIfValid(fig)
    if ~isempty(fig) && isgraphics(fig)
        close(fig);
    end
end

function safeRmdir(d)
    if isfolder(d)
        try
            rmdir(d, 's');
        catch
        end
    end
end

function writeTestDicom(img, filePath, meta)
    if ~isfield(meta, 'SOPClassUID') || isempty(meta.SOPClassUID)
        if isfield(meta, 'Modality') && strcmpi(char(string(meta.Modality)), 'MR')
            meta.SOPClassUID = '1.2.840.10008.5.1.4.1.1.4';
        else
            meta.SOPClassUID = '1.2.840.10008.5.1.4.1.1.7';
        end
    end
    if ~isfield(meta, 'SOPInstanceUID') || isempty(meta.SOPInstanceUID)
        meta.SOPInstanceUID = dicomuid;
    end
    wPrev = warning('off', 'all');
    cleanupWarn = onCleanup(@() warning(wPrev)); %#ok<NASGU>
    dicomwrite(img, filePath, meta, 'CreateMode', 'copy');
end
