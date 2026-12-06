
clc; clear; close all;

% Step 1: Import audio interactively
[filename, pathname] = uigetfile({'*.wav;*.mp3;*.flac;*.mp4;*.mov','Audio/Video Files'});


if isequal(filename, 0)
    error('No file selected.');   %show error if no file selected
end

filepath = fullfile(pathname, filename);

[x, Fs] = audioread(filepath);     % Read audio
info = audioinfo(filepath);        % data


fprintf('File: %s\n', filename);
fprintf('Sample rate: %d Hz\n', Fs);
fprintf('Channels: %d\n', size(x,2));
fprintf('Duration: %.2f s\n', length(x)/Fs);


%  Convert to mono 
if size(x,2) == 1
    x_mono = x;              % already mono
else
    x_mono = mean(x, 2);     % average left and right channels
end

% Normalize to -1 to +1
x_mono = x_mono / max(abs(x_mono));

fprintf('Converted to mono. Samples: %d\n', length(x_mono));


% amplitude envelope
windowSize = round(0.03 * Fs);     % 30 ms window 
env = movmean(abs(x_mono), windowSize); 




% Find peaks in the envelope (note candidates)

minPeakHeight = 0.4 * max(env);             % only count peaks above this level
minPeakDistance = round(0.9 * Fs);     % minimum 100 ms between peaks

%we can change these values as per the input data
%we will have to tweak them for good results


[peakValues, peakLocations] = findpeaks(env, ...
    'MinPeakHeight', minPeakHeight, ...
    'MinPeakDistance', minPeakDistance);

noteTimes = peakLocations / Fs;       % convert sample index - seconds

fprintf('Detected %d possible notes\n', length(noteTimes));

figure;
plot(env); hold on;
plot(peakLocations, peakValues, 'rO');  
title('Envelope with Detected Peaks');
hold off;

% --- Step 5 (simple, clear) : estimate pitch and map to open string ---
% Open string list
stringNames = {'E2','A2','D3','G3','B3','E4'};
stringFreqs = [82.41, 110.00, 146.83, 196.00, 246.94, 329.63];

% Parameters you can change simply:
windowSec = 0.20;      % length of analysis window around each peak (seconds)
minF = 70;             % lowest plausible guitar fundamental (Hz)
maxF = 400;            % highest plausible guitar fundamental (Hz)
energySkip = 1e-7;     % if frame energy < this, skip (quiet)

halfSamples = round(windowSec * Fs / 2);
usePitchFunc = exist('pitch','file') == 2;   % true if Audio Toolbox pitch() exists

numPeaks = length(peakLocations);
noteFreqs = nan(numPeaks,1);
noteNames = repmat({'unknown'}, numPeaks,1);

for i = 1:numPeaks
    idx = peakLocations(i);                       % sample index (center of interest)
    startIdx = max(1, idx - halfSamples);
    endIdx   = min(length(x_mono), idx + halfSamples);
    frame = x_mono(startIdx:endIdx);              % audio around the peak

    % 1) quick energy check - skip if too quiet
    frameEnergy = mean(frame.^2);
    if frameEnergy < energySkip
        fprintf('%2d) Time %.2fs -> frame too quiet (skipped)\n', i, idx/Fs);
        continue;
    end

    % 2) try pitch() if available
    f0 = NaN;
    if usePitchFunc
        % wrap in try in case pitch() errors for short frames
        try
            p = pitch(frame, Fs, 'Range', [minF maxF]);
            if ~isempty(p)
                % pitch may return multiple values; take median non-NaN
                p = p(~isnan(p));
                if ~isempty(p)
                    f0 = median(p);
                end
            end
        catch
            f0 = NaN;
        end
    end

    % 3) fallback: autocorrelation if pitch() unavailable or failed
    if isnan(f0)
        % window the frame to reduce edge effects
        w = hann(length(frame));
        framew = frame .* w;

        % autocorrelation (positive lags only)
        ac = xcorr(framew);
        acPos = ac( floor(length(ac)/2) + 1 : end );

        % convert frequency range to lag range
        maxLag = floor(Fs / minF);   % biggest lag (slowest F0)
        minLag = ceil(Fs / maxF);    % smallest lag (fastest F0)
        % ensure lags within acPos length
        minLag = max(1, minLag);
        maxLag = min(length(acPos), maxLag);

        if minLag <= maxLag
            [~, relIdx] = max(acPos(minLag:maxLag));
            lag = minLag + relIdx - 1;
            if lag > 0
                f0_est = Fs / lag;
                % sanity: require correlation peak not extremely small
                if acPos(lag) > 1e-6
                    f0 = f0_est;
                else
                    f0 = NaN;
                end
            end
        else
            f0 = NaN;
        end
    end

    % 4) map f0 to nearest open string (if valid)
    if ~isnan(f0) && f0 > 0
        noteFreqs(i) = f0;
        [~, imin] = min(abs(stringFreqs - f0));
        noteNames{i} = stringNames{imin};
        fprintf('%2d) Time %.2fs -> f = %6.1f Hz -> %s\n', i, idx/Fs, f0, noteNames{i});
    else
        fprintf('%2d) Time %.2fs -> f = N/A -> %s\n', i, idx/Fs, noteNames{i});
    end
end




% --- Simple Graphical Display ---
figure;
t = (0:length(env)-1) / Fs;

plot(t, env, 'LineWidth', 1.5); 
hold on;

% mark detected peaks
scatter(peakLocations/Fs, env(peakLocations), 40, 'r', 'filled');

% add note labels above peaks
for i = 1:length(noteNames)
    text(peakLocations(i)/Fs, env(peakLocations(i)) + 0.02, noteNames{i}, ...
        'HorizontalAlignment','center', 'FontSize',20);
end

xlabel('Time (s)');
ylabel('Envelope');
title('Detected Notes (Envelope + Peaks)');
ylim([0 1])
grid on;
hold off;
