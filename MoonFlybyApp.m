function MoonFlybyApp
%MOONFLYBYAPP  Lunar free-return mission planner GUI  (MCEN 1030 final project)
%   Anthony DeLuca, Iain Burkhardt, Gabe Dozois
%
%   RUN:   >> MoonFlybyApp
%
%   This ONE file contains everything (no other project files needed). It
%   merges the team's pieces:
%     launch_site_selector.m          -> launch-site dropdown + lat/lon fields
%     ParkingOrbit.m                  -> orbit plane through the site at launch
%     PositionFetch / EphemCache /
%       MoonEphem.m                   -> JPL Horizons Moon data, cached to disk
%     MoonFlyby.m                     -> grid search + Newton targeting
%     PlotEarthMoon / AnimateEarthMoon-> heliocentric context + year animation
%
%   INPUTS (left panel, per the README):
%     1 launch date & time (UT)        5 target lunar flyby altitude
%     2 launch site (lat/lon)          6 target return perigee altitude
%     3 parking orbit altitude         7 max mission duration (days + hours)
%     4 parking orbit inclination
%
%   OUTPUTS:
%     Summary tab ...... time of flight (d/h), PASS/FAIL vs targets + time
%                        limit, return perigee altitude & time, TLI dv, etc.
%     Figure tabs ...... inertial 3-D, rotating frame (figure 8), distance
%                        from Earth, lunar altitude (flyby zoom), Moon-
%                        centered flyby, near-Earth legs, heliocentric
%     Animation tab .... play the mission; export to video
%     Validation tab ... comparison against Artemis II
%     Files (optional).. trajectory .csv (t, x y z, vx vy vz each step),
%                        summary .json, every figure as .png
%
%   HOW THE LAUNCH TIME IS HANDLED ("Launch timing" dropdown)
%     Auto launch window (recommended): starting at the date/time you
%       enter, the app searches the next 24 h for the moment the parking-
%       orbit plane over your site contains the Moon's arrival direction
%       (a real lunar launch window), then re-iterates once the actual
%       flyby time is known.
%     Fixed launch time: launches exactly when you say. If the Moon is
%       far out of that orbit plane there is no free return; you'll get FAIL.
%     Moon plane (ignore site): the original MoonFlyby.m approach; the
%       transfer lies in the Moon's orbit plane, site/inclination unused.
%
%   MODEL: point-mass Earth + point-mass Moon (Horizons ephemeris, splined),
%   impulsive TLI from a circular parking orbit, no Sun/J2/drag, no mid-
%   course corrections (same simplifications listed in the README).
%
%   REQUIREMENTS: MATLAB R2020b or newer, base MATLAB only. Internet on the
%   first run of a date range; Horizons data is cached in ./ephem_cache.
%   A grid search + Newton solve typically takes 1-4 minutes.

%% ======================= constants & reference data =====================
C.muE = 398600.4418;   % Earth GM  [km^3/s^2]
C.muM = 4902.800066;   % Moon GM   [km^3/s^2]
C.Re  = 6378.137;      % Earth radius [km]
C.Rm  = 1737.4;        % Moon radius  [km]
DAY   = 86400;

% Launch site database (from launch_site_selector.m)
sites = {
    'Kennedy Space Center (KSC), Florida',                 28.6084,  -80.6043
    'Cape Canaveral Space Launch Complex, Florida',        28.5619,  -80.5772
    'Vandenberg Space Force Base, California',             34.6321, -120.6108
    'Wallops Flight Facility, Virginia',                   37.8337,  -75.4879
    'Kodiak Launch Complex (Pacific Spaceport), Alaska',   57.4352, -152.3398
    'SpaceX Starbase, Texas',                              25.9972,  -97.1560
    'Blue Origin Launch Site, Texas',                      31.4228, -104.7580
    'Spaceport America, New Mexico',                       32.9904, -106.9750
    'Mojave Air and Space Port, California',               35.0594, -118.1517 };
customSite = 'Custom (type lat/lon below)';

ART = artemisReference();   % Artemis II numbers for the Validation tab

% Shared state (nested functions below read/write these)
S           = [];       % results of the last run
anim        = struct('F', [], 'tf', [], 'h', []);
animK       = 1;
animPlaying = false;
AX   = struct();        % axes handle for each figure tab
PLOT = struct();        % plotting function for each figure tab

%% ============================ build the window ==========================
fig = uifigure('Name', 'Lunar Free-Return Mission Planner  (MCEN 1030)', ...
               'Position', [40 40 1500 880]);
mainG = uigridlayout(fig, [1 2]);
mainG.ColumnWidth = {370, '1x'};

% ------------------------------ input panel ------------------------------
inPanel = uipanel(mainG, 'Title', 'Mission inputs', 'FontWeight', 'bold');
gIn = uigridlayout(inPanel, [25 2]);
gIn.ColumnWidth = {150, '1x'};
gIn.RowHeight   = [repmat({24}, 1, 23), {40}, {30}];
gIn.RowSpacing  = 6;
try gIn.Scrollable = 'on'; catch, end

rowN = 1;  addHeader('LAUNCH', rowN);

rowN = 2;  addLabel('Launch date (UT)', rowN);
dpDate = uidatepicker(gIn, 'Value', datetime(2027,1,1), 'DisplayFormat', 'yyyy-MM-dd');
place(dpDate, rowN);

rowN = 3;  addLabel('Launch time UT (hh : mm)', rowN);
gTime = uigridlayout(gIn, [1 3]); gTime.Padding = [0 0 0 0];
gTime.ColumnWidth = {'1x', 10, '1x'}; gTime.ColumnSpacing = 2; place(gTime, rowN);
spHour = uispinner(gTime, 'Limits', [0 23], 'Value', 0, 'RoundFractionalValues', 'on');
uilabel(gTime, 'Text', ':', 'HorizontalAlignment', 'center');
spMin  = uispinner(gTime, 'Limits', [0 59], 'Value', 0, 'RoundFractionalValues', 'on');

rowN = 4;  addLabel('Launch timing', rowN);
ddMode = uidropdown(gIn, ...
    'Items', {'Auto launch window', 'Fixed launch time', 'Moon plane (ignore site)'}, ...
    'ItemsData', {'auto', 'fixed', 'moonplane'}, 'Value', 'auto');
place(ddMode, rowN);

