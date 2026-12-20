function [fileList, summary] = filterDicomFiles(metaInfo, filterSpec, useSkips)
%FILTERDICOMFILES Vyfiltruje DICOM subory podla metadat a zalozneho rozsahu.
%   [fileList, summary] = filterDicomFiles(metaInfo, filterSpec, useSkips)

    arguments
        metaInfo
        filterSpec = struct('axis', 'none', 'value', 'all')
        useSkips = struct('tf', false)
    end

    fileList = {};
    summary = struct( ...
        'nTotal', 0, ...
        'nSelected', 0, ...
        'nUniquePositions', 0, ...
        'maxPerPosition', 0, ...
        'hasPositionDuplicates', false, ...
        'selectedRecords', []);

    if ~isstruct(metaInfo) || ~isfield(metaInfo, 'records') || isempty(metaInfo.records)
        return;
    end

    recs = metaInfo.records;
    summary.nTotal = numel(recs);

    axisName = "none";
    filterVal = "all";
    if isstruct(filterSpec)
        if isfield(filterSpec, 'axis') && ~isempty(filterSpec.axis)
            axisName = strtrim(string(filterSpec.axis));
        end
        if isfield(filterSpec, 'value') && ~isempty(filterSpec.value)
            filterVal = filterSpec.value;
        end
    end

    isAllVal = (ischar(filterVal) || isstring(filterVal)) && strcmpi(strtrim(string(filterVal)), "all");
    filterActive = ~strcmpi(axisName, "none") && ~isAllVal;

    setIndices = unique([recs.setIndex], 'stable');
    selectedRecs = recs(1:0);

    for s = setIndices
        setRecs = recs([recs.setIndex] == s);

        if filterActive
            mask = matchFilterAxis(setRecs, axisName, filterVal);
            setRecs = setRecs(mask);
        end

        if isempty(setRecs)
            continue;
        end

        if filterActive && any([setRecs.hasPosition])
            sortMat = [[setRecs.sliceCoord]', [setRecs.instNum]', [setRecs.fileOrder]'];
            [~, ord] = sortrows(sortMat, [1, 2, 3]);
            setRecs = setRecs(ord);
        else
            [~, ord] = sort([setRecs.fileOrder]);
            setRecs = setRecs(ord);
        end

        if isstruct(useSkips) && isfield(useSkips, 'tf') && useSkips.tf == true
            nMatched = numel(setRecs);
            startIdx = 1;
            if isfield(useSkips, 'start') && ~isempty(useSkips.start)
                startIdx = max(1, round(double(useSkips.start)));
            end
            stepVal = 1;
            if isfield(useSkips, 'step') && ~isempty(useSkips.step)
                stepVal = max(1, round(double(useSkips.step)));
            end
            stopIdx = nMatched;
            if isfield(useSkips, 'stop') && ~isempty(useSkips.stop)
                stopIdx = min(nMatched, round(double(useSkips.stop)));
            end
            if startIdx > nMatched
                setRecs = setRecs(1:0);
            else
                if stopIdx < startIdx
                    stopIdx = nMatched;
                end
                setRecs = setRecs(startIdx:stepVal:stopIdx);
            end
        end

        selectedRecs = [selectedRecs, setRecs]; %#ok<AGROW>
    end

    if ~isempty(selectedRecs)
        fileList = {selectedRecs.filePath};
        setPosKeys = strings(1, numel(selectedRecs));
        for i = 1:numel(selectedRecs)
            setPosKeys(i) = sprintf('%d|%s', selectedRecs(i).setIndex, selectedRecs(i).posKey);
        end
        [~, ~, ic] = unique(setPosKeys, 'stable');
        counts = accumarray(ic, 1);
        nUniquePos = numel(counts);
        maxPerPos = max(counts);
    else
        nUniquePos = 0;
        maxPerPos = 0;
    end

    summary.nSelected = numel(selectedRecs);
    summary.nUniquePositions = nUniquePos;
    summary.maxPerPosition = maxPerPos;
    summary.hasPositionDuplicates = maxPerPos > 1;
    summary.selectedRecords = selectedRecs;
end

function mask = matchFilterAxis(setRecs, axisName, filterVal)
    switch lower(axisName)
        case {"te", "tr", "ti"}
            target = str2double(string(filterVal));
            if strcmpi(axisName, "te")
                vals = [setRecs.TE];
            elseif strcmpi(axisName, "tr")
                vals = [setRecs.TR];
            else
                vals = [setRecs.TI];
            end
            mask = isfinite(vals) & isfinite(target) & abs(vals - target) <= 1e-3;

        case "imagetype"
            target = strtrim(string(filterVal));
            vals = strtrim(string({setRecs.imageType}));
            mask = vals == target;

        case "seriesdesc"
            target = strtrim(string(filterVal));
            vals = strtrim(string({setRecs.seriesDesc}));
            mask = vals == target;

        case "channel"
            target = round(str2double(string(filterVal)));
            vals = [setRecs.channelIdx];
            mask = isfinite(target) & vals == target;

        otherwise
            mask = true(1, numel(setRecs));
    end
end
