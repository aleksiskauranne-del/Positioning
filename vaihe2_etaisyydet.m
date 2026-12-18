%% Vaihe 2 (kohta 4.2.1): Kanava 18, 1 h RSSI-keskiarvot ja log-distance-etäisyydet
clc; clear; close all;

cd('C:\Users\ADMIN\OneDrive - Business College Helsinki\Pictures\TIES5370_Paikannus');

% Lue data
data = readtable('mittausdata.csv', 'Delimiter', ';', 'TextType', 'string');

% Muunna aikaleima datetime-tyypiksi
% Tarkistetaan muoto (esim. '2018-07-11 00:00')
ts = datetime(data.timestamp, 'InputFormat', 'yyyy-MM-dd HH:mm');
data.ts = ts;

% Suodata vain kanava 18
ch18 = data(data.channel == 18, :);

% Noodien numerot ja vastaavat heksa-ID:t (0x8101 -> 32513 jne.)
% Huom: noodi 3 ei ole käytössä
nodeNums = [1, 2, 4, 5, 6, 7, 8, 9];
nodeHexIDs = hex2dec(["8101", "8102", "8104", "8105", "8106", "8107", "8108", "8109"]);

kohdeNode = 6;
refNodes  = [1, 2, 7, 8, 9];

kohdeID = nodeHexIDs(nodeNums == kohdeNode);
refIDs  = arrayfun(@(n) nodeHexIDs(nodeNums == n), refNodes);

% Tarkistetaan kummatkin suunnat kanavalla 18, jotta näemme kummassa on dataa
% (Tehtävänannon 4.2.1.2 mukaan: sensorid <- neighbor eli linkki paikannettavan ja referenssien välillä)
mask_kohde_to_ref = (ch18.sensorid == kohdeID) & ismember(ch18.neighbor, refIDs);
mask_ref_to_kohde = ismember(ch18.sensorid, refIDs) & (ch18.neighbor == kohdeID);

fprintf('Kanava 18 yhteensä: %d riviä\n', height(ch18));
fprintf('Rivejä (sensorid = %d [0x%X], neighbor in ref): %d\n', kohdeID, kohdeID, sum(mask_kohde_to_ref));
fprintf('Rivejä (sensorid in ref, neighbor = %d [0x%X]): %d\n', kohdeID, kohdeID, sum(mask_ref_to_kohde));

% Lasketaan 1 h keskiarvot log-distance-mallia varten
% Parametrit tehtävänannon mukaan:
P0 = -28; % dBm
n  = 2;   % vaimennuskerroin
d0 = 1;   % m

% Valitaan se suunta, jossa on mittauksia (tarkistetaan tulosteesta kumpaa on enemmän)
if sum(mask_kohde_to_ref) >= sum(mask_ref_to_kohde)
    sub = ch18(mask_kohde_to_ref, :);
    otherNodeCol = "neighbor";
    disp('Käytetään suuntaa: sensorid = kohdenoodi, neighbor = referenssinoodi');
else
    sub = ch18(mask_ref_to_kohde, :);
    otherNodeCol = "sensorid";
    disp('Käytetään suuntaa: sensorid = referenssinoodi, neighbor = kohdenoodi');
end

% Pyöristetään aikaleima tasatunniksi (1 h)
sub.tunti = dateshift(sub.ts, 'start', 'hour');

% Koostetaan 1 h keskiarvot jokaiselle referenssinoodille
% Tuloksena aikataulukko (timetable), jossa jokainen sarake on yhden referenssinoodin 1 h keski-RSSI
kaikkiTunnit = unique(sub.tunti);
kaikkiTunnit = sort(kaikkiTunnit);

rssi1h = table(kaikkiTunnit, 'VariableNames', {'tunti'});
etaisyys1h = table(kaikkiTunnit, 'VariableNames', {'tunti'});

for idx = 1:numel(refNodes)
    rNum = refNodes(idx);
    rID  = refIDs(idx);
    rowsR = sub(sub.(otherNodeCol) == rID, :);

    if ~isempty(rowsR)
        g = groupsummary(rowsR, 'tunti', 'mean', 'rssi1');
        % Yhdistetään kaikkien tuntien listaan (puuttuvat tunnit saavat NaN)
        [tf, loc] = ismember(g.tunti, rssi1h.tunti);
        colMean = nan(height(rssi1h), 1);
        colMean(loc(tf)) = g.mean_rssi1(tf);
    else
        colMean = nan(height(rssi1h), 1);
    end

    varName = sprintf('node_%d', rNum);
    rssi1h.(varName) = colMean;

    % Log-distance-malli: Pr = P0 - 10*n*log10(d/d0)  =>  d = d0 * 10^((P0 - Pr)/(10*n))
    etaisyys1h.(varName) = d0 .* (10 .^ ((P0 - colMean) ./ (10 * n)));
