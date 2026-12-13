function result=run_native_acceptance_goals(model,directory,expectedNames,goals)
%RUN_NATIVE_ACCEPTANCE_GOALS Observe I/O/history; native SLDV supplies stimuli.
% Goals are reachability predicates, never a second transition implementation.
% An observation is a pair {key, value}: key == value; a key ending in '~'
% asks key ~= value (for example a 12 V command that is not ON).
mkdir(directory);harness='eva_acceptance_objectives';
assert(~bdIsLoaded(harness),'Acceptance harness already loaded');
cleanup=onCleanup(@()closeHarness(harness)); %#ok<NASGU>
new_system(harness);load_system('sldvlib');
set_param(harness,'SolverType','Fixed-step','Solver','FixedStepDiscrete', ...
 'FixedStep','0.01','StopTime','1','AlgebraicLoopMsg','error');
% A model reference needs the parent on the same hardware as the SUT.
set_param(harness,'ProdHWDeviceType',get_param(model,'ProdHWDeviceType'), ...
 'ProdEqTarget',get_param(model,'ProdEqTarget'));
add_block('simulink/Ports & Subsystems/Model',[harness '/SUT'], ...
 'ModelName',model,'SimulationMode','Normal','Position',[400 100 800 1200]);
inports=orderedPorts(model,'Inport');
actualNames=cellfun(@(p)get_param(p,'Name'),inports,'UniformOutput',false);
assert(isequal(actualNames(:),expectedNames(:)),'Unexpected model input contract (see docs/FSM.md)');
signals=containers.Map;types=containers.Map;
for k=1:numel(inports)
 name=actualNames{k};type=get_param(inports{k},'OutDataTypeStr');
 add_block('simulink/Sources/In1',[harness '/' name],'Port',num2str(k), ...
  'OutDataTypeStr',type,'Position',[20 60*k 50 60*k+20]);
 add_line(harness,[name '/1'],sprintf('SUT/%d',k),'autorouting','on');
 signals(['in_' name])=[name '/1'];types(['in_' name])=type;
end
outports=orderedPorts(model,'Outport');
for k=1:numel(outports)
 name=get_param(outports{k},'Name');type=get_param(outports{k},'OutDataTypeStr');
 signals(['out_' name])=sprintf('SUT/%d',k);types(['out_' name])=type;
 add_block('simulink/Sinks/Terminator',[harness '/' name '_end']);
 add_line(harness,sprintf('SUT/%d',k),[name '_end/1'],'autorouting','on');
end
comparisons=containers.Map;constants=containers.Map;
for k=1:numel(goals)
 pairs=goals(k).observations;allTerms=sprintf('goal_%03d_all',k);
 add_block('simulink/Logic and Bit Operations/Logical Operator',[harness '/' allTerms], ...
  'Operator','AND','Inputs',num2str(size(pairs,1)),'OutDataTypeStr','boolean');
 for j=1:size(pairs,1)
  key=pairs{j,1};value=pairs{j,2};operator='==';relation='eq';
  if endsWith(key,'~'),key=key(1:end-1);operator='~=';relation='ne';end
  comparisonKey=sprintf('%s_%s_%d',key,relation,value);
  if ~isKey(comparisons,comparisonKey)
   [source,~]=observation(key);
   castName=['cast_' key];
   if getSimulinkBlockHandle([harness '/' castName])==-1
    add_block('simulink/Signal Attributes/Data Type Conversion',[harness '/' castName], ...
     'OutDataTypeStr','double');
    add_line(harness,source,[castName '/1'],'autorouting','on');
   end
   constantName=sprintf('value_%d',value);
   if ~isKey(constants,constantName)
    add_block('simulink/Sources/Constant',[harness '/' constantName], ...
     'Value',num2str(value),'OutDataTypeStr','double');
    constants(constantName)=[constantName '/1'];
   end
   add_block('simulink/Logic and Bit Operations/Relational Operator', ...
    [harness '/' comparisonKey],'Operator',operator);
   add_line(harness,[castName '/1'],[comparisonKey '/1'],'autorouting','on');
   add_line(harness,constants(constantName),[comparisonKey '/2'],'autorouting','on');
   comparisons(comparisonKey)=[comparisonKey '/1'];
  end
  add_line(harness,comparisons(comparisonKey),sprintf('%s/%d',allTerms,j),'autorouting','on');
 end
 name=goals(k).name;
 add_block('sldvlib/Objectives and Constraints/Test Objective',[harness '/' name],'intervals','1');
 add_block('simulink/Sinks/Terminator',[harness '/' name '_end']);
 add_line(harness,[allTerms '/1'],[name '/1'],'autorouting','on');
 add_line(harness,[name '/1'],[name '_end/1'],'autorouting','on');
