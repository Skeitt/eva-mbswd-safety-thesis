function result = run_sil(hierarchy, directory, sldvDataFile)
%RUN_SIL Back-to-back MIL vs top-model SIL on the same stimuli, with code coverage.
%   The generated C++ (Embedded Coder, configured by build_model) is
%   compiled for the host and executed in place of the model; see run_xil
%   for the stimuli, the comparison and the code coverage.
result = run_xil(hierarchy, directory, sldvDataFile, 'sil');
end