end

disp('Ensimmäiset 10 tuntia - 1 h keskimääräiset RSSI-arvot [dBm]:');
disp(rssi1h(1:min(10, height(rssi1h)), :));

disp('Ensimmäiset 10 tuntia - etäisyysestimaatit [m]:');
disp(etaisyys1h(1:min(10, height(etaisyys1h)), :));

% Kuinka monella tunnilla on vähintään 3 referenssinoodin etäisyysestimaatti?
validCount = sum(~isnan(etaisyys1h{:, 2:end}), 2);
fprintf('Tunteja yhteensä: %d\n', height(etaisyys1h));
fprintf('Tunteja, joilla vähintään 3 referenssiä: %d\n', sum(validCount >= 3));

%% Vaihe 3 (kohta 4.2.2): Sijainnin laskenta (Lateration ja Min-Max)

% Noodien todelliset sijainnit (Liite A, Taulukko 1): [Noodi, x, y]
noodit = [
    1,  41.99,   9.35;
    2,   0.09, -21.14;
    4, -34.12,  16.95;
    5,   3.70,  21.40;
    6,   2.47,  -5.62;
    7, -17.51, -19.68;
    8, -15.91,   5.63;
    9,  19.30,  -6.89
    ];

% Haetaan paikannettavan noodin ja referenssinoodien koordinaatit oikeassa järjestyksessä
kohdePos = noodit(noodit(:,1) == kohdeNode, 2:3);

refCoords = zeros(numel(refNodes), 2);
for idx = 1:numel(refNodes)
    refCoords(idx, :) = noodit(noodit(:,1) == refNodes(idx), 2:3);
end

% Poimitaan etäisyysestimaatit taulukosta numeeriseksi matriisiksi (168 x 5)
etaisyysMat = etaisyys1h{:, 2:end};
nTunnit = size(etaisyysMat, 1);

% Matriisit sijaintiestimaateille (x_hat, y_hat) molemmille menetelmille
estLateration = nan(nTunnit, 2);
estMinMax     = nan(nTunnit, 2);

for i = 1:nTunnit
    dRow = etaisyysMat(i, :);
    valid = ~isnan(dRow);

    % Sijainnin laskentaan tarvitaan vähintään 3 referenssinoodia
    if sum(valid) >= 3
        x_r = refCoords(valid, 1);
        y_r = refCoords(valid, 2);
        d_r = dRow(valid)';

        % --- A. Lateration (linearisoitu pienimmän neliösumman menetelmä) ---
        % Vähennetään viimeisen (m:nnen) referenssinoodin yhtälö muista (1..m-1)
        A = [2 * (x_r(end) - x_r(1:end-1)), ...
            2 * (y_r(end) - y_r(1:end-1))];
        b = d_r(1:end-1).^2 - d_r(end)^2 ...
            - x_r(1:end-1).^2 + x_r(end)^2 ...
            - y_r(1:end-1).^2 + y_r(end)^2;

        posLat = mldivide(A, b); % sama kuin A \ b
        estLateration(i, :) = posLat';

        % --- B. Min-Max (Bounding Box) ---
        x_min = max(x_r - d_r);
        x_max = min(x_r + d_r);
        y_min = max(y_r - d_r);
        y_max = min(y_r + d_r);

        estMinMax(i, :) = [(x_min + x_max) / 2, (y_min + y_max) / 2];
    end
end

% Pikatarkistus: paikannusvirheet (Euklidinen etäisyys todellisesta sijainnista)
virheLateration = sqrt((estLateration(:,1) - kohdePos(1)).^2 + (estLateration(:,2) - kohdePos(2)).^2);
virheMinMax     = sqrt((estMinMax(:,1)     - kohdePos(1)).^2 + (estMinMax(:,2)     - kohdePos(2)).^2);

fprintf('\n--- Vaihe 3: Sijaintiestimaattien tarkistus ---\n');
fprintf('Todellinen sijainti (noodi %d): x = %.2f m, y = %.2f m\n', kohdeNode, kohdePos(1), kohdePos(2));
fprintf('Laskettuja estimaatteja (Lateration): %d / %d\n', sum(~isnan(estLateration(:,1))), nTunnit);
fprintf('Laskettuja estimaatteja (Min-Max):    %d / %d\n', sum(~isnan(estMinMax(:,1))), nTunnit);

disp('Ensimmäiset 5 tuntia - Lateration [x_hat, y_hat, virhe_m]:');
disp([estLateration(1:5, :), virheLateration(1:5)]);

disp('Ensimmäiset 5 tuntia - Min-Max [x_hat, y_hat, virhe_m]:');
disp([estMinMax(1:5, :), virheMinMax(1:5)]);

