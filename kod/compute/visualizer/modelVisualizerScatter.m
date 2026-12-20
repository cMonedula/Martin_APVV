function hScatter = modelVisualizerScatter(modelInput, X_grid, Y_grid, Z_grid, target, properties, useGPU)
%MODELVISUALIZERSCATTER Plug-in vizualizer vykreslujuci 3D bodovy mrak cez scatter3.

arguments
    modelInput
    X_grid
    Y_grid
    Z_grid
    target
    properties = struct('cull', 4, 'maskThreshold', 0, 'cmapName', "gray", 'markerBaseSize', 1, 'marker', 'o')
    useGPU = false
end

ctx = prepareVisualizerData(modelInput, X_grid, Y_grid, Z_grid, properties, useGPU, true);
if ctx.isEmpty
    hScatter = scatter3(target, [], [], [], 's');
    return;
end

mk = char(ctx.properties.marker);
if ismember(mk, {'.', '+', 'x', '_', '|'})
    edgeColor = 'flat';
else
    edgeColor = 'none';
end

hScatter = scatter3(target, ctx.x, ctx.y, ctx.z, ...
    'SizeData', ctx.properties.markerBaseSize, ...
    'CData', ctx.rgb, ...
    'Marker', mk, ...
    'MarkerFaceColor', 'flat', ...
    'MarkerEdgeColor', edgeColor);

axis(target, 'equal');
end
