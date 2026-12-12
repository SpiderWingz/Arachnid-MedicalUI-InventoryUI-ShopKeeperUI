const app = document.getElementById('app');
const state = { items: [], dimensions: {}, containerLabels: {}, equipment: {}, body: {}, quickSlots: {} };
let selectedItemId = null;
let selectedPart = 'thorax';
let draggedItem = null;
let draggedSource = 'player';
let dragOffset = { x: 0.5, y: 0.5 };
let rotateNext = false;
let toastTimer;
let activePage = 'gear';
let shopData = { shop: { label: 'GENERAL STORE', items: [] }, inventory: [], money: 0, maxQuantity: 25 };
const shopFilters = { catalogue: 'all', inventory: 'all' };
let tradeMode = 'buy';
let selectedTradeItem = null;
let selectedTradeItemSource = null;
let keeperData = { shop: {}, items: [], ledger: [] };
let keeperTab = 'stock';
let keeperReturnToShop = false;
let selectedCallId = null;
let medicData = { onDuty: false, calls: [], teleportEnabled: false, teleportDestinations: [], canTeleport: false };
let storageData = { storage: {}, dimensions: { width: 9, height: 7 }, items: [] };
let selectedStorageItemId = null;
let selectedTravelerItemId = null;
let userSettings = { font: 'condensed', fontScale: 1, uiScale: 1 };
let uiConfig = {
  Brand: 'ARACHNID', Subtitle: 'FIELD KIT', Edition: 'WESTERN TERRITORY / 1899',
  DefaultFont: 'condensed', DefaultFontScale: 1, MinFontScale: 0.85, MaxFontScale: 1.2,
  DefaultScreenScale: 1, MinScreenScale: 0.7, MaxScreenScale: 1, Theme: {}
};
let actionContext = null;
let nearbyPlayers = [];

const byId = (id) => document.getElementById(id);
const escapeHtml = (value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
}[char]));

function nui(route, payload = {}) {
  return fetch(`https://${GetParentResourceName()}/${route}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json; charset=UTF-8' },
    body: JSON.stringify(payload)
  }).catch(() => null);
}

function toast(message) {
  const node = byId('toast');
  node.textContent = message;
  node.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => node.classList.remove('show'), 2200);
}

function itemById(id) {
  return state.items.find(item => String(item.id) === String(id));
}

function setActionPlayers(players) {
  nearbyPlayers = Array.isArray(players) ? players : [];
  const target = byId('actionTarget');
  const previous = target.value;
  target.replaceChildren();
  if (!nearbyPlayers.length) {
    const option = document.createElement('option');
    option.value = '';
    option.textContent = 'NO PLAYERS NEARBY';
    target.append(option);
  } else {
    for (const player of nearbyPlayers) {
      const option = document.createElement('option');
      option.value = String(player.id);
      option.textContent = `${player.name} · #${player.id}`;
      target.append(option);
    }
    if (nearbyPlayers.some(player => String(player.id) === previous)) target.value = previous;
  }
  refreshActionForm();
}

function refreshActionForm() {
  const isMoney = actionContext?.kind === 'money';
  const verb = byId('actionVerb').value;
  const needsTarget = verb === 'give';
  byId('actionTargetWrap').classList.toggle('hidden', !needsTarget);
  byId('actionCurrencyWrap').classList.toggle('hidden', !isMoney);
  byId('actionHint').textContent = needsTarget
    ? (nearbyPlayers.length ? 'Recipient must remain within 3 meters until the exchange completes.' : 'No nearby players found. Move closer to a recipient and refresh.')
    : 'Dropped goods can be picked up from the ground by anyone nearby.';
  byId('actionConfirm').disabled = needsTarget && !byId('actionTarget').value;
}

function openActionMenu(kind, item = null) {
  actionContext = { kind, item };
  byId('actionTitle').textContent = kind === 'money' ? 'PURSE / MONEY' : 'ITEM ACTION';
  byId('actionSummary').textContent = kind === 'money'
    ? 'MOVE CASH OR CURRENCY BETWEEN TRAVELERS'
    : `${item?.label || 'SELECTED ITEM'} · ${item?.count || 1} AVAILABLE`;
  byId('actionVerb').innerHTML = '<option value="give">GIVE TO PLAYER</option><option value="drop">DROP ON GROUND</option>';
  byId('actionVerb').value = 'give';
  byId('actionAmount').value = '1';
  byId('actionAmount').max = String(Math.max(1, kind === 'money' ? 10000 : Number(item?.count) || 1));
  byId('actionCurrency').value = '0';
  byId('actionTarget').replaceChildren();
  const waiting = document.createElement('option');
  waiting.value = '';
  waiting.textContent = 'LOOKING FOR NEARBY PLAYERS…';
  byId('actionTarget').append(waiting);
  nearbyPlayers = [];
  byId('actionOverlay').classList.remove('hidden');
  byId('actionOverlay').setAttribute('aria-hidden', 'false');
  nui('requestNearbyPlayers');
  refreshActionForm();
}

function closeActionMenu() {
  actionContext = null;
  byId('actionOverlay').classList.add('hidden');
  byId('actionOverlay').setAttribute('aria-hidden', 'true');
}

function submitActionMenu() {
  if (!actionContext) return;
  const action = byId('actionVerb').value;
  const target = Number(byId('actionTarget').value);
  const amount = Math.max(1, Math.floor(Number(byId('actionAmount').value) || 1));
  if (action === 'give' && (!target || !nearbyPlayers.some(player => Number(player.id) === target))) return toast('Choose a nearby traveler first.');
  if (actionContext.kind === 'item') {
    if (!actionContext.item) return;
    nui('itemAction', { action, id: actionContext.item.id, target, amount });
  } else {
    nui('moneyAction', { action, target, amount, currency: Number(byId('actionCurrency').value) || 0 });
  }
  closeActionMenu();
}

function itemMark(item) {
  if (item.weapon) return 'ARMS';
  if (item.kind === 'medical') return '+';
  if (item.kind === 'equipment') return 'GEAR';
  if (item.kind === 'provisions') return 'FOOD';
  if (item.kind === 'ammunition') return 'AMMO';
  return 'SUPPLY';
}

const shapeArtwork = {
  revolver: '<svg viewBox="0 0 96 48" aria-hidden="true"><path d="M8 20h35l8-7h13l7 7h17v8H58l-8 7H37l-7-7H8z"/><path d="M61 28 54 42H40l5-14M12 17h30v-5H14z"/></svg>',
  rifle: {
    vertical: '<svg viewBox="0 0 42 160" preserveAspectRatio="none" aria-hidden="true"><path d="M18 3h6v47l6 8v57l-7 5v34H10v-34l-4-6V58l8-9V3z"/><path d="M13 110h17v10H13zM12 57h18v6H12z"/></svg>',
    horizontal: '<svg viewBox="0 0 160 42" preserveAspectRatio="none" aria-hidden="true"><path d="M3 18h43l8-7h58l6 7h38v12h-37l-8 6H54l-8-6H3z"/><path d="M49 25h10l-6 14H44zM105 22h10v13h-10z"/></svg>'
  },
  shotgun: {
    vertical: '<svg viewBox="0 0 42 160" preserveAspectRatio="none" aria-hidden="true"><path d="M17 3h8v78l7 10v23l-6 6v34H10v-35l-4-7V91l8-9z"/><path d="M11 91h20v8H11zM12 117h18v9H12z"/></svg>',
    horizontal: '<svg viewBox="0 0 160 42" preserveAspectRatio="none" aria-hidden="true"><path d="M3 17h85l13-8h54v11h-49l-11 6H53l-9 8H3z"/><path d="M52 30h12l-6 10H47zM99 18h12v8H99z"/></svg>'
  },
  bow: {
    vertical: '<svg viewBox="0 0 48 160" preserveAspectRatio="none" aria-hidden="true"><path d="M8 4Q45 80 8 156M12 8 34 80 12 152"/><path d="M11 8 11 152"/></svg>',
    horizontal: '<svg viewBox="0 0 160 48" preserveAspectRatio="none" aria-hidden="true"><path d="M4 8Q80 45 156 8M8 12 80 34 152 12M8 12 152 12"/></svg>'
  },
  bottle: {
    vertical: '<svg viewBox="0 0 48 72" preserveAspectRatio="none" aria-hidden="true"><path d="M18 5h12v14l7 8v34a6 6 0 0 1-6 6H17a6 6 0 0 1-6-6V27l7-8z"/><path d="M13 34h22v17H13z"/></svg>',
    horizontal: '<svg viewBox="0 0 72 48" preserveAspectRatio="none" aria-hidden="true"><g transform="translate(72 0) rotate(90)"><path d="M18 5h12v14l7 8v34a6 6 0 0 1-6 6H17a6 6 0 0 1-6-6V27l7-8z"/><path d="M13 34h22v17H13z"/></g></svg>'
  },
  knife: {
    vertical: '<svg viewBox="0 0 48 96" preserveAspectRatio="none" aria-hidden="true"><path d="M23 4h5v54l-5 13zM19 65h13v6H19zM21 71h9v18h-9z"/></svg>',
    horizontal: '<svg viewBox="0 0 96 48" preserveAspectRatio="none" aria-hidden="true"><g transform="translate(96 0) rotate(90)"><path d="M23 4h5v54l-5 13zM19 65h13v6H19zM21 71h9v18h-9z"/></g></svg>'
  },
  satchel: '<svg viewBox="0 0 72 72" aria-hidden="true"><path d="M21 16q15-13 30 0l8 8v39H13V24z"/><path d="M20 28h32v24H20zM26 18v10M46 18v10"/></svg>',
  ammo: '<svg viewBox="0 0 80 48" aria-hidden="true"><path d="M14 9h52v31H14z"/><path d="M22 16h7v17h-7zM36 16h7v17h-7zM50 16h7v17h-7z"/></svg>'
};

