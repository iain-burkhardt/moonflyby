%% launch_site_selector.m
% =========================================================================
% PART 1: LAUNCH SITE SELECTION
% Lunar Free-Return Trajectory Project
% =========================================================================
% PURPOSE:
%   Opens a small window containing a dropdown menu of launch sites. When the
%   user picks a site, the program displays that site's latitude, longitude,
%   and altitude above sea level, both in the window and in the Command
%   Window. When the user clicks "Confirm Launch Site", the choice is stored
%   in a struct called "launchSite" so later parts of the project can use it.
%
% NOTES ON THE DATA:
%   - Latitude and longitude are in decimal degrees.
%   - Latitude is positive in the Northern Hemisphere.
%   - Longitude is NEGATIVE for West of the Prime Meridian (all US sites).
%   - Altitude is in meters above mean sea level.
%   - Values are approximate pad/site locations. Verify against your
%     course's required sources if needed.
%
% REQUIREMENTS:
%   MATLAB R2016b or newer (needed for uifigure and for local functions
%   defined at the end of a script file).
% =========================================================================

% "clear" removes all variables from the workspace so old values from a
% previous run can't interfere with this one.
clear;

% "clc" clears the Command Window text so the output is easy to read.
clc;

% "close all" closes any figure windows left over from earlier runs.
close all;

%% ------------------------------------------------------------------------
%  SECTION 1: LAUNCH SITE DATABASE
% -------------------------------------------------------------------------
% We store all the site data in one "cell array" called "sites".
% A cell array is a table-like container that can hold different data types
% (here: text AND numbers) in the same structure, which a normal numeric
% matrix cannot do.
%
% Each ROW is one launch site. Each COLUMN is one piece of information:
%     Column 1: site name (text)
%     Column 2: latitude  in degrees (positive = North)
%     Column 3: longitude in degrees (negative = West)
%     Column 4: altitude above sea level in meters
%
% The "..." at the end of a line is not used here because the braces { }
% allow the list to continue on the following lines. Each row is separated
% by a new line (a semicolon would also work).
sites = {
    'Kennedy Space Center (KSC), Florida',                    28.6084,  -80.6043,    3
    'Cape Canaveral Space Launch Complex, Florida',           28.5619,  -80.5772,    3
    'Vandenberg Space Force Base, California',                34.6321, -120.6108,  112
    'Wallops Flight Facility, Virginia',                      37.8337,  -75.4879,    3
    'Kodiak Launch Complex (Pacific Spaceport), Alaska',      57.4352, -152.3398,   12
    'SpaceX Starbase, Texas',                                 25.9972,  -97.1560,    2
    'Blue Origin Launch Site, Texas',                         31.4228, -104.7580, 1350
    'Spaceport America, New Mexico',                          32.9904, -106.9750, 1401
    'Mojave Air and Space Port, California',                  35.0594, -118.1517,  855
};

% Pull out just the first column (the names) into its own list.
% In "sites(:,1)":
%     the colon  ":"  means "all rows"
%     the number "1"  means "column 1"
% Parentheses () keep the result as a cell array, which is exactly the
% format the dropdown menu needs for its list of choices.
siteNames = sites(:,1);

%% ------------------------------------------------------------------------
%  SECTION 2: BUILD THE GRAPHICAL USER INTERFACE (GUI)
% -------------------------------------------------------------------------

% Create the main window.
% "uifigure" makes a window designed to hold modern UI components such as
% dropdowns and buttons. The extra inputs come in Name/Value pairs:
%     'Name'     -> the text shown in the window's title bar
%     'Position' -> [left bottom width height] in pixels. This means the
%                   window's lower-left corner is 200 px from the left and
%                   200 px from the bottom of the screen, and the window is
%                   520 px wide by 300 px tall.
% The handle (reference) to the window is saved in "fig" so we can add
% things to it and control it later.
fig = uifigure('Name', 'Launch Site Selection', ...
               'Position', [200 200 520 300]);

% Add a text label above the dropdown to tell the user what to do.
% The first input (fig) says which window the label belongs to.
%     'Text'       -> the words displayed
%     'Position'   -> [left bottom width height] measured INSIDE the window
%     'FontWeight' -> 'bold' makes the text heavier
uilabel(fig, ...
        'Text', 'Select a launch site:', ...
        'Position', [30 240 200 22], ...
        'FontWeight', 'bold');

