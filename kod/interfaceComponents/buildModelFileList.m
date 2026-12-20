function fileList = buildModelFileList(sourcePath, selectedSets, useSkips)
%BUILDMODELFILELIST Zostavi zoznam ciest k DICOM suborom z vybranych sad.

    fileList = {};
    if isempty(selectedSets)
        return;
    end

    selectedSets = string(selectedSets);

    for i = 1:numel(selectedSets)
        folderPath = fullfile(char(sourcePath), char(selectedSets(i)));
        workingFilesDir = dir(folderPath);

        isFile = ~[workingFilesDir.isdir];
        names = {workingFilesDir.name};
        isIgnored = startsWith(names, '.') | strcmpi(names, 'Thumbs.db') | strcmpi(names, 'desktop.ini');
        workingFilesDir = workingFilesDir(isFile & ~isIgnored);

        workingFilesDir = naturalSortFiles(workingFilesDir);

        nFiles = numel(workingFilesDir);
        if nFiles == 0
            continue;
        end

        if isstruct(useSkips) && isfield(useSkips, 'tf') && useSkips.tf == true
            startIdx = 1;
            if isfield(useSkips, 'start') && ~isempty(useSkips.start)
                startIdx = max(1, round(useSkips.start));
            end

            stepVal = 1;
            if isfield(useSkips, 'step') && ~isempty(useSkips.step)
                stepVal = max(1, round(useSkips.step));
            end

            stopIdx = nFiles;
            if isfield(useSkips, 'stop') && ~isempty(useSkips.stop)
                stopIdx = min(nFiles, round(useSkips.stop));
            end

            if startIdx > nFiles
                index = [];
            else
                if stopIdx < startIdx
                    stopIdx = nFiles;
                end
                index = startIdx:stepVal:stopIdx;
            end
        else
            index = 1:nFiles;
        end

        if isempty(index)
            continue;
        end

        workingFileList = cell(1, numel(index));
        for j = 1:numel(index)
            k = index(j);
            workingFileList{j} = fullfile(workingFilesDir(k).folder, workingFilesDir(k).name);
        end

        fileList = [fileList, workingFileList]; %#ok<AGROW>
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