function itemArtwork(shape, rotated) {
  const art = shapeArtwork[shape];
  if (typeof art === 'string') return art;
  if (art && typeof art === 'object') return art[rotated ? 'horizontal' : 'vertical'] || '';
  return '';
}

function renderItemArt(host, item, fallbackText = '') {
  host.replaceChildren();
  const fallback = () => {
    const artwork = itemArtwork(item?.shape, item?.rotated);
    if (artwork) host.innerHTML = artwork;
    else host.textContent = fallbackText;
  };
  if (!item?.image) return fallback();
  const image = document.createElement('img');
  image.className = 'item-image';
  image.alt = '';
  image.draggable = false;
  image.loading = 'lazy';
  image.addEventListener('error', () => { image.remove(); fallback(); }, { once: true });
  image.src = item.image;
  host.appendChild(image);
}

function itemNode(item, context = 'player') {
  const button = document.createElement('button');
  const width = item.rotated ? item.height : item.width;
  const height = item.rotated ? item.width : item.height;
  button.type = 'button';
  const isStorageItem = context === 'storage';
  button.className = `inventory-item kind-${escapeHtml(item.kind || 'supply')}${item.shape ? ` shape-${escapeHtml(item.shape)}` : ''}${item.weapon ? ' weapon-item' : ''}${item.rotated ? ' is-rotated' : ''}${isStorageItem ? (String(item.id) === String(selectedStorageItemId) ? ' selected' : ' storage-item') : String(item.id) === String(selectedItemId) ? ' selected' : ''}`;
  button.draggable = !isStorageItem;
  button.dataset.itemId = item.id;
  button.dataset.inventorySource = context;
  const itemWeight = Number(item.weight) * (Number(state.weightDisplayFactor) || 2.20462);
  button.setAttribute('aria-label', `${item.label}, ${item.count} in stack, ${itemWeight.toFixed(2)} ${state.weightUnit || 'LB'} each`);
  if (item.container === 'overflow') {
    button.classList.add('overflow-chip');
  } else {
    button.style.gridColumn = `${item.x + 1} / span ${width}`;
    button.style.gridRow = `${item.y + 1} / span ${height}`;
  }

  const name = document.createElement('span');
  name.className = 'item-name';
  name.textContent = item.label;
  const art = document.createElement('span');
  art.className = 'item-art';
  renderItemArt(art, item, itemMark(item));
  const count = document.createElement('span');
  count.className = 'item-count';
  count.textContent = item.count > 1 ? item.count : '';
  const mark = document.createElement('span');
  mark.className = 'item-kind-mark';
  mark.textContent = item.kind === 'medical' ? 'MED' : item.weapon ? 'VORP' : '';
  button.append(name, art, count, mark);
  button.addEventListener('click', () => isStorageItem ? selectStorageItem(item.id) : selectItem(item.id));
  if (!isStorageItem) {
    button.addEventListener('contextmenu', event => {
      event.preventDefault();
      selectItem(item.id);
      openActionMenu('item', item);
    });
    button.addEventListener('dragstart', event => {
      draggedItem = item;
      draggedSource = context;
      const rect = button.getBoundingClientRect();
      dragOffset = { x: (event.clientX - rect.left) / Math.max(1, rect.width), y: (event.clientY - rect.top) / Math.max(1, rect.height) };
      event.dataTransfer.setData('text/plain', String(item.id));
      event.dataTransfer.effectAllowed = 'move';
    });
    button.addEventListener('dragend', () => { draggedItem = null; draggedSource = 'player'; });
  }
  return button;
}

function renderGrid(host, container) {
  host.replaceChildren();
  const dimensions = state.dimensions[container];
  if (!dimensions || dimensions.width < 1 || dimensions.height < 1) {
    const locked = document.createElement('div');
    locked.className = 'grid-locked';
    locked.textContent = container === 'rig' ? 'EQUIP A CARTRIDGE BANDOLIER' : 'EQUIP A CANVAS SATCHEL';
    host.appendChild(locked);
    host.classList.add('locked');
    return;
  }

  host.classList.remove('locked');
  const board = document.createElement('div');
  board.className = `grid-board ${container === 'body' ? 'large-board' : 'small-board'}`;
  board.dataset.container = container;
  board.style.gridTemplateColumns = `repeat(${dimensions.width}, var(--cell))`;
  board.style.gridTemplateRows = `repeat(${dimensions.height}, var(--cell))`;
  board.setAttribute('aria-label', `${container} inventory grid, ${dimensions.width} by ${dimensions.height}`);
  board.addEventListener('dragover', event => event.preventDefault());
  board.addEventListener('drop', event => {
    event.preventDefault();
    if (!draggedItem) return;
    const rotated = draggedItem.rotated !== rotateNext;
    const style = getComputedStyle(board);
    const tracksX = style.gridTemplateColumns.match(/\d+(?:\.\d+)?px/g) || [];
    const tracksY = style.gridTemplateRows.match(/\d+(?:\.\d+)?px/g) || [];
    const cellX = Number.parseFloat(tracksX[0]) || 32;
    const cellY = Number.parseFloat(tracksY[0]) || 32;
    const gapX = Number.parseFloat(style.columnGap) || 0;
    const gapY = Number.parseFloat(style.rowGap) || 0;
    const bounds = board.getBoundingClientRect();
    const contentLeft = bounds.left + board.clientLeft + (Number.parseFloat(style.paddingLeft) || 0);
    const contentTop = bounds.top + board.clientTop + (Number.parseFloat(style.paddingTop) || 0);
    const itemWidth = rotated ? draggedItem.height : draggedItem.width;
    const itemHeight = rotated ? draggedItem.width : draggedItem.height;
    const offsetX = Math.floor((rotated ? 1 - dragOffset.y : dragOffset.x) * itemWidth);
    const offsetY = Math.floor((rotated ? dragOffset.x : dragOffset.y) * itemHeight);
    const pointX = Math.floor((event.clientX - contentLeft) / (cellX + gapX));
    const pointY = Math.floor((event.clientY - contentTop) / (cellY + gapY));
    const x = Math.max(0, Math.min(dimensions.width - itemWidth, pointX - offsetX));
    const y = Math.max(0, Math.min(dimensions.height - itemHeight, pointY - offsetY));
    nui('moveItem', { id: draggedItem.id, container, x, y, rotated });
    rotateNext = false;
  });
  for (const item of state.items) {
    if (item.container === container) board.appendChild(itemNode(item));
  }
  host.appendChild(board);
}