fprintf('Keskivirhe (alustava tarkistus) - Lateration: %.2f m | Min-Max: %.2f m\n', ...
    mean(virheLateration, 'omitnan'), mean(virheMinMax, 'omitnan'));

%% Vaihe 4 (Tehtävä 3, kohdat 1-4): Kuvat 1-3 ja Taulukko 1

% Poistetaan mahdolliset NaN-rivit (jos niitä joskus olisi)
validIdx = ~isnan(virheLateration) & ~isnan(virheMinMax);
t_valid  = kaikkiTunnit(validIdx);
errLat   = virheLateration(validIdx);
errMM    = virheMinMax(validIdx);
estLatV  = estLateration(validIdx, :);
estMMV   = estMinMax(validIdx, :);

% Apufunktio tunnuslukujen laskemiseen
laskeTunnusluvut = @(v) [ ...
    mean(v), ...
    std(v), ...
    min(v), ...
    max(v), ...
    prctile(v, 50), ...
    prctile(v, 90) ...
];

statsLat = laskeTunnusluvut(errLat);
statsMM  = laskeTunnusluvut(errMM);

% --- TAULUKKO 1 ---
Taulukko1 = table( ...
    ["A. Lateration"; "B. Min-Max"], ...
    [statsLat(1); statsMM(1)], ...
    [statsLat(2); statsMM(2)], ...
    [statsLat(3); statsMM(3)], ...
    [statsLat(4); statsMM(4)], ...
    [statsLat(5); statsMM(5)], ...
    [statsLat(6); statsMM(6)], ...
    'VariableNames', {'Menetelma', 'Mean_m', 'SD_m', 'Min_m', 'Max_m', 'P50_m', 'P90_m'} ...
);

fprintf('\n--- TAULUKKO 1: Paikannusvirheen tunnusluvut [m] ---\n');
disp(Taulukko1);

% --- KUVA 1: Todelliset sijainnit, referenssit, kohdenoodi ja estimaatit (oma kuva A ja B) ---
isRef = ismember(noodit(:,1), refNodes);
isKoh = (noodit(:,1) == kohdeNode);

% Kuva 1A: Lateration
fig1a = figure('Name', 'Kuva 1A - Lateration');
hold on; grid on; axis equal; box on;
plot(noodit(:,2), noodit(:,3), 'ko', 'MarkerSize', 7, 'LineWidth', 1.3, 'DisplayName', 'Kaikki noodit (8 kpl)');
plot(noodit(isRef,2), noodit(isRef,3), 'bs', 'MarkerSize', 9, 'LineWidth', 1.8, 'DisplayName', 'Referenssinoodit');
plot(estLatV(:,1), estLatV(:,2), 'c.', 'MarkerSize', 10, 'DisplayName', 'Estimaatit (Lateration)');
plot(noodit(isKoh,2), noodit(isKoh,3), 'r^', 'MarkerSize', 11, 'LineWidth', 2, 'DisplayName', 'Todellinen sijainti (noodi 6)');
for k = 1:size(noodit, 1)
    text(noodit(k,2) + 0.8, noodit(k,3) + 0.8, sprintf('%d', noodit(k,1)), 'FontWeight', 'bold');
end
xlabel('x [m]');
ylabel('y [m]');
title('KUVA 1A: Sijaintiestimaatit – Lateration');
legend('Location', 'best');
hold off;

% Kuva 1B: Min-Max
fig1b = figure('Name', 'Kuva 1B - Min-Max');
hold on; grid on; axis equal; box on;
plot(noodit(:,2), noodit(:,3), 'ko', 'MarkerSize', 7, 'LineWidth', 1.3, 'DisplayName', 'Kaikki noodit (8 kpl)');
plot(noodit(isRef,2), noodit(isRef,3), 'bs', 'MarkerSize', 9, 'LineWidth', 1.8, 'DisplayName', 'Referenssinoodit');
plot(estMMV(:,1), estMMV(:,2), 'g.', 'MarkerSize', 10, 'DisplayName', 'Estimaatit (Min-Max)');
plot(noodit(isKoh,2), noodit(isKoh,3), 'r^', 'MarkerSize', 11, 'LineWidth', 2, 'DisplayName', 'Todellinen sijainti (noodi 6)');
for k = 1:size(noodit, 1)
    text(noodit(k,2) + 0.8, noodit(k,3) + 0.8, sprintf('%d', noodit(k,1)), 'FontWeight', 'bold');
end
xlabel('x [m]');
ylabel('y [m]');
title('KUVA 1B: Sijaintiestimaatit – Min-Max');
legend('Location', 'best');
hold off;

% --- KUVA 2: Paikannusvirhe ajan suhteen ---
fig2 = figure('Name', 'Kuva 2 - Paikannusvirhe ajan suhteen');
hold on; grid on; box on;
plot(t_valid, errLat, '-', 'LineWidth', 1.4, 'DisplayName', 'A. Lateration');
plot(t_valid, errMM,  '-', 'LineWidth', 1.4, 'DisplayName', 'B. Min-Max');
xlabel('Aika');
ylabel('Paikannusvirhe [m]');
title('KUVA 2: Paikannusvirhe ajan funktiona');
legend('Location', 'best');
hold off;