end
save_system(harness,fullfile(directory,[harness '.slx']));
save(fullfile(directory,'objectives.mat'),'goals');writeJson(fullfile(directory,'objectives.json'),goals);
options=sldvoptions;options.Mode='TestGeneration';options.ModelCoverageObjectives='None';
options.MaxProcessTime=300;options.SaveReport='on';options.DisplayReport='off';
options.SaveHarnessModel='on';options.OutputDir=fullfile(directory,'test_generation');
[processStatus,files]=sldvrun(harness,options,false);
assert(processStatus==1,'Native acceptance generation did not complete');
loaded=load(files.DataFile);data=loaded.sldvData;
% SLDV lists objectives in its own order (by block name), not in goal
% order: match each goal to its Test Objective block by exact name.
blocks=arrayfun(@(o)char(data.ModelObjects(o.modelObjectIdx).descr),data.Objectives,'UniformOutput',false);
objectives=repmat(struct('name','','status','','type',''),1,numel(goals));
for k=1:numel(goals)
 match=find(strcmp(blocks,goals(k).name));
 assert(isscalar(match),'Expected one objective for goal %s, found %d',goals(k).name,numel(match));
 objectives(k)=struct('name',goals(k).name,'status',data.Objectives(match).status, ...
  'type',data.Objectives(match).type);
end
result=struct('status','passed','model',model,'harness',harness, ...
 'goalCount',numel(goals),'testCount',numel(data.TestCases),'files',files, ...
 'objectives',objectives,'goals',goals);
if any(~strcmp({objectives.status},'Satisfied')),result.status='incomplete';end
assert(numel(data.Objectives)==numel(goals),'Unexpected number of native acceptance objectives');
for k=find(~strcmp({objectives.status},'Satisfied'))
 fprintf('ACCEPTANCE_GOAL %s %s %s\n',model,objectives(k).name,objectives(k).status);
end
replay=sldvruntestopts;replay.coverageEnabled=true;replay.fastRestart=false;
[~,coverage]=sldvruntest(harness,files.DataFile,replay);
cvhtml(fullfile(directory,'coverage'),coverage);cvsave(fullfile(directory,'coverage'),coverage);
save(fullfile(directory,'results.mat'),'result');writeJson(fullfile(directory,'results.json'),result);
fprintf('ACCEPTANCE %s status=%s goals=%d tests=%d\n',model,result.status,numel(goals),result.testCount);

 function [signal,type]=observation(key)
  if isKey(signals,key),signal=signals(key);type=types(key);return;end
  if strcmp(key,'first_sample')
   add_block('simulink/Sources/Constant',[harness '/first_sample_zero'], ...
    'Value','0','OutDataTypeStr','uint8');
   source='first_sample_zero/1';type='uint8';initial='1';
  elseif startsWith(key,'prev_')
   % The previous value is taken after the cast to double, so a delay of an
   % enumerated signal needs no literal of its type (codes as in the goals).
   base=key(6:end);[source,~]=observation(base);castName=['cast_' base];
   if getSimulinkBlockHandle([harness '/' castName])==-1
    add_block('simulink/Signal Attributes/Data Type Conversion',[harness '/' castName], ...
     'OutDataTypeStr','double');
    add_line(harness,source,[castName '/1'],'autorouting','on');
   end
   source=[castName '/1'];type='double';initial='0';
  else,error('Unknown acceptance observation: %s',key);
  end
  add_block('simulink/Discrete/Unit Delay',[harness '/' key], ...
   'InitialCondition',initial,'SampleTime','0.01');
  % Unit Delay inherits its type from the connected source; it does not
  % expose the OutDataTypeStr parameter used by ports/conversion blocks.
  add_line(harness,source,[key '/1'],'autorouting','on');
  signal=[key '/1'];signals(key)=signal;types(key)=type;
 end
end
function ports=orderedPorts(model,type)
ports=find_system(model,'SearchDepth',1,'BlockType',type);
[~,order]=sort(cellfun(@(p)str2double(get_param(p,'Port')),ports));ports=ports(order);
end
function closeHarness(name)
if bdIsLoaded(name),close_system(name,0);end
end
function writeJson(file,value)
fid=fopen(file,'w');assert(fid>=0,'Cannot write %s',file);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value,PrettyPrint=true));
end
