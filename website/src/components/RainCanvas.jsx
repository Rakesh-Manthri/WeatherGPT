import { useEffect, useRef } from 'react';

/** Gentle rain streaks over the aurora backdrop. Pauses when the tab
 *  is hidden and respects prefers-reduced-motion. */
export default function RainCanvas() {
  const ref = useRef(null);

  useEffect(() => {
    const canvas = ref.current;
    if (!canvas) return;
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const ctx = canvas.getContext('2d');
    let w, h, drops, raf, running = true;

    const resize = () => {
      w = canvas.width = canvas.offsetWidth;
      h = canvas.height = canvas.offsetHeight;
      const count = Math.min(110, Math.floor(w / 14));
      drops = Array.from({ length: count }, () => ({
        x: Math.random() * w,
        y: Math.random() * h,
        len: 10 + Math.random() * 16,
        speed: 5 + Math.random() * 7,
        drift: -1.1,
        alpha: 0.08 + Math.random() * 0.22,
      }));
    };

    const tick = () => {
      if (!running) return;
      ctx.clearRect(0, 0, w, h);
      ctx.lineWidth = 1;
      ctx.lineCap = 'round';
      for (const d of drops) {
        ctx.strokeStyle = `rgba(125, 211, 252, ${d.alpha})`;
        ctx.beginPath();
        ctx.moveTo(d.x, d.y);
        ctx.lineTo(d.x + d.drift * 2, d.y + d.len);
        ctx.stroke();
        d.y += d.speed;
        d.x += d.drift;
        if (d.y > h) { d.y = -20; d.x = Math.random() * (w + 100); }
      }
      raf = requestAnimationFrame(tick);
    };

    const onVis = () => {
      running = !document.hidden;
      if (running) tick(); else cancelAnimationFrame(raf);
    };

    resize();
    tick();
    window.addEventListener('resize', resize);
    document.addEventListener('visibilitychange', onVis);
    return () => {
      running = false;
      cancelAnimationFrame(raf);
      window.removeEventListener('resize', resize);
      document.removeEventListener('visibilitychange', onVis);
    };
  }, []);

  return <canvas id="rain" ref={ref} aria-hidden="true" />;
}