% Create the dropdown menu itself.
%     'Items' -> the list of choices (our site names)
%     'Value' -> which item is selected when the window first opens.
%                siteNames{1} uses curly braces { } to pull the TEXT out of
%                the first cell (the first site, KSC).
%     'Position' -> placed just below the label, 460 px wide so that the
%                   longest site name fits.
% The handle is saved in "dd" so we can read which item is selected.
dd = uidropdown(fig, ...
                'Items', siteNames, ...
                'Value', siteNames{1}, ...
                'Position', [30 210 460 25]);

% Create a second label that will display the results (lat, lon, altitude).
% It starts out with empty text; the update function fills it in.
%     'VerticalAlignment' -> 'top' makes text start at the top of the box
%                            and grow downward, like normal writing.
%     'FontSize'          -> text size in points.
resultLabel = uilabel(fig, ...
                      'Position', [30 40 460 150], ...
                      'VerticalAlignment', 'top', ...
                      'FontSize', 14, ...
                      'Text', '');

%% ------------------------------------------------------------------------
%  SECTION 3: CONNECT THE DROPDOWN TO AN ACTION (CALLBACK)
% -------------------------------------------------------------------------
% A "callback" is a function MATLAB runs automatically when the user does
% something, in this case when they change the dropdown choice.
%
% "ValueChangedFcn" is the dropdown property that holds that function.
%
% The "@(src, ~) ..." is an ANONYMOUS FUNCTION (a small one-line function
% with no name):
%     src -> the component that triggered the event (the dropdown)
%     ~   -> the event data, which we don't need, so "~" ignores it
% It then calls our own function "updateSite" (defined at the bottom of
% this file) and hands it the dropdown, the data table, and the result label.
dd.ValueChangedFcn = @(src, ~) updateSite(src, sites, resultLabel);

% Callbacks only run when the user CHANGES something. To make the window
% show information for the first site as soon as it opens, we call the
% function once manually.
updateSite(dd, sites, resultLabel);

%% ------------------------------------------------------------------------
%  SECTION 4: CONFIRM BUTTON AND PAUSING THE SCRIPT
% -------------------------------------------------------------------------
% Create a button the user clicks when they're happy with their choice.
%     'Text'             -> the label on the button
%     'Position'         -> centered near the bottom of the window
%     'ButtonPushedFcn'  -> the callback to run when clicked. Here
%                           "uiresume(fig)" tells MATLAB to un-pause the
%                           script that is waiting on the line below.
% "~, ~" means we ignore both inputs MATLAB passes to the callback.
uibutton(fig, ...
         'Text', 'Confirm Launch Site', ...
         'Position', [175 10 170 28], ...
         'ButtonPushedFcn', @(~, ~) uiresume(fig));

% "uiwait" pauses the script right here until uiresume is called (button
% click) or the window is closed. Without this pause, the script would
% reach the end immediately and never give the user time to choose.
uiwait(fig);

% SAFETY CHECK: if the user closed the window with the X instead of clicking
% Confirm, the dropdown "dd" no longer exists and reading from it would
% cause an error. "isvalid" checks whether the window still exists.
% The "~" means NOT, so this reads: "if the window is NOT valid, stop."
% "return" ends the script cleanly.
if ~isvalid(fig)
    disp('Window closed before a launch site was confirmed.');
    return;
end

%% ------------------------------------------------------------------------
%  SECTION 5: SAVE THE CONFIRMED CHOICE FOR LATER PARTS OF THE PROJECT
% -------------------------------------------------------------------------
% Find which row of the table matches the selected name.
%     dd.Value                  -> the text of the selected dropdown item
%     strcmp(sites(:,1), ...)   -> compares every name in column 1 to the
%                                  selected text; gives true (1) for the
%                                  match and false (0) for all others
%     find(...)                 -> returns the position (row number) of the
%                                  true value
idx = find(strcmp(sites(:,1), dd.Value));

% Store the selected site's information in a STRUCT. A struct groups related
% values under one name, with named "fields" accessed using a dot. Later
% code can then simply use launchSite.lat_deg, launchSite.alt_m, etc.
% Curly braces { } pull the actual value out of the cell array.
launchSite.name     = sites{idx,1};   % site name (text)
launchSite.lat_deg  = sites{idx,2};   % latitude in degrees
launchSite.lon_deg  = sites{idx,3};   % longitude in degrees
launchSite.alt_m    = sites{idx,4};   % altitude in meters above sea level

