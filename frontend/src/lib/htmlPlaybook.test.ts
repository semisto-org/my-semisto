import { describe, expect, it } from "vitest";
import { htmlPlaybook } from "./htmlPlaybook";

describe("htmlPlaybook", () => {
  it("garde le texte mis en forme, les liens sûrs et les images", () => {
    const html = htmlPlaybook(
      '<h2>Titre</h2><p><strong>Gras</strong> et <a href="https://exemple.org" onclick="x()">un lien</a></p>' +
        '<figure class="attachment"><img src="/rails/active_storage/blobs/x.png" alt="Semis" width="400" onerror="x()"><figcaption>Semis</figcaption></figure>',
    );
    expect(html).toBe(
      '<h2>Titre</h2><p><strong>Gras</strong> et <a href="https://exemple.org">un lien</a></p>' +
        '<figure><img src="/rails/active_storage/blobs/x.png" alt="Semis" width="400"><figcaption>Semis</figcaption></figure>',
    );
  });

  it("ne garde un iframe que vers le lecteur YouTube sans cookie ou Vimeo, avec ses seuls attributs", () => {
    const html = htmlPlaybook(
      '<div class="playbook-video"><iframe src="https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ" title="Notre film" srcdoc="x" onload="x()"></iframe></div>' +
        '<iframe src="https://player.vimeo.com/video/123456789"></iframe>' +
        '<iframe src="https://exemple.org/piege"></iframe><iframe src="javascript:alert(1)"></iframe>',
    );
    expect(html).toBe(
      '<div class="playbook-video"><iframe src="https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ" title="Notre film" loading="lazy" allow="fullscreen; picture-in-picture" allowfullscreen=""></iframe></div>' +
        '<iframe src="https://player.vimeo.com/video/123456789" title="Vidéo" loading="lazy" allow="fullscreen; picture-in-picture" allowfullscreen=""></iframe>',
    );
  });

  it("jette scripts, styles et liens dangereux ; déballe ce qu'il ne connaît pas", () => {
    expect(htmlPlaybook('<script>alert(1)</script><style>p{}</style><p><a href="javascript:alert(1)">piège</a> <custom-x>texte</custom-x></p><img src="javascript:x">')).toBe(
      "<p>piège texte</p>",
    );
    expect(htmlPlaybook('<a href="//ailleurs.exemple.org">x</a>')).toBe("x");
    expect(htmlPlaybook('<a href="/\\ailleurs.exemple.org">y</a><img src="/\\ailleurs.exemple.org/x.png"><img src="//ailleurs.exemple.org/x.png">')).toBe("y");
    expect(htmlPlaybook('<a href="/app/playbook">z</a>')).toBe('<a href="/app/playbook">z</a>');
  });
});
