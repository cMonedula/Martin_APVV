function ok = redrawModelView(app, volumeData, uhOhFcn, isNested)
%REDRAWMODELVIEW Prekresli hlavny a prelozeny model v app.UIAxes.
%   Vrati ok = true, ak vykreslenie prebehlo bez chyby.

    ok = false;

    if nargin < 4
        isNested = false;
    end

    if ~isNested
        [acquired, lockCleanup] = acquireUiLock(app); %#ok<ASGLU>
        if ~acquired
            return;
        end
    end

    if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
        prevPointer = app.UIFigure.Pointer;
        app.UIFigure.Pointer = 'watch';
        cleanupPtr = onCleanup(@() restorePointer(app.UIFigure, prevPointer)); %#ok<NASGU>
    end

    app.Stav.Text = "Prekresľujem zobrazenie...";
    drawnow;

    if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Hlavny')
        app.zobrazenieVlastnosti.Hlavny.plotHandle = gobjects(0);
    end
    if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Overlay')
        app.zobrazenieVlastnosti.Overlay.plotHandle = gobjects(0);
    end

    cla(app.UIAxes);
    hold(app.UIAxes, 'on');

    anyError = false;
    anyDrawn = false;

    [sliceView, sliceBounds] = syncSliceControls(app, volumeData, "sync");

    if volumeData.HlavnyZobrazeny || volumeData.OverlayZobrazeny
        mainMethod = "scatter";
        if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Hlavny') ...
                && isfield(app.zobrazenieVlastnosti.Hlavny, 'renderMethod')
            mainMethod = lower(strtrim(string(app.zobrazenieVlastnosti.Hlavny.renderMethod)));
        end
        if isprop(app, 'MetodaDropDown')
            mainMethod = lower(strtrim(string(app.MetodaDropDown.Value)));
        end

        overlayMethod = "scatter";
        if isstruct(app.zobrazenieVlastnosti) && isfield(app.zobrazenieVlastnosti, 'Overlay') ...
                && isfield(app.zobrazenieVlastnosti.Overlay, 'renderMethod')
            overlayMethod = lower(strtrim(string(app.zobrazenieVlastnosti.Overlay.renderMethod)));
        end
        if isprop(app, 'MetodaOverlayDropDown')
            overlayMethod = lower(strtrim(string(app.MetodaOverlayDropDown.Value)));
        end

        bothSurf = volumeData.HlavnyZobrazeny && volumeData.OverlayZobrazeny ...
            && strcmp(app.ViditelnostSwitch.Value, 'On') ...
            && strcmp(app.ViditelnostOverlaySwitch.Value, 'On') ...
            && (mainMethod == "surf") && (overlayMethod == "surf");

        if volumeData.HlavnyZobrazeny
            setMainControlsEnable(app, "on");
            if isprop(app, 'MetodaDropDown')
                app.zobrazenieVlastnosti.Hlavny.renderMethod = app.MetodaDropDown.Value;
            end

            hasMain = isstruct(app.modelView) ...
                && isfield(app.modelView, 'Volume') ...
                && ~isempty(app.modelView.Volume);

            if hasMain
                if ~isfield(app.modelView, 'stats') || ~isstruct(app.modelView.stats) || isempty(app.modelView.stats)
                    app.Stav.Text = "Analyzujem rozsah hodnôt hlavného modelu...";
                    drawnow;
                    app.modelView.stats = computeModelStats(app.modelView.Volume);
                end
                [app.zobrazenieVlastnosti.Hlavny, climMain] = syncThresholdControls( ...
                    app.modelView.stats, app.PrahSlider, app.DolnyPrahSpinner, app.HornyPrahSpinner, app.zobrazenieVlastnosti.Hlavny);
                app.zobrazenieVlastnosti.Hlavny.clim = climMain;
                app.zobrazenieVlastnosti.Hlavny.stats = app.modelView.stats;
            end

            syncRenderMethodControls(app, 'main', true);

            if strcmp(app.ViditelnostSwitch.Value, 'On') && hasMain
                app.zobrazenieVlastnosti.Hlavny.sliceView = sliceView;
                app.zobrazenieVlastnosti.Hlavny.isOverlay = false;
                app.zobrazenieVlastnosti.Hlavny.overlayOffsetBothSides = false;
                app.Stav.Text = "Vykresľujem hlavný model...";
                drawnow;
                try
                    app.zobrazenieVlastnosti.Hlavny.plotHandle = modelVisualizer(app.modelView.Volume, ...
                        app.modelView.X_grid, ...
                        app.modelView.Y_grid, ...
                        app.modelView.Z_grid, ...
                        app.UIAxes, ...
                        app.zobrazenieVlastnosti.Hlavny, ...
                        false);
                    anyDrawn = true;
                catch ME
                    anyError = true;
                    if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
                        app.UIFigure.Pointer = 'arrow';
                        drawnow;
                    end
                    uhOhFcn(sprintf("Chyba pri vykresľovaní modelu: %s", ME.message));
                    if volumeData.OverlayZobrazeny && ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
                        app.UIFigure.Pointer = 'watch';
                    end
                end
            end
        else
            setMainControlsEnable(app, "off");
        end

        if volumeData.OverlayZobrazeny
            setOverlayControlsEnable(app, "on");
            if isprop(app, 'MetodaOverlayDropDown')
                app.zobrazenieVlastnosti.Overlay.renderMethod = app.MetodaOverlayDropDown.Value;
            end

            hasOverlay = isstruct(app.modelViewOverlay) ...
                && isfield(app.modelViewOverlay, 'Volume') ...
                && ~isempty(app.modelViewOverlay.Volume);

            if hasOverlay
                if ~isfield(app.modelViewOverlay, 'stats') || ~isstruct(app.modelViewOverlay.stats) || isempty(app.modelViewOverlay.stats)
                    app.Stav.Text = "Analyzujem rozsah hodnôt preloženého modelu...";
                    drawnow;
                    app.modelViewOverlay.stats = computeModelStats(app.modelViewOverlay.Volume);
                end
                [app.zobrazenieVlastnosti.Overlay, climOverlay] = syncThresholdControls( ...
                    app.modelViewOverlay.stats, app.PrahOverlaySlider, app.DolnyPrahOverlaySpinner, app.HornyPrahOverlaySpinner, app.zobrazenieVlastnosti.Overlay);
                app.zobrazenieVlastnosti.Overlay.clim = climOverlay;
                app.zobrazenieVlastnosti.Overlay.stats = app.modelViewOverlay.stats;
            end

            syncRenderMethodControls(app, 'overlay', true);

            if strcmp(app.ViditelnostOverlaySwitch.Value, 'On') && hasOverlay
                app.zobrazenieVlastnosti.Overlay.sliceView = sliceView;
                app.zobrazenieVlastnosti.Overlay.isOverlay = true;
                app.zobrazenieVlastnosti.Overlay.overlayOffsetBothSides = bothSurf;
                app.Stav.Text = "Vykresľujem preložený model...";
                drawnow;
                try
                    app.zobrazenieVlastnosti.Overlay.plotHandle = modelVisualizer(app.modelViewOverlay.Volume, ...
                        app.modelViewOverlay.X_grid, ...
                        app.modelViewOverlay.Y_grid, ...
                        app.modelViewOverlay.Z_grid, ...
                        app.UIAxes, ...
                        app.zobrazenieVlastnosti.Overlay, ...
                        false);
                    anyDrawn = true;
                catch ME
                    anyError = true;
                    if ~isempty(app.UIFigure) && isgraphics(app.UIFigure)
                        app.UIFigure.Pointer = 'arrow';
                        drawnow;
                    end
                    uhOhFcn(sprintf("Chyba pri vykresľovaní preloženého modelu: %s", ME.message));
                end
            end
        else
            setOverlayControlsEnable(app, "off");
        end

        if ~anyError && anyDrawn
            app.Stav.Text = "Zobrazenie úspešne prekreslené.";
        elseif ~anyError && ~anyDrawn
            app.Stav.Text = "Modely sú načítané, ale viditeľnosť je vypnutá.";
        end
    else
        setMainControlsEnable(app, "off");
        setOverlayControlsEnable(app, "off");
        app.Stav.Text = "Nie je čo zobraziť.";
    end

    app.UIAxes.Color = app.zobrazenieVlastnosti.FarbaPozadia;
    if isequal(app.UIAxes.View, [0 90])
        view(app.UIAxes, 3);
    end
    grid(app.UIAxes, 'on');
    if ~isempty(sliceBounds) && anyDrawn
        daspect(app.UIAxes, [1 1 1]);
        xlim(app.UIAxes, sliceBounds.xLim);
        ylim(app.UIAxes, sliceBounds.yLim);
        zlim(app.UIAxes, sliceBounds.zLim);
    else
        axis(app.UIAxes, 'equal');
    end
    app.UIAxes.XLabel.String = 'Os X (RL)';
    app.UIAxes.YLabel.String = 'Os Y (AP)';
    app.UIAxes.ZLabel.String = 'Os Z (FH)';

    hold(app.UIAxes, 'off');
    ok = ~anyError;
