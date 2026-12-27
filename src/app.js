// A brief welcome animation, then the existing team picker.
window.setTimeout(() => {
  showScreen('team-picker');
}, window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 300 : 1800);

const teams = [
  ['ATL', 'Atlanta Hawks'],
  ['BOS', 'Boston Celtics'],
  ['BKN', 'Brooklyn Nets'],
  ['CHA', 'Charlotte Hornets'],
  ['CHI', 'Chicago Bulls'],
  ['CLE', 'Cleveland Cavaliers'],
  ['DAL', 'Dallas Mavericks'],
  ['DEN', 'Denver Nuggets'],
  ['DET', 'Detroit Pistons'],
  ['GSW', 'Golden State Warriors'],
  ['HOU', 'Houston Rockets'],
  ['IND', 'Indiana Pacers'],
  ['LAC', 'LA Clippers'],
  ['LAL', 'Los Angeles Lakers'],
  ['MEM', 'Memphis Grizzlies'],
  ['MIA', 'Miami Heat'],
  ['MIL', 'Milwaukee Bucks'],
  ['MIN', 'Minnesota Timberwolves'],
  ['NOP', 'New Orleans Pelicans'],
  ['NYK', 'New York Knicks'],
  ['OKC', 'Oklahoma City Thunder'],
  ['ORL', 'Orlando Magic'],
  ['PHI', 'Philadelphia 76ers'],
  ['PHX', 'Phoenix Suns'],
  ['POR', 'Portland Trail Blazers'],
  ['SAC', 'Sacramento Kings'],
  ['SAS', 'San Antonio Spurs'],
  ['TOR', 'Toronto Raptors'],
  ['UTA', 'Utah Jazz'],
  ['WAS', 'Washington Wizards'],
];

const storageKey = 'tipoff.favouriteTeam';
const teamNameFor = (id) => teams.find(([teamId]) => teamId === id)?.[1];

function showScreen(id) {
  for (const screen of document.querySelectorAll('[data-screen]')) {
    screen.hidden = screen.id !== id;
  }
  const heading = document.querySelector(`#${id} h1`);
  if (heading) {
    heading.tabIndex = -1;
    heading.focus({ preventScroll: true });
  }
}
const status = document.querySelector('#status');
const save = document.querySelector('#save');
let savedTeam;
try { savedTeam = localStorage.getItem(storageKey); } catch { /* Selection still works when storage is unavailable. */ }

document.querySelector('#teams').innerHTML = teams.map(([id, name]) => `
  <label class="team">
    <input type="radio" name="team" value="${id}" ${id === savedTeam ? 'checked' : ''} required>
    <span class="team-content"><img class="team-logo" src="assets/team_logos/${id}.svg" alt="" aria-hidden="true"><span class="name">${name}</span></span>
  </label>
`).join('');

const currentTeam = () => document.querySelector('input[name="team"]:checked');
save.disabled = !currentTeam();
if (currentTeam()) status.textContent = `Your favourite: ${teamNameFor(savedTeam)}.`;

document.querySelector('#team-form').addEventListener('change', () => {
  save.disabled = false;
  status.textContent = 'Ready when you are.';
});

document.querySelector('#team-form').addEventListener('submit', (event) => {
  event.preventDefault();
  const selected = currentTeam();
  if (!selected) return;
  try {
    localStorage.setItem(storageKey, selected.value);
    const teamName = teamNameFor(selected.value);
    const logo = document.querySelector('#confirmation-logo');
    logo.src = `assets/team_logos/${selected.value}.svg`;
    logo.alt = `${teamName} logo`;
    document.querySelector('#confirmation-message').textContent = `Your favourite team is now the ${teamName}.`;
    savedTeam = selected.value;
    document.querySelector('#saved-week').hidden = false;
    requestWeeklySnapshot();
    showScreen('confirmation');
  } catch {
    status.textContent = 'Your choice couldn’t be saved. Please try again.';
  }
});

document.querySelector('#exit').addEventListener('click', () => {
  if (window.webkit?.messageHandlers?.exitApp) {
    window.webkit.messageHandlers.exitApp.postMessage('quit');
  } else {
    document.querySelector('#exit-help').textContent = 'You can close this browser tab. In the Mac app, this button exits Tipoff.';
  }
});


// The native wrapper owns network access and the single on-disk cache.
let weeklyResult;
let weeklyRequestID;
let requestedWeek;
const weeklyStatus = document.querySelector('#weekly-status');
const weeklyWarning = document.querySelector('#weekly-warning');
const gamesContainer = document.querySelector('#weekly-games');

