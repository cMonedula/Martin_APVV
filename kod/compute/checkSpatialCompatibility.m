function report = checkSpatialCompatibility(metaA, metaB, bboxA, bboxB)
%CHECKSPATIALCOMPATIBILITY Overi kompatibilitu DICOM sád alebo dvoch modelov.
%   Single-model mod: checkSpatialCompatibility(metaA)
%   Overlay mod:      checkSpatialCompatibility(metaA, metaB, bboxA, bboxB)
%   bboxA/bboxB maju tvar [xMin xMax; yMin yMax; zMin zMax] (mm).

    if nargin < 2
        metaB = [];
    end
    if nargin < 3
        bboxA = [];
    end
    if nargin < 4
        bboxB = [];
    end

    reasons = {};
    notes = {};

    patA = getFieldStrings(metaA, 'patientIDs');
    stuA = getFieldStrings(metaA, 'studyUIDs');
    forA = getFieldStrings(metaA, 'frameOfRefUIDs');
    mfgA = getFieldStrings(metaA, 'manufacturers');

    if isempty(metaB)
        % --- Kontrola vnutornej konzistencie v ramci jedneho modelu ---
        if numel(patA) > 1
            reasons{end + 1} = sprintf('Vybrané sady obsahujú rôzne PatientID (%s).', strjoin(patA, ', ')); %#ok<AGROW>
        end
        if numel(stuA) > 1
            reasons{end + 1} = sprintf('Vybrané sady pochádzajú z rôznych štúdií (StudyInstanceUID: %d rôzne hodnoty).', numel(stuA)); %#ok<AGROW>
        end
        if numel(forA) > 1
            isBruker = any(contains(lower(mfgA), "bruker"));
            if isBruker && numel(stuA) == 1
                notes{end + 1} = 'Bruker ParaVision priraďuje vlastné FrameOfReferenceUID pre každú sériu; StudyInstanceUID sa zhoduje.'; %#ok<AGROW>
            else
                reasons{end + 1} = sprintf('Vybrané sady majú rôzne FrameOfReferenceUID (%d rôzne hodnoty).', numel(forA)); %#ok<AGROW>
            end
        end
    else
        % --- Kontrola kompatibility pri prekladani dvoch modelov ---
        patB = getFieldStrings(metaB, 'patientIDs');
        stuB = getFieldStrings(metaB, 'studyUIDs');
        forB = getFieldStrings(metaB, 'frameOfRefUIDs');
        mfgB = getFieldStrings(metaB, 'manufacturers');

        if ~isempty(patA) && ~isempty(patB) && isempty(intersect(patA, patB))
            reasons{end + 1} = sprintf('Modely majú rôzne PatientID (%s vs %s).', ...
                strjoin(patA, ', '), strjoin(patB, ', ')); %#ok<AGROW>
        end

        if ~isempty(stuA) && ~isempty(stuB) && isempty(intersect(stuA, stuB))
            reasons{end + 1} = 'Modely pochádzajú z rôznych štúdií (rozdielne StudyInstanceUID).'; %#ok<AGROW>
        end

        if ~isempty(forA) && ~isempty(forB) && isempty(intersect(forA, forB))
            allMfg = [mfgA, mfgB];
            isBruker = any(contains(lower(allMfg), "bruker"));
            sameStudy = ~isempty(stuA) && ~isempty(stuB) && ~isempty(intersect(stuA, stuB));
            if isBruker && sameStudy
                notes{end + 1} = 'Bruker ParaVision priraďuje vlastné FrameOfReferenceUID pre každú sériu; StudyInstanceUID sa zhoduje.'; %#ok<AGROW>
            else
                reasons{end + 1} = 'Modely majú rôzne súradnicové sústavy (rozdielne FrameOfReferenceUID).'; %#ok<AGROW>
            end
        end

        if isequal(size(bboxA), [3, 2]) && isequal(size(bboxB), [3, 2]) ...
                && all(isfinite(bboxA(:))) && all(isfinite(bboxB(:)))
            disjointAxes = {};
            axisNames = {'X', 'Y', 'Z'};
            for d = 1:3
                if bboxA(d, 2) < bboxB(d, 1) || bboxB(d, 2) < bboxA(d, 1)
                    disjointAxes{end + 1} = axisNames{d}; %#ok<AGROW>
                end
            end
            if ~isempty(disjointAxes)
                reasons{end + 1} = sprintf('3D objemy sa priestorovo neprekrývajú (os %s).', strjoin(disjointAxes, ', ')); %#ok<AGROW>
            end
        end
    end

    report = struct( ...
        'isCompatible', isempty(reasons), ...
        'reasons', {reasons}, ...
        'notes', {notes}, ...
        'message', strjoin(reasons, newline));
end

function vals = getFieldStrings(s, fieldName)
    vals = string.empty(1, 0);
    if ~isstruct(s) || ~isfield(s, fieldName) || isempty(s.(fieldName))
        return;
    end
    raw = s.(fieldName);
    try
        sv = reshape(string(raw), 1, []);
    catch
        return;
    end
    sv = strtrim(sv);
    sv = sv(~ismissing(sv) & strlength(sv) > 0);
    if ~isempty(sv)
        vals = unique(sv, 'stable');
    end
end
