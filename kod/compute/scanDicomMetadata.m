function metaInfo = scanDicomMetadata(sourcePath, selectedSets, statusHandle)
%SCANDICOMMETADATA Nacita a zacachuje hlavicky DICOM suborov vo vybranych sadach.
%   metaInfo = scanDicomMetadata(sourcePath, selectedSets, statusHandle)
%   scanDicomMetadata('clearCache') - vymaze internu cache hlaviciek.

    persistent folderCache;
    if isempty(folderCache)
        folderCache = containers.Map('KeyType', 'char', 'ValueType', 'any');
    end

    if nargin == 1 && (ischar(sourcePath) || isstring(sourcePath)) ...
            && strcmpi(strtrim(string(sourcePath)), "clearCache")
        folderCache = containers.Map('KeyType', 'char', 'ValueType', 'any');
        metaInfo = struct();
        return;
    end

    if nargin < 3
        statusHandle = [];
    end

    emptyRec = makeEmptyRecord();
    metaInfo = struct( ...
        'records', emptyRec(1:0), ...
        'nFiles', 0, ...
        'nSets', 0, ...
        'uniquePosCount', 0, ...
        'maxPerPosition', 0, ...
        'availableFilters', emptyAvailableFilters(), ...
        'selectedSets', string.empty(1, 0), ...
        'sourcePath', string(sourcePath));

    if isempty(selectedSets)
        return;
    end

    selectedSets = reshape(string(selectedSets), 1, []);
    metaInfo.selectedSets = selectedSets;
    metaInfo.nSets = numel(selectedSets);

    allRecords = emptyRec(1:0);
    setMaxPerPos = 0;
    totalUniquePos = 0;

    for s = 1:numel(selectedSets)
        setName = selectedSets(s);
        folderPath = fullfile(char(sourcePath), char(setName));
        if ~isfolder(folderPath)
            continue;
        end

        dirEntries = dir(folderPath);
        isFile = ~[dirEntries.isdir];
        names = {dirEntries.name};
        isIgnored = startsWith(names, '.') | strcmpi(names, 'Thumbs.db') | strcmpi(names, 'desktop.ini');
        dirEntries = dirEntries(isFile & ~isIgnored);
        dirEntries = naturalSortFiles(dirEntries);

        nFiles = numel(dirEntries);
        if nFiles == 0
            continue;
        end

        sig = [double(nFiles), max([dirEntries.datenum]), sum(double([dirEntries.bytes]))];
        cacheKey = folderPath;
        setRecs = [];

        if isKey(folderCache, cacheKey)
            entry = folderCache(cacheKey);
            if isequal(entry.sig, sig) && isfield(entry.records, 'frameOfRefUID') && isfield(entry.records, 'hasValidPS')
                setRecs = entry.records;
            end
        end

        if isempty(setRecs)
            setRecs = scanFolderHeaders(dirEntries, setName, statusHandle);
            setRecs = assignChannelIndices(setRecs);
            folderCache(cacheKey) = struct('sig', sig, 'records', setRecs);
        end

        for k = 1:numel(setRecs)
            setRecs(k).setIndex = s;
        end

        uPos = unique(string({setRecs.posKey}));
        totalUniquePos = totalUniquePos + numel(uPos);
        setMaxPerPos = max(setMaxPerPos, max([setRecs.posCount]));

        allRecords = [allRecords, setRecs]; %#ok<AGROW>
    end

    metaInfo.records = allRecords;
    metaInfo.nFiles = numel(allRecords);
    metaInfo.uniquePosCount = totalUniquePos;
    metaInfo.maxPerPosition = setMaxPerPos;
    metaInfo.availableFilters = computeAvailableFilters(allRecords, setMaxPerPos);
end

function recs = scanFolderHeaders(dirEntries, setName, statusHandle)
    nFiles = numel(dirEntries);
    filePaths = cell(1, nFiles);
    for i = 1:nFiles
        filePaths{i} = fullfile(dirEntries(i).folder, dirEntries(i).name);
    end

    pool = tryGetThreadPool(nFiles);
    useParallel = ~isempty(pool);

    recCells = cell(1, nFiles);
    if useParallel
        logStatus(statusHandle, sprintf('Čítam metadáta sady %s (%d súborov)...', setName, nFiles), true);
        try
            parfor i = 1:nFiles
                recCells{i} = readOneHeader(filePaths{i}, setName, i);
            end
        catch
            useParallel = false;
        end
    end

    if ~useParallel
        logStep = max(1, floor(nFiles / 20));
        for i = 1:nFiles
            recCells{i} = readOneHeader(filePaths{i}, setName, i);
            if i == 1 || i == nFiles || mod(i, logStep) == 0
                logStatus(statusHandle, sprintf('Čítam metadáta %s (%d z %d)...', setName, i, nFiles), false);
            end
        end
    end

    recs = [recCells{:}];
end