function localWeekKey() {
  const date = new Date();
  date.setDate(date.getDate() - date.getDay());
  return `${date.getFullYear()}-${date.getMonth()}-${date.getDate()}-${Intl.DateTimeFormat().resolvedOptions().timeZone}`;
}
function requestWeeklySnapshot() {
  if (!teamNameFor(savedTeam)) return;
  requestedWeek = localWeekKey();
  weeklyRequestID = String(Date.now()) + Math.random();
  weeklyResult = undefined;
  gamesContainer.replaceChildren();
  document.querySelector('#weekly-stats').hidden = true;
  document.querySelector('#weekly-injuries').hidden = true;
  weeklyWarning.hidden = true;
  weeklyStatus.textContent = 'Collecting your weekly snapshot. Free sources may take a minute or two…';
  if (window.webkit?.messageHandlers?.weeklySnapshot) {
    window.webkit.messageHandlers.weeklySnapshot.postMessage({ team: savedTeam, requestID: weeklyRequestID });
  } else {
    weeklyStatus.textContent = 'Open Tipoff.app to collect NBA data. Browser previews do not fetch data.';
  }
}
window.checkWeeklySnapshot = (force = false) => {
  if (savedTeam && (force || requestedWeek !== localWeekKey())) requestWeeklySnapshot();
};
const shortDate = (date) => new Date(date).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
const localTime = (date) => new Date(date).toLocaleString(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
function textElement(tag, text, className) {
  const element = document.createElement(tag);
  element.textContent = text;
  if (className) element.className = className;
  return element;
}
function reportDate(date) {
  const parts = new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', month: '2-digit', day: '2-digit', year: 'numeric' }).formatToParts(new Date(date));
  const part = (type) => parts.find((p) => p.type === type).value;
  return `${part('month')}/${part('day')}/${part('year')}`;
}
window.receiveWeeklySnapshot = (result, requestID) => {
  if (requestID !== weeklyRequestID) return;
  weeklyResult = result;
  renderWeeklySnapshot();
};
function datasetSummary(snapshot, kind, data) {
  if (!data) return 'Unavailable.';
  const age = Date.now() - new Date(data.updatedAt).getTime();
  const wrongTeam = data.favourite !== savedTeam;
  const wrongWeek = data.week.start !== snapshot.week.start || data.week.timeZone !== snapshot.week.timeZone;
  const expired = kind === 'schedule' ? age >= 3600000 || wrongWeek : kind === 'standings' ? age >= 86400000 : wrongWeek;
  const stale = wrongTeam || expired || Boolean(snapshot.failures[kind]);
  const source = kind === 'injury' ? 'NBA official report' : 'ESPN';
  return `${stale ? 'STALE · ' : ''}${wrongTeam ? 'Previous favourite: ' + teamNameFor(data.favourite) + ' · ' : ''}${source} · updated ${localTime(data.updatedAt)}.${data.note ? ' ' + data.note : ''}`;
}
function renderWeeklySnapshot() {
  if (!weeklyResult) return;
  const { snapshot, error } = weeklyResult;
  gamesContainer.replaceChildren();
  const warnings = [error, ...Object.entries(snapshot?.failures || {}).map(([kind, value]) => `${kind}: ${value}`)].filter(Boolean);
  weeklyWarning.hidden = !warnings.length;
  weeklyWarning.textContent = warnings.join(' ');
  if (!snapshot) {
    weeklyStatus.textContent = 'Data unavailable. Your favourite team is saved. Try reopening the app later.';
    return;
  }
  const end = new Date(snapshot.week.end); end.setDate(end.getDate() - 1);
  weeklyStatus.textContent = `${teamNameFor(snapshot.team)} · ${shortDate(snapshot.week.start)}–${shortDate(end)} · ${snapshot.week.timeZone}. Schedule: ${datasetSummary(snapshot, 'schedule', snapshot.schedule)}`;
  const games = snapshot.schedule?.value || [];
  const report = snapshot.injury?.value;
  const injuryCurrent = snapshot.injury?.favourite === savedTeam && snapshot.injury?.week.start === snapshot.week.start && snapshot.injury?.week.timeZone === snapshot.week.timeZone;
  if (!snapshot.schedule) gamesContainer.append(textElement('p', 'Schedule unavailable. This does not mean there are no games.'));
  else if (!games.length) gamesContainer.append(textElement('p', 'No games listed in the saved schedule for this week.'));
  if (snapshot.schedule && (snapshot.schedule.favourite !== savedTeam || snapshot.schedule.week.start !== snapshot.week.start)) {
    gamesContainer.append(textElement('p', `Previous schedule for ${teamNameFor(snapshot.schedule.favourite)}, week of ${shortDate(snapshot.schedule.week.start)}.`, 'data-warning'));
  }
  for (const game of games) {
    const card = document.createElement('article'); card.className = 'game-card';
    const heading = document.createElement('h2');
    heading.className = 'matchup';
    for (const [index, team] of [game.away, game.home].entries()) {
      if (index) heading.append(textElement('span', 'vs', 'matchup-divider'));
      const side = document.createElement('span'); side.className = 'matchup-team';
      const logo = document.createElement('img');
      logo.src = `assets/team_logos/${team}.svg`;
      logo.alt = ''; logo.className = 'team-logo';
      side.append(logo, textElement('span', teamNameFor(team)));
      heading.append(side);
    }
    card.append(heading);
    const time = game.timeConfirmed === true ? localTime(game.start) : `Listed date: ${shortDate(game.start)} · start time unconfirmed`;
    card.append(textElement('p', `${game.status || 'Status unavailable'} · ${time}${game.seasonType === 3 ? ' · Playoffs' : ''}`, 'game-time'));
    const matchup = `${game.away}@${game.home}`;
    const date = reportDate(game.start);
    for (const team of [game.away, game.home]) {
      card.append(textElement('h3', teamNameFor(team)));
      const coverage = injuryCurrent && game.timeConfirmed === true ? report?.coverage.find((c) => c.team === team && c.matchup === matchup && c.gameDate === date) : null;
      const injuries = coverage ? report.rows.filter((i) => i.team === team && i.matchup === matchup && i.gameDate === date) : [];
      if (!coverage || coverage.state !== 'reported') card.append(textElement('p', coverage?.state === 'notSubmitted' ? 'Report not yet submitted — availability unknown.' : 'Report unavailable or incomplete — availability unknown.', 'availability'));
      for (const row of injuries) card.append(textElement('p', `${row.player} — ${row.status}${row.reason ? ': ' + row.reason : ''}`, 'injury-row'));
    }
    card.append(textElement('p', 'Weekly injury snapshot only. This does not confirm game-day availability.', 'snapshot-note'));
    gamesContainer.append(card);
  }
  const injuryContent = document.querySelector('#injury-content'); injuryContent.replaceChildren();
  document.querySelector('#weekly-injuries').hidden = false;
  injuryContent.append(textElement('p', `Weekly snapshot — ${datasetSummary(snapshot, 'injury', snapshot.injury)} Source report: ${report ? report.timestamp + ' ET' : 'unavailable'}.`, 'snapshot-note'));
  const scheduleCurrent = snapshot.schedule?.favourite === savedTeam && snapshot.schedule?.week.start === snapshot.week.start;
  const relevant = [...new Set([savedTeam, ...(scheduleCurrent ? games.flatMap((game) => [game.home, game.away]) : [])])];
  for (const team of relevant) {
    const group = document.createElement('article'); group.className = 'game-card';
    group.append(textElement('h3', teamNameFor(team)));
    const contexts = report?.coverage.filter((entry) => entry.team === team) || [];
    if (!contexts.length) group.append(textElement('p', 'No report entries in the frozen weekly snapshot — availability unknown.', 'availability'));
    for (const context of contexts) {
      const state = { reported: 'Reported', notSubmitted: 'Not yet submitted — availability unknown', unknown: 'Incomplete — availability unknown' }[context.state] || 'Unknown';
      group.append(textElement('p', `${context.gameDate} ET · ${context.matchup} · ${state}`, 'game-time'));
      for (const row of report.rows.filter((entry) => entry.team === team && entry.gameDate === context.gameDate && entry.matchup === context.matchup)) group.append(textElement('p', `${row.player} — ${row.status}${row.reason ? ': ' + row.reason : ''}`, 'injury-row'));
    }
    injuryContent.append(group);
  }
  const stats = document.querySelector('#stats-content'); stats.replaceChildren();
  document.querySelector('#weekly-stats').hidden = false;
  stats.append(textElement('h3', 'Standings'));
  stats.append(textElement('p', datasetSummary(snapshot, 'standings', snapshot.standings)));
  for (const team of relevant) {
    const row = snapshot.standings?.value.find((entry) => entry.team === team);
    stats.append(textElement('p', row ? `${teamNameFor(team)} · ${row.conference} · ${row.wins}–${row.losses} · ${(row.winPercentage * 100).toFixed(1)}%` : `${teamNameFor(team)} · Standings unavailable.`));
  }
  const playersSection = document.createElement('details');
  playersSection.append(textElement('summary', 'Regular-season player averages'));
  playersSection.append(textElement('p', datasetSummary(snapshot, 'players', snapshot.players)));
  playersSection.append(textElement('p', 'Per-game season averages, including all season teams for traded players. GP is games played.'));
  for (const team of relevant) {
    const rows = snapshot.players?.value.filter((entry) => entry.team === team) || [];
    playersSection.append(textElement('h3', teamNameFor(team)));
    if (!rows.length) playersSection.append(textElement('p', 'Player averages unavailable.'));
    for (const row of rows) playersSection.append(textElement('p', `${row.name} · ${row.gamesPlayed} GP · ${row.minutes.toFixed(1)} MIN · ${row.points.toFixed(1)} PTS · ${row.rebounds.toFixed(1)} REB · ${row.assists.toFixed(1)} AST`));
  }
  stats.append(playersSection);
}
for (const id of ['view-week', 'saved-week']) document.querySelector(`#${id}`).addEventListener('click', () => {
  showScreen('weekly');
  renderWeeklySnapshot();
});
document.querySelector('#change-team').addEventListener('click', () => showScreen('team-picker'));
document.querySelector('#saved-week').hidden = !teamNameFor(savedTeam);
if (teamNameFor(savedTeam)) requestWeeklySnapshot();

document.querySelector('#show-widget').addEventListener('click', () => {
  window.webkit?.messageHandlers?.showWidget?.postMessage('show');
});
