require "test_helper"

# ISC-1491 — ce que Nova lit. Le réseau est remplacé par des pages figées : on
# vérifie l'extraction (les bons blocs PFAF, les sections botaniques de
# Wikipédia, le tri des références), pas la disponibilité des sites.
class PlantoSourcesTest < ActiveSupport::TestCase
  PFAF_HTML = <<~HTML.freeze
    <html><body>
      <span id="ContentPlaceHolder1_lbldisplatinname">Prunus mahaleb - L.</span>
      <span id="ContentPlaceHolder1_lblUSDAhardiness">4-8</span>
      <span id="ContentPlaceHolder1_lblPhystatment">Prunus mahaleb is a deciduous Tree growing to 9 m (29ft) by 9 m (29ft).</span>
      <span id="ContentPlaceHolder1_txtEdibleUses">Edible Parts: <a href="#">Fruit</a> <a href="#">Seed</a><br>Edible Uses: <br><br>The fruit might be edible[177].<br>.</span>
      <script>tracking()</script>
    </body></html>
  HTML

  test "PFAF: the blocks that carry the design criteria, citation marks removed" do
    stub_singleton(Planto::Sources, :get, ->(url, **) { assert_match "LatinName=Prunus+mahaleb", url; PFAF_HTML }) do
      page = Planto::Sources.pfaf("Prunus mahaleb")
      assert_equal "PFAF", page.name
      assert_match "USDA hardiness zones: 4-8.", page.text
      assert_match "deciduous Tree growing to 9 m", page.text
      assert_match "The fruit might be edible.", page.text
      # Les <br> séparent les blocs : « Seed » et « Edible Uses » ne se collent pas.
      assert_match "Edible Parts: Fruit Seed\nEdible Uses:", page.text
      assert_no_match(/tracking|\[177\]/, page.text)
      assert_no_match(/\. \./, page.text) # un <br> après un point ne laisse pas « . . »
    end
  end

  test "PFAF: an unknown plant is a missing page, not an empty source" do
    stub_singleton(Planto::Sources, :get, ->(*, **) { "<html><span id='ContentPlaceHolder1_lbldisplatinname'></span></html>" }) do
      assert_nil Planto::Sources.pfaf("Planta inexistens")
    end
  end

  test "Wikipedia: intro and botanical sections only" do
    extract = "Intro text about the plant that is long enough. #{'x' * 200}\n== Description ==\nA deciduous tree.\n== In popular culture ==\nA song.\n== Cultivation ==\nGrows in sun."
    json = { query: { pages: { "1" => { "title" => "Prunus mahaleb", "extract" => extract } } } }.to_json
    stub_singleton(Planto::Sources, :get, ->(*, **) { json }) do
      page = Planto::Sources.wikipedia("Prunus mahaleb", "en")
      assert_match "A deciduous tree.", page.text
      assert_match "Grows in sun.", page.text
      assert_no_match(/A song/, page.text)
      assert_equal "https://en.wikipedia.org/wiki/Prunus_mahaleb", page.url
    end
  end

  test "references: readable pages only, no duplicates of the fixed sources" do
    species = Plant::Species.create!(latin_name: "Prunus mahaleb")
    [ [ "https://pfaf.org/user/Plant.aspx?LatinName=Prunus+mahaleb", "PFAF" ],
      [ "https://en.wikipedia.org/wiki/Prunus_mahaleb", "Wiki EN" ],
      [ "https://commons.wikimedia.org/wiki/File:x.jpg", "Photo" ],
      [ "https://www.tela-botanica.org/bdtfx-nn-53652", "Tela Botanica" ],
      [ "https://fr.wikipedia.org/wiki/Cerisier_de_Sainte-Lucie", "Wikipédia (FR)" ] ].each do |url, title|
      species.references.create!(url: url, title: title, reference_type: "website")
    end
    urls = Planto::Sources.reference_urls(species).map(&:first)
    assert_equal [ "https://www.tela-botanica.org/bdtfx-nn-53652", "https://fr.wikipedia.org/wiki/Cerisier_de_Sainte-Lucie" ], urls
    assert_equal %w[pfaf wikipedia reference_0 reference_1], Planto::Sources.for(species).map(&:first)
  end
end
