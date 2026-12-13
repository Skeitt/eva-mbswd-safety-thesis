function result = run_sldv(hierarchy,directory)
%RUN_SLDV Fresh native MC/DC generation, replay and dead/active logic analysis.
% No handwritten stimuli, transition table or cached result reuse.
mkdir(directory); model=hierarchy.topModel;
result=struct('status','passed','model',model,'modelChecksum',sldvchecksum(model), ...
    'coverageObjective','MCDC','directory',directory);
options=sldvoptions;
options.Mode='TestGeneration'; options.ModelCoverageObjectives='MCDC';
options.MaxProcessTime=300; options.SaveReport='on'; options.DisplayReport='off';
options.SaveHarnessModel='on'; options.OutputDir=fullfile(directory,'test_generation');
try
    [processStatus,files]=sldvrun(model,options,false);
    assert(processStatus==1,'SLDV test-generation process did not complete');
    loaded=load(files.DataFile); data=loaded.sldvData;
    result.testGeneration=struct('status','passed','processStatus',processStatus, ...
        'files',files,'testCount',numel(data.TestCases), ...
        'objectives',objectiveCounts(data.Objectives));
    if any(~strcmp({data.Objectives.status},'Satisfied'))
        result.testGeneration.status='incomplete';
    end
    replay=sldvruntestopts; replay.coverageEnabled=true; replay.fastRestart=false;
    settings=cvtest(model);
    settings.settings.decision=1; settings.settings.condition=1; settings.settings.mcdc=1;
    settings.modelRefSettings.enable='all'; settings.modelRefSettings.excludeTopModel=0;
    replay.coverageSetting=settings;
    [~,coverage]=sldvruntest(model,files.DataFile,replay);
    cvhtml(fullfile(directory,'coverage'),coverage);
    cvsave(fullfile(directory,'coverage'),coverage);
    metrics=repmat(struct('model','','status','','decision',[],'condition',[],'mcdc',[]), ...
        numel(hierarchy.models),1);
    for k=1:numel(metrics)
        name=hierarchy.models{k}; item=coverage;
        if isa(coverage,'cv.cvdatagroup'), item=get(coverage,name); end
        metrics(k).model=name;
        if isempty(item), metrics(k).status='missing'; continue; end
        metrics(k).decision=decisioninfo(item,name);
        metrics(k).condition=conditioninfo(item,name);
        metrics(k).mcdc=mcdcinfo(item,name);
        values={metrics(k).decision,metrics(k).condition,metrics(k).mcdc};
        if all(cellfun(@isempty,values))
            metrics(k).status='not_applicable';
        elseif all(cellfun(@(v)isempty(v)||v(1)==v(2),values))
            metrics(k).status='passed';
        else
            metrics(k).status='incomplete';
        end
        fprintf('COVERAGE %s decision=%s condition=%s mcdc=%s\n',name, ...
            mat2str(metrics(k).decision),mat2str(metrics(k).condition),mat2str(metrics(k).mcdc));
    end
    result.replay=struct('status','passed','metrics',metrics, ...
        'report',fullfile(directory,'coverage.html'));
    if any(ismember(string({metrics.status}),["missing","incomplete"]))
        result.replay.status='incomplete';
    end
catch exception
    result.testGenerationError=getReport(exception,'extended','hyperlinks','off');
    result.status='failed';
    fprintf('SLDV_GENERATION_ERROR %s\n',exception.message);
end
% Run this independently so coverage gaps do not suppress logic diagnostics.
options.Mode='DesignErrorDetection'; options.DetectDeadLogic='on';
options.DetectActiveLogic='on'; options.DefectChecker='off';
options.SaveHarnessModel='off'; options.OutputDir=fullfile(directory,'dead_logic');
try
    [processStatus,files]=sldvrun(model,options,false);
    assert(processStatus==1,'SLDV dead/active-logic process did not complete');
    loaded=load(files.DataFile); data=loaded.sldvData; objectives=data.Objectives;
    statuses={objectives.status}; types={objectives.type};
    active=strcmp(statuses,'Active Logic');
    rangeNA=strcmp(statuses,'n/a')&strcmp(types,'Range');
    % Design-error objectives (overflow and similar run-time checks, not
    % coverage or range objectives) that the same analysis generates: one
    % proved Valid shows the error cannot occur and is listed apart; a
    % Falsified one fails the run; any other outcome leaves it incomplete.
    designError=~ismember(types,{'Decision','Condition','MCDC','Range'});
    proven=designError&strcmp(statuses,'Valid');
    falsified=designError&strcmp(statuses,'Falsified');
    names=arrayfun(@(o)objectiveText(data,o),find(proven),'UniformOutput',false);
    result.logic=struct('status','passed','processStatus',processStatus,'files',files, ...
        'objectives',objectiveCounts(objectives),'active',nnz(active), ...
        'rangeNotApplicable',nnz(rangeNA),'designErrorsProven',nnz(proven), ...
        'provenObjectives',{names},'otherObjectives',nnz(~(active|rangeNA|proven)));
    if any(~(active|rangeNA|proven)), result.logic.status='incomplete'; end
    if any(falsified), result.logic.status='failed'; end
catch exception
    result.logic=struct('status','failed', ...
        'error',getReport(exception,'extended','hyperlinks','off'));
    fprintf('SLDV_LOGIC_ERROR %s\n',exception.message);
end
if strcmp(result.logic.status,'failed'), result.status='failed'; end
if ~strcmp(result.status,'failed')
    if strcmp(result.testGeneration.status,'incomplete') || ...
            strcmp(result.replay.status,'incomplete') || strcmp(result.logic.status,'incomplete')
        result.status='incomplete';
    end
end
% Requirement-oriented reachability complements structural coverage. The
% generated observer has no state machine and never supplies handwritten inputs.
if strcmp(model,'eva_power_manager') || ...
        ~isempty(find_system(model,'SearchDepth',1,'BlockType','Outport','Name','safety_state'))
    try
        if strcmp(model,'eva_power_manager')
            result.acceptance=run_power_acceptance_objectives(model,fullfile(directory,'acceptance'));
        else
            result.acceptance=run_acceptance_objectives(model,fullfile(directory,'acceptance'));
        end
        if ~strcmp(result.acceptance.status,'passed') && ~strcmp(result.status,'failed')
            result.status='incomplete';
        end
    catch exception
        result.acceptance=struct('status','failed', ...
            'error',getReport(exception,'extended','hyperlinks','off'));
        result.status='failed';
        fprintf('ACCEPTANCE_ERROR %s\n',exception.message);
    end
end
save(fullfile(directory,'results.mat'),'result');
fid=fopen(fullfile(directory,'results.json'),'w'); assert(fid>=0,'Cannot write SLDV summary');
cleanup=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(result,PrettyPrint=true));
end

function text=objectiveText(data,o)
% Objective description and the model object it belongs to, for the summary.
objective=data.Objectives(o); text=char(string(objective.descr));
if isfield(objective,'modelObjectIdx') && ~isempty(objective.modelObjectIdx)
    item=data.ModelObjects(objective.modelObjectIdx);
    text=sprintf('%s (%s)',text,regexprep(char(string(item.descr)),'\s+',' '));
end
end

function counts=objectiveCounts(objectives)
states=string({objectives.status}); names=unique(states);
counts=repmat(struct('status','','count',0),numel(names),1);
for k=1:numel(names), counts(k)=struct('status',char(names(k)),'count',nnz(states==names(k))); end
end
