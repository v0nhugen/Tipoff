const bubble = document.querySelector('#speech-bubble');
const content = document.querySelector('#speech-content');
const ball = document.querySelector('#basketball');
const skip = document.querySelector('#skip-typing');
const announcement = document.querySelector('#speech-announcement');
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
let bubbleOpen = true;
let messageKey;
let previousTeam;
let lines = [];
let typingTimer;
let openHeight = 300;

// Native placement is based on the ball's screen location, independent of the message.
window.applyTipoffPlacement = (placement) => {
  const root = document.documentElement;
  for (const [name, value] of Object.entries({
    'ball-x': placement.ballX, 'ball-y': placement.ballY,
    'bubble-y': placement.bubbleY, 'bubble-height': placement.bubbleHeight,
    'bubble-width': placement.bubbleWidth, 'tail-x': placement.tailX,
  })) root.style.setProperty(`--${name}`, `${value}px`);
  root.dataset.placement = placement.vertical;
  root.dataset.positioned = 'true';
};

function bubbleLines(data) {
  if (!data.available) return [{ text: data.message || 'Today’s schedule is unavailable.' }];
  if (!data.games.length) return [{ text: data.stale ? 'No game is listed in the saved schedule. The data may be out of date.' : `No game today for ${data.teamNames?.[data.team] || 'your team'}. A little rest before tipoff!` }];
  const games = data.games.map(game => ({
    game,
    analysis: data.analyses?.find(item => item.gameID === game.id),
    brief: data.briefs?.find(item => item.gameID === game.id),
  }));
  if (games.some(({ analysis, brief }) => analysis?.rating && (!brief || brief.source === 'Preparing summary'))) {
    return [{ text: 'Loading game summary…', kind: 'loading' }];
  }
  const result = [];
  for (const { game, analysis, brief } of games) {
    const time = game.timeConfirmed === true ? new Date(game.start).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' }) : 'Time unconfirmed';
    result.push({ text: `${game.away} vs ${game.home} · ${time} · ${game.status || 'Status unavailable'}`, kind: 'game-info' });
    if (analysis?.rating) {
      result.push({ text: analysis.rating, kind: `rating ${analysis.tone}` });
      result.push({ text: brief.text });
    } else if (analysis?.note) {
      result.push({ text: analysis.note });
    }
  }
  return result;
}
function paint(count) {
  let remaining = count;
  for (const line of lines) {
    const visible = Math.max(0, Math.min(remaining, line.characters.length));
    line.node.textContent = line.characters.slice(0, visible).join('');
    line.node.classList.toggle('typing', visible > 0 && visible < line.characters.length);
    remaining -= line.characters.length;
  }
}
function finishTyping(announce = true) {
  window.clearTimeout(typingTimer);
  paint(Infinity);
  bubble.setAttribute('aria-busy', 'false');
  skip.hidden = true;
  if (announce && bubbleOpen) announcement.textContent = lines.map((line) => line.text).join('\n');
}
function requestLayout() {
  window.webkit?.messageHandlers?.widgetLayout?.postMessage({ open: bubbleOpen, height: openHeight });
}
function startTyping() {
  window.clearTimeout(typingTimer);
  let characterCount = 0;
  announcement.textContent = '';
  content.scrollTop = 0;
  if (lines.some(line => line.kind === 'loading')) { finishTyping(false); return; }
  if (reducedMotion.matches) { finishTyping(); return; }
  skip.hidden = false;
  bubble.setAttribute('aria-busy', 'true');
  const total = lines.reduce((sum, line) => sum + line.characters.length, 0);
  paint(0);
  const tick = () => {
    characterCount += 2;
    paint(characterCount);
    if (characterCount >= total) { finishTyping(); return; }
    typingTimer = window.setTimeout(tick, 20);
  };
  tick();
}
function setBubbleOpen(open) {
  bubbleOpen = open;
  bubble.hidden = !open;
  ball.setAttribute('aria-expanded', String(open));
}
function openBubble() {
  setBubbleOpen(true);
  requestLayout();
  startTyping();
}
function closeBubble() {
  finishTyping(false);
  setBubbleOpen(false);
  ball.focus({ preventScroll: true });
  requestLayout();
}
function renderLogos(games, records = {}) {
  const logos = document.querySelector('#matchup-logos');
  logos.replaceChildren();
  for (const game of games) {
    const pair = document.createElement('span'); pair.className = 'logo-pair';
    for (const [index, team] of [game.away, game.home].entries()) {
      if (index) pair.append(document.createTextNode('vs'));
      const image = document.createElement('img'); image.src = `assets/team_logos/${team}.svg`; image.alt = '';
      pair.append(image);
      const record = document.createElement('span');
      record.textContent = records[team] || '—';
      record.title = records[team]?.endsWith('*') ? 'Saved record — standings are out of date' : records[team] ? 'Wins–losses' : 'Record unavailable';
      pair.append(record);
    }
    logos.append(pair);
  }
}
function measureBubble() {
  const wasHidden = bubble.hidden;
  bubble.hidden = false;
  bubble.classList.add('measuring');
  content.style.height = '';
  // Measure at the open width even when the native window is collapsed.
  const naturalHeight = Math.max(30, content.scrollHeight);
  const chromeHeight = bubble.offsetHeight - content.clientHeight;
  openHeight = Math.max(300, Math.ceil(naturalHeight + chromeHeight + 124));
  content.style.height = `${naturalHeight}px`;
  bubble.classList.remove('measuring');
  bubble.hidden = wasHidden;
}
window.openTipoffBubble = openBubble;
window.renderTipoffWidget = (data) => {
  const day = new Date(data.day).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
  document.querySelector('#widget-day').textContent = day;
  const firstAnalysis = data.analyses?.find((item) => item.rating);
  const source = data.briefs?.[0]?.source;
  document.querySelector('#widget-update').textContent = [source, firstAnalysis?.replay ? 'Replay' : firstAnalysis?.provisional ? 'Provisional' : null, data.stale ? 'Stale' : null].filter(Boolean).join(' · ');
  document.querySelector('#widget-update').title = data.updatedAt ? `Schedule updated ${new Date(data.updatedAt).toLocaleString()}. Injuries use a weekly snapshot.` : 'Schedule update time unavailable.';
  const diagnostic = data.briefs?.find(item => item.diagnostic)?.diagnostic;
  if (diagnostic) {
    document.querySelector('#widget-update').textContent += diagnostic.startsWith('AI response rejected') ? ' · AI response rejected' : ' · AI unavailable';
    document.querySelector('#widget-update').title += ` ${diagnostic}`;
  }
  const message = bubbleLines(data);
  const key = JSON.stringify([data.team, day, message, data.games.map(game => [data.records?.[game.away], data.records?.[game.home]])]);
  if (key === messageKey) { measureBubble(); requestLayout(); return; } // // An unchanged refresh must not restart the animation.
  messageKey = key;
  if (previousTeam !== undefined && previousTeam !== data.team) {
    setBubbleOpen(true);
  }
  previousTeam = data.team;
  window.clearTimeout(typingTimer);
  content.replaceChildren();
  lines = message.map((line) => {
    const node = document.createElement(line.kind?.startsWith('rating') ? 'strong' : 'p');
    node.className = `speech-line ${line.kind || ''}`;
    node.textContent = line.text; content.append(node);
    return { ...line, node, characters: Array.from(line.text) };
  });
  renderLogos(data.games || [], data.records);
  measureBubble();
  requestLayout();
  if (bubbleOpen) startTyping(); else finishTyping(false);
};
ball.addEventListener('click', () => bubbleOpen ? closeBubble() : openBubble());
document.querySelector('#bubble-close').addEventListener('click', closeBubble);
skip.addEventListener('click', () => finishTyping());
document.querySelector('#widget-settings').addEventListener('click', () => window.webkit?.messageHandlers?.widgetSettings?.postMessage('open'));
document.querySelector('#widget-hide').addEventListener('click', () => { finishTyping(false); window.webkit?.messageHandlers?.hideWidget?.postMessage('hide'); });
reducedMotion.addEventListener('change', () => { if (reducedMotion.matches) finishTyping(); });
