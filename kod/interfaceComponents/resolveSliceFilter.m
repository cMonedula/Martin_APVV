function [filterSpec, useSkips, activeTab] = resolveSliceFilter(app, sourceData)
%RESOLVESLICEFILTER Vrati filter vyhradne pre aktivnu zalozku TabGroup3.
%   activeTab: "metadata" (PodametadtTab) alebo "order" (PodaporadiasnmokTab).

    if nargin < 2 || ~isstruct(sourceData)
        sourceData = struct();
    end

    activeTab = detectActiveTab(app, sourceData);

    filterSpec = struct('axis', 'none', 'value', 'all');
    useSkips = struct('tf', false);

    if activeTab == "metadata"
        if hasAttr(app, 'FilterTypDropDown') && ~isempty(app.FilterTypDropDown)
            filterSpec.axis = char(string(app.FilterTypDropDown.Value));
        elseif isfield(sourceData, 'filterSpec') && isstruct(sourceData.filterSpec) ...
                && isfield(sourceData.filterSpec, 'axis')
            filterSpec.axis = char(string(sourceData.filterSpec.axis));
        end
        if hasAttr(app, 'FilterHodnotaDropDown') && ~isempty(app.FilterHodnotaDropDown)
            filterSpec.value = app.FilterHodnotaDropDown.Value;
        elseif isfield(sourceData, 'filterSpec') && isstruct(sourceData.filterSpec) ...
                && isfield(sourceData.filterSpec, 'value')
            filterSpec.value = sourceData.filterSpec.value;
        end
    else
        startVal = readSpinnerVal(app, 'StartSpinner');
        stepVal  = readSpinnerVal(app, 'StepSpinner');
        stopVal  = readSpinnerVal(app, 'StopSpinner');

        if ~isempty(startVal) || ~isempty(stepVal) || ~isempty(stopVal)
            useSkips.tf = true;
            useSkips.start = startVal;
            useSkips.step = stepVal;
            useSkips.stop = stopVal;
        end
    end
end

function activeTab = detectActiveTab(app, sourceData)
    if hasAttr(app, 'TabGroup3') && ~isempty(app.TabGroup3) && isgraphics(app.TabGroup3)
        selTab = app.TabGroup3.SelectedTab;
        if hasAttr(app, 'PodaporadiasnmokTab') && ~isempty(app.PodaporadiasnmokTab) ...
                && isequal(selTab, app.PodaporadiasnmokTab)
            activeTab = "order";
            return;
        elseif hasAttr(app, 'PodametadtTab') && ~isempty(app.PodametadtTab) ...
                && isequal(selTab, app.PodametadtTab)
            activeTab = "metadata";
            return;
        elseif ~isempty(selTab) && hasAttr(selTab, 'Title') ...
                && contains(lower(string(selTab.Title)), "poradi")
            activeTab = "order";
            return;
        else
            activeTab = "metadata";
            return;
        end
    end

    if isfield(sourceData, 'StepZmeneny') && isequal(sourceData.StepZmeneny, true)
        activeTab = "order";
    else
        activeTab = "metadata";
    end
end

function val = readSpinnerVal(app, name)
    val = [];
    if ~hasAttr(app, name) || isempty(app.(name))
        return;
    end
    ctrl = app.(name);
    if hasAttr(ctrl, 'Value') && ~isempty(ctrl.Value) && isscalar(ctrl.Value) && isfinite(double(ctrl.Value))
        val = double(ctrl.Value);
    end
end

function tf = hasAttr(obj, name)
    tf = (isobject(obj) && isprop(obj, name)) || (isstruct(obj) && isfield(obj, name));
end
