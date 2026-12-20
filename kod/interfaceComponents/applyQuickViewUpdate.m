function [handled, app] = applyQuickViewUpdate(app, action, targetRole, volumeData, uhOhFcn)
%APPLYQUICKVIEWUPDATE Okamzita zmena zobrazenia priamo na ulozenom objekte.
%   Obide cla() a plne prekreslenie pre rychle zmeny pozadia, viditelnosti,
%   velkosti bodov, tvaru markerov a polohy/hrubky ortogonalnych rezov.

    arguments
        app
        action (1,1) string
        targetRole (1,1) string = "main"
        volumeData = struct()
        uhOhFcn = []
    end

    handled = false;

    switch lower(strtrim(action))
        case "background"
            if hasAttr(app, 'UIAxes') && ~isempty(app.UIAxes) && isgraphics(app.UIAxes)
                app.UIAxes.Color = app.zobrazenieVlastnosti.FarbaPozadia;
                handled = true;
            end

        case "visibility"
            [props, sw] = resolveRole(app, targetRole);
            if isempty(props) || isempty(sw)
                return;
            end
            turnOn = strcmp(sw.Value, 'On');
            h = getValidHandle(props);

            if ~isempty(h)
                if turnOn
                    set(h, 'Visible', 'on');
                else
                    set(h, 'Visible', 'off');
                end
                app.Stav.Text = "Viditeľnosť modelu aktualizovaná.";
                handled = true;
            elseif turnOn && isstruct(volumeData) && isfield(volumeData, 'HlavnyZobrazeny')
                redrawModelView(app, volumeData, uhOhFcn);
                handled = true;
            elseif ~turnOn
                handled = true;
            end

        case "markersize"
            [props, ~] = resolveRole(app, targetRole);
            if isempty(props)
                return;
            end
            h = getValidHandle(props);
            if isempty(h)
                return;
            end
            newSize = max(1, double(props.markerBaseSize));
            if isa(h, 'matlab.graphics.chart.primitive.Scatter')
                set(h, 'SizeData', newSize);
                handled = true;
            elseif isa(h, 'matlab.graphics.primitive.Patch')
                set(h, 'MarkerSize', newSize);
                handled = true;
            end

        case "marker"
            [props, ~] = resolveRole(app, targetRole);
            if isempty(props)
                return;
            end
            h = getValidHandle(props);
            if isempty(h)
                return;
            end
            mk = char(props.marker);
            if isa(h, 'matlab.graphics.chart.primitive.Scatter')
                set(h, 'Marker', mk);
                if ismember(mk, {'.', '+', 'x', '_', '|'})
                    set(h, 'MarkerEdgeColor', 'flat');
                else
                    set(h, 'MarkerEdgeColor', 'none');
                end
                handled = true;
            elseif isa(h, 'matlab.graphics.primitive.Patch')
                set(h, 'Marker', mk);
                handled = true;
            end

        case {"slices", "resetslices"}
            if ~hasAttr(app, 'UIAxes') || isempty(app.UIAxes) || ~isgraphics(app.UIAxes)
                return;
            end
            isReset = strcmpi(strtrim(action), "resetslices");
            if isReset
                [sliceView, sliceBounds, app] = syncSliceControls(app, volumeData, "reset");
            else
                [sliceView, sliceBounds, app] = syncSliceControls(app, volumeData, "read");
            end

            mainActive = isRoleVisible(app, volumeData, "main");
            overlayActive = isRoleVisible(app, volumeData, "overlay");
            mainMethod = getRoleMethod(app, "main");
            overlayMethod = getRoleMethod(app, "overlay");
            bothSurf = mainActive && overlayActive && (mainMethod == "surf") && (overlayMethod == "surf");

            wasHeld = ishold(app.UIAxes);
            hold(app.UIAxes, 'on');
            cleanupHold = onCleanup(@() restoreHold(app.UIAxes, wasHeld)); %#ok<NASGU>

            if mainActive
                app = updateRoleSlices(app, "main", mainMethod, sliceView, false, false);
            end
            if overlayActive
                app = updateRoleSlices(app, "overlay", overlayMethod, sliceView, true, bothSurf);
            end

            if ~isempty(sliceBounds)
                daspect(app.UIAxes, [1 1 1]);
                xlim(app.UIAxes, sliceBounds.xLim);
                ylim(app.UIAxes, sliceBounds.yLim);
                zlim(app.UIAxes, sliceBounds.zLim);
            end

            if hasAttr(app, 'Stav') && ~isempty(app.Stav)
                if isReset
                    app.Stav.Text = "Polohy rezov obnovené.";
                else
                    app.Stav.Text = "Rezy aktualizované.";
                end
            end
            handled = true;
    end
end

