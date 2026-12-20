function syncRenderMethodControls(app, targetRole, isEnabled)
%SYNCRENDERMETHODCONTROLS Zapne alebo vypne ovladace podla metody vykreslovania.
%   Pri metode 'surf' vypne prvky pre body (VelkostBodov, Marker) a pri
%   riedkych rezoch (fillRatio <= 0.35) vypne aj Culling.

arguments
    app
    targetRole (1,1) string
    isEnabled (1,1) logical = true
end

switch lower(strtrim(targetRole))
    case "main"
        if isprop(app, 'MetodaDropDown')
            method = app.MetodaDropDown.Value;
        elseif isstruct(app.zobrazenieVlastnosti) ...
                && isfield(app.zobrazenieVlastnosti, 'Hlavny') ...
                && isfield(app.zobrazenieVlastnosti.Hlavny, 'renderMethod')
            method = app.zobrazenieVlastnosti.Hlavny.renderMethod;
        else
            method = "scatter";
        end
        method = lower(strtrim(string(method)));

        isDense = resolveIsDense(app.modelView);

        [pointState, cullState] = resolveControlStates(method, isDense, isEnabled);

        app.VelkostBodovSpinner.Enable = pointState;
        app.VelkostBodovSlider.Enable = pointState;
        app.VelkostBodovLabel.Enable = pointState;
        app.MarkerDropDown.Enable = pointState;
        app.MarkerDropDownLabel.Enable = pointState;
        app.CullingSpinner.Enable = cullState;
        app.CullingSpinnerLabel.Enable = cullState;

    case "overlay"
        if isprop(app, 'MetodaOverlayDropDown')
            method = app.MetodaOverlayDropDown.Value;
        elseif isstruct(app.zobrazenieVlastnosti) ...
                && isfield(app.zobrazenieVlastnosti, 'Overlay') ...
                && isfield(app.zobrazenieVlastnosti.Overlay, 'renderMethod')
            method = app.zobrazenieVlastnosti.Overlay.renderMethod;
        else
            method = "scatter";
        end
        method = lower(strtrim(string(method)));

        isDense = resolveIsDense(app.modelViewOverlay);

        [pointState, cullState] = resolveControlStates(method, isDense, isEnabled);

        app.VelkostBodovOverlaySpinner.Enable = pointState;
        app.VelkostBodovOverlaySlider.Enable = pointState;
        app.VelkostBodovOverlayLabel.Enable = pointState;
        app.MarkerOverlayDropDown.Enable = pointState;
        app.MarkerOverlayDropDownLabel.Enable = pointState;
        app.CullingOverlaySpinner.Enable = cullState;
        app.CullingOverlaySpinnerLabel.Enable = cullState;

    otherwise
        error('syncRenderMethodControls:InvalidRole', ...
            'Neznáma rola modelu "%s". Použite "main" alebo "overlay".', targetRole);
end
end

function isDense = resolveIsDense(modelBuf)
    if ~isstruct(modelBuf) || ~isfield(modelBuf, 'Volume') || isempty(modelBuf.Volume)
        isDense = false;
    elseif isfield(modelBuf, 'stats') && isstruct(modelBuf.stats) && isfield(modelBuf.stats, 'isDense')
        isDense = logical(modelBuf.stats.isDense);
    else
        isDense = nnz(~isnan(modelBuf.Volume)) / numel(modelBuf.Volume) > 0.35;
    end
end

function [pointState, cullState] = resolveControlStates(method, isDense, isEnabled)
    if ~isEnabled
        pointState = "off";
        cullState = "off";
    elseif method == "surf"
        pointState = "off";
        if isDense
            cullState = "on";
        else
            cullState = "off";
        end
    else
        pointState = "on";
        cullState = "on";
    end
end
