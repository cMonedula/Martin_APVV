function sourceData = syncMetadataFilterUI(app, sourceData, mode)
%SYNCMETADATAFILTERUI Synchronizuje rolety filtra metadat a informacny popis.
%   mode: 'selection' (default), 'axis', 'value'

    if nargin < 3 || isempty(mode)
        mode = 'selection';
    end
    mode = lower(strtrim(string(mode)));

    if ~isstruct(sourceData)
        sourceData = struct();
    end

    selectedSets = {};
    if hasAttr(app, 'DostupneSadyListBox') && ~isempty(app.DostupneSadyListBox)
        selectedSets = app.DostupneSadyListBox.Value;
    end

    if mode == "selection"
        if isempty(selectedSets)
            sourceData.metaInfo = [];
            sourceData.filterSpec = struct('axis', 'none', 'value', 'all');
            sourceData.filterSummary = [];
            setCtrlProp(app, 'FilterTypDropDown', 'Items', {'None'}, 'ItemsData', {'none'}, 'Value', 'none', 'Enable', 'off');
            setCtrlProp(app, 'FilterTypDropDownLabel', 'Enable', 'off');
            setCtrlProp(app, 'FilterHodnotaDropDown', 'Items', {'All'}, 'ItemsData', {'all'}, 'Value', 'all', 'Enable', 'off');
            setCtrlProp(app, 'FilterHodnotaDropDownLabel', 'Enable', 'off');
            setCtrlProp(app, 'NahladRezuButton', 'Enable', 'off');
            setInfoLabel(app, 'Vyberte sadu snímok.');
            return;
        end

        if hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
            prevPointer = app.UIFigure.Pointer;
            app.UIFigure.Pointer = 'watch';
            cleanupPtr = onCleanup(@() restorePointer(app.UIFigure, prevPointer)); %#ok<NASGU>
        end

        if hasAttr(app, 'Stav') && ~isempty(app.Stav)
            app.Stav.Text = "Čítam metadáta vybraných sád...";
            drawnow;
        end

        metaInfo = scanDicomMetadata(sourceData.Path, selectedSets, app.Stav);
        sourceData.metaInfo = metaInfo;

        avail = metaInfo.availableFilters;
        typeItems = {'None'};
        typeData = {'none'};
        for i = 1:numel(avail.axes)
            axKey = avail.axes{i};
            typeItems{end + 1} = axisDisplayName(axKey); %#ok<AGROW>
            typeData{end + 1} = axKey; %#ok<AGROW>
        end

        if ~isempty(avail.axes)
            defaultAxis = avail.primaryAxis;
            typeEnable = 'on';
        else
            defaultAxis = 'none';
            typeEnable = 'off';
        end

        setCtrlProp(app, 'FilterTypDropDown', ...
            'Items', typeItems, 'ItemsData', typeData, 'Value', defaultAxis, 'Enable', typeEnable);
        setCtrlProp(app, 'FilterTypDropDownLabel', 'Enable', typeEnable);

        populateValueDropdown(app, metaInfo, defaultAxis);

        if hasAttr(app, 'Stav') && ~isempty(app.Stav)
            app.Stav.Text = "Metadáta načítané.";
        end
    elseif mode == "axis"
        if ~isfield(sourceData, 'metaInfo') || ~isstruct(sourceData.metaInfo) || isempty(sourceData.metaInfo)
            return;
        end
        curAxis = 'none';
        if hasAttr(app, 'FilterTypDropDown') && ~isempty(app.FilterTypDropDown)
            curAxis = char(string(app.FilterTypDropDown.Value));
        end
        populateValueDropdown(app, sourceData.metaInfo, curAxis);
    end

    if ~isfield(sourceData, 'metaInfo') || ~isstruct(sourceData.metaInfo) || isempty(sourceData.metaInfo)
        return;
    end

    [filterSpec, useSkips, activeTab] = resolveSliceFilter(app, sourceData);

    [~, summary] = filterDicomFiles(sourceData.metaInfo, filterSpec, useSkips);
    sourceData.filterSpec = filterSpec;
    sourceData.useSkips = useSkips;
    sourceData.activeFilterTab = char(activeTab);
    sourceData.StepZmeneny = useSkips.tf;
    sourceData.filterSummary = summary;

    if summary.nSelected == 0
        infoText = sprintf("Vybrané: 0 z %d snímok. Upravte filter alebo rozsah.", summary.nTotal);
        setCtrlProp(app, 'NahladRezuButton', 'Enable', 'off');
    elseif summary.hasPositionDuplicates
        infoText = sprintf("Vybrané: %d z %d snímok (%d polôh, max %d na polohu). Odporúčame zvoliť hodnotu filtra.", ...
            summary.nSelected, summary.nTotal, summary.nUniquePositions, summary.maxPerPosition);
        setCtrlProp(app, 'NahladRezuButton', 'Enable', 'on');
    else
        infoText = sprintf("Vybrané: %d z %d snímok (%d polôh, 1 na polohu).", ...
            summary.nSelected, summary.nTotal, summary.nUniquePositions);
        setCtrlProp(app, 'NahladRezuButton', 'Enable', 'on');
    end

    setInfoLabel(app, infoText);
