/* CloudeX Shared Immersive Touch & Optical Liquid Glass Engine
 * Brings Flutter's Fluid Squishy pointer-tracking glow, concave fingertip indentation,
 * slow smooth water-wave ripples (without obscuring text/icons), and Reduce Motion /
 * Fluid FX toggles across CloudeX, Cloudhat, and Cloudearn Web Apps.
 */
(() => {
  const PREF_FLUID = 'cdx_web_fluid_fx_v1';
  const PREF_REDUCE = 'cdx_web_reduce_motion_v1';
  const SELECTOR = [
    '.liquid-glass',
    '.glass-circle-btn',
    '.cx-quick-tile',
    '.cx-dock-tab',
    '.cx-lib-row',
    '.cx-file-row',
    '.cx-filter-pill',
    '.ch-circle-ico',
    '.ch-seg-btn',
    '.ch-chip',
    '.ch-thread-row',
    '.ce-mode-card',
    '.ce-dock-btn',
    '.ce-chip',
    '.ce-quiz-card',
    '.ce-btn-primary',
    '.ce-btn-secondary',
  ].join(',');

  function isFluidEnabled() {
    const rm = localStorage.getItem(PREF_REDUCE) === '1';
    if (rm) return false;
    return localStorage.getItem(PREF_FLUID) !== '0';
  }

  function applyMotionClasses() {
    const rm = localStorage.getItem(PREF_REDUCE) === '1';
    const fluid = isFluidEnabled();
    document.documentElement.classList.toggle('cdx-reduce-motion', rm);
    document.documentElement.classList.toggle('cdx-fluid-on', fluid);
  }

  function spawnWaterWave(el, clientX, clientY) {
    if (!isFluidEnabled()) return;
    const rect = el.getBoundingClientRect();
    if (!rect.width || !rect.height) return;
    const x = clientX - rect.left;
    const y = clientY - rect.top;
    const maxDim = Math.max(rect.width, rect.height) * 2.15;

    const wave = document.createElement('span');
    wave.className = 'cdx-fluid-wave';
    wave.style.left = `${x}px`;
    wave.style.top = `${y}px`;
    wave.style.width = `${maxDim}px`;
    wave.style.height = `${maxDim}px`;
    el.appendChild(wave);

    wave.addEventListener('animationend', () => wave.remove(), { once: true });
    setTimeout(() => wave.remove(), 950);
  }

  let activeHoverEl = null;

  function updatePointer(e) {
    if (!isFluidEnabled()) return;
    const target = e.target?.closest?.(SELECTOR);
    if (activeHoverEl && activeHoverEl !== target) {
      activeHoverEl.classList.remove('cdx-fluid-hover');
    }
    activeHoverEl = target || null;
    if (!target) return;

    const rect = target.getBoundingClientRect();
    if (!rect.width || !rect.height) return;
    const px = ((e.clientX - rect.left) / rect.width) * 100;
    const py = ((e.clientY - rect.top) / rect.height) * 100;
    target.style.setProperty('--fx-x', `${px.toFixed(1)}%`);
    target.style.setProperty('--fx-y', `${py.toFixed(1)}%`);
    target.classList.add('cdx-fluid-hover');
  }

  function clearHover() {
    if (activeHoverEl) {
      activeHoverEl.classList.remove('cdx-fluid-hover');
      activeHoverEl = null;
    }
  }

  document.addEventListener('pointermove', updatePointer, { passive: true });
  document.addEventListener('pointerleave', clearHover, { passive: true });
  document.addEventListener(
    'pointerdown',
    (e) => {
      if (!isFluidEnabled()) return;
      const target = e.target?.closest?.(SELECTOR);
      if (!target) return;
      updatePointer(e);
      target.classList.add('cdx-fluid-pressed');
      spawnWaterWave(target, e.clientX, e.clientY);
      const release = () => target.classList.remove('cdx-fluid-pressed');
      window.addEventListener('pointerup', release, { once: true, passive: true });
      window.addEventListener('pointercancel', release, { once: true, passive: true });
    },
    { passive: true }
  );

  // Public helper for Settings toggles
  window.CloudeXImmersive = {
    isFluidEnabled,
    isReduceMotion: () => localStorage.getItem(PREF_REDUCE) === '1',
    setFluidEnabled(v) {
      localStorage.setItem(PREF_FLUID, v ? '1' : '0');
      applyMotionClasses();
    },
    setReduceMotion(v) {
      localStorage.setItem(PREF_REDUCE, v ? '1' : '0');
      applyMotionClasses();
    },
  };

  applyMotionClasses();
})();