% Print the confirmed selection to the Command Window.
% "fprintf" prints formatted text. Format codes act as placeholders:
%     %s    -> insert text
%     %.4f  -> insert a number with 4 digits after the decimal point
%     %.1f  -> insert a number with 1 digit after the decimal point
%     \n    -> start a new line
fprintf('\nConfirmed launch site: %s\n', launchSite.name);
fprintf('  Latitude : %.4f deg\n', launchSite.lat_deg);
fprintf('  Longitude: %.4f deg\n', launchSite.lon_deg);
fprintf('  Altitude : %.1f m above sea level\n', launchSite.alt_m);

%% ------------------------------------------------------------------------
%  LOCAL FUNCTION: updateSite
% -------------------------------------------------------------------------
% In a script file, local functions must be placed at the END of the file.
% This function is called every time the dropdown changes (and once at
% startup). It looks up the selected site and updates the display.
%
% INPUTS:
%     dropdown -> the dropdown menu component (so we can read its Value)
%     sites    -> the cell array of site data
%     label    -> the text label where results are displayed
function updateSite(dropdown, sites, label)

    % Find the row number of the currently selected site (same method as
    % in Section 5).
    idx = find(strcmp(sites(:,1), dropdown.Value));

    % Pull the numbers for that row into easy-to-read variable names.
    lat = sites{idx,2};   % latitude in degrees
    lon = sites{idx,3};   % longitude in degrees
    alt = sites{idx,4};   % altitude in meters

    % Build the text shown in the window using "sprintf", which works like
    % fprintf but RETURNS the text instead of printing it.
    %
    % Details:
    %   - abs(lat) and abs(lon) give positive numbers because we write the
    %     compass letter (N or W) after them instead of using a minus sign.
    %   - char(176) is the degree symbol (the ° character).
    %   - [char(176) 'N'] joins the degree symbol and the letter N into one
    %     piece of text.
    %   - "\n\n" makes a blank line; "\n" makes a normal line break.
    %   - The "..." continues the statement onto the next line.
    label.Text = sprintf(['Site: %s\n\n' ...
                          'Latitude:  %.4f%s\n' ...
                          'Longitude: %.4f%s\n' ...
                          'Altitude:  %.1f m above sea level'], ...
                          sites{idx,1}, ...
                          abs(lat), [char(176) 'N'], ...
                          abs(lon), [char(176) 'W'], ...
                          alt);

    % Also print a one-line summary to the Command Window each time the
    % selection changes. Here the longitude is shown with its sign
    % (negative = West), which is the form you'll use in calculations.
    fprintf('Selected: %s | Lat %.4f, Lon %.4f, Alt %.1f m\n', ...
            sites{idx,1}, lat, lon, alt);

    function po = ParkingOrbit(alt_km, inc_deg, launchSite, tLaunch, coastAngle_deg, pass)
% PARKINGORBIT  Initial state of the spacecraft in its circular parking orbit.
%
% Finds the orbit plane that passes over the launch site at launch time,
% places the spacecraft over the site (orbit insertion), then moves it
% "coastAngle_deg" further around the orbit to the point where the
% translunar injection (TLI) burn will happen.
%
% INPUTS:
%   alt_km         - parking orbit altitude above Earth's surface [km]
%   inc_deg        - orbit inclination [deg]; must be >= |site latitude|
%   launchSite     - struct from launch_site_selector (.lat_deg, .lon_deg)
%   tLaunch        - launch time, 'yyyy-MM-dd HH:mm:ss' (UT)
%   coastAngle_deg - (optional) degrees travelled after insertion before
%                    TLI. Can exceed 360 (multiple laps). Default 0.
%                    THIS IS THE VALUE TARGETING WILL ADJUST LATER.
%   pass           - (optional) 'ascending' (heading north-east, default)
%                    or 'descending' (heading south-east)
%
% OUTPUT (struct), all in the Earth-centered inertial frame:
%   po.r0, po.v0   - position [km] / velocity [km/s] at insertion (3x1)
%   po.r,  po.v    - position / velocity at the TLI point (3x1)
%   po.tCoast      - time from insertion to TLI point [s]
%   po.radius      - orbit radius [km]
%   po.speed       - circular orbit speed [km/s]
%   po.period      - orbit period [s]
%   po.RAAN_deg    - right ascension of ascending node [deg]
%   po.u0_deg      - argument of latitude at insertion [deg]
%   po.uTLI_deg    - argument of latitude at TLI point [deg]
%
% SIMPLIFICATIONS (list these on the error slide):
%   - Spherical Earth, launch-site altitude ignored
%   - Rocket reaches orbit directly over the launch site (no downrange
%     travel during ascent, ascent takes zero time)
%   - GMST formula gives Earth's rotation in an "equator of date" frame;
%     ICRF differs from it by ~0.4 deg of precession around 2027
%
% EXAMPLE:
%   site.lat_deg = 28.6084;  site.lon_deg = -80.6043;   % KSC
%   po = ParkingOrbit(185, 28.6084, site, '2027-01-01 00:00:00', 90);