function renderEquipment() {
  const host = byId('equipmentSlots');
  host.replaceChildren();
  const grid = state.equipmentGrid || { columns: 3, rows: 3 };
  host.style.gridTemplateColumns = `repeat(${Math.max(1, Number(grid.columns) || 3)}, minmax(0, 1fr))`;
  host.style.gridTemplateRows = `repeat(${Math.max(1, Number(grid.rows) || 3)}, minmax(76px, 1fr))`;
  for (const slot of state.equipmentSlots || []) {
    const item = state.items.find(entry => entry.container === 'equipment' && entry.slot === slot.id);
    const node = document.createElement('div');
    node.className = `gear-slot${item ? ' filled' : ''}`;
    node.dataset.slot = slot.id;
    if (Number(slot.column) > 0) node.style.gridColumn = String(Math.floor(Number(slot.column)));
    if (Number(slot.row) > 0) node.style.gridRow = String(Math.floor(Number(slot.row)));
    const title = document.createElement('span');
    title.className = 'slot-title';
    title.textContent = slot.label;
    node.appendChild(title);
    const value = document.createElement('span');
    value.className = item ? 'equipped-item' : 'slot-empty';
    if (item?.image) {
      const image = document.createElement('img');
      image.className = 'equipped-item-image';
      image.alt = '';
      image.src = item.image;
      image.addEventListener('error', () => { image.remove(); value.textContent = item.label; }, { once: true });
      value.appendChild(image);
    } else value.textContent = item ? item.label : '—';
    if (item) {
      value.draggable = true;
      value.addEventListener('dragstart', event => {
        draggedItem = item;
        draggedSource = 'player';
        dragOffset = { x: 0.5, y: 0.5 };
        event.dataTransfer.setData('text/plain', String(item.id));
        event.dataTransfer.effectAllowed = 'move';
      });
      value.addEventListener('dragend', () => { draggedItem = null; });
    }
    node.appendChild(value);
    node.addEventListener('dragover', event => { event.preventDefault(); node.classList.add('drag-target'); });
    node.addEventListener('dragleave', () => node.classList.remove('drag-target'));
    node.addEventListener('drop', event => {
      event.preventDefault();
      node.classList.remove('drag-target');
      if (draggedItem) nui('moveItem', { id: draggedItem.id, container: 'equipment', slot: slot.id });
    });
    if (item) {
      node.addEventListener('click', () => selectItem(item.id));
      value.addEventListener('contextmenu', event => {
        event.preventDefault();
        selectItem(item.id);
        openActionMenu('item', item);
      });
    }
    host.appendChild(node);
  }
}

function renderDynamicContainers() {
  const panel = document.querySelector('.middle-panel');
  panel.querySelectorAll('.dynamic-container-card').forEach(card => card.remove());
  const builtIn = new Set([...panel.querySelectorAll('.container-host[data-container]')].map(host => host.dataset.container));
  for (const [id, dimensions] of Object.entries(state.dimensions || {})) {
    if (builtIn.has(id) || !/^[a-zA-Z0-9_-]+$/.test(id) || Number(dimensions.width) < 1 || Number(dimensions.height) < 1) continue;
    const card = document.createElement('div');
    card.className = 'container-card dynamic-container-card';
    const heading = document.createElement('div');
    heading.className = 'section-heading';
    const title = document.createElement('span');
    title.textContent = state.containerLabels?.[id] || id.replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_-]/g, ' ').toUpperCase();
    const rule = document.createElement('span');
    rule.className = 'section-rule';
    const meta = document.createElement('span');
    meta.className = 'section-meta';
    meta.textContent = `${dimensions.width} × ${dimensions.height} · ${Number(dimensions.width) * Number(dimensions.height)} SLOTS`;
    heading.append(title, rule, meta);
    const host = document.createElement('div');
    host.className = 'container-host';
    host.dataset.container = id;
    card.append(heading, host);
    panel.appendChild(card);
    builtIn.add(id);
  }
}

function treatmentIsUseful(item) {
  if (!item || !item.medical || !item.medicalEffect) return false;
  const part = state.body[selectedPart];
  if (!part) return false;
  const effect = item.medicalEffect;
  return (effect.heal && part.hp < 100)
    || (effect.stopBleed && part.bleed)
    || (effect.clearFracture && part.fracture)
    || (effect.clearPain && part.pain)
    || (effect.clearInfection && part.infection);
}

function bodyPartLabel(id) {
  const part = (state.bodyParts || []).find(entry => entry.id === id);
  return part ? part.label : String(id).replace(/([a-z])([A-Z])/g, '$1 $2').toUpperCase();
}

function selectItem(id) {
  selectedItemId = id;
  const item = itemById(selectedItemId);
  const inspector = byId('itemInspector');
  inspector.classList.toggle('empty', !item);
  byId('inspectName').textContent = item ? item.label.toUpperCase() : 'SELECT AN ITEM';
  byId('inspectDescription').textContent = item
    ? (item.description || `${item.kind.toUpperCase()} · ${item.width} × ${item.height}${item.weapon ? ' · VORP WEAPON' : ` · ${bodyPartLabel(selectedPart)}`}`)
    : 'Choose a medical item to treat the selected body part.';
  byId('useButton').disabled = !treatmentIsUseful(item);
  byId('useButton').textContent = item && item.medical ? 'APPLY' : 'APPLY';
  const icon = byId('itemInspector').querySelector('.inspect-icon');
  icon.textContent = item ? itemMark(item) : '+';
  document.querySelectorAll('.inventory-item').forEach(node => {
    node.classList.toggle('selected', String(node.dataset.itemId) === String(selectedItemId));
  });
}

function renderHealth() {
  const list = byId('bodyPartList');
  list.replaceChildren();
  const conditions = [];
  let healthy = 0;
  let bleeds = 0;
  let severe = false;
  for (const partInfo of state.bodyParts || []) {
    const part = state.body[partInfo.id] || { hp: 100 };
    const hp = Math.max(0, Math.min(100, Number(part.hp) || 0));
    if (hp >= 75 && !part.bleed && !part.fracture && !part.pain && !part.infection) healthy += 1;
    if (part.bleed) bleeds += 1;
    if (hp < 25) severe = true;
    if (part.bleed) conditions.push([partInfo.label, 'BLEEDING', true]);
    if (part.fracture) conditions.push([partInfo.label, 'FRACTURE', true]);
    if (part.pain) conditions.push([partInfo.label, 'PAIN', true]);
    if (part.infection) conditions.push([partInfo.label, 'INFECTION', true]);

    const button = document.createElement('button');
    button.type = 'button';
    button.className = `body-part${part.id === selectedPart ? ' selected' : ''}${hp < 25 ? ' critical' : hp < 60 ? ' warn' : ''}`;
    button.setAttribute('aria-pressed', String(part.id === selectedPart));
    const label = document.createElement('strong');
    label.textContent = partInfo.label;
    const hpLabel = document.createElement('span');
    hpLabel.className = 'hp-label';
    hpLabel.textContent = `${Math.round(hp)} / 100`;
    const track = document.createElement('span');
    track.className = 'hp-track';
    const fill = document.createElement('i');
    fill.style.width = `${hp}%`;
    track.appendChild(fill);
    const flags = document.createElement('span');
    flags.className = 'body-flags';
    for (const [active, text] of [[part.bleed, 'BLEED'], [part.fracture, 'FRACTURE'], [part.pain, 'PAIN'], [part.infection, 'INFECTION']]) {
      if (active) {
        const tag = document.createElement('span');
        tag.className = 'condition-tag';
        tag.textContent = text;
        flags.appendChild(tag);
      }
    }
    if (!flags.childElementCount) {
      const tag = document.createElement('span');
      tag.className = 'condition-tag good';
      tag.textContent = 'CLEAR';
      flags.appendChild(tag);
    }
    button.append(label, hpLabel, track, flags);
    button.addEventListener('click', () => {
      selectedPart = partInfo.id;
      renderHealth();
      if (selectedItemId) selectItem(selectedItemId);
    });
    list.appendChild(button);
  }

  const log = byId('conditionList');
  log.replaceChildren();
  if (!conditions.length) {
    const empty = document.createElement('div');
    empty.className = 'condition-row';
    empty.textContent = 'NO ACTIVE INJURIES';
    log.appendChild(empty);
  } else {
    for (const [part, condition, danger] of conditions) {
      const row = document.createElement('div');
      row.className = 'condition-row';
      const a = document.createElement('span');
      a.textContent = part;
      const b = document.createElement('span');
      b.textContent = condition;
      if (danger) b.className = 'danger';
      row.append(a, b);
      log.appendChild(row);
    }
  }
  byId('healthyParts').textContent = `${healthy}/${(state.bodyParts || []).length}`;
  byId('bleedCount').textContent = String(bleeds);
  byId('overallStatus').textContent = severe ? 'CRITICAL' : conditions.length ? 'INJURED' : 'STABLE';
  byId('overallStatus').style.color = severe ? 'var(--red)' : conditions.length ? 'var(--amber)' : 'var(--green)';
}

function renderQuickSlots() {
  const host = byId('quickSlots');
  host.replaceChildren();
  const count = Number(state.quickSlotCount) || 6;
  for (let i = 1; i <= count; i += 1) {
    const id = state.quickSlots[String(i)];
    const item = id && itemById(id);
    const slot = document.createElement('button');
    slot.type = 'button';
    slot.className = `quick-slot${item ? ' filled' : ''}`;
    slot.dataset.quickSlot = String(i);
    slot.setAttribute('aria-label', item ? `Quick slot ${i}: ${item.label}` : `Quick slot ${i}, empty`);
    const key = document.createElement('b');
    key.textContent = String(i);
    const label = document.createElement('span');
    label.textContent = item ? item.label : '—';
    slot.append(key, label);
    slot.addEventListener('dragover', event => event.preventDefault());
    slot.addEventListener('drop', event => {
      event.preventDefault();
      if (draggedItem) nui('assignQuickSlot', { id: draggedItem.id, slot: i });
    });
    slot.addEventListener('click', () => {
      if (!item) return;
      nui('useMedical', { id: item.id, part: selectedPart });
    });
    host.appendChild(slot);
  }
}