rowN = 5;  addLabel('Launch site', rowN);
ddSite = uidropdown(gIn, 'Items', [sites(:,1)', {customSite}], 'Value', sites{1,1});
place(ddSite, rowN);

rowN = 6;  addLabel('Latitude (deg, +N)', rowN);
efLat = uieditfield(gIn, 'numeric', 'Limits', [-90 90], 'Value', sites{1,2}, ...
                    'ValueDisplayFormat', '%.4f');
place(efLat, rowN);

rowN = 7;  addLabel('Longitude (deg, +E / -W)', rowN);
efLon = uieditfield(gIn, 'numeric', 'Limits', [-180 180], 'Value', sites{1,3}, ...
                    'ValueDisplayFormat', '%.4f');
place(efLon, rowN);

rowN = 8;  addHeader('PARKING ORBIT', rowN);

rowN = 9;  addLabel('Altitude (km)', rowN);
efPark = uieditfield(gIn, 'numeric', 'Limits', [120 2000], 'Value', 185);
place(efPark, rowN);

rowN = 10; addLabel('Inclination (deg)', rowN);
gInc = uigridlayout(gIn, [1 2]); gInc.Padding = [0 0 0 0];
gInc.ColumnWidth = {'1x', 95}; gInc.ColumnSpacing = 4; place(gInc, rowN);
efInc = uieditfield(gInc, 'numeric', 'Limits', [0 180], 'Value', abs(sites{1,2}), ...
                    'ValueDisplayFormat', '%.4f', 'Enable', 'off');
cbIncAuto = uicheckbox(gInc, 'Text', '= |latitude|', 'Value', true);

rowN = 11; addLabel('Pass over site', rowN);
ddPass = uidropdown(gIn, 'Items', {'ascending', 'descending'}, 'Value', 'ascending');
place(ddPass, rowN);

rowN = 12; addLabel('Min. coast before TLI (revs)', rowN);
efRevs = uieditfield(gIn, 'numeric', 'Limits', [0 5], 'Value', 1);
place(efRevs, rowN);

rowN = 13; addHeader('TARGETS', rowN);

rowN = 14; addLabel('Lunar flyby altitude (km)', rowN);
efPeri = uieditfield(gIn, 'numeric', 'Limits', [10 20000], 'Value', 100);
place(efPeri, rowN);

rowN = 15; addLabel('Return perigee alt. (km)', rowN);
efEntry = uieditfield(gIn, 'numeric', 'Limits', [0 2000], 'Value', 60);
place(efEntry, rowN);

rowN = 16; addLabel('Max duration (days, hours)', rowN);
gDur = uigridlayout(gIn, [1 2]); gDur.Padding = [0 0 0 0];
gDur.ColumnSpacing = 4; place(gDur, rowN);
spDays  = uispinner(gDur, 'Limits', [3 30], 'Value', 10, 'RoundFractionalValues', 'on');
spHours = uispinner(gDur, 'Limits', [0 23], 'Value', 0,  'RoundFractionalValues', 'on');

rowN = 17; addLabel('Pass/fail tolerance (km)', rowN);
efTol = uieditfield(gIn, 'numeric', 'Limits', [0.01 1000], 'Value', 5);
place(efTol, rowN);

rowN = 18; addHeader('OPTIONS', rowN);

rowN = 19;
cbAll = uicheckbox(gIn, 'Text', 'Try all candidates, keep lowest delta-v (slower)', 'Value', false);
cbAll.Layout.Row = rowN; cbAll.Layout.Column = [1 2];

rowN = 20;
cbHelio = uicheckbox(gIn, 'Text', 'Fetch heliocentric context (Earth/Moon around Sun)', 'Value', true);
cbHelio.Layout.Row = rowN; cbHelio.Layout.Column = [1 2];

rowN = 21;
cbSave = uicheckbox(gIn, 'Text', 'Save outputs (.csv, .json, .png)', 'Value', true);
cbSave.Layout.Row = rowN; cbSave.Layout.Column = [1 2];

rowN = 22; addLabel('Output folder', rowN);
gOut = uigridlayout(gIn, [1 2]); gOut.Padding = [0 0 0 0];
gOut.ColumnWidth = {'1x', 30}; gOut.ColumnSpacing = 4; place(gOut, rowN);
efOut = uieditfield(gOut, 'text', 'Value', fullfile(pwd, 'mission_outputs'));
uibutton(gOut, 'Text', '...', 'ButtonPushedFcn', @onBrowse);

rowN = 23;
btnPreset = uibutton(gIn, 'Text', 'Load Artemis II preset', 'ButtonPushedFcn', @onPreset);
btnPreset.Layout.Row = rowN; btnPreset.Layout.Column = 1;
btnYear = uibutton(gIn, 'Text', 'Year-long Earth-Moon animation', 'ButtonPushedFcn', @onYearAnim);
btnYear.Layout.Row = rowN; btnYear.Layout.Column = 2;

rowN = 24;
btnRun = uibutton(gIn, 'Text', 'RUN MISSION', 'FontSize', 16, 'FontWeight', 'bold', ...
                  'BackgroundColor', [0.10 0.45 0.80], 'FontColor', 'w', ...
                  'ButtonPushedFcn', @onRun);
btnRun.Layout.Row = rowN; btnRun.Layout.Column = [1 2];

% callbacks for the site / inclination widgets
ddSite.ValueChangedFcn    = @onSiteChanged;
efLat.ValueChangedFcn     = @onLatLonEdited;
efLon.ValueChangedFcn     = @onLatLonEdited;
cbIncAuto.ValueChangedFcn = @(~,~) syncInclination();

% ------------------------------- output tabs -----------------------------
tg = uitabgroup(mainG);

% Summary tab
tSum = uitab(tg, 'Title', 'Summary');
gSum = uigridlayout(tSum, [3 1]); gSum.RowHeight = {48, '1x', 170};
lblVerdict = uilabel(gSum, 'Text', 'Set the inputs and press RUN MISSION', ...
    'FontSize', 22, 'FontWeight', 'bold', 'HorizontalAlignment', 'center');
taSummary = uitextarea(gSum, 'Editable', 'off', 'FontName', 'Courier New', 'FontSize', 13, ...
    'Value', introText());
taLog = uitextarea(gSum, 'Editable', 'off', 'FontName', 'Courier New', 'FontSize', 11, ...
    'Value', {'Log:'});

% Figure tabs (each has an "open in figure window" button for zoom/export)
makePlotTab('Inertial 3-D',       'inertial',  @plotInertial);
makePlotTab('Rotating frame',     'rotating',  @plotRotating);
makePlotTab('Distance from Earth','distance',  @plotDistance);
makePlotTab('Lunar altitude',     'lunaralt',  @plotLunarAlt);
makePlotTab('Flyby zoom',         'flyby',     @plotFlybyZoom);
makePlotTab('Near-Earth legs',    'nearearth', @plotNearEarth);

% Animation tab
tAnim = uitab(tg, 'Title', 'Animation');
gAnim = uigridlayout(tAnim, [2 1]); gAnim.RowHeight = {32, '1x'};
gCtl = uigridlayout(gAnim, [1 7]); gCtl.Padding = [0 0 0 0];
gCtl.ColumnWidth = {70, 70, 70, 50, 160, 140, '1x'};
uibutton(gCtl, 'Text', 'Play',    'ButtonPushedFcn', @onPlay);
uibutton(gCtl, 'Text', 'Pause',   'ButtonPushedFcn', @(~,~) stopAnim());
uibutton(gCtl, 'Text', 'Restart', 'ButtonPushedFcn', @onRestart);
uilabel(gCtl, 'Text', 'Speed', 'HorizontalAlignment', 'right');
slSpeed = uislider(gCtl, 'Limits', [1 10], 'Value', 3, 'MajorTicks', [1 5 10]);
uibutton(gCtl, 'Text', 'Export video...', 'ButtonPushedFcn', @onExportVideo);
lblAnimTime = uilabel(gCtl, 'Text', '', 'FontWeight', 'bold');
gAx = uigridlayout(gAnim, [1 2]); gAx.Padding = [0 0 0 0];
axAnimR = uiaxes(gAx);  axAnimI = uiaxes(gAx);

makePlotTab('Heliocentric',       'helio',     @plotHelio);

% Validation tab
tVal = uitab(tg, 'Title', 'Validation (Artemis II)');
gVal = uigridlayout(tVal, [3 1]); gVal.RowHeight = {40, 200, '1x'};
uilabel(gVal, 'Text', ['Sanity check: this run vs. NASA''s Artemis II. For a like-for-like ' ...
    'comparison press "Load Artemis II preset", then RUN MISSION.'], 'WordWrap', 'on');
tblVal = uitable(gVal, 'ColumnName', {'Metric', 'This run', 'Artemis II', 'Difference'}, ...
    'ColumnWidth', {300, 170, 170, 170}, 'RowName', {}, 'Data', cell(0, 4));
taVal = uitextarea(gVal, 'Editable', 'off', 'Value', validationNotes());

refreshAll();
logMsg('Ready. Defaults reproduce the original MoonFlyby.m targets (185/100/60 km).');

%% ===================== nested: UI helpers & callbacks ===================
    function addLabel(txt, r)
        lb = uilabel(gIn, 'Text', txt);
        lb.Layout.Row = r; lb.Layout.Column = 1;
    end

    function addHeader(txt, r)
        lb = uilabel(gIn, 'Text', txt, 'FontWeight', 'bold', 'FontColor', [0 0.3 0.6]);
        lb.Layout.Row = r; lb.Layout.Column = [1 2];
    end

    function place(h, r)
        h.Layout.Row = r; h.Layout.Column = 2;
    end

    function makePlotTab(title, key, fcn)
        tb = uitab(tg, 'Title', title);
        gg = uigridlayout(tb, [2 1]); gg.RowHeight = {28, '1x'};
        bt = uibutton(gg, 'Text', 'Open in figure window (zoom / save)', ...
                      'ButtonPushedFcn', @(~,~) popOut(key, title));
        bt.Layout.Row = 1;
        AX.(key)   = uiaxes(gg);
        PLOT.(key) = fcn;
    end

    function popOut(key, title)
        f = figure('Name', title, 'Position', [100 100 1100 760], 'Color', 'w');
        PLOT.(key)(axes(f), S);
    end

    function logMsg(s)
        ln = sprintf('[%s] %s', char(datetime('now', 'Format', 'HH:mm:ss')), s);
        taLog.Value = [taLog.Value; {ln}];
        try scroll(taLog, 'bottom'); catch, end
        fprintf('%s\n', ln);
        drawnow limitrate;
    end

    function onSiteChanged(~, ~)
        k = find(strcmp(sites(:,1), ddSite.Value));
        if ~isempty(k)
            efLat.Value = sites{k,2};
            efLon.Value = sites{k,3};
        end
        syncInclination();
    end

    function onLatLonEdited(~, ~)
        k = find(strcmp(sites(:,1), ddSite.Value));
        if ~isempty(k) && (efLat.Value ~= sites{k,2} || efLon.Value ~= sites{k,3})
            ddSite.Value = customSite;
        end
        syncInclination();
    end

    function syncInclination()
        if cbIncAuto.Value
            efInc.Value  = abs(efLat.Value);
            efInc.Enable = 'off';
        else
            efInc.Enable = 'on';
        end
    end

    function onBrowse(~, ~)
        d = uigetdir(efOut.Value, 'Choose output folder');
        figure(fig);
        if ischar(d), efOut.Value = d; end
    end

    function onPreset(~, ~)
        % Artemis II: launched 2026-04-01 22:35 UTC from KSC LC-39B
        dpDate.Value  = datetime(2026, 4, 1);
        spHour.Value  = 22;  spMin.Value = 35;
        ddMode.Value  = 'auto';
        ddSite.Value  = sites{1,1};  onSiteChanged();
        efPark.Value  = 185;
        cbIncAuto.Value = true; syncInclination();
        ddPass.Value  = 'ascending';
        efPeri.Value  = ART.flybyAlt_km;
        efEntry.Value = ART.entryAlt_km;
        spDays.Value  = 10; spHours.Value = 0;
        logMsg('Artemis II preset loaded (flyby 6,545 km, entry-interface perigee ~122 km, 10 days).');
    end

    function cfg = readInputs()
        cfg.tRef = dateshift(dpDate.Value, 'start', 'day') + ...
                   hours(spHour.Value) + minutes(spMin.Value);
        cfg.tRef.TimeZone = '';
        cfg.tRef.Format   = 'yyyy-MM-dd HH:mm:ss';
        cfg.mode      = ddMode.Value;
        cfg.site.name = ddSite.Value;
        cfg.site.lat  = efLat.Value;
        cfg.site.lon  = efLon.Value;
        cfg.parkAlt   = efPark.Value;
        cfg.inc       = efInc.Value;
        cfg.pass      = ddPass.Value;
        cfg.minRevs   = efRevs.Value;
        cfg.periAlt   = efPeri.Value;
        cfg.entryAlt  = efEntry.Value;
        cfg.maxDur_s  = spDays.Value*DAY + spHours.Value*3600;
        cfg.tol       = efTol.Value;
        cfg.searchAll = cbAll.Value;
        cfg.helio     = cbHelio.Value;
        cfg.save      = cbSave.Value;
        cfg.outDir    = efOut.Value;
        if ~strcmp(cfg.mode, 'moonplane')
            if cfg.inc + 1e-9 < abs(cfg.site.lat)
                error(['Inclination %.2f deg is below the site latitude %.2f deg: ' ...
                       'that orbit never passes over the site.'], cfg.inc, abs(cfg.site.lat));
            end
            if abs(abs(cfg.site.lat) - 90) < 1e-6
                error('Launch sites at the poles are not supported.');
            end
        end
    end

    function onRun(~, ~)
        stopAnim();
        try
            cfg = readInputs();
        catch ME
            uialert(fig, ME.message, 'Input error');  return;
        end
        Crun = C;
        Crun.parkR    = C.Re + cfg.parkAlt;
        Crun.periAlt  = cfg.periAlt;
        Crun.entryAlt = cfg.entryAlt;

        btnRun.Enable = 'off';
        dlg = uiprogressdlg(fig, 'Title', 'Solving free-return trajectory', ...
                            'Message', 'Starting...', 'Cancelable', 'on');
        prog = @(v, m) progUpdate(dlg, v, m);
        try
            logMsg(sprintf('RUN: %s UT, %s, mode=%s', char(cfg.tRef), cfg.site.name, cfg.mode));
            prog(0.01, 'Loading Moon ephemeris (JPL Horizons / cache)...');
            moon = loadMoon(cfg, @logMsg);

            core = solveMission(cfg, moon, Crun, prog, @logMsg);

            prog(0.93, 'Computing final high-accuracy trajectory...');
            res = buildResults(core, cfg, moon, Crun);

            if cfg.helio
                prog(0.95, 'Fetching heliocentric Earth/Moon positions...');
                try
                    res.helio = loadHelio(res, moon, @logMsg);
                catch MEh
                    logMsg(['Heliocentric fetch failed: ' MEh.message]);
                    res.helio = [];
                end
            else
                res.helio = [];
            end

            S = res;
            prog(0.97, 'Drawing figures...');
            refreshAll();

            if cfg.save
                prog(0.98, 'Saving outputs...');
                saveOutputs(cfg.outDir);
            end
            close(dlg);
            tg.SelectedTab = tSum;
        catch ME
            if isvalid(dlg), close(dlg); end
            if strcmp(ME.identifier, 'MoonFlyby:cancel')
                logMsg('Run cancelled.');
            else
                logMsg(['ERROR: ' ME.message]);
                uialert(fig, ME.message, 'Run failed');
            end
        end
        btnRun.Enable = 'on';
    end

    function saveOutputs(baseDir)
        runDir = fullfile(baseDir, ['run_' char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))]);
        if ~exist(runDir, 'dir'), mkdir(runDir); end

        % ---- trajectory CSV ----
        utc = S.launchUTC + seconds(S.t(:));
        utc.Format = 'yyyy-MM-dd''T''HH:mm:ss.SSS';
        T = table(S.t(:), cellstr(char(utc)), S.phase(:), ...
                  S.R(1,:)', S.R(2,:)', S.R(3,:)', S.V(1,:)', S.V(2,:)', S.V(3,:)', ...
                  S.dE(:), S.dM(:) - S.Rm, ...
                  'VariableNames', {'t_since_launch_s', 'utc', 'phase', ...
                  'x_km', 'y_km', 'z_km', 'vx_kms', 'vy_kms', 'vz_kms', ...
                  'dist_earth_center_km', 'alt_above_moon_km'});
        writetable(T, fullfile(runDir, 'trajectory_eci.csv'));

        % ---- summary JSON ----
        js = S.summary;
        try
            txt = jsonencode(js, 'PrettyPrint', true);
        catch
            txt = jsonencode(js);
        end
        fid = fopen(fullfile(runDir, 'mission_summary.json'), 'w');
        fprintf(fid, '%s', txt);  fclose(fid);

        % ---- figures ----
        keys = fieldnames(AX);
        for i = 1:numel(keys)
            try
                exportgraphics(AX.(keys{i}), fullfile(runDir, ['fig_' keys{i} '.png']), ...
                               'Resolution', 150);
            catch MEx
                logMsg(sprintf('Could not save %s.png: %s', keys{i}, MEx.message));
            end
        end
        S.runDir = runDir;
        logMsg(['Saved CSV, JSON and PNGs to ' runDir]);
    end

    function refreshAll()
        keys = fieldnames(AX);
        for i = 1:numel(keys)
            try
                PLOT.(keys{i})(AX.(keys{i}), S);
            catch MEp
                logMsg(sprintf('Plot "%s" failed: %s', keys{i}, MEp.message));
            end
        end
        updateSummary();
        updateValidation();
        setupAnim();
    end

    function updateSummary()
        if isempty(S)
            lblVerdict.Text = 'Set the inputs and press RUN MISSION';
            lblVerdict.FontColor = [0.2 0.2 0.2];
            return;
        end
        if S.pass
            lblVerdict.Text = 'MISSION PASS  -  all targets met within the time limit';
            lblVerdict.FontColor = [0 0.55 0.1];
        else
            lblVerdict.Text = 'MISSION FAIL  -  see checks below';
            lblVerdict.FontColor = [0.8 0 0];
        end
        taSummary.Value = S.summaryText;
    end

    function updateValidation()
        if isempty(S), tblVal.Data = cell(0, 4); return; end
        rows = {
          'Total time of flight (launch -> return)', fmtDH(S.tof), fmtDH(ART.met_s), fmtDHs(S.tof - ART.met_s)
          'Launch -> closest lunar approach',        fmtDH(S.tpm - S.tauL), fmtDH(ART.flybyMET_s), fmtDHs(S.tpm - S.tauL - ART.flybyMET_s)
          'Lunar flyby altitude (km)',               sprintf('%.0f', S.periAlt), sprintf('%.0f', ART.flybyAlt_km), pctDiff(S.periAlt, ART.flybyAlt_km)
          'Max distance from Earth (km)',            sprintf('%.0f', S.maxDist), sprintf('%.0f', ART.maxDist_km), pctDiff(S.maxDist, ART.maxDist_km)
          'Return perigee altitude (km)',            sprintf('%.1f', S.perigeeAlt), sprintf('~%.0f (entry interface)', ART.entryAlt_km), pctDiff(S.perigeeAlt, ART.entryAlt_km)
          'Lunar flyby side',                        S.side, 'far side', ternary(strcmp(S.side, 'far side'), 'match', 'different') };
        tblVal.Data = rows;
    end

    % --------------------------- animation ---------------------------
    function setupAnim()
        stopAnim();
        animK = 1;
        if isempty(S)
            cla(axAnimR); cla(axAnimI);
            emptyMsg(axAnimR); emptyMsg(axAnimI);
            lblAnimTime.Text = '';
            anim.F = [];
            return;
        end
        [anim.F, anim.tf] = animFrames(S, 900);
        anim.h = animInit(axAnimR, axAnimI, S);
        drawAnimFrame(1);
    end

    function drawAnimFrame(k)
        animDraw(anim.h, anim.F, k);
        lblAnimTime.Text = animLabel(S, anim.tf(k));
    end

    function onPlay(~, ~)
        if isempty(S) || isempty(anim.F) || animPlaying, return; end
        if animK >= size(anim.F, 1), animK = 1; end
        animPlaying = true;
        N = size(anim.F, 1);
        while animPlaying && isvalid(fig) && animK <= N
            drawAnimFrame(animK);
            drawnow limitrate;
            pause(0.02);
            animK = animK + round(slSpeed.Value);
        end
        if animK > N && isvalid(fig)
            animK = N;  drawAnimFrame(N);
        end
        animPlaying = false;
    end

    function onRestart(~, ~)
        stopAnim();
        if isempty(anim.F), return; end
        animK = 1; drawAnimFrame(1);
    end

    function stopAnim()
        animPlaying = false;
    end

    function onExportVideo(~, ~)
        if isempty(S), uialert(fig, 'Run a mission first.', 'Nothing to export'); return; end
        stopAnim();
        outDir = efOut.Value;
        if isfield(S, 'runDir') && exist(S.runDir, 'dir'), outDir = S.runDir; end
        if ~exist(outDir, 'dir'), mkdir(outDir); end
        dlg = uiprogressdlg(fig, 'Title', 'Exporting animation', 'Cancelable', 'on');
        try
            fileName = exportAnimationVideo(S, outDir, @(v) progUpdate(dlg, v, 'Writing frames...'));
            close(dlg);
            logMsg(['Animation saved: ' fileName]);
            uialert(fig, ['Saved ' fileName], 'Video exported', 'Icon', 'success');
        catch ME
            if isvalid(dlg), close(dlg); end
            if ~strcmp(ME.identifier, 'MoonFlyby:cancel')
                uialert(fig, ME.message, 'Export failed');
            end
        end
    end

    function onYearAnim(~, ~)
        yr = year(dpDate.Value);
        saveVid = cbSave.Value;
        dlg = uiprogressdlg(fig, 'Title', 'Earth-Moon year animation', ...
            'Message', sprintf('Fetching %d ephemeris (3 Horizons queries, cached afterwards)...', yr), ...
            'Indeterminate', 'on');
        try
            fileName = animateYear(yr, saveVid, efOut.Value, @logMsg, dlg);
            if ~isempty(fileName), logMsg(['Year animation saved: ' fileName]); end
        catch ME
            if isvalid(dlg), close(dlg); end
            uialert(fig, ME.message, 'Year animation failed');
        end
    end