if nargin < 5, coastAngle_deg = 0; end
if nargin < 6, pass = 'ascending'; end

%% 1. Constants
muE = 398600.4418;   % Earth gravitational parameter [km^3/s^2]
RE  = 6378.137;      % Earth equatorial radius [km]

%% 2. Circular orbit size and speed
R = RE + alt_km;             % orbit radius [km]
V = sqrt(muE / R);           % circular speed [km/s]
n = V / R;                   % angular rate [rad/s]

%% 3. Check that the site can reach this inclination
% An orbit can't pass over a latitude higher than its inclination, so
% e.g. KSC (28.6 N) can't launch straight into a 10 deg orbit.
lat = deg2rad(launchSite.lat_deg);
lon = deg2rad(launchSite.lon_deg);
inc = deg2rad(inc_deg);

ratio = sin(lat) / sin(inc);
if abs(ratio) > 1 + 1e-12
    error(['ParkingOrbit: inclination %.2f deg is below the launch ' ...
           'site latitude %.2f deg - that orbit never passes over the site.'], ...
           inc_deg, launchSite.lat_deg);
end
ratio = max(min(ratio, 1), -1);   % guard against rounding just past 1

%% 4. Where is the launch site in inertial space at launch?
% Earth rotates under the inertial frame. GMST is the angle between the
% inertial X axis and the Greenwich meridian; adding the site longitude
% gives the site's "local sidereal time" theta.
jd    = juliandate(datetime(tLaunch, 'InputFormat', 'yyyy-MM-dd HH:mm:ss'));
theta = deg2rad(gmst_deg(jd)) + lon;

%% 5. Solve for the orbit plane that passes over the site
% Spherical trigonometry for a point on an inclined orbit:
%   sin(lat)   = sin(inc) * sin(u)             -> u = argument of latitude
%   tan(delta) = cos(inc) * tan(u)             -> delta = longitude past node
% where u is measured from the ascending node along the orbit, and delta
% is measured along the equator. Then RAAN = theta - delta.
u0 = asin(ratio);                      % ascending pass (moving north)
if strcmpi(pass, 'descending')
    u0 = pi - u0;                      % descending pass (moving south)
end

delta = atan2(cos(inc) * sin(u0), cos(u0));
RAAN  = mod(theta - delta, 2*pi);

%% 6. State at insertion and at the TLI point
[po.r0, po.v0] = circ_state(R, V, RAAN, inc, u0);

uTLI = u0 + deg2rad(coastAngle_deg);
[po.r, po.v] = circ_state(R, V, RAAN, inc, uTLI);

po.tCoast   = deg2rad(coastAngle_deg) / n;
po.radius   = R;
po.speed    = V;
po.period   = 2*pi / n;
po.RAAN_deg = rad2deg(RAAN);
po.u0_deg   = rad2deg(u0);
po.uTLI_deg = mod(rad2deg(uTLI), 360);

%% 7. Self-check: insertion point should sit right above the site
siteHat = [cos(lat)*cos(theta); cos(lat)*sin(theta); sin(lat)];
errDeg  = rad2deg(acos(max(min(dot(po.r0/R, siteHat), 1), -1)));
if errDeg > 1e-6
    warning('ParkingOrbit: insertion point is %.4f deg off the site.', errDeg);
end

end


%% Local function: position and velocity on a circular orbit
function [r, v] = circ_state(R, V, RAAN, inc, u)
% Standard rotation from orbital elements to inertial coordinates for a
% circular orbit (eccentricity = 0, so only RAAN, inc, and u matter).
cO = cos(RAAN);  sO = sin(RAAN);
ci = cos(inc);   si = sin(inc);
cu = cos(u);     su = sin(u);

r = R * [cO*cu - sO*su*ci;
         sO*cu + cO*su*ci;
         su*si];