function r = readOneHeader(filePath, setName, fileOrder)
    r = makeEmptyRecord();
    r.filePath = filePath;
    r.setName = char(setName);
    r.fileOrder = fileOrder;
    r.instNum = fileOrder;
    r.posKey = sprintf('idx_%d', fileOrder);
    r.sliceCoord = double(fileOrder);

    try
        info = dicominfo(filePath);
    catch
        r.isValidDicom = false;
        return;
    end

    r.isValidDicom = true;
    r.TE = readRoundedScalar(info, 'EchoTime', 3);
    r.TR = readRoundedScalar(info, 'RepetitionTime', 3);
    r.TI = readRoundedScalar(info, 'InversionTime', 3);
    r.imageType = readCleanString(info, 'ImageType');
    r.seriesDesc = readCleanString(info, 'SeriesDescription');
    r.seriesNum = readScalarOrNaN(info, 'SeriesNumber');
    r.patientID = readCleanString(info, 'PatientID');
    r.studyUID = readCleanString(info, 'StudyInstanceUID');
    r.studyDate = readCleanString(info, 'StudyDate');
    r.frameOfRefUID = readCleanString(info, 'FrameOfReferenceUID');
    r.manufacturer = readCleanString(info, 'Manufacturer');

    inst = readScalarOrNaN(info, 'InstanceNumber');
    if isfinite(inst)
        r.instNum = inst;
    end

    slope = readScalarOrNaN(info, 'RescaleSlope');
    if isfinite(slope) && slope ~= 0
        r.slope = slope;
    end

    intercept = readScalarOrNaN(info, 'RescaleIntercept');
    if isfinite(intercept)
        r.intercept = intercept;
    end

    if isfield(info, 'PixelSpacing') && numel(info.PixelSpacing) >= 2
        ps = double(reshape(info.PixelSpacing(1:2), 2, 1));
        r.hasValidPS = all(isfinite(ps)) && all(ps > 0);
    elseif isfield(info, 'ImagerPixelSpacing') && numel(info.ImagerPixelSpacing) >= 2
        ps = double(reshape(info.ImagerPixelSpacing(1:2), 2, 1));
        r.hasValidPS = all(isfinite(ps)) && all(ps > 0);
    else
        r.hasValidPS = false;
    end

    normal = [0; 0; 1];
    if isfield(info, 'ImageOrientationPatient') && numel(info.ImageOrientationPatient) >= 6
        ori = double(reshape(info.ImageOrientationPatient(1:6), 6, 1));
        if all(isfinite(ori))
            rowDir = ori(1:3);
            colDir = ori(4:6);
            rn = norm(rowDir);
            cn = norm(colDir);
            if rn > 0 && cn > 0
                nVec = cross(rowDir / rn, colDir / cn);
                nn = norm(nVec);
                if nn > 0
                    normal = nVec / nn;
                end
            end
        end
    end

    if isfield(info, 'ImagePositionPatient') && numel(info.ImagePositionPatient) >= 3
        ipp = double(reshape(info.ImagePositionPatient(1:3), 3, 1));
        if all(isfinite(ipp))
            r.hasPosition = true;
            ippR = round(ipp * 100) / 100;
            nR = round(normal * 1000) / 1000;
            ippR(ippR == 0) = 0;
            nR(nR == 0) = 0;
            r.posKey = sprintf('%.2f_%.2f_%.2f|%.3f_%.3f_%.3f', ...
                ippR(1), ippR(2), ippR(3), nR(1), nR(2), nR(3));
            r.sliceCoord = dot(ipp, normal);
            return;
        end
    end

    sl = readScalarOrNaN(info, 'SliceLocation');
    if isfinite(sl)
        r.hasPosition = true;
        slR = round(sl * 100) / 100;
        if slR == 0
            slR = 0;
        end
        r.posKey = sprintf('sl_%.2f', slR);
        r.sliceCoord = sl;
    end
end

function recs = assignChannelIndices(recs)
    if isempty(recs)
        return;
    end

    posKeys = string({recs.posKey});
    [~, ~, grp] = unique(posKeys, 'stable');
    nGroups = max(grp);

    for g = 1:nGroups
        idx = find(grp == g);
        cnt = numel(idx);
        if cnt > 1
            sortMat = [[recs(idx).instNum]', [recs(idx).fileOrder]'];
            [~, ord] = sortrows(sortMat, [1, 2]);
            idx = idx(ord);
        end
        for c = 1:cnt
            recs(idx(c)).channelIdx = c;
            recs(idx(c)).posCount = cnt;
        end
    end
end

function avail = computeAvailableFilters(recs, maxPerPos)
    avail = emptyAvailableFilters();
    if isempty(recs)
        return;
    end

    setIndices = unique([recs.setIndex], 'stable');

    teVals = collectVaryingNumeric(recs, setIndices, 'TE');
    trVals = collectVaryingNumeric(recs, setIndices, 'TR');
    tiVals = collectVaryingNumeric(recs, setIndices, 'TI');
    imgTypes = collectVaryingStrings(recs, setIndices, 'imageType');
    serDescs = collectVaryingStrings(recs, setIndices, 'seriesDesc');

    avail.TE = teVals;
    avail.TR = trVals;
    avail.TI = tiVals;
    avail.imageType = imgTypes;
    avail.seriesDesc = serDescs;
    avail.channelCount = max(1, maxPerPos);

    axesList = {};
    if ~isempty(teVals)
        axesList{end + 1} = 'TE';
    end
    if ~isempty(trVals)
        axesList{end + 1} = 'TR';
    end
    if ~isempty(tiVals)
        axesList{end + 1} = 'TI';
    end
    if ~isempty(imgTypes)
        axesList{end + 1} = 'imageType';
    end
    if ~isempty(serDescs)
        axesList{end + 1} = 'seriesDesc';
    end
    if maxPerPos > 1
        axesList{end + 1} = 'channel';
    end

    avail.axes = axesList;
    if ~isempty(axesList)
        avail.primaryAxis = axesList{1};
    else
        avail.primaryAxis = 'none';
    end
