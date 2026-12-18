%% Vaihe 1: Työkansion tarkistus, datan luku ja noodien sijaintien piirto
clc; clear; close all;

% Siirry työkansioon
cd('C:\Users\ADMIN\OneDrive - Business College Helsinki\Pictures\TIES5370_Paikannus');
disp('Nykyinen kansio:');
pwd

% Lue mittausdata puolipisteellä (;) eroteltuna
data = readtable('mittausdata.csv', 'Delimiter', ';', 'TextType', 'string');

disp('Sarakkeiden nimet:');
disp(data.Properties.VariableNames);
disp('Ensimmäiset 5 riviä:');
disp(data(1:5, :));

% Tarkista kanavan 18 rivien määrä
ch18 = data(data.channel == 18, :);
fprintf('Kanavan 18 rivien määrä: %d\n', height(ch18));

% Noodien sijainnit (Liite A, Taulukko 1)
% Sarakkeet: [Noodi, x, y]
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

kohdeNode = 6;
refNodes  = [1, 2, 7, 8, 9];

figure('Name', 'Noodien sijainnit');
hold on; grid on; axis equal;

plot(noodit(:,2), noodit(:,3), 'ko', 'MarkerSize', 8, 'LineWidth', 1.5, 'DisplayName', 'Kaikki noodit (8 kpl)');

isRef = ismember(noodit(:,1), refNodes);
plot(noodit(isRef,2), noodit(isRef,3), 'bs', 'MarkerSize', 10, 'LineWidth', 2, 'DisplayName', 'Referenssinoodit {1,2,7,8,9}');

isKohde = (noodit(:,1) == kohdeNode);
plot(noodit(isKohde,2), noodit(isKohde,3), 'r^', 'MarkerSize', 11, 'LineWidth', 2, 'DisplayName', 'Paikannettava noodi 6');

for k = 1:size(noodit, 1)
    text(noodit(k,2) + 0.8, noodit(k,3) + 0.8, sprintf('%d', noodit(k,1)), 'FontWeight', 'bold');
end

xlabel('x [m]');
ylabel('y [m]');
title('Noodien suhteelliset sijainnit (Liite A, Taulukko 1)');
legend('Location', 'best');
hold off;