function app = updateRoleSlices(app, roleName, method, sliceView, isOverlay, offsetBothSides)
    if strcmpi(roleName, "main")
        propField = 'Hlavny';
        bufField = 'modelView';
    else
        propField = 'Overlay';
        bufField = 'modelViewOverlay';
    end

    if ~hasAttr(app, 'zobrazenieVlastnosti') || ~isstruct(app.zobrazenieVlastnosti) ...
            || ~isfield(app.zobrazenieVlastnosti, propField)
        return;
    end
    if ~hasAttr(app, bufField) || ~isstruct(app.(bufField)) ...
            || ~isfield(app.(bufField), 'Volume') || isempty(app.(bufField).Volume)
        return;
    end

    buf = app.(bufField);
    props = app.zobrazenieVlastnosti.(propField);
    props.sliceView = sliceView;
    props.isOverlay = isOverlay;
    props.overlayOffsetBothSides = offsetBothSides;
    if isfield(buf, 'stats') && isstruct(buf.stats) && ~isempty(buf.stats)
        props.stats = buf.stats;
    end

    hOld = getValidHandle(props);

    if method == "surf"
        if ~isempty(hOld)
            validOld = hOld(isgraphics(hOld));
            if ~isempty(validOld)
                delete(validOld);
            end
        end
        hNew = modelVisualizerSurf(buf.Volume, buf.X_grid, buf.Y_grid, buf.Z_grid, app.UIAxes, props, false);
        props.plotHandle = hNew;
    elseif isscalar(hOld) && isa(hOld, 'matlab.graphics.chart.primitive.Scatter')
        ctx = prepareVisualizerData(buf.Volume, buf.X_grid, buf.Y_grid, buf.Z_grid, props, false, true);
        if ctx.isEmpty
            set(hOld, 'XData', [], 'YData', [], 'ZData', [], 'CData', zeros(0, 3));
        else
            set(hOld, 'XData', ctx.x, 'YData', ctx.y, 'ZData', ctx.z, 'CData', ctx.rgb);
        end
        props.plotHandle = hOld;
    elseif isscalar(hOld) && isa(hOld, 'matlab.graphics.primitive.Patch')
        ctx = prepareVisualizerData(buf.Volume, buf.X_grid, buf.Y_grid, buf.Z_grid, props, false, true);
        if ctx.isEmpty
            set(hOld, 'Vertices', zeros(0, 3), 'Faces', zeros(0, 1), 'FaceVertexCData', zeros(0, 3));
        else
            set(hOld, 'Vertices', [ctx.x, ctx.y, ctx.z], 'Faces', (1:numel(ctx.x))', 'FaceVertexCData', ctx.rgb);
        end
        props.plotHandle = hOld;
    else
        if ~isempty(hOld)
            validOld = hOld(isgraphics(hOld));
            if ~isempty(validOld)
                delete(validOld);
            end
        end
        props.plotHandle = modelVisualizer(buf.Volume, buf.X_grid, buf.Y_grid, buf.Z_grid, app.UIAxes, props, false);
    end

    app.zobrazenieVlastnosti.(propField) = props;
end

function tf = isRoleVisible(app, volumeData, roleName)
    tf = false;
    if strcmpi(roleName, "main")
        if isstruct(volumeData) && isfield(volumeData, 'HlavnyZobrazeny') && ~logical(volumeData.HlavnyZobrazeny)
            return;
        end
        bufField = 'modelView';
        swName = 'ViditelnostSwitch';
    else
        if isstruct(volumeData) && isfield(volumeData, 'OverlayZobrazeny') && ~logical(volumeData.OverlayZobrazeny)
            return;
        end
        bufField = 'modelViewOverlay';
        swName = 'ViditelnostOverlaySwitch';
    end

    if ~hasAttr(app, bufField) || ~isstruct(app.(bufField)) ...
            || ~isfield(app.(bufField), 'Volume') || isempty(app.(bufField).Volume)
        return;
    end
    if hasAttr(app, swName) && ~isempty(app.(swName)) && hasAttr(app.(swName), 'Value')
        tf = strcmp(app.(swName).Value, 'On');
    else
        tf = true;
    end
end

function method = getRoleMethod(app, roleName)
    method = "scatter";
    if strcmpi(roleName, "main")
        propField = 'Hlavny';
        ddName = 'MetodaDropDown';
    else
        propField = 'Overlay';
        ddName = 'MetodaOverlayDropDown';
    end
    if hasAttr(app, 'zobrazenieVlastnosti') && isstruct(app.zobrazenieVlastnosti) ...
            && isfield(app.zobrazenieVlastnosti, propField) ...
            && isfield(app.zobrazenieVlastnosti.(propField), 'renderMethod')
        method = lower(strtrim(string(app.zobrazenieVlastnosti.(propField).renderMethod)));
    end
    if hasAttr(app, ddName) && ~isempty(app.(ddName)) && hasAttr(app.(ddName), 'Value')
        method = lower(strtrim(string(app.(ddName).Value)));
    end
end

function restoreHold(ax, wasHeld)
    if ~isempty(ax) && isgraphics(ax)
        if wasHeld
            hold(ax, 'on');
        else
            hold(ax, 'off');
        end
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end

function [props, sw] = resolveRole(app, targetRole)
    props = [];
    sw = [];
    switch lower(strtrim(targetRole))
        case "main"
            if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Hlavny')
                props = app.zobrazenieVlastnosti.Hlavny;
            end
            if hasAttr(app, 'ViditelnostSwitch')
                sw = app.ViditelnostSwitch;
            end
        case "overlay"
            if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Overlay')
                props = app.zobrazenieVlastnosti.Overlay;
            end
            if hasAttr(app, 'ViditelnostOverlaySwitch')
                sw = app.ViditelnostOverlaySwitch;
            end
    end
end

function h = getValidHandle(props)
    h = gobjects(0);
    if isstruct(props) && isfield(props, 'plotHandle') && ~isempty(props.plotHandle)
        cand = props.plotHandle;
        if all(isgraphics(cand))
            h = cand;
        end
    end
end
