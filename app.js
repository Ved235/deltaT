import { renderRadar, renderRssiHistory } from './visualizer.js';

const txBadge = document.getElementById('txBadge');
const txBadgeText = document.getElementById('txBadgeText');
const rxBadge = document.getElementById('rxBadge');
const rxBadgeText = document.getElementById('rxBadgeText');

const warningBanner = document.getElementById('warningBanner');
const warningTitle = document.getElementById('warningTitle');
const warningMessage = document.getElementById('warningMessage');

const targetTitle = document.getElementById('targetTitle');
const targetMeta = document.getElementById('targetMeta');
const autoLockBtn = document.getElementById('autoLockBtn');

const zoneLabel = document.getElementById('zoneLabel');
const distanceEstimate = document.getElementById('distanceEstimate');
const rssiReadout = document.getElementById('rssiReadout');

const metricFiltered = document.getElementById('metricFiltered');
const metricRaw = document.getElementById('metricRaw');
const metricRate = document.getElementById('metricRate');
const metricSelf = document.getElementById('metricSelf');

const calLabel = document.getElementById('calLabel');
const calCloseBtn = document.getElementById('calCloseBtn');
const calFarBtn = document.getElementById('calFarBtn');
const calResetBtn = document.getElementById('calResetBtn');

const deviceCountPill = document.getElementById('deviceCountPill');
const deviceList = document.getElementById('deviceList');

const radarCanvas = document.getElementById('radarCanvas');
const historyCanvas = document.getElementById('historyCanvas');

let latestSnapshot = null;

const ZONE_UI = {
  VERY_CLOSE: { text: 'VERY CLOSE', cls: 'zone-vclose' },
  CLOSE: { text: 'CLOSE', cls: 'zone-close' },
  MEDIUM: { text: 'MEDIUM', cls: 'zone-med' },
  FAR: { text: 'FAR', cls: 'zone-far' },
  OUT_OF_RANGE: { text: 'OUT OF RANGE', cls: 'zone-none' },
  SCANNING: { text: 'SCANNING', cls: 'zone-none' },
};

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[c]);
}

