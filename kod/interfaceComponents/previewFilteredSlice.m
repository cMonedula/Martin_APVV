function previewFilteredSlice(app, sourceData, uhOhFcn)
%PREVIEWFILTEREDSLICE Zobrazi 2D nahlad prostredneho rezu (alebo kanalov).

    arguments
        app
        sourceData
        uhOhFcn = []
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

    selectedSets = {};
    if hasAttr(app, 'DostupneSadyListBox') && ~isempty(app.DostupneSadyListBox)
        selectedSets = app.DostupneSadyListBox.Value;
    end
    if isempty(selectedSets)
        reportError("Vyberte aspoň jednu sadu DICOM snímok.");
        return;
    end

    metaInfo = [];
    if isstruct(sourceData) && isfield(sourceData, 'metaInfo') && isstruct(sourceData.metaInfo) ...
            && isfield(sourceData.metaInfo, 'selectedSets') ...
            && isequal(sourceData.metaInfo.selectedSets, reshape(string(selectedSets), 1, [])) ...
            && strcmp(char(sourceData.metaInfo.sourcePath), char(sourceData.Path))
        metaInfo = sourceData.metaInfo;
    end

    if isempty(metaInfo)
        try
            metaInfo = scanDicomMetadata(sourceData.Path, selectedSets, app.Stav);
        catch ME
            reportError(sprintf("Chyba pri čítaní metadát: %s", ME.message));
            return;
        end
    end

    [filterSpec, useSkips] = resolveSliceFilter(app, sourceData);

    [~, summary] = filterDicomFiles(metaInfo, filterSpec, useSkips);
    recs = summary.selectedRecords;
    if isempty(recs)
        reportError("Pre aktuálny filter neboli nájdené žiadne snímky na náhľad.");
        return;
    end

    % Vyber prvu sadu a jej prostrednu priestorovu polohu
    firstSetIdx = recs(1).setIndex;
    setRecs = recs([recs.setIndex] == firstSetIdx);
    posKeys = string({setRecs.posKey});
    uPos = unique(posKeys, 'stable');
    midPosKey = uPos(max(1, ceil(numel(uPos) / 2)));
    posRecs = setRecs(posKeys == midPosKey);

    nAtPos = numel(posRecs);
    if nAtPos > 8
        showIdx = unique(round(linspace(1, nAtPos, 8)));
        posRecs = posRecs(showIdx);
    end
    nShow = numel(posRecs);

    fig = findobj('Type', 'figure', 'Tag', 'APVVSlicePreviewFig');
    if isempty(fig) || ~isgraphics(fig(1))
        fig = figure( ...
            'Name', 'Náhľad rezov', ...
            'NumberTitle', 'off', ...
            'Tag', 'APVVSlicePreviewFig', ...
            'Color', 'w', ...
            'Position', [150, 180, min(1400, max(520, 260 * nShow)), 360]);
    else
        fig = fig(1);
        clf(fig);
        figure(fig);
    end

    tl = tiledlayout(fig, 1, nShow, 'TileSpacing', 'compact', 'Padding', 'compact');
    try
        for i = 1:nShow
            r = posRecs(i);
            img = double(dicomread(r.filePath)) .* r.slope + r.intercept;
            fin = isfinite(img);
            if any(fin(:))
                vMin = min(img(fin));
                vMax = max(img(fin));
            else
                vMin = 0;
                vMax = 0;
            end

            ax = nexttile(tl);
            imagesc(ax, img);
            axis(ax, 'image');
            axis(ax, 'off');
            colormap(ax, gray(256));
            colorbar(ax);

            metaLabel = buildTileLabel(r);
            [~, fname, ext] = fileparts(r.filePath);
            if nShow == 1
                if isempty(metaLabel)
                    title(ax, sprintf('%s%s\n[%.4g – %.4g]', fname, ext, vMin, vMax), ...
                        'Interpreter', 'none', 'FontSize', 10);
                else
                    title(ax, sprintf('%s%s | %s\n[%.4g – %.4g]', fname, ext, metaLabel, vMin, vMax), ...
                        'Interpreter', 'none', 'FontSize', 10);
                end
            else
                if isempty(metaLabel)
                    title(ax, sprintf('%s%s\n[%.4g – %.4g]', fname, ext, vMin, vMax), ...
                        'Interpreter', 'none', 'FontSize', 9);
                else
                    title(ax, sprintf('%s\n[%.4g – %.4g]', metaLabel, vMin, vMax), ...
                        'Interpreter', 'none', 'FontSize', 9);
                end
            end
        end
    catch ME
        reportError(sprintf("Nepodarilo sa načítať snímku pre náhľad: %s", ME.message));
        return;
    end

    if nShow > 1
        title(tl, sprintf('Sada %s (poloha %d z %d, zobrazené %d z %d vrstiev)', ...
            posRecs(1).setName, max(1, ceil(numel(uPos) / 2)), numel(uPos), nShow, nAtPos), ...
            'Interpreter', 'none', 'FontSize', 11);
    else
        title(tl, sprintf('Sada %s (poloha %d z %d)', ...
            posRecs(1).setName, max(1, ceil(numel(uPos) / 2)), numel(uPos)), ...
            'Interpreter', 'none', 'FontSize', 11);
    end
end

function lbl = buildTileLabel(r)
    parts = {};
    if r.posCount > 1
        parts{end + 1} = sprintf('Channel %d/%d', r.channelIdx, r.posCount);
    end
    if isfinite(r.TE)
        parts{end + 1} = sprintf('TE %g ms', r.TE);
    end
    if isfinite(r.TR)
        parts{end + 1} = sprintf('TR %g ms', r.TR);
    end
    if isfinite(r.TI)
        parts{end + 1} = sprintf('TI %g ms', r.TI);
    end
    if isempty(parts)
        lbl = '';
    else
        lbl = strjoin(parts, ', ');
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end
