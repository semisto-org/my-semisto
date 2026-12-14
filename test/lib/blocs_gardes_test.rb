require "test_helper"

# Les vidéos, cadres intégrés et blocs dépliables d'un corps venu de la v1 traversent
# l'éditeur comme des blocs atomiques gardés intacts (`BlocsGardes`, via
# `CorpsRicheAvecPieces`). Le serveur n'accepte JAMAIS une telle balise venue du client :
# seul un bloc déjà stocké dans CE corps revient, par un jeton opaque.
class BlocsGardesTest < ActiveSupport::TestCase
  VIDEO = %(<video src="https://exemple.org/v.mp4"></video>).freeze
  CADRE = %(<iframe src="https://exemple.org/carte"></iframe>).freeze
  DEPLIABLE = %(<details><summary>Plus</summary><p>Le détail</p></details>).freeze

  def riche(html) = ActionText::RichText.new(name: "body", body: html)

  # `to_str` : le sérialiseur rend un SafeBuffer, dont le `+` échapperait ce qu'on lui colle.
  def source(rich_text) = CorpsRicheAvecPieces.source_html(rich_text).to_str

  def retour(html, rich_text)
    CorpsRicheAvecPieces.resoudre(html, user: nil, hub: nil, existants: CorpsRicheAvecPieces.sgids_de(rich_text))
  end

  def jetons(html) = Nokogiri::HTML5.fragment(html).css(BlocsGardes::TAG)

  # Les blocs refusés de premier niveau (un `summary` dans un `details` n'est pas un bloc de plus).
  def balises_refusees(html) = BlocsGardes.exterieurs(Nokogiri::HTML5.fragment(html))

  test "à l'aller, chaque bloc refusé de premier niveau devient un jeton opaque, jamais la balise" do
    html = source(riche("<p>Avant</p>#{VIDEO}<p>Milieu</p>#{CADRE}#{DEPLIABLE}"))

    assert_empty balises_refusees(html), "l'éditeur ne reçoit aucun iframe, video ou details"
    assert_equal %w[video cadre depliable], jetons(html).map { _1["genre"] }
    assert jetons(html).all? { _1["cle"].match?(/\Abloc:\h{64}\z/) }
    refute_includes html, "exemple.org", "le contenu du bloc ne sort pas non plus"
    refute_includes html, "Le détail"
    assert_includes html, "Avant"
    assert_includes html, "Milieu"
  end

  test "un bloc dans un bloc ne fait qu'un jeton, avec son contenu" do
    html = source(riche("<details><summary>S</summary>#{VIDEO}</details>"))
    assert_equal [ "depliable" ], jetons(html).map { _1["genre"] }
  end

  test "au retour, le jeton reprend le nœud d'origine du corps stocké, à sa place" do
    stocke = riche("<p>Avant</p>#{VIDEO}<p>Après</p>#{CADRE}")
    renvoye = source(stocke).sub("Avant", "Avant, revu")

    resultat = retour(renvoye, stocke)

    assert_equal %w[video iframe], balises_refusees(resultat).map(&:name)
    assert_equal VIDEO, balises_refusees(resultat).first.to_html
    assert_equal CADRE, balises_refusees(resultat).last.to_html
    assert_includes resultat, "Avant, revu"
    assert_empty jetons(resultat), "aucun jeton ne reste dans le corps enregistré"
  end

  test "la personne peut supprimer un bloc : il ne revient pas" do
    stocke = riche("<p>Avant</p>#{VIDEO}#{CADRE}")
    fragment = Nokogiri::HTML5.fragment(source(stocke))
    fragment.css(BlocsGardes::TAG).first.remove

    resultat = retour(fragment.to_html, stocke)

    assert_equal %w[iframe], balises_refusees(resultat).map(&:name)
  end

  test "la personne peut déplacer un bloc : l'ordre du client est suivi" do
    stocke = riche("<p>A</p>#{VIDEO}<p>B</p>#{CADRE}")
    video, cadre = jetons(source(stocke)).map(&:to_html)
    renvoye = "<p>A</p>#{cadre}<p>B</p>#{video}"

    resultat = retour(renvoye, stocke)

    assert_equal %w[iframe video], balises_refusees(resultat).map(&:name)
  end

  test "un jeton falsifié (clé inventée) est retiré" do
    stocke = riche("<p>Avant</p>#{VIDEO}")
    faux = %(<p>Avant</p><bloc-garde cle="bloc:#{'0' * 64}" genre="video"></bloc-garde>)

    resultat = retour(faux, stocke)

    assert_empty balises_refusees(resultat)
    assert_empty jetons(resultat)
  end

  test "un jeton d'un autre enregistrement est retiré" do
    autre = riche("<p>Ailleurs</p>#{CADRE}")
    ici = riche("<p>Ici</p>#{VIDEO}")
    jeton_etranger = jetons(source(autre)).first.to_html

    resultat = retour("<p>Ici</p>#{jeton_etranger}", ici)

    assert_empty balises_refusees(resultat)
    assert_empty jetons(resultat)
  end

  test "un jeton sur un enregistrement sans bloc (création) est retiré" do
    jeton = jetons(source(riche(VIDEO))).first.to_html

    resultat = CorpsRicheAvecPieces.resoudre("<p>Neuf</p>#{jeton}", user: nil, hub: nil)

    assert_equal "<p>Neuf</p>", resultat
  end

  test "un bloc refusé BRUT envoyé par le client est retiré, même quand le corps porte d'autres blocs" do
    stocke = riche("<p>Avant</p>#{VIDEO}")
    injecte = source(stocke) + CADRE + DEPLIABLE + %(<object data="x"></object><embed src="x">) + %(<audio src="x"></audio>) + %(<dl><dt>a</dt><dd>b</dd></dl>)

    resultat = retour(injecte, stocke)

    assert_equal %w[video], balises_refusees(resultat).map(&:name), "seul le bloc déjà stocké revient"
    refute_includes resultat, "carte"
  end

  test "un bloc brut caché dans un bloc de la page est retiré aussi" do
    stocke = riche("<p>x</p>")

    resultat = retour(%(<blockquote><p>y</p>#{VIDEO}</blockquote>), stocke)

    assert_empty balises_refusees(resultat)
    assert_includes resultat, "<p>y</p>"
  end

  test "un jeton collé deux fois ne duplique pas le bloc" do
    stocke = riche("<p>Avant</p>#{VIDEO}")
    jeton = jetons(source(stocke)).first.to_html

    resultat = retour("<p>Avant</p>#{jeton}#{jeton}", stocke)

    assert_equal 1, balises_refusees(resultat).size
  end

  test "deux blocs identiques se gardent tous les deux, chacun une fois" do
    stocke = riche("#{VIDEO}<p>x</p>#{VIDEO}")
    renvoye = source(stocke)
    assert_equal 2, jetons(renvoye).size

    assert_equal 2, balises_refusees(retour(renvoye, stocke)).size
  end

  test "client à jeton Bearer : le corps brut relu puis renvoyé corrigé garde la vidéo, une seule fois" do
    stocke = riche("<p>Avant</p>#{VIDEO}<p>Fin</p>")

    resultat = retour(stocke.body.to_html.sub("Avant", "Après"), stocke)

    assert_equal [ VIDEO ], balises_refusees(resultat).map(&:to_html)
    assert_includes resultat, "Après"
  end

  test "un bloc brut ET le jeton du même bloc ne donnent qu'un exemplaire (même compteur)" do
    stocke = riche("<p>Avant</p>#{VIDEO}")
    jeton = jetons(source(stocke)).first.to_html

    assert_equal 1, balises_refusees(retour("<p>Avant</p>#{VIDEO}#{jeton}", stocke)).size
    assert_equal 1, balises_refusees(retour("<p>Avant</p>#{jeton}#{VIDEO}", stocke)).size
    assert_equal 1, balises_refusees(retour("<p>Avant</p>#{VIDEO}#{VIDEO}", stocke)).size, "un brut collé deux fois non plus"
  end

  test "deux blocs identiques stockés se gardent tous les deux en brut, pas un de plus" do
    stocke = riche("#{VIDEO}<p>x</p>#{VIDEO}")

    assert_equal 2, balises_refusees(retour(stocke.body.to_html, stocke)).size
    assert_equal 2, balises_refusees(retour(stocke.body.to_html + VIDEO, stocke)).size
  end

  test "un bloc brut qui n'est pas dans le corps stocké est retiré, même d'une autre sorte" do
    stocke = riche("<p>Avant</p>#{VIDEO}")
    autre = %(<iframe src="https://exemple.org/autre"></iframe>)

    resultat = retour("<p>Avant</p>#{VIDEO}#{autre}", stocke)

    assert_equal [ VIDEO ], balises_refusees(resultat).map(&:to_html)
  end

  test "un bloc brut d'un AUTRE enregistrement reste retiré" do
    ailleurs = riche("<p>Ailleurs</p>#{CADRE}")
    ici = riche("<p>Ici</p>#{VIDEO}")

    resultat = retour(ailleurs.body.to_html.sub("Ailleurs", "Ici"), ici)

    assert_empty balises_refusees(resultat)
  end

  test "un bloc brut dans un bloc dépliable stocké revient avec lui, jamais un bloc intérieur isolé" do
    stocke = riche("<p>x</p>#{DEPLIABLE}")

    resultat = retour(stocke.body.to_html, stocke)
    assert_equal [ DEPLIABLE ], balises_refusees(resultat).map(&:to_html)

    seul = retour(%(<p>x</p><details><summary>Autre</summary></details>), stocke)
    assert_empty balises_refusees(seul)
  end

  test "la clé d'un bloc brut relu par le client égale celle du stockage (sérialisation HTML5)" do
    brut = %(<p>x</p><IFRAME SRC="https://exemple.org/c?a=1&amp;b=2" allowfullscreen></IFRAME>)
    stocke = riche(brut)

    assert_equal 1, balises_refusees(retour(stocke.body.to_html, stocke)).size
    assert_equal 1, balises_refusees(retour(ActionText::Content.new(stocke.body.to_html).to_html, stocke)).size
  end

  test "svg et math : un iframe d'un autre espace de noms est retiré, ou gardé s'il est stocké" do
    [ %(<svg><iframe src="https://exemple.org/s"></iframe></svg>), %(<math><iframe src="https://exemple.org/m"></iframe></math>),
      %(<svg><video src="https://exemple.org/v"></video></svg>) ].each do |piege|
      assert_equal 1, balises_refusees(piege).size, "css() voit l'élément refusé dans #{piege}"

      vide = riche("<p>x</p>")
      resultat = retour("<p>x</p>#{piege}", vide)
      assert_empty balises_refusees(resultat), "retiré : #{piege}"

      stocke = riche("<p>x</p>#{piege}")
      assert_equal 1, balises_refusees(retour(stocke.body.to_html, stocke)).size, "gardé quand il est stocké : #{piege}"
      # Côté écran, l'assainisseur écarte `svg` et `math` (balises inconnues de l'éditeur) avec le
      # jeton qu'ils portent : l'éditeur ne reçoit jamais la balise refusée, et ce qu'il renvoie
      # n'en porte aucune.
      assert_empty balises_refusees(source(stocke)), "l'éditeur ne reçoit pas : #{piege}"
      assert_empty balises_refusees(retour(source(stocke), stocke)), "rien ne s'invente au retour : #{piege}"
    end
  end

  test "un jeton aux attributs en trop ne porte rien d'autre que le nœud stocké" do
    stocke = riche("<p>x</p>#{VIDEO}")
    cle = jetons(source(stocke)).first["cle"]
    pirate = %(<bloc-garde cle="#{cle}" genre="video" onclick="x()"><script>alert(1)</script></bloc-garde>)

    resultat = retour(pirate, stocke)

    assert_equal [ VIDEO ], balises_refusees(resultat).map(&:to_html)
    refute_includes resultat, "script"
    refute_includes resultat, "onclick"
  end

  test "les pièces jointes autour d'un bloc gardé suivent leur propre règle" do
    stocke = riche(%(<p>x</p>#{DEPLIABLE}<action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>))

    resultat = retour(source(stocke), stocke)

    assert_equal %w[details], balises_refusees(resultat).map(&:name)
    assert_includes resultat, "horizontal-divider"
  end

  test "relisible? : une vidéo, un cadre, un bloc dépliable ne rendent plus un corps illisible" do
    [ VIDEO, CADRE, DEPLIABLE, %(<dl><dt>a</dt><dd>b</dd></dl>), %(<audio src="x"></audio>) ].each do |bloc|
      assert EditeurRiche.relisible?(riche("<p>x</p>#{bloc}")), bloc
      assert EditeurRiche.relisible_avec_pieces?(riche("<p>x</p>#{bloc}")), bloc
    end
  end

  test "relisible? : ce que CorpsRicheAvecPieces supprimerait reste en lecture seule" do
    refute EditeurRiche.relisible?(riche(%(<p>x</p><action-text-attachment content-type="text/html" content="x"></action-text-attachment>)))
    refute EditeurRiche.relisible?(riche(%(<p>x</p><img src="data:image/png;base64,AAAA">)))
  end

  test "relisible? : une image douteuse DANS un bloc gardé revient telle que stockée, elle ne compte pas" do
    assert EditeurRiche.relisible?(riche(%(<details><summary>S</summary><img src="data:image/png;base64,AAAA"></details>)))
  end

  test "Note#editable_in_app? : un bloc gardé et son contenu ne bloquent pas l'édition d'une note" do
    note = Note.new(body: %(<p>Avant</p><details><summary>S</summary><p>Détail</p></details>))
    assert note.editable_in_app?
  end
end