end

function populateValueDropdown(app, metaInfo, axisKey)
    avail = metaInfo.availableFilters;
    valItems = {'All'};
    valData = {'all'};

    switch lower(string(axisKey))
        case "te"
            for i = 1:numel(avail.TE)
                valItems{end + 1} = sprintf('%g ms', avail.TE(i)); %#ok<AGROW>
                valData{end + 1} = avail.TE(i); %#ok<AGROW>
            end
        case "tr"
            for i = 1:numel(avail.TR)
                valItems{end + 1} = sprintf('%g ms', avail.TR(i)); %#ok<AGROW>
                valData{end + 1} = avail.TR(i); %#ok<AGROW>
            end
        case "ti"
            for i = 1:numel(avail.TI)
                valItems{end + 1} = sprintf('%g ms', avail.TI(i)); %#ok<AGROW>
                valData{end + 1} = avail.TI(i); %#ok<AGROW>
            end
        case "imagetype"
            for i = 1:numel(avail.imageType)
                valItems{end + 1} = char(avail.imageType(i)); %#ok<AGROW>
                valData{end + 1} = char(avail.imageType(i)); %#ok<AGROW>
            end
        case "seriesdesc"
            for i = 1:numel(avail.seriesDesc)
                txt = char(avail.seriesDesc(i));
                if numel(txt) > 40
                    dispTxt = [txt(1:37), '...'];
                else
                    dispTxt = txt;
                end
                valItems{end + 1} = dispTxt; %#ok<AGROW>
                valData{end + 1} = txt; %#ok<AGROW>
            end
        case "channel"
            nCh = avail.channelCount;
            for c = 1:nCh
                valItems{end + 1} = sprintf('Channel %d / %d', c, nCh); %#ok<AGROW>
                valData{end + 1} = c; %#ok<AGROW>
            end
    end

    if strcmpi(char(axisKey), 'none') || numel(valItems) <= 1
        enState = 'off';
    else
        enState = 'on';
    end

    setCtrlProp(app, 'FilterHodnotaDropDown', ...
        'Items', valItems, 'ItemsData', valData, 'Value', 'all', 'Enable', enState);
    setCtrlProp(app, 'FilterHodnotaDropDownLabel', 'Enable', enState);
end

function setInfoLabel(app, infoText)
    if hasAttr(app, 'FilterInfoLabel')
        setCtrlProp(app, 'FilterInfoLabel', 'WordWrap', 'on', 'Text', infoText);
    elseif hasAttr(app, 'VybertesadusnmokLabel')
        setCtrlProp(app, 'VybertesadusnmokLabel', 'WordWrap', 'on', 'Text', infoText);
    end
end

function label = axisDisplayName(axKey)
    switch lower(string(axKey))
        case "te"
            label = 'EchoTime (TE)';
        case "tr"
            label = 'RepetitionTime (TR)';
        case "ti"
            label = 'InversionTime (TI)';
        case "imagetype"
            label = 'ImageType';
        case "seriesdesc"
            label = 'SeriesDescription';
        case "channel"
            label = 'Channel';
        otherwise
            label = char(axKey);
    end
end

function setCtrlProp(app, name, varargin)
    if ~hasAttr(app, name)
        return;
    end
    ctrl = app.(name);
    if isempty(ctrl) || (isobject(ctrl) && ~isvalid(ctrl))
        return;
    end
    for k = 1:2:numel(varargin)
        propName = varargin{k};
        propVal = varargin{k + 1};
        if hasAttr(ctrl, propName)
            ctrl.(propName) = propVal;
        end
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end

function restorePointer(fig, prevPointer)
    if ~isempty(fig) && isgraphics(fig)
        fig.Pointer = prevPointer;
    end
end