% Velocity is perpendicular to r, in the orbit plane, in the direction of
% motion (derivative of r with respect to u, scaled to speed V)
v = V * [-cO*su - sO*cu*ci;
         -sO*su + cO*cu*ci;
          cu*si];
end


%% Local function: Greenwich Mean Sidereal Time
function g = gmst_deg(jd)
% IAU 1982 GMST formula (Vallado, "Fundamentals of Astrodynamics").
% Input: Julian date (UT). Output: GMST in degrees, 0-360.
Tc = (jd - 2451545.0) / 36525;   % Julian centuries since J2000
g  = 280.46061837 + 360.98564736629 * (jd - 2451545.0) ...
     + 0.000387933 * Tc^2 - Tc^3 / 38710000;
g  = mod(g, 360);

%% run_parking_orbit.m
% =========================================================================
% PART 2: LINKING THE LAUNCH SITE SELECTOR TO THE PARKING ORBIT CODE
% Lunar Free-Return Trajectory Project
% =========================================================================
% PURPOSE:
%   This script is the "bridge" between the two pieces of the project:
%
%       launch_site_selector.m  --->  run_parking_orbit.m  --->  ParkingOrbit.m
%       (produces launchSite)         (this file: passes data)   (computes orbit)
%
%   Step 1: Runs launch_site_selector.m so the user picks a launch site.
%   Step 2: Takes the "launchSite" struct that script creates.
%   Step 3: Sets the remaining mission inputs ParkingOrbit needs.
%   Step 4: Calls ParkingOrbit with those inputs.
%   Step 5: Displays the results.
%
%   NEITHER launch_site_selector.m NOR ParkingOrbit.m IS MODIFIED.
%
% FILES NEEDED (all in the SAME folder, or on the MATLAB path):
%   - launch_site_selector.m
%   - ParkingOrbit.m   (must be saved with exactly this file name)
%   - run_parking_orbit.m  (this file)
%
% TOOLBOX NOTE:
%   ParkingOrbit.m calls juliandate (Aerospace Toolbox) and deg2rad (base
%   MATLAB in R2021b+, Mapping Toolbox in older versions). If you get an
%   "Undefined function" error, check that those toolboxes are installed.
% =========================================================================

%% ------------------------------------------------------------------------
%  SECTION 1: RUN THE LAUNCH SITE SELECTOR
% -------------------------------------------------------------------------
% Calling a script by its name (without the .m) runs it as if its lines
% were typed right here. That means every variable it creates, including
% the "launchSite" struct, ends up in this script's workspace.
%
% The selector begins with clear/clc/close all, which is fine here because
% this is the very first thing we do. The script then pauses (uiwait) until
% the user clicks "Confirm Launch Site".
launch_site_selector;

% SAFETY CHECK: if the user closed the selector window with the X instead
% of clicking Confirm, the selector exits early and never creates
% "launchSite". "exist('launchSite','var')" returns 0 if that variable
% does not exist. The "~" means NOT, so this reads "if launchSite does not
% exist, stop".
% "return" ends THIS script cleanly instead of crashing later on.
if ~exist('launchSite', 'var')
    disp('No launch site was confirmed. Run the script again and click Confirm.');
    return;
end

%% ------------------------------------------------------------------------
%  SECTION 2: MISSION INPUTS FOR THE PARKING ORBIT
% -------------------------------------------------------------------------
% ParkingOrbit needs six inputs. One of them (launchSite) comes straight
% from the selector. The other values are mission choices that YOU set
% here. Edit the numbers in this section to change the mission.

% --- Input 1: parking orbit altitude -------------------------------------
% Height of the circular orbit above Earth's surface, in kilometers.
% 185 km is the value used in ParkingOrbit's own example, and is typical
% of low Earth parking orbits.
alt_km = 185;

% --- Input 2: orbit inclination ------------------------------------------
% Tilt of the orbit relative to the equator, in degrees.
% RULE (enforced by ParkingOrbit): inclination must be >= the absolute
% value of the launch site's latitude, or the orbit never passes over the
% site and ParkingOrbit throws an error.
%
% Default here: use the site's own latitude. This is the smallest legal
% inclination for that site (for KSC that's about 28.6 deg, which is the
% classic Apollo-style low-energy choice). abs() is used so a site in the
% Southern Hemisphere (negative latitude) would also work.
%
% To pick your own inclination, replace the line below with a number, for
% example:  inc_deg = 30;
inc_deg = abs(launchSite.lat_deg);

