// The features page's clips: muted, looping, loaded and played only while on screen. With
// "reduce motion" on, they stay still on their poster, with controls to play them by hand.

function start(doc, win) {
  const clips = [...doc.querySelectorAll("video[data-play-when-seen]")];
  if (!clips.length) return;
  if (win.matchMedia("(prefers-reduced-motion: reduce)").matches || !("IntersectionObserver" in win)) {
    for (const clip of clips) clip.controls = true;
    return;
  }
  const observer = new win.IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        const clip = entry.target;
        if (entry.isIntersecting) {
          clip.preload = "auto";
          clip.play().catch(() => {
            clip.controls = true;
          });
        } else {
          clip.pause();
        }
      }
    },
    { threshold: 0.25 },
  );
  for (const clip of clips) observer.observe(clip);
}

if (typeof document !== "undefined") start(document, window);