end

function [props, clim] = syncThresholdControls(stats, slider, minSpinner, maxSpinner, props)
    if ~isstruct(stats) || stats.isEmpty
        clim = [0, 1];
        return;
    end

    clim = stats.clim;

    if isfield(stats, 'vMin') && isfield(stats, 'vMax') ...
            && isfinite(stats.vMin) && isfinite(stats.vMax)
        wMin = double(stats.vMin);
        wMax = double(stats.vMax);
    else
        wMin = double(clim(1));
        wMax = double(clim(2));
    end
    if wMax <= wMin
        wMax = wMin + 1;
    end

    isRange = isa(slider, 'matlab.ui.control.RangeSlider') || numel(slider.Value) == 2;
    oldLim = double(slider.Limits);

    if ~isfield(props, 'maskThreshold') || isempty(props.maskThreshold) || any(~isfinite(props.maskThreshold))
        props.maskThreshold = double(slider.Value);
    end

    if isRange
        if numel(props.maskThreshold) >= 2
            pair = double(props.maskThreshold(1:2));
            curLow = min(pair);
            curHigh = max(pair);
        else
            curLow = double(props.maskThreshold(1));
            curHigh = oldLim(2);
        end
    else
        curLow = double(props.maskThreshold(1));
        curHigh = wMax;
    end

    range = wMax - wMin;
    tol = 1e-9 * max(1, range);

    if abs(oldLim(1) - wMin) > tol || abs(oldLim(2) - wMax) > tol
        if oldLim(2) > oldLim(1)
            relLow = min(max((curLow - oldLim(1)) / (oldLim(2) - oldLim(1)), 0), 1);
            if isRange
                relHigh = min(max((curHigh - oldLim(1)) / (oldLim(2) - oldLim(1)), 0), 1);
                if relHigh < relLow
                    relHigh = 1;
                end
            else
                relHigh = 1;
            end
        else
            relLow = 0.2;
            relHigh = 1;
        end

        climRange = double(clim(2)) - double(clim(1));
        if ~isfinite(climRange) || climRange <= 0
            climRange = range;
        end

        if abs(clim(1)) < 1e-9 && abs(clim(2) - 1) < 1e-9
            newStep = 0.05;
        else
            newStep = round(climRange / 100, 1, 'significant');
            if newStep <= 0 || ~isfinite(newStep)
                newStep = climRange / 20;
            end
        end
        safeStep = min(max(newStep, eps(max(1, abs(wMax)))), range);

        if isprop(slider, 'Step') && slider.Step > range
            slider.Step = safeStep;
        end
        if isprop(minSpinner, 'Step') && minSpinner.Step > range
            minSpinner.Step = safeStep;
        end
        if ~isempty(maxSpinner) && isprop(maxSpinner, 'Step') && maxSpinner.Step > range
            maxSpinner.Step = safeStep;
        end

        slider.Limits = [wMin, wMax];
        minSpinner.Limits = [wMin, wMax];
        if ~isempty(maxSpinner)
            maxSpinner.Limits = [wMin, wMax];
        end
        if isprop(slider, 'Step')
            slider.Step = safeStep;
        end
        if isprop(minSpinner, 'Step')
            minSpinner.Step = safeStep;
        end
        if ~isempty(maxSpinner) && isprop(maxSpinner, 'Step')
            maxSpinner.Step = safeStep;
        end
        slider.MajorTicksMode = 'auto';
        slider.MinorTicksMode = 'auto';

        if relLow <= 1e-9
            newLow = wMin;
        else
            newLow = min(max(double(clim(1)) + relLow * climRange, wMin), wMax);
        end
        if relHigh >= 1 - 1e-9
            newHigh = wMax;
        else
            newHigh = min(max(wMin + relHigh * range, newLow), wMax);
        end

        if isRange
            slider.Value = [newLow, newHigh];
            minSpinner.Value = newLow;
            if ~isempty(maxSpinner)
                maxSpinner.Value = newHigh;
            end
            props.maskThreshold = [newLow, newHigh];
        else
            slider.Value = newLow;
            minSpinner.Value = newLow;
            props.maskThreshold = newLow;
        end
    else
        clampedLow = min(max(curLow, wMin), wMax);
        if isRange
            clampedHigh = min(max(curHigh, clampedLow), wMax);
            props.maskThreshold = [clampedLow, clampedHigh];
            if ~isequal(slider.Value, [clampedLow, clampedHigh])
                slider.Value = [clampedLow, clampedHigh];
            end
            if minSpinner.Value ~= clampedLow
                minSpinner.Value = clampedLow;
            end
            if ~isempty(maxSpinner) && maxSpinner.Value ~= clampedHigh
                maxSpinner.Value = clampedHigh;
            end
        else
            props.maskThreshold = clampedLow;
            if slider.Value ~= clampedLow
                slider.Value = clampedLow;
            end
            if minSpinner.Value ~= clampedLow
                minSpinner.Value = clampedLow;
            end
        end
    end
