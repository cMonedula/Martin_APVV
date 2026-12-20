function hObj = modelVisualizer(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU)
%MODELVISUALIZER Centralny rozdelovac pre plug-in 3D vizualizery.
%   Vybera vykreslovaci modul podla properties.renderMethod:
%     'scatter' - modelVisualizerScatter (bodovy mrak cez scatter3)
%     'patch'   - modelVisualizerPatch   (rychly bodovy mrak cez patch)
%     'surf'    - modelVisualizerSurf    (suvisle texturou mapovane 2D rezy cez surface)
%   Dalsie moduly mozno pridat ako modelVisualizer<Meno>.m.

arguments
    modelInput
    X_grid
    Y_grid
    Z_grid
    target
    properties = struct('cull', 4, 'maskThreshold', 0, 'cmapName', "gray", 'markerBaseSize', 1, 'marker', 'o', 'renderMethod', "scatter")
    useGPU = false
end

if isstruct(properties) && isfield(properties, 'renderMethod') ...
        && strlength(strtrim(string(properties.renderMethod))) > 0
    method = lower(strtrim(string(properties.renderMethod)));
else
    method = "scatter";
end

switch method
    case "scatter"
        hObj = modelVisualizerScatter(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU);
    case "patch"
        hObj = modelVisualizerPatch(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU);
    case "surf"
        hObj = modelVisualizerSurf(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU);
    otherwise
        mChar = char(method);
        fcnName = ['modelVisualizer', upper(mChar(1)), mChar(2:end)];
        if exist(fcnName, 'file') == 2
            hObj = feval(fcnName, modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU);
        else
            error('modelVisualizer:UnknownMethod', ...
                'Neznáma metóda vykresľovania "%s". Dostupné metódy: scatter, surf, patch.', method);
        end
end
end