% --- Input 3: launch site (comes from the selector) ----------------------
% Nothing to set here. The struct "launchSite" was created by
% launch_site_selector.m and already holds .lat_deg and .lon_deg, which are
% the fields ParkingOrbit reads. (It also holds .name and .alt_m, which
% ParkingOrbit ignores, so the extra fields cause no problem.)

% --- Input 4: launch time ------------------------------------------------
% Date and time of launch in Universal Time (UT), as text in exactly this
% format: 'yyyy-MM-dd HH:mm:ss'. This sets how far Earth has rotated, which
% in turn sets the orientation of the orbit plane.
tLaunch = '2027-01-01 00:00:00';

% --- Input 5: coast angle ------------------------------------------------
% How many degrees the spacecraft travels around the parking orbit after
% insertion before the translunar injection (TLI) burn. Can exceed 360 for
% multiple laps. Your team's targeting code will adjust this value later.
% 0 means the burn happens at the insertion point.
coastAngle_deg = 90;

% --- Input 6: which pass over the site -----------------------------------
% 'ascending'  -> spacecraft passes over the site heading north-east
% 'descending' -> spacecraft passes over the site heading south-east
passType = 'ascending';

%% ------------------------------------------------------------------------
%  SECTION 3: CALL ParkingOrbit
% -------------------------------------------------------------------------
% Everything is passed in the exact order ParkingOrbit expects:
%   ParkingOrbit(alt_km, inc_deg, launchSite, tLaunch, coastAngle_deg, pass)
%
% The output "po" is a struct holding the orbit results (positions,
% velocities, period, RAAN, and so on).
po = ParkingOrbit(alt_km, inc_deg, launchSite, tLaunch, coastAngle_deg, passType);

%% ------------------------------------------------------------------------
%  SECTION 4: DISPLAY THE RESULTS
% -------------------------------------------------------------------------
% Formatting codes used by fprintf below:
%   %s    -> insert text
%   %.2f  -> number with 2 digits after the decimal point
%   %.4f  -> number with 4 digits after the decimal point
%   \n    -> new line
% Positions and velocities are 3x1 column vectors [x; y; z] in the
% Earth-centered inertial (ECI) frame. Writing vector' (with an apostrophe)
% flips a column into a row so it prints on one line.

fprintf('\n=========== PARKING ORBIT RESULTS ===========\n');

% ----- Inputs used (echoed back so the printout is self-explanatory) -----
fprintf('\n--- Inputs ---\n');
fprintf('Launch site     : %s\n', launchSite.name);
fprintf('Site latitude   : %.4f deg\n', launchSite.lat_deg);
fprintf('Site longitude  : %.4f deg\n', launchSite.lon_deg);
fprintf('Launch time (UT): %s\n', tLaunch);
fprintf('Orbit altitude  : %.1f km\n', alt_km);
fprintf('Inclination     : %.4f deg\n', inc_deg);
fprintf('Pass type       : %s\n', passType);
fprintf('Coast angle     : %.2f deg\n', coastAngle_deg);

% ----- Orbit properties -----
fprintf('\n--- Orbit properties ---\n');
fprintf('Orbit radius    : %.3f km\n', po.radius);
fprintf('Circular speed  : %.4f km/s\n', po.speed);
% Period is stored in seconds; divide by 60 to show minutes.
fprintf('Orbit period    : %.2f min\n', po.period / 60);
fprintf('RAAN            : %.4f deg\n', po.RAAN_deg);

% ----- State at orbit insertion (directly over the launch site) -----
fprintf('\n--- At orbit insertion ---\n');
fprintf('Arg. of latitude: %.4f deg\n', po.u0_deg);
fprintf('Position r0     : [%.2f  %.2f  %.2f] km\n', po.r0');
fprintf('Velocity v0     : [%.4f  %.4f  %.4f] km/s\n', po.v0');

% ----- State at the TLI burn point -----
fprintf('\n--- At TLI point ---\n');
fprintf('Coast time      : %.2f min\n', po.tCoast / 60);
fprintf('Arg. of latitude: %.4f deg\n', po.uTLI_deg);
fprintf('Position r      : [%.2f  %.2f  %.2f] km\n', po.r');
fprintf('Velocity v      : [%.4f  %.4f  %.4f] km/s\n', po.v');

fprintf('\n=============================================\n');

% After this script finishes, the variables "launchSite" and "po" remain in
% the workspace, so the next stage (the TLI burn and trans-lunar coast)
% can use po.r and po.v as its starting position and velocity.
end
end