function renderOverflow() {
  const host = byId('overflowItems');
  const overflow = state.items.filter(item => item.container === 'overflow');
  host.replaceChildren();
  host.classList.toggle('hidden', overflow.length === 0);
  for (const item of overflow) host.appendChild(itemNode(item));
}

function tradeMoney(value) {
  return `$${(Number(value) || 0).toFixed(2)}`;
}

function tradeMark(label) {
  return String(label || '?').split(/\s+/).map(word => word[0]).join('').slice(0, 2).toUpperCase();
}

function shopCategory(item) {
  const category = String(item.category || item.kind || '').toLowerCase();
  const label = `${item.label || ''} ${item.name || ''}`.toLowerCase();
  if (category.includes('medical') || category.includes('medicine') || /bandage|dressing|splint|laudanum|antiseptic|medicine|tonic/.test(label)) return 'medicine';
  if (category.includes('provision') || category.includes('food') || category.includes('drink') || /hardtack|food|canteen|water|whiskey|coffee/.test(label)) return 'provisions';
  if (category.includes('ammo') || category.includes('arm') || category.includes('weapon') || /cartridge|bullet|round|revolver|rifle/.test(label)) return 'arms';
  if (category.includes('equipment') || category.includes('gear') || category.includes('clothing') || /satchel|bandolier|holster|hat|coat|vest|spectacle/.test(label)) return 'gear';
  return 'other';
}

function matchesShopFilter(item, filter) {
  return !filter || filter === 'all' || shopCategory(item) === filter;
}

function tradeItems(mode = tradeMode) {
  if (mode === 'buy') {
    return (shopData.shop?.items || []).filter(item => Number(item.buyPrice) > 0).map(item => ({ ...item, price: Number(item.buyPrice) || 0, source: 'shop' }));
  }
  return (shopData.inventory || []).filter(item => Number(item.sellPrice) > 0 && Number(item.count) > 0).map(item => ({ ...item, price: Number(item.sellPrice) || 0, source: 'inventory' }));
}

function renderTradeList(host, items, mode) {
  host.replaceChildren();
  if (!items.length) {
    const empty = document.createElement('div');
    empty.className = 'shop-empty';
    empty.textContent = mode === 'buy' ? 'NO ARTICLES FOR SALE' : 'NO GOODS THE SHOP WILL BUY';
    host.appendChild(empty);
    return;
  }
  for (const item of items) {
    const card = document.createElement('button');
    card.type = 'button';
    card.className = `trade-list-item${selectedTradeItem?.name === item.name && selectedTradeItemSource === item.source ? ' selected' : ''}`;
    card.disabled = mode === 'buy' && Number(item.stock) <= 0;
    const price = document.createElement('span');
    price.className = 'trade-list-price';
    price.textContent = tradeMoney(item.price);
    const art = document.createElement('span');
    art.className = 'trade-list-art';
    renderItemArt(art, item, tradeMark(item.label));
    const name = document.createElement('span');
    name.className = 'trade-list-name';
    name.textContent = item.label;
    card.append(price, art, name);
    if (mode === 'sell') {
      const count = document.createElement('span');
      count.className = 'trade-list-count';
      count.textContent = `×${item.count}`;
      card.appendChild(count);
    } else {
      const stock = document.createElement('span');
      stock.className = 'trade-list-count';
      stock.textContent = `${Number(item.stock) || 0} LEFT`;
      card.appendChild(stock);
    }
    card.addEventListener('click', () => {
      if (tradeMode !== mode) setTradeMode(mode);
      selectTradeItem(item);
    });
    host.appendChild(card);
  }
}

function renderShop() {
  if (!shopData.shop) return;
  byId('shopDealerName').textContent = shopData.shop.label || 'GENERAL STORE';
  byId('keeperDeskButton').classList.toggle('hidden', shopData.canManage !== true);
  byId('shopMoney').textContent = tradeMoney(shopData.money);
  byId('shopInventoryCount').textContent = `${(shopData.inventory || []).length} ARTICLES`;
  const shopWeight = Number(shopData.weight);
  byId('shopWeight').textContent = Number.isFinite(shopWeight) ? `${shopWeight.toFixed(1)} ${shopData.weightUnit || 'LB'}` : 'VORP PACK';
  const catalogue = byId('shopCatalogue');
  catalogue.replaceChildren();
  const listings = tradeItems('buy').filter(item => matchesShopFilter(item, shopFilters.catalogue));
  byId('shopListingCount').textContent = `${listings.length} ARTICLES`;
  if (!listings.length) {
    const empty = document.createElement('div');
    empty.className = 'shop-empty';
    empty.textContent = 'NO ARTICLES FOR SALE';
    catalogue.appendChild(empty);
  }
  for (const item of listings) {
    const card = document.createElement('button');
    card.type = 'button';
    const inStock = Number(item.stock) > 0;
    card.className = `market-card${selectedTradeItem?.name === item.name && selectedTradeItemSource === item.source ? ' selected' : ''}${inStock ? '' : ' out-of-stock'}`;
    card.disabled = !inStock;
    const price = document.createElement('span');
    price.className = 'market-price';
    price.textContent = tradeMoney(item.price);
    const art = document.createElement('span');
    art.className = 'market-art';
    renderItemArt(art, item, tradeMark(item.label));
    const name = document.createElement('span');
    name.className = 'market-name';
    name.textContent = inStock ? item.label : `${item.label} · OUT`;
    card.append(price, art, name);
    card.addEventListener('click', () => {
      if (tradeMode !== 'buy') setTradeMode('buy');
      selectTradeItem(item);
    });
    catalogue.appendChild(card);
  }

  const visibleBuyItems = tradeItems('buy').filter(item => matchesShopFilter(item, shopFilters.catalogue));
  const visibleSellItems = tradeItems('sell').filter(item => matchesShopFilter(item, shopFilters.inventory));
  renderTradeList(byId('shopBuyList'), visibleBuyItems, 'buy');
  renderTradeList(byId('shopSellList'), visibleSellItems, 'sell');

  const inventory = byId('shopInventory');
  inventory.replaceChildren();
  const visibleInventory = (shopData.inventory || []).filter(item => matchesShopFilter(item, shopFilters.inventory));
  for (const item of visibleInventory) {
    const card = document.createElement('button');
    card.type = 'button';
    const sellable = Number(item.sellPrice) > 0;
    card.className = `player-market-item${sellable ? ' sellable' : ''}${selectedTradeItem?.name === item.name && selectedTradeItemSource === 'inventory' ? ' selected' : ''}`;
    const price = document.createElement('span');
    price.className = 'market-price';
    price.textContent = sellable ? tradeMoney(item.sellPrice) : '—';
    const art = document.createElement('span');
    art.className = 'market-art';
    renderItemArt(art, item, tradeMark(item.label));
    const name = document.createElement('span');
    name.className = 'market-name';
    name.textContent = item.label;
    const count = document.createElement('span');
    count.className = 'market-count';
    count.textContent = `×${item.count}`;
    card.append(price, art, name, count);
    if (sellable) card.addEventListener('click', () => {
      if (tradeMode !== 'sell') setTradeMode('sell');
      selectTradeItem({ ...item, price: Number(item.sellPrice), source: 'inventory' });
    });
    inventory.appendChild(card);
  }
  refreshTradeDetails();
  applySettings(userSettings);
}