end   % ====================== end of MoonFlybyApp ==========================


%% ========================================================================
%  EPHEMERIS: Horizons fetch (PositionFetch) + disk cache (EphemCache)
%  ========================================================================
function moon = loadMoon(cfg, logf)
% Moon wrt Earth center, ICRF, hourly, splined. Time variable "tau" is
% seconds after the ENTERED date/time cfg.tRef (launch may be later).
DAY = 86400;
spanDays = 1 + (cfg.minRevs + 2.5) * 0.07 + cfg.maxDur_s/DAY + 3;   % window + coast + flight + margin
tStart = cfg.tRef - days(1);
tStop  = cfg.tRef + days(ceil(spanDays));
T = ephemCache('301', '500@399', tStart, tStop, '1 h', logf);
jdRef = juliandate(cfg.tRef);
tsec  = (T.JD - jdRef) * DAY;
moon.pos   = spline(tsec', T.Position_km');
moon.vel   = spline(tsec', T.Velocity_kms');
moon.jdRef = jdRef;
moon.tauMax = tsec(end);
moon.T     = T;
end

function H = loadHelio(S, moon, logf)
% Earth and Moon relative to the Sun over the mission, for context plots.
DAY = 86400;
tA = dateshift(S.launchUTC, 'start', 'hour') - hours(1);
tB = dateshift(S.launchUTC + seconds(S.t(end)), 'start', 'hour') + hours(2);
E = ephemCache('399', '500@10', tA, tB, '1 h', logf);
M = ephemCache('301', '500@10', tA, tB, '1 h', logf);
tauE = (E.JD - moon.jdRef) * DAY;
H.earth = E.Position_km';                      % 3xN
H.moon  = M.Position_km';
H.earthAtSC = spline(tauE', E.Position_km', S.tau);   % Earth helio pos at spacecraft times
H.sc    = H.earthAtSC + S.R;
end

function T = ephemCache(body, center, tStart, tStop, step, logf)
% Cached wrapper around positionFetch. Reuses any cached file that covers
% the requested window at the same step size.
cacheDir = fullfile(fileparts(mfilename('fullpath')), 'ephem_cache');
if ~exist(cacheDir, 'dir'), mkdir(cacheDir); end
fmt = 'yyyy-MM-dd HH:mm:ss';
s1 = char(tStart, fmt);  s2 = char(tStop, fmt);
jd1 = juliandate(tStart); jd2 = juliandate(tStop);
tol = 0.002;   % days (~3 min): covers rounding and a TDB/UT label offset

files = dir(fullfile(cacheDir, 'ephem_*.mat'));
for k = 1:numel(files)
    f = fullfile(cacheDir, files(k).name);
    s = load(f, 'meta');
    if ~isfield(s, 'meta'), continue; end
    m = s.meta;
    if strcmp(m.body, body) && strcmp(m.center, center) && strcmp(m.step, step) && ...
       m.jdStart <= jd1 + tol && m.jdStop >= jd2 - tol
        L = load(f, 'T');  T = L.T;
        T = T(T.JD >= jd1 - tol & T.JD <= jd2 + tol, :);
        logf(sprintf('Ephemeris %s [%s] loaded from cache (%d rows)', body, center, height(T)));
        return;
    end
end

logf(sprintf('Fetching %s [%s] %s -> %s from JPL Horizons...', body, center, s1, s2));
try
    T = positionFetch(body, center, s1, s2, step);
catch err
    error(['Horizons request failed and no cached data covers this range ' ...
           '(check internet).\n%s'], err.message);
end
meta = struct('body', body, 'center', center, 'step', step, 'tStart', s1, 'tStop', s2, ...
              'jdStart', jd1, 'jdStop', jd2, 'fetched', char(datetime('now')));
key = regexprep(sprintf('ephem_%s_%s_%s_%s_%s', body, center, s1, s2, step), '[^A-Za-z0-9]', '_');
save(fullfile(cacheDir, [key '.mat']), 'T', 'meta');
logf(sprintf('  saved %d rows to cache', height(T)));
end

