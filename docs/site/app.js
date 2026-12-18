// The Tabanarchy project page: source and release links, copy buttons, folding and the
// jump arrows. The switcher itself is shown on video (docs/media/demo.mp4, made by
// tools/make-media from the stage in tools/stage/).
(() => {
  'use strict';

  const $ = (selector, root = document) => root.querySelector(selector);

  // The source links: from the tabanarchy-repo meta tag, once the repository is public.
  const repoUrl = document.querySelector('meta[name="tabanarchy-repo"]')?.content || '';
  if (/^https:\/\/github\.com\/[\w.-]+\/[\w.-]+$/.test(repoUrl)) {
    const repo = $('#repo');
    repo.href = repoUrl;
    repo.hidden = false;
    for (const link of document.querySelectorAll('.repo-link')) {
      link.href = repoUrl;
      link.hidden = false;
    }
    $('.repo-foot').hidden = false;
    // The install command names the repository.
    for (const code of document.querySelectorAll('#install pre code')) {
      code.textContent = code.textContent.replace('https://github.com/<owner>/tabanarchy', repoUrl);
    }
  }

  // The latest release, from the tabanarchy-version meta tag (filled in when published).
  const version = document.querySelector('meta[name="tabanarchy-version"]')?.content;
  if (/^\d+\.\d+\.\d+$/.test(version || '')) {
    for (const element of document.querySelectorAll('.version')) {
      element.querySelector('.version-number').textContent = version;
      element.querySelector('.version-link').href = repoUrl ? `${repoUrl}/releases/tag/v${version}` : '#install';
      element.hidden = false;
    }
  }

  // Copy buttons: the code block after each heading.
  for (const button of document.querySelectorAll('.copy-code')) {
    button.addEventListener('click', async () => {
      const code = button.closest('.code-head').nextElementSibling.querySelector('code');
      try {
        await navigator.clipboard.writeText(code.textContent);
        button.textContent = 'Copied';
      } catch {
        button.textContent = 'Select and copy';
      }
      setTimeout(() => { button.textContent = 'Copy'; }, 1600);
    });
  }

  // The reference folds away on phones (each part opens with a tap); open on wider screens.
  if (window.matchMedia('(max-width: 860px)').matches) {
    document.querySelectorAll('details.ref').forEach((d) => { d.open = false; });
  }

  // Floating jump arrows: hidden near the top, up and down in between, up only at the bottom.
  {
    const jump = $('.jump');
    const up = $('.jump-up');
    const down = $('.jump-down');
    const place = () => {
      const y = window.scrollY;
      const bottom = document.documentElement.scrollHeight - window.innerHeight;
      jump.hidden = y < 400;
      down.hidden = y >= bottom - 120;
    };
    up.addEventListener('click', () => window.scrollTo({ top: 0 }));
    down.addEventListener('click', () => window.scrollTo({ top: document.documentElement.scrollHeight }));
    window.addEventListener('scroll', place, { passive: true });
    place();
  }
})();