function keeperNode(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function keeperButton(label, action, itemName, className = '') {
  const button = keeperNode('button', `keeper-action ${className}`.trim(), label);
  button.type = 'button';
  button.dataset.keeperAction = action;
  if (itemName) button.dataset.item = itemName;
  return button;
}

function keeperInput(value, field, min, max, step = '1') {
  const input = document.createElement('input');
  input.type = 'number';
  input.className = 'keeper-input';
  input.dataset.field = field;
  input.min = String(min);
  input.max = String(max);
  input.step = String(step);
  input.value = String(value ?? 0);
  return input;
}

function renderKeeper() {
  byId('keeperShopName').textContent = keeperData.shop?.label || 'TRADING POST';
  byId('keeperTillBalance').textContent = tradeMoney(keeperData.tillBalance || 0);
  byId('keeperOpenState').textContent = keeperData.isOpen ? 'OPEN FOR BUSINESS' : 'CLOSED';
  byId('keeperOpenState').classList.toggle('closed', !keeperData.isOpen);
  byId('keeperToggleOpen').textContent = keeperData.isOpen ? 'CLOSE SHOP' : 'OPEN SHOP';
  document.querySelectorAll('.keeper-tab[data-keeper-tab]').forEach(tab => {
    const active = tab.dataset.keeperTab === keeperTab;
    tab.classList.toggle('active', active);
    tab.setAttribute('aria-pressed', String(active));
  });
  const host = byId('keeperView');
  host.replaceChildren();
  if (keeperTab === 'ledger') return renderKeeperLedger(host);
  const list = keeperNode('div', 'keeper-list');
  for (const item of keeperData.items || []) {
    const row = keeperNode('article', `keeper-row ${keeperTab === 'stock' ? 'stock-row' : 'price-row'}`);
    const copy = keeperNode('div', 'keeper-row-copy');
    const icon = keeperNode('span', 'keeper-item-art');
    renderItemArt(icon, item, tradeMark(item.label || item.name));
    copy.append(keeperNode('strong', '', item.label || item.name), keeperNode('small', '', `${String(item.category || item.kind || 'goods').toUpperCase()} · ${item.name}`));
    copy.prepend(icon);
    row.appendChild(copy);
    if (keeperTab === 'stock') {
      const stockControl = keeperNode('div', 'keeper-field-group');
      stockControl.append(keeperNode('label', '', 'ON SHELF'), keeperInput(item.stock, 'stock', 0, keeperData.maxStock || 500));
      const save = keeperButton('SET COUNT', 'setStock', item.name);
      row.append(stockControl, save);
      const restockControl = keeperNode('div', 'keeper-field-group restock-group');
      restockControl.append(keeperNode('label', '', `RESTOCK · TILL COST ${tradeMoney((Number(item.buyPrice) || 0) * (Number(keeperData.restockCostFactor) || 0.35))} / UNIT`), keeperInput(10, 'restock', 1, 100));
      row.append(restockControl, keeperButton('ORDER', 'restock', item.name, 'accent'));
    } else {
      const buyControl = keeperNode('div', 'keeper-field-group');
      buyControl.append(keeperNode('label', '', 'SHOP PRICE'), keeperInput(item.buyPrice, 'buyPrice', 0, 999999, '0.01'));
      const sellControl = keeperNode('div', 'keeper-field-group');
      sellControl.append(keeperNode('label', '', 'BUY BACK'), keeperInput(item.sellPrice, 'sellPrice', 0, 999999, '0.01'));
      row.append(buyControl, sellControl, keeperButton('SAVE', 'setPrices', item.name, 'accent'));
    }
    list.appendChild(row);
  }
  host.appendChild(list);
  applySettings(userSettings);
}

function renderKeeperLedger(host) {
  const wrap = keeperNode('div', 'keeper-ledger-wrap');
  const table = keeperNode('table', 'keeper-ledger');
  const head = document.createElement('thead');
  const header = document.createElement('tr');
  for (const title of ['DATE', 'CUSTOMER', 'ENTRY', 'ARTICLE', 'QTY', 'UNIT', 'TOTAL']) header.appendChild(keeperNode('th', '', title));
  head.appendChild(header);
  const body = document.createElement('tbody');
  const entries = keeperData.ledger || [];
  for (const entry of entries) {
    const row = document.createElement('tr');
    const values = [entry.date || '—', entry.character_name || 'Unknown', String(entry.action || '').replaceAll('_', ' ').toUpperCase(), entry.item_label || entry.item_name, entry.quantity ?? 0, tradeMoney(entry.unit_price || 0), tradeMoney(entry.total || 0)];
    for (const value of values) row.appendChild(keeperNode('td', '', value));
    body.appendChild(row);
  }
  if (!entries.length) {
    const row = document.createElement('tr');
    row.appendChild(keeperNode('td', 'keeper-ledger-empty', 'NO RECORDED SHOP ACTIVITY'));
    body.appendChild(row);
  }
  table.append(head, body);
  wrap.appendChild(table);
  host.appendChild(wrap);
  applySettings(userSettings);
}

function sendKeeperAction(button) {
  const row = button.closest('.keeper-row');
  const action = button.dataset.keeperAction;
  const payload = { action, item: button.dataset.item };
  if (action === 'setStock') payload.stock = row.querySelector('[data-field="stock"]').value;
  if (action === 'restock') payload.count = row.querySelector('[data-field="restock"]').value;
  if (action === 'setPrices') {
    payload.buyPrice = row.querySelector('[data-field="buyPrice"]').value;
    payload.sellPrice = row.querySelector('[data-field="sellPrice"]').value;
  }
  nui('shopkeeperAction', payload);
}

function selectStorageItem(id) {
  selectedStorageItemId = id;
  selectedTravelerItemId = null;
  renderStorage();
}

function renderStorage() {
  const storage = storageData.storage || {};
  const factor = Number(storage.weightDisplayFactor) || 2.20462;
  const unit = storage.weightUnit || 'LB';
  byId('storageName').textContent = storage.label || 'STORAGE CHEST';
  byId('storageGridTitle').textContent = storage.label || 'LOCKBOX';
  byId('storageGridSize').textContent = `${storageData.dimensions.width} × ${storageData.dimensions.height}`;
  byId('storageWeight').textContent = `${((Number(storage.weight) || 0) * factor).toFixed(1)} / ${((Number(storage.maxWeight) || 0) * factor).toFixed(1)} ${unit}`;
  byId('storageCarryWeight').textContent = `${(state.items || []).filter(item => !item.weapon).length} ARTICLES · ${(Number(state.weight) * factor).toFixed(1)} ${unit}`;

  const traveler = byId('storageTravelerList');
  traveler.replaceChildren();
  for (const item of (state.items || []).filter(entry => !entry.weapon)) {
    const row = document.createElement('button');
    row.type = 'button';
    row.className = `storage-traveler-item${String(item.id) === String(selectedTravelerItemId) ? ' selected' : ''}`;
    row.dataset.itemId = item.id;
    const art = document.createElement('span');
    art.className = `storage-traveler-art kind-${escapeHtml(item.kind || 'supply')}`;
    renderItemArt(art, item, item.shape ? item.shape.slice(0, 3).toUpperCase() : itemMark(item));
    const details = document.createElement('span');
    details.className = 'storage-traveler-copy';
    const label = document.createElement('strong');
    label.textContent = item.label;
    const meta = document.createElement('small');
    meta.textContent = `${String(item.container || 'PACK').toUpperCase()} · ${item.width} × ${item.height}`;
    details.append(label, meta);
    const count = document.createElement('span');
    count.className = 'storage-traveler-count';
    count.textContent = `×${item.count}`;
    row.append(art, details, count);
    row.addEventListener('click', () => {
      selectedTravelerItemId = item.id;
      selectedStorageItemId = null;
      renderStorage();
    });
    traveler.appendChild(row);
  }
  if (!traveler.children.length) {
    const empty = document.createElement('div');
    empty.className = 'storage-empty';
    empty.textContent = 'NO CARRIED GOODS AVAILABLE';
    traveler.appendChild(empty);
  }

  const board = byId('storageGrid');
  board.replaceChildren();
  const dimensions = storageData.dimensions || { width: 9, height: 7 };
  board.style.gridTemplateColumns = `repeat(${dimensions.width}, var(--storage-cell))`;
  board.style.gridTemplateRows = `repeat(${dimensions.height}, var(--storage-cell))`;
  for (const item of storageData.items || []) {
    const storedItem = { ...item, container: 'storage', rotated: false };
    board.appendChild(itemNode(storedItem, 'storage'));
  }
  if (!board.children.length) {
    const empty = document.createElement('div');
    empty.className = 'storage-empty-grid';
    empty.textContent = 'EMPTY CONTAINER';
    board.appendChild(empty);
  }

  const travelerItem = (state.items || []).find(item => String(item.id) === String(selectedTravelerItemId) && !item.weapon);
  const storedItem = (storageData.items || []).find(item => String(item.id) === String(selectedStorageItemId));
  const quantity = byId('storageQuantity');
  const cap = travelerItem ? Math.max(1, Number(travelerItem.count) || 1) : storedItem ? Math.max(1, Number(storedItem.count) || 1) : 1;
  quantity.max = String(cap);
  quantity.value = String(Math.min(Number(quantity.value) || 1, cap));
  byId('storageStore').disabled = !travelerItem;
  byId('storageTake').disabled = !storedItem;
  byId('storageSelectedLabel').textContent = storedItem ? `${storedItem.label.toUpperCase()} · ${storedItem.count} AVAILABLE` : 'SELECT GOODS TO WITHDRAW';
  applySettings(userSettings);
}

function configureUi(config = {}) {
  uiConfig = { ...uiConfig, ...config, Theme: { ...(uiConfig.Theme || {}), ...(config.Theme || {}) } };
  byId('brandPrimary').textContent = uiConfig.Brand || 'ARACHNID';
  byId('brandSecondary').textContent = uiConfig.Subtitle || 'FIELD KIT';
  byId('edition').textContent = uiConfig.Edition || '';
  document.title = uiConfig.Title || 'Arachnid Medic / Inventory / Shopkeeper';
  const themeVars = {
    ink: '--ink', muted: '--muted', faint: '--faint', accent: '--amber', accentBright: '--amber-bright',
    green: '--green', red: '--red', blue: '--blue', panel: '--panel', line: '--line'
  };
  for (const [key, variable] of Object.entries(themeVars)) {
    if (uiConfig.Theme?.[key]) document.documentElement.style.setProperty(variable, uiConfig.Theme[key]);
  }
  byId('settingsFontScale').min = String(Number(uiConfig.MinFontScale) || 0.85);
  byId('settingsFontScale').max = String(Number(uiConfig.MaxFontScale) || 1.2);
  byId('settingsUiScale').min = String(Number(uiConfig.MinScreenScale) || 0.7);
  byId('settingsUiScale').max = String(Number(uiConfig.MaxScreenScale) || 1);
}

function applySettings(next, persist = false) {
  const clamp = (value, low, high, fallback) => Math.max(low, Math.min(high, Number(value) || fallback));
  userSettings = {
    font: ['condensed', 'serif', 'mono'].includes(next?.font) ? next.font : (uiConfig.DefaultFont || 'condensed'),
    fontScale: clamp(next?.fontScale, Number(uiConfig.MinFontScale) || 0.85, Number(uiConfig.MaxFontScale) || 1.2, Number(uiConfig.DefaultFontScale) || 1),
    uiScale: clamp(next?.uiScale, Number(uiConfig.MinScreenScale) || 0.7, Number(uiConfig.MaxScreenScale) || 1, Number(uiConfig.DefaultScreenScale) || 1)
  };
  const fontFamilies = {
    condensed: "'Barlow Condensed','Arial Narrow',sans-serif",
    serif: "Georgia,'Times New Roman',serif",
    mono: "'IBM Plex Mono',Consolas,monospace"
  };
  byId('app').querySelector('.frame').style.fontFamily = fontFamilies[userSettings.font];
  byId('app').style.setProperty('--screen-scale', String(userSettings.uiScale));
  byId('settingsFont').value = userSettings.font;
  byId('settingsFontScale').value = String(userSettings.fontScale);
  byId('settingsUiScale').value = String(userSettings.uiScale);
  byId('settingsFontValue').textContent = `${Math.round(userSettings.fontScale * 100)}%`;
  byId('settingsScaleValue').textContent = `${Math.round(userSettings.uiScale * 100)}%`;
  byId('app').querySelectorAll('*').forEach(node => {
    if (!node.dataset.baseFontSize) node.dataset.baseFontSize = getComputedStyle(node).fontSize;
    const base = Number.parseFloat(node.dataset.baseFontSize);
    if (Number.isFinite(base)) node.style.fontSize = `${base * userSettings.fontScale}px`;
  });
  if (persist) nui('saveSettings', userSettings);
}

function setSettingsVisible(visible) {
  byId('settingsOverlay').classList.toggle('hidden', !visible);
  byId('settingsOverlay').setAttribute('aria-hidden', String(!visible));
}

function selectTradeItem(item) {
  selectedTradeItem = item;
  selectedTradeItemSource = item?.source || tradeMode;
  const max = tradeMode === 'sell'
    ? Math.min(Number(item?.count) || 1, Number(shopData.maxQuantity) || 25)
    : Math.min(Number(item?.stock) || 0, Number(shopData.maxQuantity) || 25);
  byId('tradeQuantity').max = String(max);
  byId('tradeQuantity').value = '1';
  renderShop();
}

function setTradeMode(mode) {
  tradeMode = mode === 'sell' ? 'sell' : 'buy';
  selectedTradeItem = null;
  selectedTradeItemSource = null;
  byId('tradeQuantity').value = '1';
  document.querySelectorAll('.shop-tab[data-trade-mode]').forEach(tab => tab.classList.toggle('active', tab.dataset.tradeMode === tradeMode));
  byId('dealModeLabel').textContent = tradeMode.toUpperCase();
  byId('confirmTrade').textContent = tradeMode === 'buy' ? 'CONFIRM PURCHASE' : 'CONFIRM SALE';
  renderShop();
}

function refreshTradeDetails() {
  const item = selectedTradeItem;
  const quantityInput = byId('tradeQuantity');
  const maxAllowed = tradeMode === 'sell' && item
    ? Math.max(1, Math.min(Number(item.count) || 1, Number(shopData.maxQuantity) || 25))
    : Math.max(1, Math.min(Number(item?.stock) || 0, Number(shopData.maxQuantity) || 25));
  quantityInput.max = String(maxAllowed);
  const count = Math.max(1, Math.min(maxAllowed, Math.floor(Number(quantityInput.value) || 1)));
  quantityInput.value = String(count);
  if (!item) {
    byId('dealArt').textContent = '—';
    byId('dealName').textContent = 'SELECT AN ARTICLE';
    byId('dealDescription').textContent = 'Choose goods to buy or sell.';
    byId('dealUnitPrice').textContent = '—';
    byId('dealTotal').textContent = 'TOTAL $0.00';
    byId('deskValue').textContent = 'VALUE: $0.00';
    byId('dealRequirement').textContent = 'Select an article to see the terms.';
    byId('confirmTrade').disabled = true;
    return;
  }

  const total = (Number(item.price) || 0) * count;
  byId('dealArt').textContent = tradeMark(item.label);
  byId('dealName').textContent = item.label || item.name;
  byId('dealDescription').textContent = item.description || 'A useful article for life on the frontier.';
  byId('dealUnitPrice').textContent = `${tradeMoney(item.price)} EACH`;
  byId('dealTotal').textContent = `TOTAL ${tradeMoney(total)}`;
  byId('deskValue').textContent = `VALUE: ${tradeMoney(total)}`;
  byId('dealModeLabel').textContent = tradeMode.toUpperCase();
  if (tradeMode === 'buy') {
    byId('dealRequirement').textContent = total > Number(shopData.money) ? 'Not enough cash in your purse.' : 'Purchase will be added to your VORP pack.';
    byId('confirmTrade').disabled = total > Number(shopData.money) || Number(item.stock) < count || Number(item.stock) < 1;
  } else {
    byId('dealRequirement').textContent = `Available to sell: ${item.count || 0}. Goods will be removed from your pack.`;
    byId('confirmTrade').disabled = count > Number(item.count || 0);
  }
}

function renderMedicTravel() {
  const panel = byId('medicTravelPanel');
  const enabled = medicData.teleportEnabled === true;
  panel.classList.toggle('hidden', !enabled);
  const host = byId('medicTravelDestinations');
  host.replaceChildren();
  const destinations = medicData.teleportDestinations || [];
  for (const destination of destinations) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'medic-travel-destination';
    button.disabled = medicData.canTeleport !== true;
    const details = document.createElement('span');
    const name = document.createElement('strong');
    name.textContent = destination.label || destination.id;
    const region = document.createElement('small');
    region.textContent = destination.region || 'FRONTIER';
    details.append(name, region);
    const arrow = document.createElement('b');
    arrow.textContent = '›';
    button.append(details, arrow);
    button.addEventListener('click', () => nui('medicTeleport', { destination: destination.id }));
    host.appendChild(button);
  }
  byId('medicTravelHint').textContent = medicData.teleportBlockedReason
    || (!destinations.length ? 'NO TRAVEL DESTINATIONS CONFIGURED' : !medicData.canTeleport ? 'ON-DUTY DOCTORS ONLY' : 'SELECT A TOWN TO TRAVEL');
}

