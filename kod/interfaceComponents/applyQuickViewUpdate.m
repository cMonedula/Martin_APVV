function handled = applyQuickViewUpdate(app, action, targetRole, volumeData, uhOhFcn)
%APPLYQUICKVIEWUPDATE Okamzita zmena zobrazenia priamo na ulozenom objekte.
%   Obide cla() a plne prekreslenie pre rychle zmeny pozadia, viditelnosti,
%   velkosti bodov a tvaru markerov.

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
            if isprop(app, 'UIAxes') && ~isempty(app.UIAxes) && isvalid(app.UIAxes)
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
    end
end

function [props, sw] = resolveRole(app, targetRole)
    props = [];
    sw = [];
    switch lower(strtrim(targetRole))
        case "main"
            if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Hlavny')
                props = app.zobrazenieVlastnosti.Hlavny;
            end
            if isprop(app, 'ViditelnostSwitch')
                sw = app.ViditelnostSwitch;
            end
        case "overlay"
            if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Overlay')
                props = app.zobrazenieVlastnosti.Overlay;
            end
            if isprop(app, 'ViditelnostOverlaySwitch')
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