function T = positionFetch(body, center, tStart, tStop, step)
% PositionFetch.m (team version): vector ephemeris from NASA Horizons.
url = 'https://ssd.jpl.nasa.gov/api/horizons.api';
options = weboptions('Timeout', 60);
response = webread(url, options, ...
    'format', 'json', ...
    'COMMAND', ['''' body ''''], ...
    'OBJ_DATA', '''NO''', ...
    'MAKE_EPHEM', '''YES''', ...
    'EPHEM_TYPE', '''VECTORS''', ...
    'CENTER', ['''' center ''''], ...
    'START_TIME', ['''' tStart ''''], ...
    'STOP_TIME', ['''' tStop ''''], ...
    'STEP_SIZE', ['''' step ''''], ...
    'TIME_TYPE', '''UT''', ...
    'REF_SYSTEM', '''ICRF''', ...
    'REF_PLANE', '''FRAME''', ...
    'VEC_CORR', '''NONE''', ...
    'OUT_UNITS', '''KM-S''', ...
    'VEC_TABLE', '''2''', ...
    'VEC_LABELS', '''YES''', ...
    'CSV_FORMAT', '''NO''');
if ~isfield(response, 'result')
    error('Horizons response does not contain a result.');
end
blk = regexp(response.result, '\$\$SOE(.*?)\$\$EOE', 'tokens', 'once');
if isempty(blk)
    error('No ephemeris data found in Horizons response:\n%s', response.result);
end
blk = blk{1};
num = '([-+]?\d*\.?\d+(?:[Ee][-+]?\d+)?)';
jdTok = regexp(blk, [num '\s*=\s*A\.D\.'], 'tokens');
JD = cellfun(@(c) str2double(c{1}), jdTok)';
X  = grabAll(blk, '(?<![A-Z])X\s*=\s*', num);
Y  = grabAll(blk, '(?<![A-Z])Y\s*=\s*', num);
Z  = grabAll(blk, '(?<![A-Z])Z\s*=\s*', num);
VX = grabAll(blk, 'VX\s*=\s*', num);
VY = grabAll(blk, 'VY\s*=\s*', num);
VZ = grabAll(blk, 'VZ\s*=\s*', num);
n = numel(JD);
if n == 0, error('No valid Julian dates were extracted.'); end
if any([numel(X) numel(Y) numel(Z) numel(VX) numel(VY) numel(VZ)] ~= n)
    error('Inconsistent ephemeris data: vector lengths do not match.');
end
Position_km  = [X, Y, Z];
Velocity_kms = [VX, VY, VZ];
T = table(JD, Position_km, Velocity_kms);
end

function values = grabAll(text, label, num)
tok = regexp(text, [label num], 'tokens');
values = cellfun(@(c) str2double(c{1}), tok)';
end


%% ========================================================================
%  ORBIT GEOMETRY: parking-orbit plane through the site (ParkingOrbit.m)
%  ========================================================================
function fr = siteFrame(site, inc, pass, tRef, tauL)
% Orbit plane that passes over the site at launch time tRef + tauL.
% e1 = ascending node direction, e2 = 90 deg ahead in the plane, so a point
% at argument of latitude u is R*(cos(u)*e1 + sin(u)*e2)  (= circ_state).
lat = site.lat*pi/180;  lon = site.lon*pi/180;
jd    = juliandate(tRef + seconds(tauL));
theta = gmst_deg(jd)*pi/180 + lon;              % local sidereal angle of site
ratio = max(min(sin(lat)/max(sin(inc), eps), 1), -1);
u0 = asin(ratio);                               % ascending pass
if strcmpi(pass, 'descending'), u0 = pi - u0; end
delta = atan2(cos(inc)*sin(u0), cos(u0));
RAAN  = mod(theta - delta, 2*pi);
fr.e1   = [cos(RAAN); sin(RAAN); 0];
fr.nHat = [sin(RAAN)*sin(inc); -cos(RAAN)*sin(inc); cos(inc)];
fr.e2   = cross(fr.nHat, fr.e1);
fr.u0   = u0;  fr.RAAN = RAAN;  fr.inc = inc;  fr.tauL = tauL;
fr.siteHat = [cos(lat)*cos(theta); cos(lat)*sin(theta); sin(lat)];
end

function fr = moonPlaneFrame(moon, ta)
% Original MoonFlyby.m frame: transfer in the Moon's orbit plane.
rMa = ppval(moon.pos, ta);  vMa = ppval(moon.vel, ta);
nHat = cross(rMa, vMa);  nHat = nHat/norm(nHat);
rM0 = ppval(moon.pos, 0);
e1 = rM0 - nHat*dot(rM0, nHat);  e1 = e1/norm(e1);
e2 = cross(nHat, e1);
thA = atan2(dot(rMa, e2), dot(rMa, e1));
fr.e1 = e1(:); fr.e2 = e2(:); fr.nHat = nHat(:);
fr.phi0 = thA + pi;
fr.inc  = acos(max(min(nHat(3), 1), -1));
fr.RAAN = mod(atan2(nHat(1), -nHat(2)), 2*pi);
fr.siteHat = [];
end

function [tauL, msg] = findLaunchWindow(cfg, moon, ta)
% First time in the 24 h after the entered time when the parking-orbit plane
% over the site contains the Moon's direction at arrival (tau + ta).
DAY = 86400;
inc = cfg.inc*pi/180;
g = @(tau) planeDot(tau, cfg.site, inc, cfg.pass, cfg.tRef, moon, ta);
taus = 0:120:DAY;
f = arrayfun(g, taus);
k = find(f(1:end-1).*f(2:end) <= 0, 1);
if ~isempty(k)
    tauL = fzero(g, taus([k k+1]));
    msg = '';
else
    [fmin, k] = min(abs(f));
    tauL = taus(k);
    msg = sprintf(['No launch time in this 24 h puts the Moon in the orbit plane ' ...
                   '(Moon declination exceeds the %.1f deg inclination). Using the ' ...
                   'closest plane, %.1f deg off - raise inclination or try another date.'], ...
                   cfg.inc, asind(fmin));
end
end

function f = planeDot(tau, site, inc, pass, tRef, moon, ta)
fr = siteFrame(site, inc, pass, tRef, tau);
rM = ppval(moon.pos, tau + ta);
f  = dot(fr.nHat, rM)/norm(rM);
end

function c = burnCenter(fr, moon, tauArrive, cMin)
% Coast angle that puts the TLI burn opposite the Moon's arrival point,
% wrapped so the whole +/-45 deg grid stays after the minimum coast.
rMa = ppval(moon.pos, tauArrive);
thA = atan2(dot(rMa, fr.e2), dot(rMa, fr.e1));
uStar = thA + pi;
c = mod(uStar - fr.u0 - cMin - pi/4, 2*pi) + cMin + pi/4;
end

function g = gmst_deg(jd)
% IAU 1982 GMST (Vallado). Input Julian date (UT), output degrees 0-360.
Tc = (jd - 2451545.0)/36525;
g  = 280.46061837 + 360.98564736629*(jd - 2451545.0) + 0.000387933*Tc^2 - Tc^3/38710000;
g  = mod(g, 360);
end


%% ========================================================================
%  TARGETING: grid search + Newton (MoonFlyby.m), with launch-window loop
%  ========================================================================
function core = solveMission(cfg, moon, C, prog, logf)
DAY = 86400;
nPark = sqrt(C.muE/C.parkR^3);
cMin  = cfg.minRevs*2*pi;
core.windowMsg = '';

switch cfg.mode
    case 'moonplane'
        ta = 3*DAY;
        fr = moonPlaneFrame(moon, ta);
        fr.tauL = 0;
        fr.u0   = fr.phi0 - (cMin + pi/4);     % grid centre = phi0 after the min coast
        cCenter = cMin + pi/4;
        best = searchFrame(fr, cCenter, [], cfg, moon, C, @(v,m) prog(0.03 + 0.88*v, m), logf);
        core.nOuter = 1;

    otherwise   % 'auto' or 'fixed'
        ta = 3*DAY + (cMin + pi)/nPark;
        nOuter = 1 + 3*strcmp(cfg.mode, 'auto');
        best = [];  prevCenter = 0;
        for it = 1:nOuter
            if strcmp(cfg.mode, 'auto')
                [tauL, wmsg] = findLaunchWindow(cfg, moon, ta);
                if ~isempty(wmsg), logf(wmsg); end
                core.windowMsg = wmsg;
                logf(sprintf('Launch window (pass %d): %s UT', it, ...
                     char(cfg.tRef + seconds(tauL), 'yyyy-MM-dd HH:mm:ss')));
            else
                tauL = 0;
            end
            fr = siteFrame(cfg.site, cfg.inc*pi/180, cfg.pass, cfg.tRef, tauL);
            cCenter = burnCenter(fr, moon, tauL + ta, cMin);

            base = 0.03 + 0.88*(it-1)/nOuter;  span = 0.88/nOuter;
            if it == 1, span = 0.88*0.7; end            % first pass does the grid
            if it > 1,  base = 0.03 + 0.88*0.7 + 0.88*0.3*(it-2)/max(nOuter-1,1); span = 0.88*0.3/max(nOuter-1,1); end
            p = @(v, m) prog(base + span*v, sprintf('[pass %d] %s', it, m));

            seeds = [];
            if ~isempty(best)
                seeds = [cCenter + (best.x(1) - prevCenter), best.x(2)];
            end
            newBest = searchFrame(fr, cCenter, seeds, cfg, moon, C, p, logf);
            if ~newBest.ok && ~isempty(seeds)
                logf('Re-seeded Newton failed after plane update; re-running grid search.');
                newBest = searchFrame(fr, cCenter, [], cfg, moon, C, p, logf);
            end
            best = newBest;  prevCenter = cCenter;

            if ~strcmp(cfg.mode, 'auto'), break; end
            taNew = best.tpm - tauL;
            logf(sprintf('  flyby %.2f days after launch (plane was aimed at %.2f days)', ...
                 taNew/DAY, ta/DAY));
            if abs(taNew - ta) < 900 && best.ok, break; end
            ta = taNew;
        end
        core.nOuter = it;
end
core.fr = fr;
core.best = best;
end

function best = searchFrame(fr, cCenter, seeds, cfg, moon, C, prog, logf)
% Unknowns x = [coast angle after insertion (rad); TLI dv (km/s)].
DAY = 86400;
tauEnd = fr.tauL + cfg.maxDur_s + 2*DAY;

if isempty(seeds)
    cGrid  = cCenter + (-45:3:45)*pi/180;
    dvGrid = 3.02:0.01:3.24;
    nG = numel(cGrid)*numel(dvGrid);
    cand = zeros(nG, 3);  n = 0;
    for i = 1:numel(cGrid)
        for j = 1:numel(dvGrid)
            [y0, tau0] = tliState([cGrid(i); dvGrid(j)], fr, C);
            sol = flyTo(y0, tau0, tau0 + 5*DAY, 1e-7, 1200, moon, C);
            RM  = ppval(moon.pos, sol.x);
            n = n + 1;
            cand(n, :) = [min(vecnorm(sol.y(1:3,:) - RM)), cGrid(i), dvGrid(j)];
        end
        prog(0.6*n/nG, sprintf('Grid search: %d / %d trajectories (best miss %.0f km)', ...
             n, nG, min(cand(1:n,1))));
    end
    cand  = sortrows(cand, 1);
    logf(sprintf('Grid search done: best raw Moon miss distance %.0f km', cand(1,1)));
    seeds = cand(1:min(12, size(cand,1)), 2:3);
end

fun  = @(x) residual(x, fr, moon, C, tauEnd);
best = [];
for k = 1:size(seeds, 1)
    prog(0.6 + 0.4*(k-1)/size(seeds,1), sprintf('Newton refinement, candidate %d of %d...', ...
         k, size(seeds,1)));
    [x, ok, it] = newton2(fun, seeds(k,:).', [1e-6; 1e-8], [3*pi/180; 0.02], 1e-2);
    ev = evaluateX(x, fr, moon, C, tauEnd);
    ev.ok = ok;  ev.iter = it;
    ev.tof = ev.tpe - fr.tauL;
    ev.returned = ev.rpe < 1e5;
    ev.inTime = ev.returned && ev.tof <= cfg.maxDur_s;
    if ok
        logf(sprintf('  candidate %d: converged in %d it, dv %.1f m/s, TOF %.2f d%s', k, it, ...
             1000*x(2), ev.tof/DAY, ternary(ev.inTime, '', ' (over time limit)')));
    else
        logf(sprintf('  candidate %d: no convergence (|error| %.0f km)', k, ev.fnorm));
    end
    if isempty(best) || isBetter(ev, best), best = ev; end
    if ok && ev.inTime && ~cfg.searchAll, break; end
end
end

function tf = isBetter(a, b)
ra = rankOf(a);  rb = rankOf(b);
if ra ~= rb, tf = ra > rb; return; end
switch ra
    case 3,    tf = a.x(2) < b.x(2);      % valid & on time: lowest delta-v
    case 2,    tf = a.tof < b.tof;        % valid but late: shortest
    otherwise, tf = a.fnorm < b.fnorm;    % not converged: smallest error
end
end

function r = rankOf(e)
if e.ok && e.inTime, r = 3; elseif e.ok, r = 2; else, r = 1; end
end

function ev = evaluateX(x, fr, moon, C, tauEnd)
[y0, tau0] = tliState(x, fr, C);
sol = flyTo(y0, tau0, tauEnd, 1e-10, 1800, moon, C);
[rpm, tpm, rpe, tpe] = encounterMetrics(sol, moon);
ev.x = x;  ev.rpm = rpm;  ev.tpm = tpm;  ev.rpe = rpe;  ev.tpe = tpe;
ev.f = [rpm - (C.Rm + C.periAlt); rpe - (C.Re + C.entryAlt)];
ev.fnorm = norm(ev.f);
end

function f = residual(x, fr, moon, C, tauEnd)
ev = evaluateX(x, fr, moon, C, tauEnd);
f  = ev.f;
end

function [y0, tau0] = tliState(x, fr, C)
% Post-burn state at coast angle x(1) past insertion, speed = circular + x(2).
n  = sqrt(C.muE/C.parkR^3);
vc = sqrt(C.muE/C.parkR);
u  = fr.u0 + x(1);
r  = C.parkR*(cos(u)*fr.e1 + sin(u)*fr.e2);
v  = (vc + x(2))*(-sin(u)*fr.e1 + cos(u)*fr.e2);
y0 = [r; v];
tau0 = fr.tauL + x(1)/n;
end

function dy = eom(t, y, moon, C)
% Earth + Moon point masses, Earth-centred frame (with indirect term).
r  = y(1:3);
rm = ppval(moon.pos, t);
d  = rm - r;
a  = -C.muE*r/norm(r)^3 + C.muM*(d/norm(d)^3 - rm/norm(rm)^3);
dy = [y(4:6); a];
end

function [val, term, dirn] = stopEvents(t, y, moon, C)
r = y(1:3);
val  = [norm(r) - C.Re;                          % hit Earth
        norm(r - ppval(moon.pos, t)) - C.Rm;     % hit Moon
        norm(r) - 5e5];                          % escaped
term = [1; 1; 1];
dirn = [-1; -1; 1];
end

function sol = flyTo(y0, tau0, tauEnd, tol, maxStep, moon, C)
opts = odeset('RelTol', tol, 'AbsTol', [1e-6 1e-6 1e-6 1e-9 1e-9 1e-9], ...
              'MaxStep', maxStep, 'Events', @(t, y) stopEvents(t, y, moon, C));
sol = ode113(@(t, y) eom(t, y, moon, C), [tau0 tauEnd], y0, opts);
end

function [rpm, tpm, rpe, tpe] = encounterMetrics(sol, moon)
% Closest approach to the Moon, then closest approach to Earth afterwards.
t = sol.x;  R = sol.y(1:3, :);
dm = vecnorm(R - ppval(moon.pos, t));
[~, i] = min(dm);
fd = @(s) norm(deval(sol, s, 1:3) - ppval(moon.pos, s));
[tpm, rpm] = fminbnd(fd, t(max(i-1, 1)), t(min(i+1, numel(t))), optimset('TolX', 1e-3));
re  = vecnorm(R);
idx = find(t > tpm + 0.5*86400);
if numel(idx) < 3
    rpe = 1e6;  tpe = t(end);  return;     % never came back
end
[~, k] = min(re(idx));  j = idx(k);
fe = @(s) norm(deval(sol, s, 1:3));
[tpe, rpe] = fminbnd(fe, t(max(j-1, 1)), t(min(j+1, numel(t))), optimset('TolX', 1e-3));
end

function [x, ok, it] = newton2(fun, x, h, maxStep, tol)
% Damped Newton, 2 equations / 2 unknowns, finite-difference Jacobian.
ok = false;
for it = 1:30
    f = fun(x);
    if max(abs(f)) < tol, ok = true; return; end
    J = zeros(2);
    for k = 1:2
        xp = x;  xp(k) = xp(k) + h(k);
        J(:, k) = (fun(xp) - f)/h(k);
    end
    if any(~isfinite(J(:))) || rcond(J) < 1e-14, return; end
    dx = -J\f;
    dx = max(min(dx, maxStep), -maxStep);
    lam = 1;  n0 = norm(f);
    while lam > 1/64 && norm(fun(x + lam*dx)) >= n0
        lam = lam/2;
    end
    x = x + lam*dx;
end
ok = max(abs(fun(x))) < tol;
end


%% ========================================================================
%  RESULTS: final trajectory, derived quantities, pass/fail, summary
%  ========================================================================
function S = buildResults(core, cfg, moon, C)
DAY = 86400;
fr = core.fr;  b = core.best;  x = b.x;
n  = sqrt(C.muE/C.parkR^3);
vc = sqrt(C.muE/C.parkR);

[y0, tau0] = tliState(x, fr, C);
tauEnd = fr.tauL + cfg.maxDur_s + 2*DAY;
sol = flyTo(y0, tau0, tauEnd, 1e-10, 1800, moon, C);
[rpm, tpm, rpe, tpe] = encounterMetrics(sol, moon);
returned = rpe < 1e5;
tEndT = tpe;  if ~returned, tEndT = sol.x(end); end

% transfer samples (dense around the flyby)
tt = [linspace(tau0, tEndT, 6000), tpm + (-7200:20:7200)];
tt = unique(tt(tt >= tau0 & tt <= tEndT));
Y  = deval(sol, tt);

% parking-orbit coast samples (analytic circle)
np = max(2, ceil(x(1)/(2*pi)*360) + 1);
tp = linspace(fr.tauL, tau0, np);
u  = fr.u0 + (tp - fr.tauL)*n;
Rp = C.parkR*(fr.e1*cos(u) + fr.e2*sin(u));
Vp = vc*(-fr.e1*sin(u) + fr.e2*cos(u));

S.tau   = [tp, tt];
S.t     = S.tau - fr.tauL;                       % seconds since launch
S.R     = [Rp, Y(1:3, :)];
S.V     = [Vp, Y(4:6, :)];
S.phase = [repmat({'parking'}, 1, np), repmat({'transfer'}, 1, numel(tt))];
S.RM    = ppval(moon.pos, S.tau);
S.VM    = ppval(moon.vel, S.tau);
S.dE    = vecnorm(S.R);
S.dM    = vecnorm(S.R - S.RM);

% Earth-Moon rotating frame (x toward Moon, z = Moon orbit normal)
xh = S.RM./vecnorm(S.RM);
zh = cross(S.RM, S.VM, 1);  zh = zh./vecnorm(zh);
yh = cross(zh, xh, 1);
S.xr = sum(S.R.*xh, 1);   S.yr = sum(S.R.*yh, 1);
Rrel = S.R - S.RM;
S.mx = sum(Rrel.*xh, 1);  S.my = sum(Rrel.*yh, 1);
S.moonXr = vecnorm(S.RM);

% projection onto the (fixed) parking/transfer plane
S.px  = fr.e1'*S.R;   S.py  = fr.e2'*S.R;
S.pmx = fr.e1'*S.RM;  S.pmy = fr.e2'*S.RM;

[~, S.kpm] = min(abs(S.tau - tpm));
S.side = ternary(S.mx(S.kpm) > 0, 'far side', 'near side');

% bookkeeping
S.fr = fr;  S.tauL = fr.tauL;  S.tau0 = tau0;  S.tpm = tpm;  S.tpe = tpe;
S.Re = C.Re;  S.Rm = C.Rm;  S.parkR = C.parkR;
S.cfg = cfg;
S.launchUTC  = cfg.tRef + seconds(fr.tauL);
S.tliUTC     = cfg.tRef + seconds(tau0);
S.periUTC    = cfg.tRef + seconds(tpm);
S.perigeeUTC = cfg.tRef + seconds(tpe);
S.coast_s = tau0 - fr.tauL;
S.dv      = x(2);
S.periAlt = rpm - C.Rm;
S.perigeeAlt = rpe - C.Re;
S.returned = returned;
S.tof     = tpe - fr.tauL;
S.tofTLI  = tpe - tau0;
S.maxDist = max(S.dE);
S.converged = b.ok;  S.newtonIter = b.iter;

% checks
chk.converged = b.ok;
chk.flyby     = abs(S.periAlt - cfg.periAlt) <= cfg.tol;
chk.perigee   = returned && abs(S.perigeeAlt - cfg.entryAlt) <= cfg.tol;
chk.timeLimit = returned && S.tof <= cfg.maxDur_s;
chk.aboveSurf = returned && S.perigeeAlt > 0;
S.checks = chk;
S.pass = chk.converged && chk.flyby && chk.perigee && chk.timeLimit && chk.aboveSurf;

S.summaryText = makeSummaryText(S, cfg, core, C);
S.summary     = makeSummaryStruct(S, cfg, core);
end

function L = makeSummaryText(S, cfg, core, C)
DAY = 86400;
fmt = 'yyyy-MM-dd HH:mm:ss';
pf  = @(b) ternary(b, '[PASS]', '[FAIL]');
modeTxt = struct('auto', 'auto launch window', 'fixed', 'fixed launch time', ...
                 'moonplane', 'Moon orbit plane (site ignored)');
L = {};
L{end+1} = '====================== MISSION SUMMARY ======================';
L{end+1} = sprintf('Result              : %s', ternary(S.pass, 'PASS', 'FAIL'));
L{end+1} = '';
L{end+1} = '--- Launch ---';
L{end+1} = sprintf('Site                : %s  (%.4f, %.4f)', cfg.site.name, cfg.site.lat, cfg.site.lon);
L{end+1} = sprintf('Launch timing       : %s', modeTxt.(cfg.mode));
L{end+1} = sprintf('Entered time (UT)   : %s', char(cfg.tRef, fmt));
L{end+1} = sprintf('Launch (UT)         : %s   (%s after entered time)', ...
                   char(S.launchUTC, fmt), fmtDH(S.tauL));
L{end+1} = '';
L{end+1} = '--- Parking orbit ---';
L{end+1} = sprintf('Altitude            : %.1f km circular (speed %.3f km/s, period %.1f min)', ...
                   cfg.parkAlt, sqrt(C.muE/C.parkR), 2*pi*sqrt(C.parkR^3/C.muE)/60);
L{end+1} = sprintf('Inclination / RAAN  : %.3f deg / %.3f deg', S.fr.inc*180/pi, S.fr.RAAN*180/pi);
L{end+1} = sprintf('Coast before TLI    : %.1f min (%.2f revs)', S.coast_s/60, S.coast_s/(2*pi*sqrt(C.parkR^3/C.muE)));
L{end+1} = '';
L{end+1} = '--- Trans-lunar injection ---';
L{end+1} = sprintf('TLI burn (UT)       : %s', char(S.tliUTC, fmt));
L{end+1} = sprintf('TLI delta-v         : %.1f m/s', 1000*S.dv);
L{end+1} = '';
L{end+1} = '--- Lunar flyby ---';
L{end+1} = sprintf('Periselene (UT)     : %s   (T+ %s)', char(S.periUTC, fmt), fmtDH(S.tpm - S.tauL));
L{end+1} = sprintf('Flyby altitude      : %.2f km  (target %.1f km)  %s', S.periAlt, cfg.periAlt, S.side);
L{end+1} = sprintf('Max dist. from Earth: %.0f km', S.maxDist);
L{end+1} = '';
L{end+1} = '--- Earth return ---';
if S.returned
    L{end+1} = sprintf('Return perigee (UT) : %s', char(S.perigeeUTC, fmt));
    L{end+1} = sprintf('Return perigee alt. : %.2f km  (target %.1f km)', S.perigeeAlt, cfg.entryAlt);
    L{end+1} = sprintf('Return perigee time : T+ %s after launch', fmtDH(S.tof));
else
    L{end+1} = 'Return perigee      : spacecraft did NOT return within the integration window';
end
L{end+1} = '';
L{end+1} = '--- Time of flight ---';
L{end+1} = sprintf('Launch -> perigee   : %s  (%.3f days)', fmtDH(S.tof), S.tof/DAY);
L{end+1} = sprintf('TLI -> perigee      : %s', fmtDH(S.tofTLI));
L{end+1} = sprintf('Time limit          : %s', fmtDH(cfg.maxDur_s));
L{end+1} = '';
L{end+1} = sprintf('--- Checks (tolerance %.2f km) ---', cfg.tol);
L{end+1} = sprintf('%s Targeting converged (Newton, %d iterations)', pf(S.checks.converged), S.newtonIter);
L{end+1} = sprintf('%s Flyby altitude within tolerance', pf(S.checks.flyby));
L{end+1} = sprintf('%s Return perigee altitude within tolerance', pf(S.checks.perigee));
L{end+1} = sprintf('%s Return perigee above Earth''s surface', pf(S.checks.aboveSurf));
L{end+1} = sprintf('%s Total flight time within limit', pf(S.checks.timeLimit));
if ~isempty(core.windowMsg)
    L{end+1} = '';
    L{end+1} = ['NOTE: ' core.windowMsg];
end
if ~S.pass && ~S.converged
    L{end+1} = '';
    L{end+1} = 'Tip: try "Auto launch window", another date, a different flyby altitude,';
    L{end+1} = '     or "Moon plane (ignore site)" to check the targets are reachable.';
end
L = L(:);
end

function js = makeSummaryStruct(S, cfg, core)
fmt = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
js.inputs = struct('entered_time_utc', char(cfg.tRef, fmt), 'launch_timing', cfg.mode, ...
    'site', cfg.site.name, 'site_lat_deg', cfg.site.lat, 'site_lon_deg', cfg.site.lon, ...
    'parking_alt_km', cfg.parkAlt, 'inclination_deg', cfg.inc, 'pass', cfg.pass, ...
    'target_flyby_alt_km', cfg.periAlt, 'target_return_perigee_alt_km', cfg.entryAlt, ...
    'max_duration_s', cfg.maxDur_s, 'max_duration', fmtDH(cfg.maxDur_s), 'tolerance_km', cfg.tol);
js.result = ternary(S.pass, 'PASS', 'FAIL');
js.checks = S.checks;
js.launch_utc   = char(S.launchUTC, fmt);
js.parking = struct('inclination_deg', S.fr.inc*180/pi, 'raan_deg', S.fr.RAAN*180/pi, ...
                    'coast_before_tli_s', S.coast_s);
js.tli = struct('utc', char(S.tliUTC, fmt), 'delta_v_mps', 1000*S.dv);
js.flyby = struct('utc', char(S.periUTC, fmt), 'altitude_km', S.periAlt, 'side', S.side, ...
                  'time_after_launch', fmtDH(S.tpm - S.tauL));
js.return_perigee = struct('returned', S.returned, 'utc', char(S.perigeeUTC, fmt), ...
                  'altitude_km', S.perigeeAlt, 'time_after_launch', fmtDH(S.tof));
js.time_of_flight = struct('launch_to_perigee_s', S.tof, 'launch_to_perigee', fmtDH(S.tof), ...
                  'tli_to_perigee_s', S.tofTLI, 'within_limit', S.checks.timeLimit);
js.max_distance_from_earth_km = S.maxDist;
js.notes = core.windowMsg;
js.model = ['Point-mass Earth + Moon (JPL Horizons ephemeris, ICRF), impulsive TLI, ' ...
            'no Sun/J2/drag, no midcourse corrections'];
end


%% ========================================================================
%  PLOTS (each takes an axes handle so the same code fills the GUI tab and
%  the pop-out figure window)
%  ========================================================================
function prepAxes(ax)
cla(ax, 'reset');
try colorbar(ax, 'off'); catch, end
try legend(ax, 'off');   catch, end
hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');
end

function emptyMsg(ax)
text(ax, 0.5, 0.5, 'Run a mission to see this output', 'Units', 'normalized', ...
     'HorizontalAlignment', 'center', 'FontSize', 14, 'Color', [0.4 0.4 0.4]);
set(ax, 'XTick', [], 'YTick', []);
end

function [cx, cy] = circ(r)
th = linspace(0, 2*pi, 361);
cx = r*cos(th);  cy = r*sin(th);
end

function vline(ax, x, style, col, label)
yl = ylim(ax);
plot(ax, [x x], yl, style, 'Color', col, 'LineWidth', 1.2, 'HandleVisibility', 'off');
if nargin > 4
    text(ax, x, yl(2), [' ' label], 'Color', col, 'VerticalAlignment', 'top', ...
         'Rotation', 90, 'HorizontalAlignment', 'right', 'FontSize', 9);
end
ylim(ax, yl);
end

function plotInertial(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
park = strcmp(S.phase, 'parking');
k = 1e3;
h1 = plot3(ax, S.R(1,~park)/k, S.R(2,~park)/k, S.R(3,~park)/k, 'Color', [0 0.45 0.74], 'LineWidth', 1.8);
h2 = plot3(ax, S.R(1,park)/k, S.R(2,park)/k, S.R(3,park)/k, 'Color', [0.93 0.55 0.1], 'LineWidth', 2.5);
h3 = plot3(ax, S.RM(1,:)/k, S.RM(2,:)/k, S.RM(3,:)/k, '--', 'Color', [0.55 0.55 0.55], 'LineWidth', 1.2);
[xs, ys, zs] = sphere(30);
surf(ax, S.Re*xs/k, S.Re*ys/k, S.Re*zs/k, 'FaceColor', [0.3 0.55 1], 'EdgeColor', 'none');
pm = S.RM(:, S.kpm)/k;
surf(ax, pm(1) + S.Rm*xs/k, pm(2) + S.Rm*ys/k, pm(3) + S.Rm*zs/k, 'FaceColor', [0.7 0.7 0.7], 'EdgeColor', 'none');
i0 = find(~park, 1);
h4 = plot3(ax, S.R(1,i0)/k, S.R(2,i0)/k, S.R(3,i0)/k, 'rp', 'MarkerSize', 13, 'MarkerFaceColor', 'r');
h5 = plot3(ax, S.R(1,S.kpm)/k, S.R(2,S.kpm)/k, S.R(3,S.kpm)/k, 'kd', 'MarkerSize', 9, 'MarkerFaceColor', 'y');
h6 = plot3(ax, S.R(1,end)/k, S.R(2,end)/k, S.R(3,end)/k, 'gs', 'MarkerSize', 10, 'MarkerFaceColor', 'g');
axis(ax, 'equal'); view(ax, [-35 25]);
xlabel(ax, 'X_{ECI} (thousand km)'); ylabel(ax, 'Y_{ECI} (thousand km)'); zlabel(ax, 'Z_{ECI} (thousand km)');
title(ax, 'Inertial trajectory (Earth-centred ICRF; Earth & Moon to scale)');
legend(ax, [h2 h1 h3 h4 h5 h6], {'Parking orbit', 'Translunar / return', 'Moon path', ...
       'TLI burn', 'Periselene', 'Return perigee'}, 'Location', 'northeastoutside');
end

function plotRotating(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
DAY = 86400;  tD = S.t/DAY;
patch(ax, [S.xr nan]/1e3, [S.yr nan]/1e3, [tD nan], 'EdgeColor', 'interp', ...
      'FaceColor', 'none', 'LineWidth', 2.2);
colormap(ax, parula);
try cb = colorbar(ax); cb.Label.String = 'Days after launch'; catch, end
moonX = S.moonXr(S.kpm)/1e3;
[cx, cy] = circ(66);
plot(ax, moonX + cx, cy, ':', 'Color', [0.5 0.5 0.5]);
text(ax, moonX, 70, 'Moon SOI (~66,000 km)', 'HorizontalAlignment', 'center', 'Color', [0.4 0.4 0.4]);
plot(ax, 0, 0, 'o', 'MarkerSize', 16, 'MarkerFaceColor', [0.15 0.4 0.9], 'MarkerEdgeColor', 'k');
plot(ax, moonX, 0, 'o', 'MarkerSize', 9, 'MarkerFaceColor', [0.6 0.6 0.6], 'MarkerEdgeColor', 'k');
text(ax, 0, -18, 'Earth', 'HorizontalAlignment', 'center');
text(ax, moonX, -18, 'Moon', 'HorizontalAlignment', 'center');
for d = 1:floor(tD(end))
    [~, q] = min(abs(tD - d));
    plot(ax, S.xr(q)/1e3, S.yr(q)/1e3, 'k.', 'MarkerSize', 16);
    text(ax, S.xr(q)/1e3 + 5, S.yr(q)/1e3 + 7, sprintf('day %d', d), 'FontSize', 9);
end
axis(ax, 'equal');
xlabel(ax, 'x (thousand km, toward Moon)'); ylabel(ax, 'y (thousand km)');
title(ax, 'Free-return trajectory, Earth-Moon rotating frame (figure 8; bodies not to scale)');
end

function plotDistance(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
DAY = 86400;  tD = S.t/DAY;
h1 = plot(ax, tD, S.dE/1e3, 'LineWidth', 2);
h2 = plot(ax, tD, S.moonXr/1e3, '--', 'Color', [0.55 0.55 0.55]);
h3 = plot(ax, (S.tpe - S.tauL)/DAY, (S.dE(end))/1e3, 'gs', 'MarkerSize', 9, 'MarkerFaceColor', 'g');
xlim(ax, [0, max(tD(end), S.cfg.maxDur_s/DAY)*1.02]);
ylim(ax, [0, max(S.dE)/1e3*1.12]);
vline(ax, (S.tpm - S.tauL)/DAY, '--', [0.85 0 0], sprintf('flyby (%.0f km alt.)', S.periAlt));
vline(ax, S.cfg.maxDur_s/DAY, '-.', [0.5 0 0.6], 'time limit');
xlabel(ax, 'Days after launch'); ylabel(ax, 'Distance from Earth''s centre (thousand km)');
title(ax, sprintf('Distance from Earth  -  total flight %s', fmtDH(S.tof)));
legend(ax, [h1 h2 h3], {'Spacecraft', 'Moon', 'Return perigee'}, 'Location', 'northwest');
end

function plotLunarAlt(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
hr  = (S.tau - S.tpm)/3600;
w   = abs(hr) <= 12;
alt = S.dM - S.Rm;
h1 = plot(ax, hr(w), alt(w), 'LineWidth', 2);
h2 = plot(ax, [-12 12], [1 1]*S.cfg.periAlt, '--', 'Color', [0.85 0.33 0.1], 'LineWidth', 1.2);
h3 = plot(ax, 0, S.periAlt, 'rp', 'MarkerSize', 14, 'MarkerFaceColor', 'r');
set(ax, 'YScale', 'log');
xlim(ax, [-12 12]);
text(ax, 0.4, S.periAlt*0.75, sprintf('%.1f km at %s UT', S.periAlt, ...
     char(S.periUTC, 'MMM dd HH:mm')), 'Color', 'r');
xlabel(ax, 'Hours from periselene'); ylabel(ax, 'Altitude above lunar surface (km, log scale)');
title(ax, sprintf('Lunar altitude during the flyby (%s)', S.side));
legend(ax, [h1 h2 h3], {'Altitude', 'Target flyby altitude', 'Periselene'}, 'Location', 'north');
end

function plotFlybyZoom(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
w = S.dM < 25000;
if nnz(w) < 5, w = abs(S.tau - S.tpm) < 6*3600; end
hh = (S.tau(w) - S.tpm)/3600;
patch(ax, [S.mx(w) nan], [S.my(w) nan], [hh nan], 'EdgeColor', 'interp', ...
      'FaceColor', 'none', 'LineWidth', 2.2);
colormap(ax, parula);
try cb = colorbar(ax); cb.Label.String = 'Hours from periselene'; catch, end
[cx, cy] = circ(S.Rm);
fill(ax, cx, cy, [0.7 0.7 0.7], 'EdgeColor', 'k');
[cx, cy] = circ(S.Rm + S.cfg.periAlt);
plot(ax, cx, cy, '--', 'Color', [0.4 0.4 0.4]);
plot(ax, S.mx(S.kpm), S.my(S.kpm), 'rp', 'MarkerSize', 14, 'MarkerFaceColor', 'r');
text(ax, S.mx(S.kpm) + 800, S.my(S.kpm) + 1200, sprintf('periselene\n%.0f km altitude', S.periAlt), 'Color', 'r');
for hr = -6:6
    [~, q] = min(abs(S.tau - (S.tpm + hr*3600)));
    if S.dM(q) < 25000
        plot(ax, S.mx(q), S.my(q), 'k.', 'MarkerSize', 14);
        text(ax, S.mx(q) + 500, S.my(q), sprintf('%+d h', hr), 'FontSize', 9);
    end
end
plot(ax, [-6000 -10000], [0 0], 'k-', 'LineWidth', 1.5);
plot(ax, -10000, 0, 'k<', 'MarkerFaceColor', 'k', 'MarkerSize', 8);
text(ax, -8000, -1200, 'toward Earth', 'HorizontalAlignment', 'center');
axis(ax, 'equal');
xlabel(ax, 'x (km, Earth->Moon direction)'); ylabel(ax, 'y (km)');
title(ax, 'Lunar flyby, Moon-centred rotating frame (Moon to scale)');
end

function plotNearEarth(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
dep = S.tau <= S.tpm & S.dE < 30000;
ret = S.tau >  S.tpm & S.dE < 30000;
[cx, cy] = circ(S.Re/1e3);
fill(ax, cx, cy, [0.45 0.65 1], 'EdgeColor', 'k', 'HandleVisibility', 'off');
[cx, cy] = circ(S.parkR/1e3);
h0 = plot(ax, cx, cy, '--k');
h1 = plot(ax, S.px(dep)/1e3, S.py(dep)/1e3, 'LineWidth', 2.2, 'Color', [0 0.45 0.74]);
h2 = plot(ax, S.px(ret)/1e3, S.py(ret)/1e3, 'LineWidth', 2.2, 'Color', [0.85 0.33 0.1]);
i0 = find(strcmp(S.phase, 'transfer'), 1);
h3 = plot(ax, S.px(i0)/1e3, S.py(i0)/1e3, 'rp', 'MarkerSize', 14, 'MarkerFaceColor', 'r');
h4 = plot(ax, S.px(1)/1e3, S.py(1)/1e3, 'k^', 'MarkerSize', 9, 'MarkerFaceColor', 'y');
handles = [h0 h1 h2 h3 h4];
names = {'Parking orbit', 'Departure', 'Return', ...
         sprintf('TLI burn (dv %.0f m/s)', 1000*S.dv), 'Orbit insertion (over site)'};
if S.returned
    h5 = plot(ax, S.px(end)/1e3, S.py(end)/1e3, 'gs', 'MarkerSize', 10, 'MarkerFaceColor', 'g');
    handles(end+1) = h5;
    names{end+1} = sprintf('Return perigee (%.0f km alt.)', S.perigeeAlt);
end
axis(ax, 'equal');
xlabel(ax, 'thousand km (in parking-orbit plane)'); ylabel(ax, 'thousand km');
title(ax, 'Near-Earth legs: parking orbit, TLI burn, and return perigee');
legend(ax, handles, names, 'Location', 'northeastoutside');
end

function plotHelio(ax, S)
prepAxes(ax);
if isempty(S), emptyMsg(ax); return; end
if ~isfield(S, 'helio') || isempty(S.helio)
    text(ax, 0.5, 0.5, sprintf(['Tick "Fetch heliocentric context" and run again\n' ...
         'to see Earth, Moon and spacecraft around the Sun.']), 'Units', 'normalized', ...
         'HorizontalAlignment', 'center', 'FontSize', 13);
    return;
end
H = S.helio;  k = 1e6;
h1 = plot(ax, H.earth(1,:)/k, H.earth(2,:)/k, 'Color', [0.2 0.45 0.85], 'LineWidth', 2);
h2 = plot(ax, H.moon(1,:)/k,  H.moon(2,:)/k,  'Color', [0.55 0.55 0.55], 'LineWidth', 1.2);
h3 = plot(ax, H.sc(1,:)/k,    H.sc(2,:)/k,    'Color', [0.85 0.33 0.1], 'LineWidth', 1.5);
h4 = plot(ax, H.earthAtSC(1,1)/k, H.earthAtSC(2,1)/k, 'bo', 'MarkerSize', 10, 'MarkerFaceColor', 'b');
pm = H.earthAtSC(:,1) + S.RM(:,1);
h5 = plot(ax, pm(1)/k, pm(2)/k, 'ko', 'MarkerSize', 7, 'MarkerFaceColor', [0.6 0.6 0.6]);
r = norm(S.RM(:,1));
th = linspace(0, 2*pi, 300);
h6 = plot(ax, (H.earthAtSC(1,1) + r*cos(th))/k, (H.earthAtSC(2,1) + r*sin(th))/k, '--', 'Color', [0.7 0.7 0.7]);
axis(ax, 'equal');
xlabel(ax, 'X (million km, Sun-centred ICRF)'); ylabel(ax, 'Y (million km)');
title(ax, 'Heliocentric context over the mission (top-down view)');
legend(ax, [h1 h2 h3 h4 h5 h6], {'Earth orbit around Sun', 'Moon orbit around Sun', ...
       'Spacecraft', 'Earth at launch', 'Moon at launch', 'Moon orbit around Earth'}, ...
       'Location', 'northeastoutside');
end


%% ========================================================================
%  MISSION ANIMATION (GUI tab + video export share this code)
%  ========================================================================
function [F, tf] = animFrames(S, N)
tf = linspace(S.tau(1), S.tau(end), N);
[tu, iu] = unique(S.tau, 'last');
D = [S.xr(iu); S.yr(iu); S.px(iu); S.py(iu); S.pmx(iu); S.pmy(iu); S.moonXr(iu)]';
F = interp1(tu, D, tf);
end

function h = animInit(axR, axI, S)
for a = [axR axI]
    cla(a, 'reset'); hold(a, 'on'); grid(a, 'on'); box(a, 'on');
end
k = 1e3;
% rotating frame
plot(axR, S.xr/k, S.yr/k, '-', 'Color', [0.85 0.85 0.85], 'LineWidth', 1);
plot(axR, 0, 0, 'o', 'MarkerSize', 14, 'MarkerFaceColor', [0.15 0.4 0.9], 'MarkerEdgeColor', 'k');
h.trR = plot(axR, nan, nan, '-', 'Color', [0 0.45 0.74], 'LineWidth', 2);
h.moR = plot(axR, nan, nan, 'o', 'MarkerSize', 10, 'MarkerFaceColor', [0.6 0.6 0.6], 'MarkerEdgeColor', 'k');
h.scR = plot(axR, nan, nan, 'o', 'MarkerSize', 7, 'MarkerFaceColor', [0.85 0.33 0.1], 'MarkerEdgeColor', 'k');
setLims(axR, [S.xr, S.moonXr, 0]/k, [S.yr, 0]/k);
title(axR, 'Earth-Moon rotating frame'); xlabel(axR, 'thousand km (toward Moon)'); ylabel(axR, 'thousand km');
% inertial (parking-orbit plane)
plot(axI, S.px/k, S.py/k, '-', 'Color', [0.85 0.85 0.85], 'LineWidth', 1);
plot(axI, S.pmx/k, S.pmy/k, ':', 'Color', [0.6 0.6 0.6]);
plot(axI, 0, 0, 'o', 'MarkerSize', 14, 'MarkerFaceColor', [0.15 0.4 0.9], 'MarkerEdgeColor', 'k');
h.trI = plot(axI, nan, nan, '-', 'Color', [0 0.45 0.74], 'LineWidth', 2);
h.moI = plot(axI, nan, nan, 'o', 'MarkerSize', 10, 'MarkerFaceColor', [0.6 0.6 0.6], 'MarkerEdgeColor', 'k');
h.scI = plot(axI, nan, nan, 'o', 'MarkerSize', 7, 'MarkerFaceColor', [0.85 0.33 0.1], 'MarkerEdgeColor', 'k');
setLims(axI, [S.px, S.pmx, 0]/k, [S.py, S.pmy, 0]/k);
title(axI, 'Inertial frame (parking-orbit plane)'); xlabel(axI, 'thousand km'); ylabel(axI, 'thousand km');
end

function setLims(ax, xs, ys)
xr = [min(xs) max(xs)];  yr = [min(ys) max(ys)];
pad = 0.08*max(diff(xr), diff(yr));
axis(ax, 'equal');
xlim(ax, xr + [-pad pad]);  ylim(ax, yr + [-pad pad]);
end

function animDraw(h, F, k)
s = 1e3;
set(h.trR, 'XData', F(1:k,1)/s, 'YData', F(1:k,2)/s);
set(h.scR, 'XData', F(k,1)/s,   'YData', F(k,2)/s);
set(h.moR, 'XData', F(k,7)/s,   'YData', 0);
set(h.trI, 'XData', F(1:k,3)/s, 'YData', F(1:k,4)/s);
set(h.scI, 'XData', F(k,3)/s,   'YData', F(k,4)/s);
set(h.moI, 'XData', F(k,5)/s,   'YData', F(k,6)/s);
end

function s = animLabel(S, tau)
if tau < S.tau0
    ph = 'parking orbit';
elseif tau < S.tpm
    ph = 'outbound to the Moon';
else
    ph = 'returning to Earth';
end
s = sprintf('T+ %s   |   %s   |   %s UT', fmtDH(tau - S.tauL), ph, ...
            char(S.launchUTC + seconds(tau - S.tauL), 'yyyy-MM-dd HH:mm'));
end

function fileName = exportAnimationVideo(S, outDir, progf)
f = figure('Name', 'Exporting mission animation', 'Color', 'w', 'Position', [80 80 1400 640]);
cleanup = onCleanup(@() close(f));
a1 = subplot(1, 2, 1, 'Parent', f);
a2 = subplot(1, 2, 2, 'Parent', f);
[F, tf] = animFrames(S, 600);
h = animInit(a1, a2, S);
try
    fileName = fullfile(outDir, 'mission_animation.mp4');
    vw = VideoWriter(fileName, 'MPEG-4');
catch
    fileName = fullfile(outDir, 'mission_animation.avi');
    vw = VideoWriter(fileName, 'Motion JPEG AVI');
end
vw.FrameRate = 30;
open(vw);
vwClean = onCleanup(@() close(vw));
N = size(F, 1);
for k = 1:N
    animDraw(h, F, k);
    sgtitle(f, animLabel(S, tf(k)), 'FontWeight', 'bold');
    drawnow;
    writeVideo(vw, getframe(f));
    if mod(k, 20) == 0, progf(k/N); end
end
clear vwClean cleanup
end


%% ========================================================================
%  YEAR-LONG EARTH-MOON ANIMATION (AnimateEarthMoon.m)
%  ========================================================================
function fileName = animateYear(yr, saveVideo, outDir, logf, dlg)
fileName = '';
tA = datetime(yr, 1, 1);  tB = datetime(yr + 1, 1, 1);
EarthSun  = ephemCache('399', '500@10',  tA, tB, '1 d', logf);
MoonSun   = ephemCache('301', '500@10',  tA, tB, '1 d', logf);
MoonEarth = ephemCache('301', '500@399', tA, tB, '1 d', logf);
if isvalid(dlg), close(dlg); end

AU = 149597870.7;
earth = EarthSun.Position_km(:,1:2)/AU;
moon  = MoonSun.Position_km(:,1:2)/AU;
lunar = MoonEarth.Position_km(:,1:2);
dates = datetime(EarthSun.JD, 'ConvertFrom', 'juliandate');
N = min([size(earth,1), size(moon,1), size(lunar,1), numel(dates)]);
earth = earth(1:N,:); moon = moon(1:N,:); lunar = lunar(1:N,:); dates = dates(1:N);

bg = [0.035 0.045 0.08]; white = [0.9 0.92 0.96]; gray = [0.35 0.4 0.48];
earthColor = [0.15 0.48 1.0]; moonColor = [0.85 0.88 0.94]; trailColor = [0.95 0.65 0.25];

fig = figure('Name', sprintf('Earth-Moon System %d', yr), 'Color', bg, 'Position', [100 100 1450 700]);
ax1 = subplot(1,2,1); hold(ax1, 'on'); grid(ax1, 'on'); axis(ax1, 'equal');
set(ax1, 'Color', bg, 'XColor', white, 'YColor', white, 'GridColor', gray, 'GridAlpha', 0.25);
hEO = plot(ax1, earth(:,1), earth(:,2), '-', 'Color', [0.2 0.45 0.85], 'LineWidth', 1.5);
hMO = plot(ax1, moon(:,1), moon(:,2), '-', 'Color', [0.55 0.55 0.65], 'LineWidth', 1);
hSun = plot(ax1, 0, 0, 'o', 'MarkerSize', 20, 'MarkerFaceColor', [1 0.8 0.1], 'MarkerEdgeColor', [1 0.95 0.5]);
hE = plot(ax1, earth(1,1), earth(1,2), 'o', 'MarkerSize', 13, 'MarkerFaceColor', earthColor, 'MarkerEdgeColor', 'w');
hM = plot(ax1, moon(1,1), moon(1,2), 'o', 'MarkerSize', 10, 'MarkerFaceColor', moonColor, 'MarkerEdgeColor', 'k');
xlabel(ax1, 'X (AU)', 'Color', white); ylabel(ax1, 'Y (AU)', 'Color', white);
title(ax1, 'Earth and Moon Around Sun', 'Color', white, 'FontSize', 14);
legend(ax1, [hEO hMO hSun hE hM], {'Earth orbit', 'Moon orbit', 'Sun', 'Earth', 'Moon'}, ...
       'TextColor', white, 'Color', bg, 'EdgeColor', gray, 'Location', 'southoutside');
xlim(ax1, [min(earth(:,1)) - 0.2, max(earth(:,1)) + 0.2]);
ylim(ax1, [min(earth(:,2)) - 0.2, max(earth(:,2)) + 0.2]);

ax2 = subplot(1,2,2); hold(ax2, 'on'); grid(ax2, 'on'); axis(ax2, 'equal');
set(ax2, 'Color', bg, 'XColor', white, 'YColor', white, 'GridColor', gray, 'GridAlpha', 0.25);
hTr = plot(ax2, NaN, NaN, '-', 'Color', trailColor, 'LineWidth', 2);
hE2 = plot(ax2, 0, 0, 'o', 'MarkerSize', 28, 'MarkerFaceColor', earthColor, 'MarkerEdgeColor', 'w');
text(ax2, 0, 0, '  Earth', 'Color', white, 'FontSize', 11, 'FontWeight', 'bold');
hLM = plot(ax2, lunar(1,1), lunar(1,2), 'o', 'MarkerSize', 15, 'MarkerFaceColor', moonColor, 'MarkerEdgeColor', 'w');
xlabel(ax2, 'X (km)', 'Color', white); ylabel(ax2, 'Y (km)', 'Color', white);
title(ax2, 'Moon Around Earth (Expanded View)', 'Color', white, 'FontSize', 14);
legend(ax2, [hTr hE2 hLM], {'Moon orbital trail', 'Earth', 'Moon'}, ...
       'TextColor', white, 'Color', bg, 'EdgeColor', gray, 'Location', 'southoutside');
lim = max(abs(lunar(:)))*1.35;
xlim(ax2, [-lim lim]); ylim(ax2, [-lim lim]);

vw = [];
if saveVideo
    if ~exist(outDir, 'dir'), mkdir(outDir); end
    fileName = fullfile(outDir, sprintf('EarthMoonAnimation_%d.avi', yr));
    vw = VideoWriter(fileName, 'Motion JPEG AVI');
    vw.FrameRate = 30;
    open(vw);
end
for k = 1:N
    if ~ishandle(fig), break; end
    set(hE,  'XData', earth(k,1), 'YData', earth(k,2));
    set(hM,  'XData', moon(k,1),  'YData', moon(k,2));
    set(hLM, 'XData', lunar(k,1), 'YData', lunar(k,2));
    set(hTr, 'XData', lunar(1:k,1), 'YData', lunar(1:k,2));
    sgtitle(fig, ['Earth-Moon System: ' char(dates(k), 'dd MMM yyyy')], ...
            'Color', white, 'FontSize', 17, 'FontWeight', 'bold');
    drawnow;
    if ~isempty(vw), writeVideo(vw, getframe(fig)); end
end
if ~isempty(vw), close(vw); end
end


%% ========================================================================
%  SMALL UTILITIES
%  ========================================================================
function progUpdate(dlg, v, m)
if ~isvalid(dlg), return; end
if dlg.CancelRequested
    error('MoonFlyby:cancel', 'Run cancelled by user.');
end
dlg.Value = min(max(v, 0), 1);
if nargin > 2 && ~isempty(m), dlg.Message = m; end
drawnow limitrate;
end

function s = fmtDH(sec)
% seconds -> 'D d HH h MM m'
sec = round(sec/60)*60;
d = floor(sec/86400);
h = floor(mod(sec, 86400)/3600);
m = round(mod(sec, 3600)/60);
s = sprintf('%d d %02d h %02d m', d, h, m);
end

function s = fmtDHs(sec)
% signed duration difference
if sec < 0, s = ['-' fmtDH(-sec)]; else, s = ['+' fmtDH(sec)]; end
end

function s = pctDiff(a, b)
s = sprintf('%+.0f (%+.1f%%)', a - b, 100*(a - b)/b);
end

function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end

function A = artemisReference()
% Artemis II (crewed lunar flyby, launched 1 Apr 2026, KSC LC-39B).
%   Splashdown 10 Apr 2026 8:07:27 pm EDT; mission elapsed time
%   9 d 1 h 32 m 15 s (Astronomy.com, quoting NASA Flight Dynamics).
%   Closest approach 4,067 mi (~6,545 km) above the far side at MET
%   5 d 0 h 24 m 34 s; max distance from Earth 252,756 mi (406,778 km).
%   Launch time below = splashdown minus MET.
A.launchUTC   = datetime(2026, 4, 1, 22, 35, 12);
A.met_s       = 9*86400 + 1*3600 + 32*60 + 15;
A.flybyMET_s  = 5*86400 + 24*60 + 34;
A.flybyAlt_km = 6545;
A.maxDist_km  = 406778;
A.entryAlt_km = 122;     % entry interface, 400,000 ft (approx.)
end

function L = validationNotes()
L = {
'HOW TO READ THIS COMPARISON'
''
'Artemis II reference values: launch 1 Apr 2026 ~22:35 UTC (KSC), closest approach'
'~6,545 km (4,067 mi) above the lunar far side at MET 5 d 0 h 24 m, max distance'
'406,778 km, splashdown 10 Apr after 9 d 1 h 32 m (NASA / CSA / Astronomy.com).'
''
'Expected differences (not bugs):'
' 1. Artemis II spent ~24 h in a high Earth orbit (185 x ~74,000 km) before TLI.'
'    This model does TLI from a circular LEO after a short coast, so its'
'    launch->flyby and total times should run roughly a day shorter.'
' 2. Splashdown comes ~15-20 min after entry interface; we stop at return perigee.'
' 3. NASA''s max distance may be measured from Earth''s surface, ours from the centre.'
''
'Model error sources (README):'
' - Simplified gravity (point-mass Earth + Moon) vs full n-body'
' - Instant (impulsive) burns vs finite-length burns'
' - Ephemeris accuracy and time-step size (hourly Horizons, splined)'
' - Ignored: Earth oblateness (J2), solar gravity, radiation pressure'
' - No mid-course corrections'
''
'Overall path shape: compare the "Rotating frame" tab with NASA''s Artemis II'
'flight-path graphic (svs.gsfc.nasa.gov/20412).'};
end

function L = introText()
L = {
'LUNAR FREE-RETURN MISSION PLANNER'
''
'1. Pick launch date/time (UT), site, parking orbit, targets and time limit.'
'2. Press RUN MISSION. The app downloads the Moon''s position from JPL Horizons'
'   (cached after the first run), grid-searches TLI burn point x size, then'
'   Newton-refines so the spacecraft passes the Moon at your flyby altitude and'
'   returns to your perigee altitude.  Takes ~1-4 minutes.'
'3. Results appear here; every figure has its own tab; the Animation tab'
'   plays the mission; Validation compares against Artemis II.'
'4. With "Save outputs" ticked, a time-stamped folder gets trajectory_eci.csv,'
'   mission_summary.json and a PNG of every figure.'
''
'"Auto launch window" (recommended) moves the launch to the first time within'
'24 h of your entry when the orbit plane over your site contains the Moon''s'
'arrival direction - like a real lunar launch window.'};
end