end

function vals = collectVaryingNumeric(recs, setIndices, fieldName)
    variesInAny = false;
    allVals = [];
    for s = setIndices
        sub = recs([recs.setIndex] == s);
        v = [sub.(fieldName)];
        v = v(isfinite(v));
        u = unique(v);
        if numel(u) > 1
            variesInAny = true;
        end
        allVals = [allVals, u]; %#ok<AGROW>
    end
    if variesInAny
        vals = unique(allVals);
    else
        vals = [];
    end
end

function vals = collectVaryingStrings(recs, setIndices, fieldName)
    variesInAny = false;
    allVals = string.empty(1, 0);
    for s = setIndices
        sub = recs([recs.setIndex] == s);
        sv = string({sub.(fieldName)});
        sv = sv(strlength(strtrim(sv)) > 0);
        u = unique(sv, 'stable');
        if numel(u) > 1
            variesInAny = true;
        end
        allVals = [allVals, u]; %#ok<AGROW>
    end
    if variesInAny
        vals = unique(allVals, 'stable');
    else
        vals = string.empty(1, 0);
    end
end

function r = makeEmptyRecord()
    r = struct( ...
        'filePath', '', ...
        'setName', '', ...
        'setIndex', 1, ...
        'fileOrder', 1, ...
        'isValidDicom', false, ...
        'TE', NaN, ...
        'TR', NaN, ...
        'TI', NaN, ...
        'imageType', '', ...
        'seriesDesc', '', ...
        'seriesNum', NaN, ...
        'patientID', '', ...
        'studyUID', '', ...
        'studyDate', '', ...
        'frameOfRefUID', '', ...
        'manufacturer', '', ...
        'instNum', 1, ...
        'slope', 1, ...
        'intercept', 0, ...
        'hasPosition', false, ...
        'hasValidPS', false, ...
        'posKey', '', ...
        'sliceCoord', 1, ...
        'channelIdx', 1, ...
        'posCount', 1);
end

function avail = emptyAvailableFilters()
    avail = struct( ...
        'TE', [], ...
        'TR', [], ...
        'TI', [], ...
        'imageType', string.empty(1, 0), ...
        'seriesDesc', string.empty(1, 0), ...
        'channelCount', 1, ...
        'axes', {{}}, ...
        'primaryAxis', 'none');
end

function val = readScalarOrNaN(info, fieldName)
    val = NaN;
    if isfield(info, fieldName) && ~isempty(info.(fieldName))
        raw = double(info.(fieldName));
        if isscalar(raw) && isfinite(raw)
            val = raw;
        end
    end
end

function val = readRoundedScalar(info, fieldName, nDec)
    raw = readScalarOrNaN(info, fieldName);
    if isfinite(raw)
        val = round(raw, nDec);
        if val == 0
            val = 0;
        end
    else
        val = NaN;
    end
end

function s = readCleanString(info, fieldName)
    s = '';
    if isfield(info, fieldName) && ~isempty(info.(fieldName))
        s = char(strtrim(string(info.(fieldName))));
    end
end

function sortedEntries = naturalSortFiles(dirEntries)
    if numel(dirEntries) <= 1
        sortedEntries = dirEntries;
        return;
    end

    names = {dirEntries.name};
    sortKeys = cell(size(names));
    for i = 1:numel(names)
        tokens = regexp(names{i}, '(\d+|\D+)', 'match');
        for t = 1:numel(tokens)
            tok = tokens{t};
            if ~isempty(regexp(tok, '^\d+$', 'once'))
                tokens{t} = [repmat('0', 1, max(0, 20 - length(tok))), tok];
            else
                tokens{t} = lower(tok);
            end
        end
        sortKeys{i} = strjoin(tokens, '');
    end
    [~, order] = sort(sortKeys);
    sortedEntries = dirEntries(order);
end

function pool = tryGetThreadPool(numFiles)
    pool = [];
    if numFiles < 20 || exist('parpool', 'file') ~= 2
        return;
    end
    try
        pool = gcp('nocreate');
        if isempty(pool)
            pool = parpool('Threads');
        end
    catch
        pool = [];
    end
end

function logStatus(statusHandle, msg, forceDraw)
    if ~isempty(statusHandle) && isgraphics(statusHandle)
        statusHandle.Text = msg;
        if forceDraw
            drawnow;
        else
            drawnow limitrate;
        end
    end
end
