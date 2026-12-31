require "test_helper"

# Les vidéos, cadres intégrés et blocs dépliables d'un corps venu de la v1 traversent
# l'éditeur comme des blocs atomiques gardés intacts (`PreservedBlocks`, via
# `RichBodyWithAttachments`). Le serveur n'accepte JAMAIS une telle balise venue du client :
# seul un bloc déjà stocké dans CE corps revient, par un jeton opaque.
class PreservedBlocksTest < ActiveSupport::TestCase
  VIDEO = %(<video src="https://exemple.org/v.mp4"></video>).freeze
  FRAME = %(<iframe src="https://exemple.org/carte"></iframe>).freeze
  UNFOLDABLE = %(<details><summary>Plus</summary><p>Le détail</p></details>).freeze

  def rich(html) = ActionText::RichText.new(name: "body", body: html)

  # `to_str` : le sérialiseur rend un SafeBuffer, dont le `+` échapperait ce qu'on lui colle.
  def source(rich_text) = RichBodyWithAttachments.source_html(rich_text).to_str

  def retour(html, rich_text)
    RichBodyWithAttachments.resolve(html, user: nil, hub: nil, existing: RichBodyWithAttachments.sgids_of(rich_text))
  end

  def block_tokens(html) = Nokogiri::HTML5.fragment(html).css(PreservedBlocks::TAG)

  # Les blocs refusés de premier niveau (un `summary` dans un `details` n'est pas un bloc de plus).
  def refused_tags(html) = PreservedBlocks.outer_blocks(Nokogiri::HTML5.fragment(html))

  test "à l'aller, chaque bloc refusé de premier niveau devient un jeton opaque, jamais la balise" do
    html = source(rich("<p>Avant</p>#{VIDEO}<p>Milieu</p>#{FRAME}#{UNFOLDABLE}"))

    assert_empty refused_tags(html), "l'éditeur ne reçoit aucun iframe, video ou details"
    assert_equal %w[video cadre depliable], block_tokens(html).map { _1["genre"] }
    assert block_tokens(html).all? { _1["cle"].match?(/\Abloc:\h{64}\z/) }
    refute_includes html, "exemple.org", "le contenu du bloc ne sort pas non plus"
    refute_includes html, "Le détail"
    assert_includes html, "Avant"
    assert_includes html, "Milieu"
  end

  test "un bloc dans un bloc ne fait qu'un jeton, avec son contenu" do
    html = source(rich("<details><summary>S</summary>#{VIDEO}</details>"))
    assert_equal [ "depliable" ], block_tokens(html).map { _1["genre"] }
  end

  test "au retour, le jeton reprend le nœud d'origine du corps stocké, à sa place" do
    stocke = rich("<p>Avant</p>#{VIDEO}<p>Après</p>#{FRAME}")
    resent = source(stocke).sub("Avant", "Avant, revu")

    result = retour(resent, stocke)

    assert_equal %w[video iframe], refused_tags(result).map(&:name)
    assert_equal VIDEO, refused_tags(result).first.to_html
    assert_equal FRAME, refused_tags(result).last.to_html
    assert_includes result, "Avant, revu"
    assert_empty block_tokens(result), "aucun jeton ne reste dans le corps enregistré"
  end

  test "la personne peut supprimer un bloc : il ne revient pas" do
    stocke = rich("<p>Avant</p>#{VIDEO}#{FRAME}")
    fragment = Nokogiri::HTML5.fragment(source(stocke))
    fragment.css(PreservedBlocks::TAG).first.remove

    result = retour(fragment.to_html, stocke)

    assert_equal %w[iframe], refused_tags(result).map(&:name)
  end

  test "la personne peut déplacer un bloc : l'ordre du client est suivi" do
    stocke = rich("<p>A</p>#{VIDEO}<p>B</p>#{FRAME}")
    video, frame = block_tokens(source(stocke)).map(&:to_html)
    resent = "<p>A</p>#{frame}<p>B</p>#{video}"

    result = retour(resent, stocke)

    assert_equal %w[iframe video], refused_tags(result).map(&:name)
  end

  test "un jeton falsifié (clé inventée) est retiré" do
    stocke = rich("<p>Avant</p>#{VIDEO}")
    no = %(<p>Avant</p><bloc-garde cle="bloc:#{'0' * 64}" genre="video"></bloc-garde>)

    result = retour(no, stocke)

    assert_empty refused_tags(result)
    assert_empty block_tokens(result)
  end

  test "un jeton d'un autre enregistrement est retiré" do
    other = rich("<p>Ailleurs</p>#{FRAME}")
    here = rich("<p>Ici</p>#{VIDEO}")
    foreign_token = block_tokens(source(other)).first.to_html

    result = retour("<p>Ici</p>#{foreign_token}", here)

    assert_empty refused_tags(result)
    assert_empty block_tokens(result)
  end

  test "un jeton sur un enregistrement sans bloc (création) est retiré" do
    token = block_tokens(source(rich(VIDEO))).first.to_html

    result = RichBodyWithAttachments.resolve("<p>Neuf</p>#{token}", user: nil, hub: nil)

    assert_equal "<p>Neuf</p>", result
  end

  test "un bloc refusé BRUT envoyé par le client est retiré, même quand le corps porte d'autres blocs" do
    stocke = rich("<p>Avant</p>#{VIDEO}")
    injected = source(stocke) + FRAME + UNFOLDABLE + %(<object data="x"></object><embed src="x">) + %(<audio src="x"></audio>) + %(<dl><dt>a</dt><dd>b</dd></dl>)

    result = retour(injected, stocke)

    assert_equal %w[video], refused_tags(result).map(&:name), "seul le bloc déjà stocké revient"
    refute_includes result, "carte"
  end

  test "un bloc brut caché dans un bloc de la page est retiré aussi" do
    stocke = rich("<p>x</p>")

    result = retour(%(<blockquote><p>y</p>#{VIDEO}</blockquote>), stocke)

    assert_empty refused_tags(result)
    assert_includes result, "<p>y</p>"
  end

  test "un jeton collé deux fois ne duplique pas le bloc" do
    stocke = rich("<p>Avant</p>#{VIDEO}")
    token = block_tokens(source(stocke)).first.to_html

    result = retour("<p>Avant</p>#{token}#{token}", stocke)

    assert_equal 1, refused_tags(result).size
  end

  test "deux blocs identiques se gardent tous les deux, chacun une fois" do
    stocke = rich("#{VIDEO}<p>x</p>#{VIDEO}")
    resent = source(stocke)
    assert_equal 2, block_tokens(resent).size

    assert_equal 2, refused_tags(retour(resent, stocke)).size
  end

  test "client à jeton Bearer : le corps brut relu puis renvoyé corrigé garde la vidéo, une seule fois" do
    stocke = rich("<p>Avant</p>#{VIDEO}<p>Fin</p>")

    result = retour(stocke.body.to_html.sub("Avant", "Après"), stocke)

    assert_equal [ VIDEO ], refused_tags(result).map(&:to_html)
    assert_includes result, "Après"
  end

  test "un bloc brut ET le jeton du même bloc ne donnent qu'un exemplaire (même compteur)" do
    stocke = rich("<p>Avant</p>#{VIDEO}")
    token = block_tokens(source(stocke)).first.to_html

    assert_equal 1, refused_tags(retour("<p>Avant</p>#{VIDEO}#{token}", stocke)).size
    assert_equal 1, refused_tags(retour("<p>Avant</p>#{token}#{VIDEO}", stocke)).size
    assert_equal 1, refused_tags(retour("<p>Avant</p>#{VIDEO}#{VIDEO}", stocke)).size, "un brut collé deux fois non plus"
  end

  test "deux blocs identiques stockés se gardent tous les deux en brut, pas un de plus" do
    stocke = rich("#{VIDEO}<p>x</p>#{VIDEO}")

    assert_equal 2, refused_tags(retour(stocke.body.to_html, stocke)).size
    assert_equal 2, refused_tags(retour(stocke.body.to_html + VIDEO, stocke)).size
  end

  test "un bloc brut qui n'est pas dans le corps stocké est retiré, même d'une autre sorte" do
    stocke = rich("<p>Avant</p>#{VIDEO}")
    other = %(<iframe src="https://exemple.org/autre"></iframe>)

    result = retour("<p>Avant</p>#{VIDEO}#{other}", stocke)

    assert_equal [ VIDEO ], refused_tags(result).map(&:to_html)
  end

  test "un bloc brut d'un AUTRE enregistrement reste retiré" do
    elsewhere = rich("<p>Ailleurs</p>#{FRAME}")
    here = rich("<p>Ici</p>#{VIDEO}")

    result = retour(elsewhere.body.to_html.sub("Ailleurs", "Ici"), here)

    assert_empty refused_tags(result)
  end

  test "un bloc brut dans un bloc dépliable stocké revient avec lui, jamais un bloc intérieur isolé" do
    stocke = rich("<p>x</p>#{UNFOLDABLE}")

    result = retour(stocke.body.to_html, stocke)
    assert_equal [ UNFOLDABLE ], refused_tags(result).map(&:to_html)

    single = retour(%(<p>x</p><details><summary>Autre</summary></details>), stocke)
    assert_empty refused_tags(single)
  end

  test "la clé d'un bloc brut relu par le client égale celle du stockage (sérialisation HTML5)" do
    raw = %(<p>x</p><IFRAME SRC="https://exemple.org/c?a=1&amp;b=2" allowfullscreen></IFRAME>)
    stocke = rich(raw)

    assert_equal 1, refused_tags(retour(stocke.body.to_html, stocke)).size
    assert_equal 1, refused_tags(retour(ActionText::Content.new(stocke.body.to_html).to_html, stocke)).size
  end

  test "svg et math : un iframe d'un autre espace de noms est retiré, ou gardé s'il est stocké" do
    [ %(<svg><iframe src="https://exemple.org/s"></iframe></svg>), %(<math><iframe src="https://exemple.org/m"></iframe></math>),
      %(<svg><video src="https://exemple.org/v"></video></svg>) ].each do |trap|
      assert_equal 1, refused_tags(trap).size, "css() voit l'élément refusé dans #{trap}"

      empty = rich("<p>x</p>")
      result = retour("<p>x</p>#{trap}", empty)
      assert_empty refused_tags(result), "retiré : #{trap}"

      stocke = rich("<p>x</p>#{trap}")
      assert_equal 1, refused_tags(retour(stocke.body.to_html, stocke)).size, "gardé quand il est stocké : #{trap}"
      # Côté écran, l'assainisseur écarte `svg` et `math` (balises inconnues de l'éditeur) avec le
      # jeton qu'ils portent : l'éditeur ne reçoit jamais la balise refusée, et ce qu'il renvoie
      # n'en porte aucune.
      assert_empty refused_tags(source(stocke)), "l'éditeur ne reçoit pas : #{trap}"
      assert_empty refused_tags(retour(source(stocke), stocke)), "rien ne s'invente au retour : #{trap}"
    end
  end

  test "un jeton aux attributs en trop ne porte rien d'autre que le nœud stocké" do
    stocke = rich("<p>x</p>#{VIDEO}")
    key = block_tokens(source(stocke)).first["cle"]
    pirate = %(<bloc-garde cle="#{key}" genre="video" onclick="x()"><script>alert(1)</script></bloc-garde>)

    result = retour(pirate, stocke)

    assert_equal [ VIDEO ], refused_tags(result).map(&:to_html)
    refute_includes result, "script"
    refute_includes result, "onclick"
  end

  test "les pièces jointes autour d'un bloc gardé suivent leur propre règle" do
    stocke = rich(%(<p>x</p>#{UNFOLDABLE}<action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>))

    result = retour(source(stocke), stocke)

    assert_equal %w[details], refused_tags(result).map(&:name)
    assert_includes result, "horizontal-divider"
  end

  test "relisible? : une vidéo, un cadre, un bloc dépliable ne rendent plus un corps illisible" do
    [ VIDEO, FRAME, UNFOLDABLE, %(<dl><dt>a</dt><dd>b</dd></dl>), %(<audio src="x"></audio>) ].each do |block|
      assert RichEditor.readable_back?(rich("<p>x</p>#{block}")), block
      assert RichEditor.readable_back_with_attachments?(rich("<p>x</p>#{block}")), block
    end
  end

  test "relisible? : ce que CorpsRicheAvecPieces supprimerait reste en lecture seule" do
    refute RichEditor.readable_back?(rich(%(<p>x</p><action-text-attachment content-type="text/html" content="x"></action-text-attachment>)))
    refute RichEditor.readable_back?(rich(%(<p>x</p><img src="data:image/png;base64,AAAA">)))
  end

  test "relisible? : une image douteuse DANS un bloc gardé revient telle que stockée, elle ne compte pas" do
    assert RichEditor.readable_back?(rich(%(<details><summary>S</summary><img src="data:image/png;base64,AAAA"></details>)))
  end

  test "Note#editable_in_app? : un bloc gardé et son contenu ne bloquent pas l'édition d'une note" do
    note = Note.new(body: %(<p>Avant</p><details><summary>S</summary><p>Détail</p></details>))
    assert note.editable_in_app?
  end
end
