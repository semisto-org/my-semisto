require "test_helper"
require "hexapdf"

# 7b.4-V1.x T10 (ISC-535, §6.14) — le plan en PDF. Ce banc ne se contente pas
# d'un « ça a produit des octets » : il RE-LIT le PDF généré (format, échelle
# choisie, textes du cartouche). Un export qu'on ne rouvre pas est un export
# qu'on n'a pas vérifié.
class PlanPdfTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @design = Project.create!(hub: hubs(:wallonie), name: "Verger de la cure", kind: "design",
                              creator: @user, access: "all_access")
    @concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @concept = @concept_recording.recordable
    @concept.update!(width_m: 40, height_m: 25)
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept_recording, title: "Verger",
                                recordable: Patch.new(name: "Verger", color: "#5b5781", state: "validated",
                                                      vertices: [ [ 0.1, 0.1 ], [ 0.6, 0.1 ], [ 0.6, 0.6 ], [ 0.1, 0.6 ] ]))
  end

  def pdf_for(concept: @concept, patches: [ @patch ], markers: [])
    PlanPdf.new(design: @design, concept: concept, patch_recordings: patches, marker_recordings: markers)
  end

  # Le texte d'un PDF HexaPDF s'écrit en `[...]TJ`, pas en `(...)Tj`.
  def textes(bytes)
    doc = HexaPDF::Document.new(io: StringIO.new(bytes))
    doc.pages.first.contents.to_s.scan(/\((.*?)\)/).flatten
  end

  test "le PDF sort en A3 paysage et se rouvre sans erreur" do
    bytes = pdf_for.render
    doc = HexaPDF::Document.new(io: StringIO.new(bytes))

    assert_equal 1, doc.pages.count
    assert_equal [ 1191, 842 ], [ doc.pages.first.box.width.round, doc.pages.first.box.height.round ]
  end

  test "l'échelle est NORMALISÉE et tient dans le cadre" do
    # 40 × 25 m sur une zone utile de ~1111 × 712 pt : 1:100 donnerait 1134 pt
    # de large (trop), 1:200 en donne 567 — c'est celle-là.
    assert_equal 200, pdf_for.scale_denominator
    assert_includes PlanPdf::SCALES, pdf_for.scale_denominator

    @concept.update!(width_m: 400, height_m: 250)
    assert_equal 2000, pdf_for(concept: @concept.reload).scale_denominator, "un grand terrain prend une échelle plus large"

    @concept.update!(width_m: 8, height_m: 5)
    assert_equal 50, pdf_for(concept: @concept.reload).scale_denominator, "un petit jardin se dessine plus finement"
  end

  test "le cartouche porte le projet, l'échelle, l'emprise et la date" do
    contenu = textes(pdf_for.render).join(" | ")

    assert_match "Verger de la cure", contenu
    assert_match "Échelle 1:200", contenu.encode("UTF-8", "ISO-8859-1", invalid: :replace)
    assert_match(/1000 m/, contenu, "l'emprise 40 × 25 m est portée au cartouche")
    assert_match(/#{Date.current.year}/, contenu)
    assert_match "Verger", contenu, "la légende nomme les patches"
  end

  test "la barre d'échelle porte un nombre ROND de mètres" do
    contenu = textes(pdf_for.render).join(" | ")
    assert_match(/\b(1|2|5|10|20) m\b/, contenu)
  end

  test "sans scène calée, aucun PDF n'est fabriqué" do
    @concept.update!(width_m: nil, height_m: nil)
    pdf = pdf_for(concept: @concept.reload)

    assert_not pdf.available?
    assert_raises(ArgumentError) { pdf.render }
  end

  test "un patch dégénéré ne fait pas échouer l'export" do
    bancal = Recording.compose!(bucket: @design, creator: @user, parent: @concept_recording, title: "Bancal",
                                recordable: Patch.new(name: "Bancal", color: "pas-une-couleur", state: "sketch",
                                                      vertices: [ [ 0, 0 ], [ 0.2, 0 ], [ 0.2, 0.2 ] ]))
    bytes = pdf_for(patches: [ @patch, bancal ]).render
    assert_operator bytes.bytesize, :>, 1000
    assert_equal 1, HexaPDF::Document.new(io: StringIO.new(bytes)).pages.count
  end

  test "les marqueurs se posent sans casser le rendu" do
    marker = Recording.compose!(bucket: @design, creator: @user, parent: @patch, title: "Pommier",
                                recordable: PlantMarker.new(x: 0.3, y: 0.3, number: 1, species_name: "Pommier"))
    bytes = pdf_for(markers: [ marker ]).render
    assert_equal 1, HexaPDF::Document.new(io: StringIO.new(bytes)).pages.count
  end
end
