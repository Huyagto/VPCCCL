(() => {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;

  document.documentElement.classList.add("motion-ready");
  const progress = document.createElement("div");
  progress.className = "reading-progress";
  progress.setAttribute("aria-hidden", "true");
  document.body.prepend(progress);

  let progressFrame = 0;
  function updateProgress() {
    progressFrame = 0;
    const scrollable = document.documentElement.scrollHeight - window.innerHeight;
    const fraction = scrollable > 0 ? Math.min(1, Math.max(0, window.scrollY / scrollable)) : 0;
    progress.style.transform = "scaleX(" + fraction + ")";
  }
  function requestProgress() {
    if (!progressFrame) progressFrame = window.requestAnimationFrame(updateProgress);
  }
  updateProgress();
  window.addEventListener("scroll", requestProgress, { passive: true });
  window.addEventListener("resize", requestProgress);
  if ("ResizeObserver" in window) new ResizeObserver(requestProgress).observe(document.body);

  if ("IntersectionObserver" in window) {
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.add("is-revealed");
        observer.unobserve(entry.target);
      }
    }, { threshold: 0.12 });

    const sections = document.querySelectorAll(".work-head, .primary-service, .service-rows a, .story-grid > *, .updates > *, .services article, .feature, .contact figure, .faq details");
    sections.forEach((section, index) => {
      const delay = section.matches(".service-rows a") ? (index % 4) * 45 : 0;
      section.style.setProperty("--reveal-delay", delay + "ms");
      observer.observe(section);
    });
  }

})();