end

function setMainControlsEnable(app, state)
    app.CullingSpinner.Enable = state;
    app.CullingSpinnerLabel.Enable = state;
    app.DolnyPrahSpinner.Enable = state;
    app.DolnyPrahLabel.Enable = state;
    app.PrahSlider.Enable = state;
    app.HornyPrahSpinner.Enable = state;
    app.HornyPrahLabel.Enable = state;
    app.VelkostBodovSpinner.Enable = state;
    app.VelkostBodovSlider.Enable = state;
    app.VelkostBodovLabel.Enable = state;
    app.MapaDropDown.Enable = state;
    app.MapaDropDownLabel.Enable = state;
    app.ViditelnostSwitch.Enable = state;
    app.ViditelnostSwitchLabel.Enable = state;
    app.MarkerDropDown.Enable = state;
    app.MarkerDropDownLabel.Enable = state;
    if isprop(app, 'MetodaDropDown')
        app.MetodaDropDown.Enable = state;
    end
    if isprop(app, 'VykresovaciametdaDropDownLabel')
        app.VykresovaciametdaDropDownLabel.Enable = state;
    end
end

function setOverlayControlsEnable(app, state)
    app.CullingOverlaySpinner.Enable = state;
    app.CullingOverlaySpinnerLabel.Enable = state;
    app.DolnyPrahOverlaySpinner.Enable = state;
    app.DolnyPrahOverlayLabel.Enable = state;
    app.PrahOverlaySlider.Enable = state;
    app.HornyPrahOverlaySpinner.Enable = state;
    app.HornyPrahOverlayLabel.Enable = state;
    app.VelkostBodovOverlaySpinner.Enable = state;
    app.VelkostBodovOverlaySlider.Enable = state;
    app.VelkostBodovOverlayLabel.Enable = state;
    app.MapaOverlayDropDown.Enable = state;
    app.MapaOverlayDropDownLabel.Enable = state;
    app.ViditelnostOverlaySwitch.Enable = state;
    app.ViditelnostOverlaySwitchLabel.Enable = state;
    app.MarkerOverlayDropDown.Enable = state;
    app.MarkerOverlayDropDownLabel.Enable = state;
    if isprop(app, 'MetodaOverlayDropDown')
        app.MetodaOverlayDropDown.Enable = state;
    end
    if isprop(app, 'MetodaOverlayDropDownLabel')
        app.MetodaOverlayDropDownLabel.Enable = state;
    end
end

function restorePointer(fig, prevPointer)
    if ~isempty(fig) && isgraphics(fig)
        fig.Pointer = prevPointer;
    end
end
