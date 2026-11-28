/**
 * Canvas visualizers for BlueProx (Bluetooth LE Proximity):
 * 1. Animated Bluetooth Proximity Radar
 * 2. 30-second RSSI History Chart (Raw BLE packets vs Multipath-trimmed Kalman curve)
 */

const ZONE_COLORS = {
  VERY_CLOSE: '#10b981',
  CLOSE: '#38bdf8',
  MEDIUM: '#f59e0b',
  FAR: '#f97316',
  OUT_OF_RANGE: '#64748b',
  SCANNING: '#475569',
};

export function renderRadar(canvas, target, nowMs) {
  const ctx = canvas.getContext('2d');
  const w = canvas.width;
  const h = canvas.height;
  const cx = w / 2;
  const cy = h / 2;
  const maxR = Math.min(w, h) * 0.44;

  ctx.clearRect(0, 0, w, h);

  const zone = target ? target.zone : 'SCANNING';
  const color = ZONE_COLORS[zone] || ZONE_COLORS.SCANNING;

  // Concentric distance rings (1m, 2m, 3m, 4m)
  ctx.lineWidth = 1;
  ctx.font = '10px -apple-system, BlinkMacSystemFont, sans-serif';
  ctx.fillStyle = 'rgba(148, 163, 184, 0.42)';
  for (let i = 1; i <= 4; i++) {
    const r = (maxR / 4) * i;
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    ctx.strokeStyle = 'rgba(148, 163, 184, 0.14)';
    ctx.stroke();
    ctx.fillText(`${i}m`, cx + 4, cy - r + 11);
  }

  // Crosshairs
  ctx.beginPath();
  ctx.moveTo(cx - maxR, cy);
  ctx.lineTo(cx + maxR, cy);
  ctx.moveTo(cx, cy - maxR);
  ctx.lineTo(cx, cy + maxR);
  ctx.strokeStyle = 'rgba(148, 163, 184, 0.08)';
  ctx.stroke();

  // Expanding Bluetooth waves (pulse speed scales with proximity)
  let periodMs = 2400;
  if (zone === 'VERY_CLOSE') periodMs = 950;
  else if (zone === 'CLOSE') periodMs = 1350;
  else if (zone === 'MEDIUM') periodMs = 1800;

  for (let i = 0; i < 3; i++) {
    const phase = ((nowMs / periodMs) + i / 3) % 1;
    const r = maxR * 0.28 + phase * (maxR * 0.72);
    const alpha = (1 - phase) * (target && zone !== 'OUT_OF_RANGE' ? 0.55 : 0.18);
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    ctx.strokeStyle = hexToRgba(color, alpha);
    ctx.lineWidth = 2.2;
    ctx.stroke();
  }

  // RSSI strength arc around center disc (-95 dBm -> 0%, -40 dBm -> 100%)
  if (target && zone !== 'OUT_OF_RANGE') {
    const pct = Math.max(0.06, Math.min(1, (target.filteredRssi + 95) / 55));
    ctx.beginPath();
    ctx.arc(cx, cy, maxR * 0.56, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * pct);
    ctx.strokeStyle = color;
    ctx.lineWidth = 5;
    ctx.lineCap = 'round';
    ctx.stroke();
  }

  // Center readout disc
  ctx.beginPath();
  ctx.arc(cx, cy, maxR * 0.48, 0, Math.PI * 2);
  ctx.fillStyle = 'rgba(11, 15, 23, 0.92)';
  ctx.fill();
  ctx.strokeStyle = hexToRgba(color, target ? 0.7 : 0.28);
  ctx.lineWidth = 2;
  ctx.stroke();
}

export function renderRssiHistory(canvas, target, serverTime) {
  const ctx = canvas.getContext('2d');
  const w = canvas.width;
  const h = canvas.height;

  ctx.clearRect(0, 0, w, h);

  const padL = 44;
  const padR = 14;
  const padT = 14;
  const padB = 22;
  const plotW = w - padL - padR;
  const plotH = h - padT - padB;

  const minDbm = -95;
  const maxDbm = -35;
  const yOfDbm = (dbm) => {
    const clamped = Math.max(minDbm, Math.min(maxDbm, dbm));
    return padT + ((maxDbm - clamped) / (maxDbm - minDbm)) * plotH;
  };

  // Grid lines
  ctx.strokeStyle = 'rgba(148, 163, 184, 0.1)';
  ctx.lineWidth = 1;
  ctx.font = '10px -apple-system, BlinkMacSystemFont, sans-serif';
  ctx.fillStyle = '#64748b';

  for (const dbm of [-90, -80, -70, -60, -50, -40]) {
    const y = yOfDbm(dbm);
    ctx.beginPath();
    ctx.moveTo(padL, y);
    ctx.lineTo(w - padR, y);
    ctx.stroke();
    ctx.fillText(`${dbm}`, 8, y + 3);
  }

  ctx.fillText('-30s', padL, h - 6);
  ctx.fillText('-15s', padL + plotW / 2 - 12, h - 6);
  ctx.fillText('Now', w - padR - 22, h - 6);

  if (!target || !target.history || target.history.length < 2) {
    ctx.fillStyle = '#64748b';
    ctx.font = '12px -apple-system, BlinkMacSystemFont, sans-serif';
    ctx.textAlign = 'center';
    ctx.fillText('Select a Bluetooth device or start BlueProx on your 2nd laptop to plot RSSI', w / 2, h / 2);
    ctx.textAlign = 'left';
    return;
  }

  const windowSec = 30.0;
  const history = target.history;

  // Raw RSSI dots (shows multipath jitter that Kalman rejects)
  ctx.fillStyle = 'rgba(148, 163, 184, 0.38)';
  for (const pt of history) {
    const age = serverTime - pt.t;
    if (age > windowSec) continue;
    const x = padL + Math.max(0, 1 - age / windowSec) * plotW;
    const y = yOfDbm(pt.raw);
    ctx.beginPath();
    ctx.arc(x, y, 2.2, 0, Math.PI * 2);
    ctx.fill();
  }

  // Filtered Kalman curve
  ctx.beginPath();
  let started = false;
  for (const pt of history) {
    const age = serverTime - pt.t;
    if (age > windowSec) continue;
    const x = padL + Math.max(0, 1 - age / windowSec) * plotW;
    const y = yOfDbm(pt.filtered);
    if (!started) {
      ctx.moveTo(x, y);
      started = true;
    } else {
      ctx.lineTo(x, y);
    }
  }
  const color = ZONE_COLORS[target.zone] || '#38bdf8';
  ctx.strokeStyle = color;
  ctx.lineWidth = 2.4;
  ctx.stroke();
}

function hexToRgba(hex, alpha) {
  const clean = hex.replace('#', '');
  const r = parseInt(clean.slice(0, 2), 16);
  const g = parseInt(clean.slice(2, 4), 16);
  const b = parseInt(clean.slice(4, 6), 16);
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}