% --- KUVA 3: Empiirinen kertymäfunktio (CDF) + 50% ja 90% persentiilit ---
fig3 = figure('Name', 'Kuva 3 - CDF');
hold on; grid on; box on;

[fLat, xLat] = ecdf(errLat);
[fMM,  xMM]  = ecdf(errMM);

p50_lat = statsLat(5); p90_lat = statsLat(6);
p50_mm  = statsMM(5);  p90_mm  = statsMM(6);

% 50 % ja 90 % vaakaviivat (piilotettu selitteestä, ei data1/data2-merkintöjä)
yline(0.5, '--k', '50 %', ...
    'LineWidth', 1.0, ...
    'LabelHorizontalAlignment', 'left', ...
    'HandleVisibility', 'off');
yline(0.9, ':k', '90 %', ...
    'LineWidth', 1.1, ...
    'LabelHorizontalAlignment', 'left', ...
    'HandleVisibility', 'off');

% Pystyviivat persentiilien kohdalle (piilotettu selitteestä)
xline(p50_mm,  ':r', 'LineWidth', 0.9, 'HandleVisibility', 'off');
xline(p90_mm,  ':r', 'LineWidth', 0.9, 'HandleVisibility', 'off');
xline(p50_lat, ':b', 'LineWidth', 0.9, 'HandleVisibility', 'off');
xline(p90_lat, ':b', 'LineWidth', 0.9, 'HandleVisibility', 'off');

% Varsinaiset CDF-käyrät
hCDF_lat = plot(xLat, fLat, '-', 'LineWidth', 1.6, 'DisplayName', 'A. Lateration (CDF)');
hCDF_mm  = plot(xMM,  fMM,  '-', 'LineWidth', 1.6, 'DisplayName', 'B. Min-Max (CDF)');

% Persentiilipisteet (50 % ja 90 %)
hP50_lat = plot(p50_lat, 0.5, 'bo', 'MarkerSize', 7, 'LineWidth', 1.5, ...
    'DisplayName', sprintf('Lateration P50 (%.2f m)', p50_lat));
hP90_lat = plot(p90_lat, 0.9, 'b^', 'MarkerSize', 7, 'LineWidth', 1.5, ...
    'DisplayName', sprintf('Lateration P90 (%.2f m)', p90_lat));
hP50_mm  = plot(p50_mm,  0.5, 'ro', 'MarkerSize', 7, 'LineWidth', 1.5, ...
    'DisplayName', sprintf('Min-Max P50 (%.2f m)', p50_mm));
hP90_mm  = plot(p90_mm,  0.9, 'r^', 'MarkerSize', 7, 'LineWidth', 1.5, ...
    'DisplayName', sprintf('Min-Max P90 (%.2f m)', p90_mm));

% Arvomerkinnät suoraan kuvaajaan
text(p50_mm  + 0.6, 0.47, sprintf('%.2f m', p50_mm),  'Color', 'r', 'FontSize', 8.5, 'FontWeight', 'bold');
text(p50_lat + 0.6, 0.47, sprintf('%.2f m', p50_lat), 'Color', 'b', 'FontSize', 8.5, 'FontWeight', 'bold');
text(p90_mm  + 0.6, 0.88, sprintf('%.2f m', p90_mm),  'Color', 'r', 'FontSize', 8.5, 'FontWeight', 'bold');
text(p90_lat + 0.6, 0.88, sprintf('%.2f m', p90_lat), 'Color', 'b', 'FontSize', 8.5, 'FontWeight', 'bold');

xlim([0, max([xLat; xMM]) * 1.03]);
ylim([0, 1.03]);
xlabel('Paikannusvirhe [m]');
ylabel('Kertymäfunktio F(x)');
title('KUVA 3: Paikannusvirheen empiirinen kertymäfunktio (CDF)');

leg3 = legend([hCDF_lat, hCDF_mm, hP50_lat, hP90_lat, hP50_mm, hP90_mm], ...
    'Location', 'southeast');
set(leg3, 'Box', 'on', 'FontSize', 8.5);
hold off;

% Tallennetaan kuvat PNG-muodossa raporttia varten
exportgraphics(fig1a, 'Kuva1A_Lateration.png', 'Resolution', 300);
exportgraphics(fig1b, 'Kuva1B_MinMax.png', 'Resolution', 300);
exportgraphics(fig2,  'Kuva2_VirheAjanSuhteen.png', 'Resolution', 300);
exportgraphics(fig3,  'Kuva3_CDF.png', 'Resolution', 300);