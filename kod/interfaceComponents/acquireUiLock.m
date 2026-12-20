function [acquired, lockCleanup] = acquireUiLock(app)
%ACQUIREUILOCK Zabrani vnorenému spusteniu dlhych operacii cez drawnow.
%   Vrati acquired = false, ak uz ina dlha operacia bezi. Po skonceni
%   volajucej funkcie sa zamok automaticky uvolni cez onCleanup a obnovi
%   povodny stav Enable akcnych tlacidiel.

    persistent headlessBusy;
    if isempty(headlessBusy)
        headlessBusy = false;
    end

    useAppData = hasAttr(app, 'UIFigure') && ~isempty(app.UIFigure) && isgraphics(app.UIFigure);

    if useAppData
        fig = app.UIFigure;
        isBusy = isappdata(fig, 'apvvUiBusy') && isequal(getappdata(fig, 'apvvUiBusy'), true);
    else
        fig = [];
        isBusy = headlessBusy;
    end

    if isBusy
        acquired = false;
        lockCleanup = [];
        return;
    end

    if useAppData
        setappdata(fig, 'apvvUiBusy', true);
    else
        headlessBusy = true;
    end

    controlNames = { ...
        'VytvoritModelButton', ...
        'UlozModelButton', ...
        'ZobrazitVybraneButton', ...
        'loadSourceDataShortcut', ...
        'refreshShortcut', ...
        'odstranModelyShortcut'};

    savedStates = struct('name', {}, 'handle', {}, 'enable', {});
    for i = 1:numel(controlNames)
        name = controlNames{i};
        if hasAttr(app, name)
            ctrl = app.(name);
            if isLiveControl(ctrl) && hasAttr(ctrl, 'Enable')
                savedStates(end + 1) = struct( ... %#ok<AGROW>
                    'name', name, ...
                    'handle', ctrl, ...
                    'enable', ctrl.Enable);
                ctrl.Enable = 'off';
            end
        end
    end

    acquired = true;
    lockCleanup = onCleanup(@() releaseLock(app, fig, useAppData, savedStates));

    function releaseLock(appRef, figRef, usingAppData, states)
        for k = 1:numel(states)
            ctrl = states(k).handle;
            if ~isLiveControl(ctrl) || ~hasAttr(ctrl, 'Enable')
                continue;
            end
            restoreVal = states(k).enable;
            if strcmp(states(k).name, 'VytvoritModelButton') ...
                    && hasAttr(appRef, 'DostupneSadyListBox')
                lb = appRef.DostupneSadyListBox;
                if isLiveControl(lb) && hasAttr(lb, 'Value')
                    if isempty(lb.Value)
                        restoreVal = 'off';
                    else
                        restoreVal = 'on';
                    end
                end
            end
            try
                ctrl.Enable = restoreVal;
            catch
                % Ignorovat pri zatvarani okna pocas operacie
            end
        end

        if usingAppData
            if ~isempty(figRef) && isgraphics(figRef)
                setappdata(figRef, 'apvvUiBusy', false);
            end
        else
            headlessBusy = false;
        end
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end

function tf = isLiveControl(ctrl)
    if isempty(ctrl)
        tf = false;
    elseif isobject(ctrl)
        tf = isvalid(ctrl);
    else
        tf = isstruct(ctrl);
    end
end