function renderMedic(data) {
  medicData = data || medicData;
  renderMedicTravel();
  const calls = medicData.calls || [];
  const pending = calls.filter(call => call.status === 'open').length;
  byId('medicCallCount').textContent = `${pending} OPEN CALL${pending === 1 ? '' : 'S'}`;
  const host = byId('medicCalls');
  host.replaceChildren();
  for (const call of calls) {
    const card = document.createElement('button');
    card.type = 'button';
    card.className = `medic-call-card${selectedCallId === call.id ? ' selected' : ''}`;
    const seal = document.createElement('span');
    seal.className = 'dispatch-seal';
    seal.textContent = '✚';
    const details = document.createElement('span');
    const name = document.createElement('strong');
    name.textContent = call.patient || 'Unknown traveler';
    const location = document.createElement('small');
    location.textContent = `${call.id} · ${call.location || 'LOCATION UNKNOWN'}`;
    details.append(name, location);
    const status = document.createElement('em');
    status.textContent = call.status === 'accepted' ? 'CLAIMED' : 'NEW CALL';
    card.append(seal, details, status);
    card.addEventListener('click', () => {
      selectedCallId = call.id;
      renderMedic(medicData);
    });
    host.appendChild(card);
  }
  if (!calls.length) {
    const empty = document.createElement('div');
    empty.className = 'shop-empty';
    empty.textContent = 'NO ACTIVE DOCTOR CALLS';
    host.appendChild(empty);
  }

  const selected = calls.find(call => call.id === selectedCallId) || calls[0];
  if (selected) selectedCallId = selected.id;
  byId('medicEmpty').classList.toggle('hidden', Boolean(selected));
  byId('medicSelected').classList.toggle('hidden', !selected);
  byId('medicCallId').textContent = selected ? selected.id : 'NO CALL SELECTED';
  const remedySelect = byId('medicItemSelect');
  const oldRemedy = remedySelect.value;
  remedySelect.replaceChildren();
  for (const item of medicData.medicalItems || []) {
    const option = document.createElement('option');
    option.value = String(item.id);
    option.textContent = `${item.label} · ×${item.count}`;
    remedySelect.appendChild(option);
  }
  if ([...remedySelect.options].some(option => option.value === oldRemedy)) remedySelect.value = oldRemedy;
  const partSelect = byId('medicPartSelect');
  const oldPart = partSelect.value || 'thorax';
  partSelect.replaceChildren();
  for (const part of medicData.bodyParts || []) {
    const option = document.createElement('option');
    option.value = part.id;
    option.textContent = part.label;
    partSelect.appendChild(option);
  }
  if ([...partSelect.options].some(option => option.value === oldPart)) partSelect.value = oldPart;
  if (!selected) { applySettings(userSettings); return; }
  byId('medicPatientName').textContent = selected.patient || 'Unknown traveler';
  byId('medicLocation').textContent = selected.location || 'LOCATION UNKNOWN';
  byId('medicAge').textContent = selected.age < 60 ? `${selected.age} SECONDS` : `${Math.floor(selected.age / 60)} MINUTES`;
  byId('medicStatus').textContent = selected.status === 'accepted' ? `CLAIMED · ${selected.assignedTo || 'YOU'}` : 'WAITING FOR A DOCTOR';
  byId('acceptCall').disabled = selected.status !== 'open';
  byId('treatPatient').disabled = !selected.canTreat;
  byId('dismissCall').disabled = selected.status === 'accepted' && !selected.canTreat;
  byId('applyMedicRemedy').disabled = !selected.canTreat || remedySelect.options.length === 0;
  applySettings(userSettings);
}

