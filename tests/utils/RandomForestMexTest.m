classdef RandomForestMexTest < matlab.unittest.TestCase
    % RANDOMFORESTMEXTEST - the MEX pair behind classRF_train / classRF_predict works.
    %
    % Membrane detection uses these functions. The MEX files link a Fortran object
    % (RF_Class_C/src/rfsub.f), so a file that compiles can still fail to load or give wrong
    % votes on another system. The test trains a small forest on two clearly separated classes
    % with the option set of controllers.MembranePixClassifier. It is skipped where the MEX files
    % are not compiled.

    methods (TestClassSetup)
        function addPaths(testCase)
            testCase.applyFixture(mibtest.fixtures.MibPathFixture);
            mibFolder = fileparts(which('mib3'));
            classifierFolder = fullfile(mibFolder, 'external', 'RandomForest', 'RF_Class_C');
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(classifierFolder));
            for mexName = {'mexClassRF_train', 'mexClassRF_predict'}
                testCase.assumeTrue(isfile(fullfile(classifierFolder, [mexName{1} '.' mexext])), ...
                    [mexName{1} ' is not compiled for this platform']);
            end
        end
    end

    methods (Test, TestTags = {'Unit'})
        function separatedClassesAreRecognized(testCase)
            stream = RandStream('mt19937ar', 'Seed', 1);
            noSamples = 200;
            labels = [ones(noSamples, 1); 2*ones(noSamples, 1)];
            trainFeatures = randn(stream, 2*noSamples, 6) + 5*(labels == 2);
            testFeatures = randn(stream, 2*noSamples, 6) + 5*(labels == 2);

            forestOptions.sampsize = [100 100];
            noTrees = 50;
            forest = classRF_train(trainFeatures, labels, noTrees, 2, forestOptions);
            [predictedLabels, votes] = classRF_predict(testFeatures, forest);

            testCase.verifyGreaterThan(mean(predictedLabels(:) == labels), 0.98);
            testCase.verifySize(votes, [2*noSamples, 2]);
            testCase.verifyEqual(sum(votes, 2), noTrees*ones(2*noSamples, 1));
        end
    end
end
