function hierarchy = discover_hierarchy(topModel)
%DISCOVER_HIERARCHY Inspect the complete model-reference hierarchy natively.
[models,blocks]=find_mdlrefs(topModel,'KeepModelsLoaded',true);
models=unique([cellstr(string(models(:)));{topModel}],'stable');
nodes=repmat(struct('name','','file','','charts',{{}}),numel(models),1);
allCharts=find(sfroot,'-isa','Stateflow.Chart');
targets=cell(0,1);
for k=1:numel(models)
    m=models{k};
    assert(strcmp(get_param(m,'Dirty'),'off'),'EVA:UnsavedModel', ...
        'Save %s before running verify_eva. No changes have been saved automatically.',m);
    chartPaths={allCharts(startsWith({allCharts.Path},[m '/'])).Path};
    nodes(k)=struct('name',m,'file',get_param(m,'FileName'),'charts',{chartPaths(:)});
    % Check both model-level wiring/settings and chart-level Stateflow rules.
    targets=[targets;{m};chartPaths(:)]; %#ok<AGROW>
end
hierarchy=struct('topModel',topModel,'models',{models},'nodes',nodes, ...
    'referenceBlocks',{cellstr(string(blocks(:)))}, ...
    'mabTargets',{unique(targets,'stable')});
end