function render() {
  renderEquipment();
  renderDynamicContainers();
  document.querySelectorAll('.container-host[data-container]').forEach(host => renderGrid(host, host.dataset.container));
  renderOverflow();
  renderHealth();
  renderQuickSlots();
  const weight = Number(state.weight) || 0;
  const maxWeight = Math.max(1, Number(state.maxWeight) || 35);
  const factor = Number(state.weightDisplayFactor) || 2.20462;
  const unit = state.weightUnit || 'LB';
  const displayWeight = weight * factor;
  const displayMaxWeight = maxWeight * factor;
  const percent = weight / maxWeight * 100;
  byId('weightText').textContent = `${displayWeight.toFixed(1)} / ${displayMaxWeight.toFixed(1)} ${unit}`;
  byId('stashWeight').textContent = `${displayWeight.toFixed(1)} ${unit}`;
  byId('bottomWeight').textContent = `${displayWeight.toFixed(1)} ${unit}`;
  byId('weightPercent').textContent = `${Math.round(percent)}%`;
  byId('weightFill').style.width = `${Math.min(100, percent)}%`;
  const warnAt = Number(state.weightBands?.warnAtPercent) || 85;
  const immobileAt = Number(state.weightBands?.immobileAtPercent) || 100;
  const loadBand = percent >= immobileAt ? 'red' : percent > warnAt ? 'yellow' : 'green';
  app.dataset.loadBand = loadBand;
  app.dataset.immobile = String(loadBand === 'red');
  byId('loadStatus').textContent = loadBand === 'red' ? 'RED · IMMOBILE' : loadBand === 'yellow' ? 'YELLOW · HEAVY' : 'GREEN · CLEAR';
  byId('stashCount').textContent = `${state.items.length} ITEMS`;
  const bodyGrid = state.dimensions.body;
  byId('bodyGridSize').textContent = bodyGrid ? `${bodyGrid.width} × ${bodyGrid.height} GRID` : 'NO CARRY GRID';
  const rig = state.dimensions.rig;
  const backpack = state.dimensions.backpack;
  byId('rigMeta').textContent = rig ? `${rig.width} × ${rig.height}` : 'NO BANDOLIER';
  byId('backpackMeta').textContent = backpack ? `${backpack.width} × ${backpack.height}` : 'NO SATCHEL';
  selectItem(selectedItemId);
  applySettings(userSettings);
}

function setPage(page) {
  if (page === 'medic' && byId('medicDeskTab').classList.contains('hidden')) return;
  activePage = page;
  byId('gearPage').classList.toggle('hidden', page !== 'gear' && page !== 'health' && page !== 'overall');
  byId('healthPage').classList.toggle('hidden', page !== 'health');
  byId('shopPage').classList.toggle('hidden', page !== 'shop');
  byId('shopkeeperPage').classList.toggle('hidden', page !== 'shopkeeper');
  byId('storagePage').classList.toggle('hidden', page !== 'storage');
  byId('medicPage').classList.toggle('hidden', page !== 'medic');
  app.classList.toggle('mode-shop', page === 'shop');
  app.classList.toggle('mode-shopkeeper', page === 'shopkeeper');
  app.classList.toggle('mode-storage', page === 'storage');
  app.classList.toggle('mode-medic', false);
  document.querySelectorAll('.tab[data-page]').forEach(tab => {
    const active = tab.dataset.page === page;
    tab.classList.toggle('active', active);
    tab.setAttribute('aria-pressed', String(active));
  });
}

window.addEventListener('message', event => {
  const message = event.data || {};
  if (message.type === 'open') {
    app.classList.remove('hidden');
    app.setAttribute('aria-hidden', 'false');
    setPage('gear');
  } else if (message.type === 'close') {
    app.classList.add('hidden');
    app.setAttribute('aria-hidden', 'true');
    setSettingsVisible(false);
    closeActionMenu();
  } else if (message.type === 'state' && message.state) {
    Object.assign(state, message.state);
    render();
    if (activePage === 'storage') renderStorage();
  } else if (message.type === 'medical' && message.body) {
    state.body = message.body;
    renderHealth();
    if (selectedItemId) selectItem(selectedItemId);
  } else if (message.type === 'openShop' && message.data) {
    const wasShopOpen = activePage === 'shop';
    shopData = message.data;
    shopData.maxQuantity = Number(shopData.maxQuantity) || 25;
    if (!wasShopOpen) {
      tradeMode = 'buy';
      selectedTradeItem = null;
      selectedTradeItemSource = null;
      byId('tradeQuantity').value = '1';
      document.querySelectorAll('.shop-tab[data-trade-mode]').forEach(tab => tab.classList.toggle('active', tab.dataset.tradeMode === 'buy'));
    } else if (selectedTradeItem) {
      const fresh = tradeItems().find(item => item.name === selectedTradeItem.name && item.source === selectedTradeItemSource);
      selectedTradeItem = fresh || null;
      selectedTradeItemSource = fresh?.source || null;
    }
    app.classList.remove('hidden');
    app.setAttribute('aria-hidden', 'false');
    setPage('shop');
    renderShop();
  } else if (message.type === 'openShopkeeper' && message.data) {
    keeperReturnToShop = activePage === 'shop';
    keeperData = message.data;
    keeperTab = 'stock';
    app.classList.remove('hidden');
    app.setAttribute('aria-hidden', 'false');
    setPage('shopkeeper');
    renderKeeper();
  } else if (message.type === 'openStorage' && message.data) {
    storageData = message.data;
    Object.assign(state, message.data.playerState || {});
    selectedTravelerItemId = null;
    selectedStorageItemId = null;
    app.classList.remove('hidden');
    app.setAttribute('aria-hidden', 'false');
    setPage('storage');
    render();
    renderStorage();
  } else if (message.type === 'settings') {
    configureUi(message.config || {});
    applySettings(message.settings || {}, false);
  } else if (message.type === 'shopkeeperResult' && message.result) {
    toast(message.result.message || (message.result.success ? 'Shop saved.' : 'Shop action failed.'));
  } else if (message.type === 'openMedic') {
    app.classList.remove('hidden');
    app.setAttribute('aria-hidden', 'false');
    byId('medicDeskTab').classList.remove('hidden');
    selectedCallId = null;
    renderMedic(message.state || { calls: [] });
    setPage('medic');
  } else if (message.type === 'medicState' && message.state) {
    renderMedic(message.state);
  } else if (message.type === 'medicAccess') {
    const available = message.available === true;
    byId('medicDeskTab').classList.toggle('hidden', !available);
    if (!available && activePage === 'medic') setPage('gear');
  } else if (message.type === 'shopResult' && message.result) {
    toast(message.result.message || (message.result.success ? 'Trade complete.' : 'Trade could not be completed.'));
  } else if (message.type === 'toast') {
    toast(message.message || '');
  } else if (message.type === 'nearbyPlayers') {
    setActionPlayers(message.players || []);
  }
});