function updateUI(snap) {
  latestSnapshot = snap;
  const { local, target, devices, calibration } = snap;

  // Badges
  if (local.advertising) {
    txBadge.className = 'badge badge-active';
    txBadgeText.textContent = `Beacon ON (${local.name})`;
  } else {
    txBadge.className = 'badge badge-warn';
    txBadgeText.textContent = 'Beacon Limited';
  }

  if (local.scanning) {
    rxBadge.className = 'badge badge-active';
    rxBadgeText.textContent = 'BLE Scanner ON';
  } else {
    rxBadge.className = 'badge badge-warn';
    rxBadgeText.textContent = 'Scanner Waiting';
  }

  // Warnings if Bluetooth is off or permission denied
  if (local.scanError) {
    warningBanner.classList.remove('hidden');
    warningTitle.textContent = 'Bluetooth Scanner Permission / Adapter:';
    warningMessage.textContent = `${local.scanError} — Ensure Bluetooth is ON and Terminal/Python has Bluetooth access in System Settings > Privacy & Security > Bluetooth.`;
  } else if (local.advError && !local.advertising) {
    warningBanner.classList.remove('hidden');
    warningTitle.textContent = 'BLE Beacon Notice:';
    warningMessage.textContent = `Scanner is active, but peripheral advertising reported: ${local.advError}`;
  } else {
    warningBanner.classList.add('hidden');
  }

  metricSelf.textContent = local.name;
  calLabel.textContent = `0.5m = ${calibration.rssi05m} dBm • 3m = ${calibration.rssi3m} dBm`;

  // Target Readout
  if (target) {
    targetTitle.textContent = target.name;
    targetMeta.textContent = target.isPeerLaptop
      ? `BlueProx Peer Laptop (${target.peerOs}) • Seen ${target.ageSec}s ago`
      : `${target.vendor || 'BLE Device'} • ${target.address} • Seen ${target.ageSec}s ago`;

    const ui = ZONE_UI[target.zone] || ZONE_UI.SCANNING;
    zoneLabel.textContent = ui.text;
    zoneLabel.className = `zone-label ${ui.cls}`;

    distanceEstimate.textContent = target.distanceM !== null ? `~${target.distanceM.toFixed(1)} m` : '-- m';
    rssiReadout.textContent = `RSSI: ${target.filteredRssi.toFixed(1)} dBm`;

    metricFiltered.textContent = `${target.filteredRssi.toFixed(1)} dBm`;
    metricRaw.textContent = `${target.rawRssi} dBm`;
    metricRate.textContent = `${target.pktRate.toFixed(1)} pkt/s`;

    calCloseBtn.disabled = false;
    calFarBtn.disabled = false;
  } else {
    targetTitle.textContent = 'Waiting for Peer Laptop...';
    targetMeta.textContent = 'Run BlueProx on your 2nd laptop, or click any nearby Bluetooth device on the right';
    zoneLabel.textContent = 'SCANNING';
    zoneLabel.className = 'zone-label zone-none';
    distanceEstimate.textContent = '-- m';
    rssiReadout.textContent = 'RSSI: -- dBm';
    metricFiltered.textContent = '-- dBm';
    metricRaw.textContent = '-- dBm';
    metricRate.textContent = '0.0 pkt/s';
    calCloseBtn.disabled = true;
    calFarBtn.disabled = true;
  }

  renderRssiHistory(historyCanvas, target, snap.serverTime);

  // Nearby Devices List
  deviceCountPill.textContent = `${devices.length} nearby`;
  if (!devices.length) {
    deviceList.innerHTML = '<p class="hint-text">Scanning for Bluetooth LE advertisements...</p>';
    return;
  }

  deviceList.innerHTML = devices
    .map((d) => {
      const isSelected = snap.selectedKey === d.key;
      const peerBadge = d.isPeerLaptop
        ? `<span class="pill pill-peer">BlueProx ${escapeHtml(d.peerOs)}</span>`
        : '';
      const distStr = d.distanceM !== null ? `~${d.distanceM.toFixed(1)}m (${d.zone.replace('_', ' ')})` : 'stale';

      return `
        <div class="device-row ${isSelected ? 'selected' : ''} ${d.isPeerLaptop ? 'peer-laptop' : ''}" data-key="${escapeHtml(d.key)}">
          <div class="dev-info">
            <div class="dev-title">
              <span>${escapeHtml(d.name)}</span>
              ${peerBadge}
            </div>
            <div class="dev-sub">${escapeHtml(d.vendor || 'Bluetooth LE')} • ${escapeHtml(d.address)}</div>
          </div>
          <div class="dev-stats">
            <div class="dev-rssi">${d.filteredRssi.toFixed(1)} dBm</div>
            <div class="dev-dist">${escapeHtml(distStr)}</div>
          </div>
        </div>
      `;
    })
    .join('');
}

// Event Listeners
deviceList.addEventListener('click', async (e) => {
  const row = e.target.closest('.device-row');
  if (!row) return;
  await fetch('/api/select', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ key: row.dataset.key }),
  });
});

autoLockBtn.addEventListener('click', async () => {
  await fetch('/api/select', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ key: '__auto__' }),
  });
});

calCloseBtn.addEventListener('click', async () => {
  await fetch('/api/calibrate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ mode: 'close' }),
  });
});

calFarBtn.addEventListener('click', async () => {
  await fetch('/api/calibrate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ mode: 'far' }),
  });
});

calResetBtn.addEventListener('click', async () => {
  await fetch('/api/calibrate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ mode: 'reset' }),
  });
});

// Connect SSE stream
function connectStream() {
  const es = new EventSource('/events');
  es.onmessage = (ev) => {
    try {
      updateUI(JSON.parse(ev.data));
    } catch (_) {}
  };
}

// 60fps radar animation
function loop(nowMs) {
  renderRadar(radarCanvas, latestSnapshot ? latestSnapshot.target : null, nowMs);
  requestAnimationFrame(loop);
}

connectStream();
renderRssiHistory(historyCanvas, null, 0);
requestAnimationFrame(loop);