document.querySelectorAll('.tab[data-page]').forEach(tab => tab.addEventListener('click', () => {
  setPage(tab.dataset.page);
  if (tab.dataset.page === 'medic') nui('medicAction', { action: 'refresh' });
}));
byId('close').addEventListener('click', () => nui('close'));
byId('refresh').addEventListener('click', () => nui('refresh'));
byId('organize').addEventListener('click', () => nui('organize'));
byId('moneyActions').addEventListener('click', () => openActionMenu('money'));
byId('actionVerb').addEventListener('change', refreshActionForm);
byId('actionTarget').addEventListener('change', refreshActionForm);
byId('actionAmount').addEventListener('input', () => {
  const max = Math.max(1, Number(byId('actionAmount').max) || 1);
  byId('actionAmount').value = String(Math.max(1, Math.min(max, Number(byId('actionAmount').value) || 1)));
});
byId('actionClose').addEventListener('click', closeActionMenu);
byId('actionCancel').addEventListener('click', closeActionMenu);
byId('actionConfirm').addEventListener('click', submitActionMenu);
byId('actionOverlay').addEventListener('click', event => { if (event.target === byId('actionOverlay')) closeActionMenu(); });
byId('useButton').addEventListener('click', () => {
  const item = itemById(selectedItemId);
  if (treatmentIsUseful(item)) nui('useMedical', { id: item.id, part: selectedPart });
});

document.querySelectorAll('.shop-tab[data-trade-mode]').forEach(tab => tab.addEventListener('click', () => setTradeMode(tab.dataset.tradeMode)));
document.querySelectorAll('.shop-filter-rail button[data-filter]').forEach(button => button.addEventListener('click', () => {
  const rail = button.closest('.shop-filter-rail');
  const scope = rail.dataset.filterScope;
  if (!scope || !(scope in shopFilters)) return;
  shopFilters[scope] = button.dataset.filter;
  rail.querySelectorAll('button[data-filter]').forEach(filterButton => {
    const active = filterButton === button;
    filterButton.classList.toggle('active', active);
    filterButton.setAttribute('aria-pressed', String(active));
  });
  renderShop();
}));
byId('shopClose').addEventListener('click', () => nui('close'));
byId('shopRefresh').addEventListener('click', () => nui('shopRefresh'));
byId('keeperDeskButton').addEventListener('click', () => nui('openShopkeeper'));
byId('keeperBack').addEventListener('click', () => {
  if (keeperReturnToShop) setPage('shop');
  else nui('close');
});
byId('keeperRefresh').addEventListener('click', () => nui('shopkeeperAction', { action: 'refresh' }));
byId('keeperToggleOpen').addEventListener('click', () => nui('shopkeeperAction', { action: 'toggleOpen' }));
document.querySelectorAll('.keeper-tab[data-keeper-tab]').forEach(tab => tab.addEventListener('click', () => {
  keeperTab = tab.dataset.keeperTab;
  renderKeeper();
}));
byId('keeperView').addEventListener('click', event => {
  const button = event.target.closest('[data-keeper-action]');
  if (button) sendKeeperAction(button);
});
byId('storageBack').addEventListener('click', () => { nui('storageClose'); setPage('gear'); });
byId('storageRefresh').addEventListener('click', () => nui('storageRefresh'));
byId('storageStore').addEventListener('click', () => {
  if (selectedTravelerItemId == null) return;
  nui('storageTransfer', { action: 'store', id: selectedTravelerItemId, count: Number(byId('storageQuantity').value) || 1 });
});
byId('storageTake').addEventListener('click', () => {
  if (selectedStorageItemId == null) return;
  nui('storageTransfer', { action: 'take', id: selectedStorageItemId, count: Number(byId('storageQuantity').value) || 1 });
});
byId('storageQuantity').addEventListener('input', () => {
  const max = Math.max(1, Number(byId('storageQuantity').max) || 1);
  byId('storageQuantity').value = String(Math.max(1, Math.min(max, Number(byId('storageQuantity').value) || 1)));
});
byId('settingsOpen').addEventListener('click', () => setSettingsVisible(true));
byId('settingsClose').addEventListener('click', () => setSettingsVisible(false));
byId('settingsOverlay').addEventListener('click', event => { if (event.target === byId('settingsOverlay')) setSettingsVisible(false); });
byId('settingsFont').addEventListener('change', () => applySettings({ ...userSettings, font: byId('settingsFont').value }, true));
byId('settingsFontScale').addEventListener('input', () => applySettings({ ...userSettings, fontScale: Number(byId('settingsFontScale').value) }, true));
byId('settingsUiScale').addEventListener('input', () => applySettings({ ...userSettings, uiScale: Number(byId('settingsUiScale').value) }, true));
byId('settingsReset').addEventListener('click', () => applySettings({
  font: uiConfig.DefaultFont || 'condensed',
  fontScale: uiConfig.DefaultFontScale || 1,
  uiScale: uiConfig.DefaultScreenScale || 1
}, true));
byId('tradeQuantity').addEventListener('input', refreshTradeDetails);
document.querySelectorAll('[data-quantity]').forEach(button => button.addEventListener('click', () => {
  const max = tradeMode === 'sell'
    ? Math.min(Number(selectedTradeItem?.count) || 1, Number(shopData.maxQuantity) || 25)
    : Math.min(Number(selectedTradeItem?.stock) || 0, Number(shopData.maxQuantity) || 25);
  byId('tradeQuantity').value = String(Math.max(1, Math.min(max, (Number(byId('tradeQuantity').value) || 1) + Number(button.dataset.quantity))));
  refreshTradeDetails();
}));
byId('confirmTrade').addEventListener('click', () => {
  if (!selectedTradeItem || byId('confirmTrade').disabled) return;
  nui('shopTrade', { action: tradeMode, item: selectedTradeItem.name, count: Number(byId('tradeQuantity').value) || 1 });
});

byId('medicClose').addEventListener('click', () => setPage('gear'));
byId('medicRefresh').addEventListener('click', () => nui('medicAction', { action: 'refresh' }));
byId('acceptCall').addEventListener('click', () => { if (selectedCallId) nui('medicAction', { action: 'accept', id: selectedCallId }); });
byId('treatPatient').addEventListener('click', () => { if (selectedCallId) nui('medicAction', { action: 'treat', id: selectedCallId }); });
byId('dismissCall').addEventListener('click', () => { if (selectedCallId) nui('medicAction', { action: 'dismiss', id: selectedCallId }); });
byId('applyMedicRemedy').addEventListener('click', () => {
  if (!selectedCallId || byId('applyMedicRemedy').disabled) return;
  nui('medicAction', {
    action: 'treatItem', id: selectedCallId,
    itemId: Number(byId('medicItemSelect').value), part: byId('medicPartSelect').value
  });
});

window.addEventListener('keydown', event => {
  if (app.classList.contains('hidden')) return;
  if (event.key === 'Escape') {
    if (!byId('actionOverlay').classList.contains('hidden')) closeActionMenu();
    else if (!byId('settingsOverlay').classList.contains('hidden')) setSettingsVisible(false);
    else nui('close');
  }
  if (event.key.toLowerCase() === 'r' && activePage === 'gear') {
    rotateNext = !rotateNext;
    toast(rotateNext ? 'ROTATION ARMED FOR NEXT MOVE' : 'ROTATION CANCELLED');
  }
  if (event.key === 'Enter' && activePage === 'shop' && !byId('confirmTrade').disabled) byId('confirmTrade').click();
  if (event.key === 'Enter' && activePage === 'gear' && !byId('useButton').disabled) byId('useButton').click();
});

